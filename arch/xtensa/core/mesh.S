/* ============================================================================
 * MeshCore Pure Xtensa LX7 Assembly — Mesh Routing Engine
 * Windowed ABI, dc232b + ESP32-S3 compatible.
 * ============================================================================ */

#undef BOARD_HELTEC_V4
#undef BOARD_HELTEC_V3
#undef BOARD_HELTEC_PAPER
#undef BOARD_T3S3
#include "meshcore_consts.inc"

    .text

/* ----------------------------------------------------------------------------
 * Internal helper: update/insert neighbor from verified ADVERT packet.
 *   a2 = node, a3 = pkt
 *   Neighbor entry (48 bytes):
 *     +0   u8[32] pubkey
 *     +32  u32    last_seen (rtc_sec)
 *     +36  i8     snr
 *     +37  u8     rssi
 *     +38  u8     hops
 *     +39  u8     flags
 * ---------------------------------------------------------------------------- */
    .align 4
    .type mesh_update_neighbor, @function
mesh_update_neighbor:
    entry   sp, 16

    l32i    a4, a2, NODE_OFF_NEIGHBOR_COUNT
    movi    a8, NEIGHBOR_MAX
    bgeu    a8, a4, .Lnbr_cnt_ok
    mov     a4, a8
.Lnbr_cnt_ok:

    movi    a5, NODE_OFF_NEIGHBORS
    add     a5, a2, a5              /* a5 = &node->neighbors[0] */
    addi    a6, a3, PKT_OFF_PAYLOAD /* a6 = advert pubkey */

    /* Search existing neighbors */
    movi    a7, 0
    mov     a8, a5
.Lnbr_search:
    bgeu    a7, a4, .Lnbr_not_found
    movi    a9, 0
.Lnbr_cmp:
    add     a10, a8, a9
    add     a11, a6, a9
    l8ui    a12, a10, 0
    l8ui    a13, a11, 0
    bne     a12, a13, .Lnbr_next
    addi    a9, a9, 1
    movi    a14, MC_PUB_KEY_SIZE
    bltu    a9, a14, .Lnbr_cmp
    /* Match at slot ptr a8 */
    j       .Lnbr_write_slot

.Lnbr_next:
    addi    a8, a8, NEIGHBOR_STRIDE
    addi    a7, a7, 1
    j       .Lnbr_search

.Lnbr_not_found:
    movi    a9, NEIGHBOR_MAX
    bltu    a4, a9, .Lnbr_append

    /* Table full: evict oldest last_seen entry */
    mov     a8, a5                  /* best slot = slot 0 */
    l32i    a10, a5, 32             /* min_ts */
    movi    a7, 1
    addi    a11, a5, NEIGHBOR_STRIDE
.Lnbr_evict:
    bgeu    a7, a9, .Lnbr_write_slot
    l32i    a12, a11, 32
    bgeu    a12, a10, .Lnbr_evict_next
    mov     a10, a12
    mov     a8, a11
.Lnbr_evict_next:
    addi    a11, a11, NEIGHBOR_STRIDE
    addi    a7, a7, 1
    j       .Lnbr_evict

.Lnbr_append:
    /* Slot ptr a8 already points to neighbors[neighbor_count] */
    addi    a4, a4, 1
    s32i    a4, a2, NODE_OFF_NEIGHBOR_COUNT

.Lnbr_write_slot:
    /* Copy 32-byte pubkey */
    movi    a9, 0
.Lnbr_cp_key:
    add     a10, a6, a9
    add     a11, a8, a9
    l8ui    a12, a10, 0
    s8i     a12, a11, 0
    addi    a9, a9, 1
    movi    a13, MC_PUB_KEY_SIZE
    bltu    a9, a13, .Lnbr_cp_key

    l32i    a10, a2, NODE_OFF_RTC_SEC
    s32i    a10, a8, 32
    l8ui    a10, a3, PKT_OFF_SNR
    s8i     a10, a8, 36
    l8ui    a10, a3, PKT_OFF_RSSI
    s8i     a10, a8, 37
    l8ui    a10, a3, PKT_OFF_PATH_LEN
    extui   a10, a10, 0, 6
    s8i     a10, a8, 38
    movi    a10, 1                  /* active flag */
    s8i     a10, a8, 39

    retw.n
    .size mesh_update_neighbor, .-mesh_update_neighbor


