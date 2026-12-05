/* ============================================================================
 * MeshCore Pure Assembly (RV32IMAC) — Mesh Packet Routing & Neighbor Table
 * Implements:
 *   mc_mesh_route_rx(NodeState *node, Packet *pkt) -> u32 action
 * Return actions:
 *   ROUTE_DROP (0), ROUTE_LOCAL (1), ROUTE_FORWARD_FLOOD (2),
 *   ROUTE_FORWARD_DIRECT (3), ROUTE_FORWARD_TRACE (4)
 * ============================================================================ */

.include "meshcore_consts.inc"

/* ----------------------------------------------------------------------------
 * Helper: update neighbor table on verified ADVERT
 *   a0 = node, a1 = pkt
 *   Neighbor layout (48 bytes):
 *     +0..31: pub_key[32]
 *     +32..35: last_seen (u32)
 *     +36: snr (i8)
 *     +37: rssi (u8)
 *     +38: hops (u8)
 *     +39: flags (u8)
 *     +40..47: reserved
 * ---------------------------------------------------------------------------- */
.section .text.mc_mesh_update_neighbor, "ax", @progbits
.balign 4
.type mc_mesh_update_neighbor, @function
mc_mesh_update_neighbor:
    lw      t0, NODE_OFF_NEIGHBOR_COUNT(a0)
    li      t1, NEIGHBOR_MAX
    bleu    t0, t1, .Lnbr_cnt_ok
    mv      t0, t1
.Lnbr_cnt_ok:
    addi    t2, a0, NODE_OFF_NEIGHBORS  /* base ptr */
    addi    t3, a1, PKT_OFF_PAYLOAD     /* advert pubkey ptr */
    li      t4, 0                       /* i = 0 */
    mv      a2, zero                    /* oldest_idx = 0 */
    li      a3, -1                      /* oldest_ts = 0xFFFFFFFF */

.Lnbr_search:
    bgeu    t4, t0, .Lnbr_not_found
    /* Track oldest entry in case table is full */
    lw      t5, 32(t2)
    bgeu    t5, a3, .Lnbr_cmp_key
    mv      a3, t5
    mv      a2, t4

.Lnbr_cmp_key:
    /* Compare 32-byte pub_key at t2 vs t3 */
    li      t5, 0
.Lnbr_cmp_loop:
    add     t6, t2, t5
    lbu     t6, 0(t6)
    add     a4, t3, t5
    lbu     a4, 0(a4)
    bne     t6, a4, .Lnbr_next
    addi    t5, t5, 1
    li      a4, MC_PUB_KEY_SIZE
    bltu    t5, a4, .Lnbr_cmp_loop
    /* Found existing neighbor at t2! */
    j       .Lnbr_write_slot

.Lnbr_next:
    addi    t2, t2, NEIGHBOR_STRIDE
    addi    t4, t4, 1
    j       .Lnbr_search

.Lnbr_not_found:
    /* If count < NEIGHBOR_MAX, use slot count and increment count */
    li      t1, NEIGHBOR_MAX
    bgeu    t0, t1, .Lnbr_evict
    li      t5, NEIGHBOR_STRIDE
    mul     t5, t0, t5
    addi    t2, a0, NODE_OFF_NEIGHBORS
    add     t2, t2, t5
    addi    t0, t0, 1
    sw      t0, NODE_OFF_NEIGHBOR_COUNT(a0)
    j       .Lnbr_write_slot

.Lnbr_evict:
    li      t5, NEIGHBOR_STRIDE
    mul     t5, a2, t5
    addi    t2, a0, NODE_OFF_NEIGHBORS
    add     t2, t2, t5

.Lnbr_write_slot:
    /* Copy 32-byte pub_key from t3 to t2 */
    li      t5, 0
