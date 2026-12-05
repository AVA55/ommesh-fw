/* ============================================================================
 * MeshCore Pure ARM Thumb-2 — Mesh Routing Core (Flood / Direct / Trace / Advert)
 * ============================================================================ */
    .syntax unified
    .thumb
    .include "meshcore_consts.inc"

    .text

/* ----------------------------------------------------------------------------
 * Internal helper: void _mc_update_neighbor(NodeState *node, const Packet *pkt)
 * Inserts or updates 48-byte neighbor entry in node->neighbors[0..15].
 * Entry: +0 pubkey(32), +32 last_seen(4), +36 snr(1), +37 rssi(1), +38 hops(1), +39 flags(1)
 * ---------------------------------------------------------------------------- */
    .type _mc_update_neighbor, %function
    .thumb_func
_mc_update_neighbor:
    push    {r4-r10, lr}
    mov     r4, r0                  /* r4 = node */
    mov     r5, r1                  /* r5 = pkt */
    add     r6, r5, #PKT_OFF_PAYLOAD /* r6 = advert pubkey */

    ldr     r7, [r4, #NODE_OFF_NEIGHBOR_COUNT]
    cmp     r7, #NEIGHBOR_MAX
    it      hi
    movhi   r7, #NEIGHBOR_MAX

    add     r8, r4, #NODE_OFF_NEIGHBORS
    movs    r9, #0                  /* idx */

.Lnbr_scan:
    cmp     r9, r7
    bhs     .Lnbr_not_found

    /* Compare 32-byte pubkey */
    movs    r2, #0
.Lnbr_cmp:
    ldrb    r0, [r8, r2]
    ldrb    r1, [r6, r2]
    cmp     r0, r1
    bne     .Lnbr_next
    adds    r2, r2, #1
    cmp     r2, #MC_PUB_KEY_SIZE
    blo     .Lnbr_cmp

    /* Matched existing entry at r8 */
    b       .Lnbr_fill

.Lnbr_next:
    add     r8, r8, #NEIGHBOR_STRIDE
    adds    r9, r9, #1
    b       .Lnbr_scan

.Lnbr_not_found:
    cmp     r7, #NEIGHBOR_MAX
    blo     .Lnbr_append
    /* Full: overwrite slot 0 */
    add     r8, r4, #NODE_OFF_NEIGHBORS
    b       .Lnbr_copy_key

.Lnbr_append:
    /* r8 already points to neighbors[neighbor_count] */
    adds    r7, r7, #1
    str     r7, [r4, #NODE_OFF_NEIGHBOR_COUNT]

.Lnbr_copy_key:
    movs    r2, #0
.Lnbr_ck_loop:
    ldrb    r0, [r6, r2]
    strb    r0, [r8, r2]
    adds    r2, r2, #1
    cmp     r2, #MC_PUB_KEY_SIZE
    blo     .Lnbr_ck_loop

.Lnbr_fill:
    ldr     r0, [r4, #NODE_OFF_RTC_SEC]
    str     r0, [r8, #32]           /* last_seen */
    ldrb    r0, [r5, #PKT_OFF_SNR]
    strb    r0, [r8, #36]           /* snr */
    ldrb    r0, [r5, #PKT_OFF_RSSI]
    strb    r0, [r8, #37]           /* rssi */
    ldrb    r0, [r5, #PKT_OFF_PATH_LEN]
    and     r0, r0, #MC_PATH_HASH_COUNT_MASK
    strb    r0, [r8, #38]           /* hops */

    ldrh    r1, [r5, #PKT_OFF_PAYLOAD_LEN]
    cmp     r1, #100
    ite     hi
    ldrbhi  r0, [r5, #(PKT_OFF_PAYLOAD + 100)]
    movls   r0, #0
    strb    r0, [r8, #39]           /* advert flags */

    pop     {r4-r10, pc}
    .size _mc_update_neighbor, . - _mc_update_neighbor


/* ----------------------------------------------------------------------------
 * u32 mc_mesh_route_rx(NodeState *node, Packet *pkt)
 * Returns: ROUTE_DROP(0), ROUTE_LOCAL(1), ROUTE_FORWARD_FLOOD(2),
 *          ROUTE_FORWARD_DIRECT(3), ROUTE_FORWARD_TRACE(4)
 * ---------------------------------------------------------------------------- */
    .global mc_mesh_route_rx
    .type mc_mesh_route_rx, %function
    .thumb_func
mc_mesh_route_rx:
    push    {r4-r10, lr}            /* 32 bytes */
    sub     sp, sp, #16             /* 8B hash8 at sp+0; total frame 48B (8B aligned) */
    mov     r4, r0                  /* r4 = node */
    mov     r5, r1                  /* r5 = pkt */

    /* rx_count++ */
    ldr     r0, [r4, #NODE_OFF_RX_COUNT]
    adds    r0, r0, #1
    str     r0, [r4, #NODE_OFF_RX_COUNT]

    /* Phase 2 #58: reject ADVERT packets with payload_len < 100 or > 132 BEFORE seen-table insertion
     * to prevent unsigned-tail flood-dedup bypass! */
    ldrb    r6, [r5, #PKT_OFF_HEADER]
    lsrs    r8, r6, #MC_PH_TYPE_SHIFT
    ands    r8, r8, #MC_PH_TYPE_MASK
    cmp     r8, #MC_PT_ADVERT
    bne     .Lrt_check_seen
    ldrh    r0, [r5, #PKT_OFF_PAYLOAD_LEN]
    cmp     r0, #100
    blo     .Lrt_drop_err
    cmp     r0, #(100 + MC_MAX_ADVERT_DATA_SIZE)
    bhi     .Lrt_drop_err

.Lrt_check_seen:
    /* Compute packet hash and check/add seen table */
    mov     r0, r5
    mov     r1, sp
    bl      mc_packet_hash

    add     r0, r4, #NODE_OFF_SEEN
    mov     r1, sp
    bl      mc_seen_check_add
    cbz     r0, .Lrt_fresh

    /* Duplicate packet -> increment dup_drop_count, return ROUTE_DROP */
    ldr     r0, [r4, #NODE_OFF_DUP_COUNT]
    adds    r0, r0, #1
    str     r0, [r4, #NODE_OFF_DUP_COUNT]
    movs    r0, #ROUTE_DROP
    b       .Lrt_ret

.Lrt_fresh:
    ldrb    r6, [r5, #PKT_OFF_HEADER]
    and     r7, r6, #MC_PH_ROUTE_MASK       /* r7 = route_type */
    lsrs    r8, r6, #MC_PH_TYPE_SHIFT
    ands    r8, r8, #MC_PH_TYPE_MASK        /* r8 = payload_type */

    /* Check if route is DIRECT or TRANSPORT_DIRECT (2 or 3) */
    cmp     r7, #MC_ROUTE_DIRECT
    beq     .Lrt_direct
    cmp     r7, #MC_ROUTE_TRANSPORT_DIRECT
    beq     .Lrt_direct

    /* --- FLOOD / TRANSPORT_FLOOD path --- */
    cmp     r8, #MC_PT_ADVERT
    bne     .Lrt_flood_fwd

    /* Handle FLOOD ADVERT: reject own echoed advert, verify sig, update neighbor */
    ldrh    r0, [r5, #PKT_OFF_PAYLOAD_LEN]
    cmp     r0, #100
    blo     .Lrt_drop_err

    /* Compare payload[0..31] vs node->pub_key[0..31] */
    add     r1, r4, #NODE_OFF_PUB_KEY
    add     r2, r5, #PKT_OFF_PAYLOAD
    movs    r3, #0
.Lrt_self_chk:
    ldrb    r9, [r1, r3]
    ldrb    r10, [r2, r3]
    cmp     r9, r10
    bne     .Lrt_adv_verify
    adds    r3, r3, #1
    cmp     r3, #MC_PUB_KEY_SIZE
    blo     .Lrt_self_chk
    /* Own echoed advert -> drop */
    movs    r0, #ROUTE_DROP
    b       .Lrt_ret

.Lrt_adv_verify:
    mov     r0, r5
    bl      mc_advert_verify_packet
    cmp     r0, #0
    beq     .Lrt_drop_err

    mov     r0, r4
    mov     r1, r5
    bl      _mc_update_neighbor

.Lrt_flood_fwd:
    /* Check repeat_enabled (node->flags bit 0) */
    ldrh    r0, [r4, #NODE_OFF_FLAGS]
    tst     r0, #1
    beq     .Lrt_local

    /* hash_size = (path_len >> 6) + 1; reject reserved 4-byte mode (3); hash_count = path_len & 0x3F */
    ldrb    r9, [r5, #PKT_OFF_PATH_LEN]
    lsrs    r10, r9, #6
    cmp     r10, #3
    beq     .Lrt_drop
    adds    r10, r10, #1            /* r10 = hash_size (1..3) */
    and     r6, r9, #MC_PATH_HASH_COUNT_MASK /* r6 = hash_count */

    /* Check max_hops and cap FLOOD at RPTR_MAX_FLOOD_HOPS (63) (Phase 2 #32) */
    ldrb    r0, [r4, #NODE_OFF_MAX_HOPS]
    cbnz    r0, .Lrt_have_maxh
    movs    r0, #RPTR_MAX_FLOOD_HOPS
.Lrt_have_maxh:
    cmp     r0, #RPTR_MAX_FLOOD_HOPS
    it      hi
    movhi   r0, #RPTR_MAX_FLOOD_HOPS
    cmp     r6, r0
    bhs     .Lrt_drop
    cmp     r6, #RPTR_MAX_FLOOD_HOPS
    bhs     .Lrt_drop

    /* v1.19 (#3682): Scope 0 rule — flood_max_unscoped applies to FLOOD and scope-0 TRANSPORT_FLOOD */
    ldrb    r0, [r4, #NODE_OFF_FLOOD_MAX_UNSCOPED]
    cbz     r0, .Lrt_chk_adv_max
    cmp     r7, #MC_ROUTE_FLOOD
    beq     1f
    cmp     r7, #MC_ROUTE_TRANSPORT_FLOOD
    bne     .Lrt_chk_adv_max
    ldrh    r1, [r5, #PKT_OFF_TC0]
    cbnz    r1, .Lrt_chk_adv_max
1:  cmp     r6, r0
    bhs     .Lrt_local
.Lrt_chk_adv_max:
    cmp     r8, #MC_PT_ADVERT
    bne     .Lrt_chk_path_sz
    ldrb    r0, [r4, #NODE_OFF_FLOOD_MAX_ADVERT]
    cbz     r0, .Lrt_chk_path_sz
    cmp     r6, r0
    bhs     .Lrt_local
.Lrt_chk_path_sz:

    /* Check (hash_count + 1) * hash_size <= MC_MAX_PATH_SIZE (64) */
    adds    r0, r6, #1
    mul     r1, r0, r10
    cmp     r1, #MC_MAX_PATH_SIZE
    bhi     .Lrt_drop

    /* Loop detection: scan existing hops in pkt->path for our pub_key[0..hash_size-1] */
    add     r1, r5, #PKT_OFF_PATH
    add     r2, r4, #NODE_OFF_PUB_KEY
    movs    r3, #0                  /* hop k */
.Lrt_loop_scan:
    cmp     r3, r6
    bhs     .Lrt_append_hop

    movs    r0, #0                  /* byte j */
.Lrt_loop_cmp:
    ldrb    r7, [r1, r0]
    ldrb    r8, [r2, r0]
    cmp     r7, r8
    bne     .Lrt_loop_next
    adds    r0, r0, #1
    cmp     r0, r10
    blo     .Lrt_loop_cmp
    /* Matched our own hash in path -> loop! */
    b       .Lrt_drop

.Lrt_loop_next:
    add     r1, r1, r10
    adds    r3, r3, #1
    b       .Lrt_loop_scan

.Lrt_append_hop:
    /* r1 already points to pkt->path[hash_count * hash_size], r2 = node->pub_key */
    movs    r0, #0
.Lrt_app_loop:
    ldrb    r7, [r2, r0]
    strb    r7, [r1, r0]
    adds    r0, r0, #1
    cmp     r0, r10
    blo     .Lrt_app_loop

    /* Update path_len = (path_len & 0xC0) | (hash_count + 1) */
    and     r9, r9, #0xC0
    adds    r6, r6, #1
    orr     r9, r9, r6
    strb    r9, [r5, #PKT_OFF_PATH_LEN]

    /* fwd_count++ */
    ldr     r0, [r4, #NODE_OFF_FWD_COUNT]
    adds    r0, r0, #1
    str     r0, [r4, #NODE_OFF_FWD_COUNT]

    movs    r0, #ROUTE_FORWARD_FLOOD
    b       .Lrt_ret

    /* --- DIRECT / TRANSPORT_DIRECT path --- */
.Lrt_direct:
    cmp     r8, #MC_PT_TRACE
    beq     .Lrt_trace

    /* Normal direct packet: check path_hash_count */
    ldrb    r9, [r5, #PKT_OFF_PATH_LEN]
    and     r6, r9, #MC_PATH_HASH_COUNT_MASK /* hash_count */
    cbz     r6, .Lrt_direct_local

    /* hash_size = (path_len >> 6) + 1 */
    lsrs    r10, r9, #6
    adds    r10, r10, #1

    /* Match first hop hash pkt->path[0..hash_size-1] against node->pub_key */
    add     r1, r5, #PKT_OFF_PATH
    add     r2, r4, #NODE_OFF_PUB_KEY
    movs    r0, #0
.Lrt_dir_cmp:
    ldrb    r3, [r1, r0]
    ldrb    r7, [r2, r0]
    cmp     r3, r7
    bne     .Lrt_drop
    adds    r0, r0, #1
    cmp     r0, r10
    blo     .Lrt_dir_cmp

    /* Check repeat_enabled */
    ldrh    r0, [r4, #NODE_OFF_FLAGS]
    tst     r0, #1
    beq     .Lrt_drop

    /* Strip first hop: shift (hash_count - 1) * hash_size bytes left by hash_size */
    subs    r6, r6, #1
    mul     r2, r6, r10             /* remaining bytes */
    add     r0, r5, #PKT_OFF_PATH   /* dst */
    add     r1, r0, r10             /* src */
    cbz     r2, .Lrt_dir_shifted
.Lrt_dir_shift:
    ldrb    r3, [r1], #1
    strb    r3, [r0], #1
    subs    r2, r2, #1
    bne     .Lrt_dir_shift

.Lrt_dir_shifted:
    and     r9, r9, #0xC0
    orr     r9, r9, r6
    strb    r9, [r5, #PKT_OFF_PATH_LEN]

    ldr     r0, [r4, #NODE_OFF_FWD_COUNT]
    adds    r0, r0, #1
    str     r0, [r4, #NODE_OFF_FWD_COUNT]

    movs    r0, #ROUTE_FORWARD_DIRECT
    b       .Lrt_ret

.Lrt_direct_local:
    /* Zero-hop direct: if ADVERT, verify and record neighbor */
    cmp     r8, #MC_PT_ADVERT
    bne     .Lrt_local
    mov     r0, r5
    bl      mc_advert_verify_packet
    cmp     r0, #0
    beq     .Lrt_drop_err
    mov     r0, r4
    mov     r1, r5
    bl      _mc_update_neighbor
    b       .Lrt_local

    /* --- DIRECT TRACE path (Phase 2 #50: cap TRACE path at 63 hops) --- */
.Lrt_trace:
    ldrh    r6, [r5, #PKT_OFF_PAYLOAD_LEN]
    cmp     r6, #9
    blo     .Lrt_drop
    ldrb    r9, [r5, #PKT_OFF_PATH_LEN]
    cmp     r9, #MC_MAX_PATH_SIZE
    bhs     .Lrt_drop

    /* flags = payload[8], path_sz = flags & 3, hash_len = 1 << path_sz */
    ldrb    r0, [r5, #(PKT_OFF_PAYLOAD + 8)]
    and     r0, r0, #3
    movs    r10, #1
    lsl     r10, r10, r0            /* r10 = hash_len */
    lsl     r7, r9, r0              /* r7 = offset = path_len << path_sz */
    sub     r8, r6, #9              /* r8 = available hash bytes */

    /* Validate trace hop table: avail % hash_len == 0 and (avail / hash_len) <= 63 (#50) */
    subs    r1, r10, #1
    tst     r8, r1
    bne     .Lrt_drop
    lsr     r1, r8, r0
    cmp     r1, #RPTR_MAX_TRACE_HOPS
    bhi     .Lrt_drop

    cmp     r7, r8
    bhs     .Lrt_local              /* reached destination */

    /* Check offset + hash_len <= avail */
    add     r0, r7, r10
    cmp     r0, r8
    bhi     .Lrt_drop

    /* Compare payload[9 + offset .. + hash_len] with node->pub_key */
    add     r1, r5, #(PKT_OFF_PAYLOAD + 9)
    add     r1, r1, r7
    add     r2, r4, #NODE_OFF_PUB_KEY
    movs    r0, #0
.Lrt_tr_cmp:
    ldrb    r3, [r1, r0]
    ldrb    r8, [r2, r0]
    cmp     r3, r8
    bne     .Lrt_drop
    adds    r0, r0, #1
    cmp     r0, r10
    blo     .Lrt_tr_cmp

    /* Must have repeat_enabled and path_len < RPTR_MAX_TRACE_HOPS (63) (#50) */
    ldrh    r0, [r4, #NODE_OFF_FLAGS]
    tst     r0, #1
    beq     .Lrt_drop
    cmp     r9, #RPTR_MAX_TRACE_HOPS
    bhs     .Lrt_drop

    /* Append pkt->snr to pkt->path[path_len++] */
    ldrb    r0, [r5, #PKT_OFF_SNR]
    add     r1, r5, #PKT_OFF_PATH
    strb    r0, [r1, r9]
    adds    r9, r9, #1
    strb    r9, [r5, #PKT_OFF_PATH_LEN]

    ldr     r0, [r4, #NODE_OFF_FWD_COUNT]
    adds    r0, r0, #1
    str     r0, [r4, #NODE_OFF_FWD_COUNT]

    movs    r0, #ROUTE_FORWARD_TRACE
    b       .Lrt_ret

.Lrt_drop_err:
    ldr     r0, [r4, #NODE_OFF_ERR_COUNT]
    adds    r0, r0, #1
    str     r0, [r4, #NODE_OFF_ERR_COUNT]
.Lrt_drop:
    movs    r0, #ROUTE_DROP
    b       .Lrt_ret

.Lrt_local:
    movs    r0, #ROUTE_LOCAL

.Lrt_ret:
    add     sp, sp, #16
    pop     {r4-r10, pc}
    .size mc_mesh_route_rx, . - mc_mesh_route_rx