/* ----------------------------------------------------------------------------
 * u32 mc_mesh_route_rx(NodeState *node, Packet *pkt)
 *   a2 = node, a3 = pkt
 *   Returns ROUTE_DROP(0), ROUTE_LOCAL(1), ROUTE_FORWARD_FLOOD(2),
 *           ROUTE_FORWARD_DIRECT(3), ROUTE_FORWARD_TRACE(4).
 *   Stack frame (48 bytes): [0..7] hash8, [16..47] save area (32B).
 * ---------------------------------------------------------------------------- */
    .align 4
    .global mc_mesh_route_rx
    .type mc_mesh_route_rx, @function
mc_mesh_route_rx:
    entry   sp, 48

    /* Increment rx_count */
    l32i    a8, a2, NODE_OFF_RX_COUNT
    addi    a8, a8, 1
    s32i    a8, a2, NODE_OFF_RX_COUNT

    /* FIX #58: Reject ADVERT with unsigned tail > 32B (or < 100B) BEFORE SeenTable */
    l8ui    a8, a3, PKT_OFF_HEADER
    extui   a8, a8, MC_PH_TYPE_SHIFT, 4
    movi    a9, MC_PT_ADVERT
    bne     a8, a9, .Lrt_hash_seen
    l16ui   a8, a3, PKT_OFF_PAYLOAD_LEN
    movi    a9, 100
    bltu    a8, a9, .Lrt_err_drop
    movi    a9, 100 + MC_MAX_ADVERT_DATA_SIZE
    bltu    a9, a8, .Lrt_err_drop

.Lrt_hash_seen:
    /* Compute packet hash into sp[0..7] */
    mov     a10, a3
    mov     a11, sp
    call8   mc_packet_hash

    /* Dedup check: mc_seen_check_add(node + NODE_OFF_SEEN, sp) */
    movi    a10, NODE_OFF_SEEN
    add     a10, a2, a10
    mov     a11, sp
    call8   mc_seen_check_add
    beqz    a10, .Lrt_not_dup

    /* Duplicate packet -> increment dup_drop_count and return ROUTE_DROP */
    l32i    a8, a2, NODE_OFF_DUP_COUNT
    addi    a8, a8, 1
    s32i    a8, a2, NODE_OFF_DUP_COUNT
    movi    a2, ROUTE_DROP
    retw.n

.Lrt_not_dup:
    l8ui    a4, a3, PKT_OFF_HEADER
    extui   a5, a4, 0, 2            /* a5 = route_type */
    extui   a6, a4, MC_PH_TYPE_SHIFT, 4   /* a6 = payload_type */
    l16ui   a7, a2, NODE_OFF_FLAGS
    extui   a7, a7, 0, 1            /* a7 = repeat_enabled (bit 0) */

    /* Check if DIRECT (route_type == 2 or 3) */
    movi    a8, MC_ROUTE_DIRECT
    beq     a5, a8, .Lrt_is_direct
    movi    a8, MC_ROUTE_TRANSPORT_DIRECT
    beq     a5, a8, .Lrt_is_direct
    j       .Lrt_is_flood

/* --- DIRECT / TRANSPORT_DIRECT --- */
.Lrt_is_direct:
    /* Special case: TRACE packet */
    movi    a8, MC_PT_TRACE
    bne     a6, a8, .Lrt_direct_norm

    l16ui   a8, a3, PKT_OFF_PAYLOAD_LEN
    movi    a9, 9
    bltu    a8, a9, .Lrt_drop
    l8ui    a9, a3, PKT_OFF_PATH_LEN    /* hop index for TRACE */
    /* FIX #50: Reject corrupt TRACE path_len > 63 */
    movi    a14, RPTR_MAX_TRACE_HOPS
    bltu    a14, a9, .Lrt_drop
    l8ui    a10, a3, PKT_OFF_PAYLOAD + 8 /* flags */
    extui   a10, a10, 0, 2              /* path_sz (0..3) */
    movi    a11, 1
    ssl     a10
    sll     a11, a11                    /* hash_len = 1 << path_sz */
    sll     a12, a9                     /* offset = path_len << path_sz */
    addi    a13, a8, -9                 /* hashes_len = payload_len - 9 */

    /* If offset >= hashes_len, trace finished -> ROUTE_LOCAL */
    bgeu    a12, a13, .Lrt_local

    /* FIX #50: Check repeat_enabled and path_len < RPTR_MAX_TRACE_HOPS (63) */
    beqz    a7, .Lrt_drop
    movi    a14, RPTR_MAX_TRACE_HOPS
    bgeu    a9, a14, .Lrt_drop
    add     a14, a12, a11
    bltu    a13, a14, .Lrt_drop

    /* Compare payload[9 + offset .. +hash_len] with node->pub_key[0..hash_len] */
    addi    a13, a3, PKT_OFF_PAYLOAD + 9
    add     a13, a13, a12
    addi    a14, a2, NODE_OFF_PUB_KEY
    movi    a15, 0