.Lnbr_copy_pub:
    add     t6, t3, t5
    lbu     t6, 0(t6)
    add     a4, t2, t5
    sb      t6, 0(a4)
    addi    t5, t5, 1
    li      a4, MC_PUB_KEY_SIZE
    bltu    t5, a4, .Lnbr_copy_pub

    /* Write last_seen, snr, rssi, hops, flags */
    lw      t5, NODE_OFF_RTC_SEC(a0)
    sw      t5, 32(t2)
    lbu     t5, PKT_OFF_SNR(a1)
    sb      t5, 36(t2)
    lbu     t5, PKT_OFF_RSSI(a1)
    sb      t5, 37(t2)
    lbu     t5, PKT_OFF_PATH_LEN(a1)
    andi    t5, t5, MC_PATH_HASH_COUNT_MASK
    sb      t5, 38(t2)

    /* flags = app_data[0] if payload_len > 100 else 0 */
    lhu     t5, PKT_OFF_PAYLOAD_LEN(a1)
    li      t6, 100
    li      a4, 0
    bleu    t5, t6, .Lnbr_store_flags
    lbu     a4, (PKT_OFF_PAYLOAD + 100)(a1)
.Lnbr_store_flags:
    sb      a4, 39(t2)
    sw      zero, 40(t2)
    sw      zero, 44(t2)
    ret
.size mc_mesh_update_neighbor, .-mc_mesh_update_neighbor

/* ----------------------------------------------------------------------------
 * u32 mc_mesh_route_rx(NodeState *node, Packet *pkt)
 *   a0 = node, a1 = pkt
 *   Returns ROUTE_* action code.
 * ---------------------------------------------------------------------------- */
.section .text.mc_mesh_route_rx, "ax", @progbits
.balign 4
.globl mc_mesh_route_rx
.type mc_mesh_route_rx, @function
mc_mesh_route_rx:
    beqz    a0, .Lrt_null_drop
    beqz    a1, .Lrt_null_drop

    /* Stack layout (48 bytes, 16-byte aligned):
     *   0..7:   hash8 (8 bytes)
     *   16..39: saved ra, s0, s1, s2, s3, s4
     */
    addi    sp, sp, -48
    sw      ra, 16(sp)
    sw      s0, 20(sp)
    sw      s1, 24(sp)
    sw      s2, 28(sp)
    sw      s3, 32(sp)
    sw      s4, 36(sp)

    mv      s0, a0                      /* s0 = node */
    mv      s1, a1                      /* s1 = pkt */

    /* Increment rx_count */
    lw      t0, NODE_OFF_RX_COUNT(s0)
    addi    t0, t0, 1
    sw      t0, NODE_OFF_RX_COUNT(s0)

    /* Extract route (s2) and payload_type (s3) */
    lbu     t0, PKT_OFF_HEADER(s1)
    andi    s2, t0, MC_PH_ROUTE_MASK
    srli    s3, t0, MC_PH_TYPE_SHIFT
    andi    s3, s3, MC_PH_TYPE_MASK

    /* Compute packet hash8 onto stack[0..7] */
    mv      a0, s1
    mv      a1, sp
    call    mc_packet_hash

    /* Check if route is DIRECT (route == 2 or route == 3 -> route >= 2) */
    li      t0, MC_ROUTE_DIRECT
    bltu    s2, t0, .Lrt_flood_or_general

    /* --- DIRECT TRACE handling --- */
    li      t0, MC_PT_TRACE
    bne     s3, t0, .Lrt_direct_normal

    lhu     t1, PKT_OFF_PAYLOAD_LEN(s1)
    li      t0, 9
    bltu    t1, t0, .Lrt_drop
    /* FIX #50: TRACE path_len must not exceed RPTR_MAX_TRACE_HOPS (63)
     * so 6-bit SNR count never overflows into bits 6..7. */
    lbu     t2, PKT_OFF_PATH_LEN(s1)    /* path_len = SNR count */
    li      t0, RPTR_MAX_TRACE_HOPS
    bgtu    t2, t0, .Lrt_drop

    lbu     t3, (PKT_OFF_PAYLOAD + 8)(s1) /* flags */
    andi    t3, t3, 0x03                /* path_sz = 0..3 */
    addi    t4, t1, -9                  /* trace_len = payload_len - 9 */
    /* FIX #50: valid_trace_path — trace_len aligned to hash_len and <= 63 hops */
    li      t6, 1
    sll     t6, t6, t3                  /* hash_len = 1 << path_sz */
    addi    t0, t6, -1
    and     t0, t4, t0
    bnez    t0, .Lrt_drop               /* misaligned trace path */
    srl     t0, t4, t3                  /* total_hops = trace_len / hash_len */
    li      t5, RPTR_MAX_TRACE_HOPS
    bgtu    t0, t5, .Lrt_drop           /* > 63 trace hops */
    sll     t5, t2, t3                  /* offset = path_len << path_sz */

    /* If offset >= trace_len: reached end of trace -> local delivery */
    bltu    t5, t4, .Lrt_trace_hop
    addi    a0, s0, NODE_OFF_SEEN
    mv      a1, sp
    call    mc_seen_check_add
    bnez    a0, .Lrt_dup_drop
    li      a0, ROUTE_LOCAL
    j       .Lrt_ret