.Lrt_trace_cmp:
    l8ui    a8, a13, 0
    l8ui    a10, a14, 0
    bne     a8, a10, .Lrt_drop
    addi    a13, a13, 1
    addi    a14, a14, 1
    addi    a15, a15, 1
    bltu    a15, a11, .Lrt_trace_cmp

    /* Append SNR byte to pkt->path[path_len], path_len++ */
    l8ui    a8, a3, PKT_OFF_SNR
    addi    a10, a3, PKT_OFF_PATH
    add     a10, a10, a9
    s8i     a8, a10, 0
    addi    a9, a9, 1
    s8i     a9, a3, PKT_OFF_PATH_LEN

    l32i    a8, a2, NODE_OFF_FWD_COUNT
    addi    a8, a8, 1
    s32i    a8, a2, NODE_OFF_FWD_COUNT
    movi    a2, ROUTE_FORWARD_TRACE
    retw.n

.Lrt_direct_norm:
    l8ui    a8, a3, PKT_OFF_PATH_LEN
    extui   a9, a8, 0, 6                /* hash_count */
    bnez    a9, .Lrt_direct_hop

    /* Zero-hop DIRECT: if ADVERT, verify and update neighbor table */
    movi    a10, MC_PT_ADVERT
    bne     a6, a10, .Lrt_local
    mov     a10, a3
    call8   mc_advert_verify_packet
    beqz    a10, .Lrt_err_drop
    mov     a10, a2
    mov     a11, a3
    call8   mesh_update_neighbor
    j       .Lrt_local

.Lrt_direct_hop:
    /* Forward if repeat_enabled && first hop matches our pub_key prefix */
    beqz    a7, .Lrt_drop
    extui   a10, a8, 6, 2
    addi    a10, a10, 1                 /* hash_size (1..3) */
    addi    a11, a3, PKT_OFF_PATH
    addi    a12, a2, NODE_OFF_PUB_KEY
    movi    a13, 0
.Lrt_dhop_cmp:
    l8ui    a14, a11, 0
    l8ui    a15, a12, 0
    bne     a14, a15, .Lrt_drop
    addi    a11, a11, 1
    addi    a12, a12, 1
    addi    a13, a13, 1
    bltu    a13, a10, .Lrt_dhop_cmp

    /* Strip first hop: shift (hash_count - 1) * hash_size bytes left by hash_size */
    addi    a9, a9, -1                  /* new hash_count */
    mull    a13, a9, a10                /* rem_bytes */
    addi    a11, a3, PKT_OFF_PATH       /* dst */
    add     a12, a11, a10               /* src = dst + hash_size */
    beqz    a13, .Lrt_dhop_shifted
.Lrt_dhop_shift:
    l8ui    a14, a12, 0
    s8i     a14, a11, 0
    addi    a12, a12, 1
    addi    a11, a11, 1
    addi    a13, a13, -1
    bnez    a13, .Lrt_dhop_shift

.Lrt_dhop_shifted:
    /* Update path_len keeping upper 2 bits */
    movi    a14, 0xC0
    and     a8, a8, a14
    or      a8, a8, a9
    s8i     a8, a3, PKT_OFF_PATH_LEN

    l32i    a8, a2, NODE_OFF_FWD_COUNT
    addi    a8, a8, 1
    s32i    a8, a2, NODE_OFF_FWD_COUNT
    movi    a2, ROUTE_FORWARD_DIRECT
    retw.n

/* --- FLOOD / TRANSPORT_FLOOD --- */
.Lrt_is_flood:
    movi    a8, MC_PT_ADVERT
    bne     a6, a8, .Lrt_flood_fwd

    /* Ignore our own advert echoed back */
    addi    a8, a3, PKT_OFF_PAYLOAD
    addi    a9, a2, NODE_OFF_PUB_KEY
    movi    a10, 0
.Lrt_self_cmp:
    l8ui    a11, a8, 0
    l8ui    a12, a9, 0
    bne     a11, a12, .Lrt_adv_verify
    addi    a8, a8, 1
    addi    a9, a9, 1
    addi    a10, a10, 1
    movi    a13, MC_PUB_KEY_SIZE
    bltu    a10, a13, .Lrt_self_cmp
    j       .Lrt_drop                   /* own advert */

.Lrt_adv_verify:
    mov     a10, a3
    call8   mc_advert_verify_packet
    beqz    a10, .Lrt_err_drop
    mov     a10, a2
    mov     a11, a3
    call8   mesh_update_neighbor