.Lrt_trace_hop:
    /* hash_len = 1 << path_sz; start = 9 + offset */
    li      t6, 1
    sll     t6, t6, t3                  /* hash_len */
    addi    a2, t5, 9                   /* start */
    add     a3, a2, t6
    bgtu    a3, t1, .Lrt_drop           /* out of bounds */

    /* Compare pkt->payload[start..+hash_len] vs node->pub_key[0..+hash_len] */
    addi    a4, s1, PKT_OFF_PAYLOAD
    add     a4, a4, a2
    addi    a5, s0, NODE_OFF_PUB_KEY
    li      a6, 0
.Lrt_trace_cmp:
    add     t0, a4, a6
    lbu     t0, 0(t0)
    add     a3, a5, a6
    lbu     a3, 0(a3)
    bne     t0, a3, .Lrt_drop
    addi    a6, a6, 1
    bltu    a6, t6, .Lrt_trace_cmp

    /* Matched! FIX #50: check path_len < RPTR_MAX_TRACE_HOPS (63) and repeat_enabled */
    li      t0, RPTR_MAX_TRACE_HOPS
    bgeu    t2, t0, .Lrt_drop
    lhu     t0, NODE_OFF_FLAGS(s0)
    andi    t0, t0, 1
    beqz    t0, .Lrt_drop

    /* Dedup check */
    addi    a0, s0, NODE_OFF_SEEN
    mv      a1, sp
    call    mc_seen_check_add
    bnez    a0, .Lrt_dup_drop

    /* Append SNR byte at pkt->path[path_len], path_len++ */
    lbu     t2, PKT_OFF_PATH_LEN(s1)
    lbu     t0, PKT_OFF_SNR(s1)
    addi    t1, s1, PKT_OFF_PATH
    add     t1, t1, t2
    sb      t0, 0(t1)
    addi    t2, t2, 1
    sb      t2, PKT_OFF_PATH_LEN(s1)

    lw      t0, NODE_OFF_FWD_COUNT(s0)
    addi    t0, t0, 1
    sw      t0, NODE_OFF_FWD_COUNT(s0)
    li      a0, ROUTE_FORWARD_TRACE
    j       .Lrt_ret

    /* --- DIRECT non-TRACE --- */
.Lrt_direct_normal:
    lbu     t2, PKT_OFF_PATH_LEN(s1)
    andi    t3, t2, MC_PATH_HASH_COUNT_MASK /* cnt */
    beqz    t3, .Lrt_flood_or_general   /* 0-hop direct -> dedup + local */

    /* Multi-hop direct: check first hop hash vs own pub_key */
    srli    t4, t2, 6
    addi    t4, t4, 1                   /* hs = 1..3 */
    addi    a4, s1, PKT_OFF_PATH
    addi    a5, s0, NODE_OFF_PUB_KEY
    li      t5, 0
.Lrt_dir_cmp:
    add     t0, a4, t5
    lbu     t0, 0(t0)
    add     t1, a5, t5
    lbu     t1, 0(t1)
    bne     t0, t1, .Lrt_drop           /* not next hop */
    addi    t5, t5, 1
    bltu    t5, t4, .Lrt_dir_cmp

    /* Repeat enabled? */
    lhu     t0, NODE_OFF_FLAGS(s0)
    andi    t0, t0, 1
    beqz    t0, .Lrt_drop

    /* Dedup check */
    addi    a0, s0, NODE_OFF_SEEN
    mv      a1, sp
    call    mc_seen_check_add
    bnez    a0, .Lrt_dup_drop

    /* Strip first hop: shift path[hs .. cnt*hs] left by hs bytes */
    lbu     t2, PKT_OFF_PATH_LEN(s1)
    andi    t3, t2, MC_PATH_HASH_COUNT_MASK
    srli    t4, t2, 6
    addi    t4, t4, 1                   /* hs */
    addi    t5, t3, -1                  /* new_cnt = cnt - 1 */
    mul     t6, t5, t4                  /* rem_bytes = new_cnt * hs */

    addi    a4, s1, PKT_OFF_PATH        /* dst = path[0] */
    add     a5, a4, t4                  /* src = path[hs] */
    beqz    t6, .Lrt_dir_shift_done
.Lrt_dir_shift:
    lbu     t0, 0(a5)
    sb      t0, 0(a4)
    addi    a4, a4, 1
    addi    a5, a5, 1
    addi    t6, t6, -1
    bnez    t6, .Lrt_dir_shift
.Lrt_dir_shift_done:
    /* Store updated path_len = (path_len & 0xC0) | new_cnt */
    andi    t2, t2, 0xC0
    or      t2, t2, t5
    sb      t2, PKT_OFF_PATH_LEN(s1)

    lw      t0, NODE_OFF_FWD_COUNT(s0)
    addi    t0, t0, 1
    sw      t0, NODE_OFF_FWD_COUNT(s0)
    li      a0, ROUTE_FORWARD_DIRECT
    j       .Lrt_ret

    /* --- Dedup + ADVERT / Local / Flood Forwarding --- */
.Lrt_flood_or_general:
    /* FIX #58: reject ADVERT with payload_len outside [100, 132] BEFORE SeenTable
     * insertion so unsigned tails > 32B cannot bypass dedup or pollute SeenTable. */
    li      t0, MC_PT_ADVERT
    bne     s3, t0, .Lrt_do_seen
    lhu     t0, PKT_OFF_PAYLOAD_LEN(s1)
    li      t1, 100
    bltu    t0, t1, .Lrt_err_drop
    li      t1, (100 + MC_MAX_ADVERT_DATA_SIZE)
    bgtu    t0, t1, .Lrt_err_drop

.Lrt_do_seen:
    addi    a0, s0, NODE_OFF_SEEN
    mv      a1, sp
    call    mc_seen_check_add
    bnez    a0, .Lrt_dup_drop

    /* Special handling for ADVERT */
    li      t0, MC_PT_ADVERT
    bne     s3, t0, .Lrt_after_advert

    /* Reject if our own pub_key echoed back */
    addi    t2, s1, PKT_OFF_PAYLOAD
    addi    t3, s0, NODE_OFF_PUB_KEY
    li      t4, 0
.Lrt_self_adv:
    add     t5, t2, t4
    lbu     t5, 0(t5)
    add     t6, t3, t4
    lbu     t6, 0(t6)
    bne     t5, t6, .Lrt_verify_adv
    addi    t4, t4, 1
    li      t5, MC_PUB_KEY_SIZE
    bltu    t4, t5, .Lrt_self_adv
    j       .Lrt_drop                   /* own advert */

.Lrt_verify_adv:
    mv      a0, s1
    call    mc_advert_verify_packet
    beqz    a0, .Lrt_err_drop

    /* Update neighbor table */
    mv      a0, s0
    mv      a1, s1
    call    mc_mesh_update_neighbor

.Lrt_after_advert:
    /* If DIRECT (0-hop), deliver locally */
    li      t0, MC_ROUTE_DIRECT
    bgeu    s2, t0, .Lrt_local

    /* FLOOD: check repeat_enabled */
    lhu     t0, NODE_OFF_FLAGS(s0)
    andi    t0, t0, 1
    beqz    t0, .Lrt_local

    /* FIX #32: reject invalid hash mode (hs==4), cap FLOOD forwarding at
     * RPTR_MAX_FLOOD_HOPS (63), max_hops, and (cnt+1)*hs <= 64. */
    lbu     t2, PKT_OFF_PATH_LEN(s1)
    andi    t3, t2, MC_PATH_HASH_COUNT_MASK /* cnt */
    srli    t4, t2, 6
    li      t0, 3
    beq     t4, t0, .Lrt_local
    addi    t4, t4, 1                   /* hs (1..3) */

    lbu     t0, NODE_OFF_MAX_HOPS(s0)
    bgeu    t3, t0, .Lrt_local
    li      t0, RPTR_MAX_FLOOD_HOPS
    bgeu    t3, t0, .Lrt_local

    /* v1.19 (#3682): Scope 0 rule — flood_max_unscoped applies to FLOOD and scope-0 TRANSPORT_FLOOD */
    lbu     t0, NODE_OFF_FLOOD_MAX_UNSCOPED(s0)
    beqz    t0, .Lrt_chk_adv_max
    li      t1, MC_ROUTE_FLOOD
    beq     s2, t1, 1f
    li      t1, MC_ROUTE_TRANSPORT_FLOOD
    bne     s2, t1, .Lrt_chk_adv_max
    lhu     t1, PKT_OFF_TC0(s1)
    bnez    t1, .Lrt_chk_adv_max