.Lrt_flood_fwd:
    beqz    a7, .Lrt_local              /* repeater disabled */

    l8ui    a8, a3, PKT_OFF_PATH_LEN
    extui   a9, a8, 0, 6                /* hash_count */
    extui   a10, a8, 6, 2
    movi    a11, 3
    beq     a10, a11, .Lrt_drop         /* reject invalid hash_size == 4 */
    addi    a10, a10, 1                 /* hash_size = 1..3 */

    /* FIX #32: Check hash_count < max_hops and hash_count < RPTR_MAX_FLOOD_HOPS (63) */
    l8ui    a11, a2, NODE_OFF_MAX_HOPS
    bgeu    a9, a11, .Lrt_local
    movi    a11, RPTR_MAX_FLOOD_HOPS
    bgeu    a9, a11, .Lrt_local

    /* v1.19 (#3682): Scope 0 rule — flood_max_unscoped applies to FLOOD and scope-0 TRANSPORT_FLOOD */
    movi    a12, NODE_OFF_FLOOD_MAX_UNSCOPED
    add     a12, a2, a12
    l8ui    a11, a12, 0
    beqz    a11, .Lrt_chk_adv_max
    movi    a12, MC_ROUTE_FLOOD
    beq     a5, a12, 1f
    movi    a12, MC_ROUTE_TRANSPORT_FLOOD
    bne     a5, a12, .Lrt_chk_adv_max
    l16ui   a12, a3, PKT_OFF_TC0
    bnez    a12, .Lrt_chk_adv_max
1:  bgeu    a9, a11, .Lrt_local
.Lrt_chk_adv_max:
    movi    a12, MC_PT_ADVERT
    bne     a6, a12, .Lrt_chk_path_sz
    movi    a12, NODE_OFF_FLOOD_MAX_ADVERT
    add     a12, a2, a12
    l8ui    a11, a12, 0
    beqz    a11, .Lrt_chk_path_sz
    bgeu    a9, a11, .Lrt_local
.Lrt_chk_path_sz:

    /* Check (hash_count + 1) * hash_size <= 64 */
    addi    a11, a9, 1
    mull    a12, a11, a10
    movi    a13, MC_MAX_PATH_SIZE
    bltu    a13, a12, .Lrt_local

    /* Loop check: see if our own hash prefix is already in pkt->path */
    beqz    a9, .Lrt_flood_append
    addi    a11, a3, PKT_OFF_PATH
    movi    a12, 0                      /* hop index */
.Lrt_loop_chk:
    addi    a13, a2, NODE_OFF_PUB_KEY
    movi    a14, 0
.Lrt_loop_byte:
    add     a15, a11, a14
    l8ui    a4, a15, 0
    add     a15, a13, a14
    l8ui    a5, a15, 0
    bne     a4, a5, .Lrt_loop_next
    addi    a14, a14, 1
    bltu    a14, a10, .Lrt_loop_byte
    /* Found our own hash in path -> routing loop, do not re-flood */
    j       .Lrt_drop

.Lrt_loop_next:
    add     a11, a11, a10
    addi    a12, a12, 1
    bltu    a12, a9, .Lrt_loop_chk

.Lrt_flood_append:
    /* Append our hash (hash_size bytes) at path[hash_count * hash_size] */
    mull    a11, a9, a10
    addi    a12, a3, PKT_OFF_PATH
    add     a12, a12, a11
    addi    a13, a2, NODE_OFF_PUB_KEY
    movi    a14, 0
.Lrt_append_cp:
    l8ui    a15, a13, 0
    s8i     a15, a12, 0
    addi    a13, a13, 1
    addi    a12, a12, 1
    addi    a14, a14, 1
    bltu    a14, a10, .Lrt_append_cp

    /* Increment hash_count in path_len (preserving upper 2 bits) */
    addi    a9, a9, 1
    movi    a14, 0xC0
    and     a8, a8, a14
    or      a8, a8, a9
    s8i     a8, a3, PKT_OFF_PATH_LEN

    l32i    a8, a2, NODE_OFF_FWD_COUNT
    addi    a8, a8, 1
    s32i    a8, a2, NODE_OFF_FWD_COUNT
    movi    a2, ROUTE_FORWARD_FLOOD
    retw.n

.Lrt_err_drop:
    l32i    a8, a2, NODE_OFF_ERR_COUNT
    addi    a8, a8, 1
    s32i    a8, a2, NODE_OFF_ERR_COUNT
.Lrt_drop:
    movi    a2, ROUTE_DROP
    retw.n

.Lrt_local:
    movi    a2, ROUTE_LOCAL
    retw.n
    .size mc_mesh_route_rx, .-mc_mesh_route_rx