1:  bgeu    t3, t0, .Lrt_local
.Lrt_chk_adv_max:
    li      t1, MC_PT_ADVERT
    bne     s3, t1, .Lrt_chk_path_sz
    lbu     t0, NODE_OFF_FLOOD_MAX_ADVERT(s0)
    beqz    t0, .Lrt_chk_path_sz
    bgeu    t3, t0, .Lrt_local
.Lrt_chk_path_sz:
    addi    t5, t3, 1
    mul     t6, t5, t4
    li      t0, MC_MAX_PATH_SIZE
    bgtu    t6, t0, .Lrt_local

    /* Loop detection: ensure own pub_key[0..hs] is not already in path */
    beqz    t3, .Lrt_flood_append
    addi    a4, s1, PKT_OFF_PATH
    addi    a5, s0, NODE_OFF_PUB_KEY
    li      t0, 0                       /* hop index 0..cnt-1 */
.Lrt_loop_scan:
    li      t1, 0
.Lrt_loop_cmp:
    add     a2, a4, t1
    lbu     a2, 0(a2)
    add     a3, a5, t1
    lbu     a3, 0(a3)
    bne     a2, a3, .Lrt_loop_next
    addi    t1, t1, 1
    bltu    t1, t4, .Lrt_loop_cmp
    /* Already in path -> loop detected! Do not forward */
    j       .Lrt_local
.Lrt_loop_next:
    add     a4, a4, t4
    addi    t0, t0, 1
    bltu    t0, t3, .Lrt_loop_scan

.Lrt_flood_append:
    /* Append own pub_key[0..hs] at path[cnt * hs] */
    mul     t6, t3, t4
    addi    a4, s1, PKT_OFF_PATH
    add     a4, a4, t6
    addi    a5, s0, NODE_OFF_PUB_KEY
    li      t1, 0
.Lrt_append_loop:
    add     a3, a5, t1
    lbu     a3, 0(a3)
    add     a2, a4, t1
    sb      a3, 0(a2)
    addi    t1, t1, 1
    bltu    t1, t4, .Lrt_append_loop

    /* path_len = (path_len & 0xC0) | (cnt + 1) */
    andi    t2, t2, 0xC0
    or      t2, t2, t5
    sb      t2, PKT_OFF_PATH_LEN(s1)

    lw      t0, NODE_OFF_FWD_COUNT(s0)
    addi    t0, t0, 1
    sw      t0, NODE_OFF_FWD_COUNT(s0)
    li      a0, ROUTE_FORWARD_FLOOD
    j       .Lrt_ret

.Lrt_local:
    li      a0, ROUTE_LOCAL
    j       .Lrt_ret

.Lrt_dup_drop:
    lw      t0, NODE_OFF_DUP_COUNT(s0)
    addi    t0, t0, 1
    sw      t0, NODE_OFF_DUP_COUNT(s0)
    li      a0, ROUTE_DROP
    j       .Lrt_ret

.Lrt_err_drop:
    lw      t0, NODE_OFF_ERR_COUNT(s0)
    addi    t0, t0, 1
    sw      t0, NODE_OFF_ERR_COUNT(s0)
.Lrt_drop:
    li      a0, ROUTE_DROP

.Lrt_ret:
    lw      ra, 16(sp)
    lw      s0, 20(sp)
    lw      s1, 24(sp)
    lw      s2, 28(sp)
    lw      s3, 32(sp)
    lw      s4, 36(sp)
    addi    sp, sp, 48
    ret

.Lrt_null_drop:
    li      a0, ROUTE_DROP
    ret
.size mc_mesh_route_rx, .-mc_mesh_route_rx
