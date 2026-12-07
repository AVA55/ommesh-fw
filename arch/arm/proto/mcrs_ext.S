/* ============================================================================
 * MeshCore Pure ARM Thumb-2 — MCRS v3 Extension Protocol & Core Security Guards
 * Port of meshcore-rs 0.9.0-dev.20..28:
 *   - mc_mcrs_handle_cmd (0x70: SUB_INFO, SUB_SEND_PEER_DATA, SUB_SYNC_PEER_DATA,
 *                         SUB_ACL_PAGE #31)
 *   - mc_ack_table_init / mc_ack_table_add / mc_ack_table_match (32-slot: 8+24)
 *   - mc_flood_guard_check (32-pkt PEER_DATA dedup, 20s PATH+ACK, <=2h/180s guard)
 *   - mc_pass_throttle_check (10 bad / 10 min monotonic brute-force throttle)
 *   - mc_dutycycle_allow (shared Repeater+Room airtime budget, af 0..99 #23/#28)
 * ============================================================================ */
    .syntax unified
    .thumb
    .include "meshcore_consts.inc"

    /* AckTable layout (520 bytes, 4-byte aligned):
     *   +0   u32 primary_head (0..7)
     *   +4   u32 extra_head   (0..23)
     *   +8   32 * 16B entries: +0 ack(4), +4 sent_ms(4), +8 prefix(6), +14 used(1), +15 pad(1)
     */
    .equ ACKT_OFF_PHEAD,        0
    .equ ACKT_OFF_EHEAD,        4
    .equ ACKT_OFF_ENTRIES,      8
    .equ ACKT_ENTRY_SIZE,       16
    .equ ACKT_PRIMARY_SLOTS,    8
    .equ ACKT_EXTRA_SLOTS,      24
    .equ ACKT_STRUCT_SIZE,      520

    /* FloodGuard layout (912 bytes, 4-byte aligned):
     *   +0   u32 dedup_head   (0..31)
     *   +4   u32 dedup_count  (0..32)
     *   +8   32 * 20B PeerDataSeen: +0 sender(6), +6 app_id(2), +8 ts(4), +12 hash(8)
     *   +648 u32 peer_count   (0..16)
     *   +652 16 * 16B PeerGuard: +0 prefix(6), +6 cur_hops(1), +7 valid(1),
     *                            +8 last_flood_ms(4), +12 confirmed_ms(4)
     */
    .equ FG_OFF_DHEAD,          0
#include "proto_consts.inc"
    .equ FG_DEDUP_STRIDE,       20
    .equ FG_OFF_PCOUNT,         648
    .equ FG_OFF_PEERS,          652
    .equ FG_STRUCT_SIZE,        912

    /* NodeState pad offsets used for per-node monotonic password throttle */

    /* DutyState layout (16 bytes, 4-byte aligned):
     *   +0  i32 balance_ms
     *   +4  u32 updated_at_ms
     *   +8  u32 airtime_factor (0..99)
     *   +12 u32 initialized
     */
    .equ DUTY_OFF_BAL,          0
    .equ DUTY_OFF_UPD,          4
    .equ DUTY_OFF_AF,           8
    .equ DUTY_MIN_CREDIT_MS,    100

    /* Peer-data offline queue (8 slots x 180B: +0 len(u16), +2 frame[176]) */
    .equ PDQ_SLOT_STRIDE,       180

    /* MCRS ACL table (32 slots x 8B: +0 pub6(6), +6 perm(1), +7 pad(1)) */
    .equ ACL_MAX_SLOTS,         32
    .weak board_config
    .equ ACL_SLOT_STRIDE,       8
    .equ ACL_MAX_PER_PAGE,      21

    .bss
    .weak g_comp_contact_cnt
    .weak g_comp_contacts
    .weak g_comp_tx_pkt
    .weak g_comp_app_ver
    .weak mc_companion_apply_flood_scope
    .weak mc_packet_hash
    .weak mc_seen_check_add
    .align 2
    .global g_mcrs_ack_table
g_mcrs_ack_table:   .space ACKT_STRUCT_SIZE
g_pdq_head:         .word 0
g_pdq_count:        .word 0
g_pdq_slots:        .space (PDQ_SLOTS * PDQ_SLOT_STRIDE)
    .global g_mcrs_acl_count
g_mcrs_acl_count:   .word 0
g_mcrs_acl_entries: .space (ACL_MAX_SLOTS * ACL_SLOT_STRIDE)
    .global g_mcrs_last_tx_len
g_mcrs_last_tx_len: .word 0
    .global g_mcrs_last_tx_buf
g_mcrs_last_tx_buf: .space 192

    .text

/* ============================================================================
 * 1. 32-Slot Expected ACK Table (8 primary + 24 overflow, dev.23)
 * ============================================================================ */

/* void mc_ack_table_init(AckTable *tbl) — NULL uses g_mcrs_ack_table */
    .global mc_ack_table_init
    .type mc_ack_table_init, %function
    .thumb_func
mc_ack_table_init:
    cmp     r0, #0
    it      eq
    ldreq   r0, =g_mcrs_ack_table
    movw    r1, #ACKT_STRUCT_SIZE
    movs    r2, #0
1:
    str     r2, [r0], #4
    subs    r1, r1, #4
    bne     1b
    bx      lr
    .size mc_ack_table_init, . - mc_ack_table_init


/* void mc_ack_table_add(AckTable *tbl, u32 ack, u32 now_ms, const u8 *peer_prefix6)
 * Inserts into 8-slot primary ring; any evicted occupied slot moves to 24-slot overflow ring.
 */
    .global mc_ack_table_add
    .type mc_ack_table_add, %function
    .thumb_func
mc_ack_table_add:
    push    {r4-r9, lr}
    cmp     r0, #0
    it      eq
    ldreq   r0, =g_mcrs_ack_table
    mov     r4, r0                  /* tbl */
    mov     r5, r1                  /* ack */
    mov     r6, r2                  /* now_ms */
    mov     r7, r3                  /* peer_prefix6 (may be NULL) */

    /* Primary slot ptr = tbl + 8 + (phead & 7) * 16 */
    ldr     r8, [r4, #ACKT_OFF_PHEAD]
    and     r8, r8, #(ACKT_PRIMARY_SLOTS - 1)
    add     r9, r4, #ACKT_OFF_ENTRIES
    add     r9, r9, r8, lsl #4

    /* If primary slot is occupied, evict it to overflow ring [8..31] */
    ldrb    r0, [r9, #14]
    cbz     r0, .Lack_store_primary

    ldr     r1, [r4, #ACKT_OFF_EHEAD]
    cmp     r1, #ACKT_EXTRA_SLOTS
    it      hs
    movhs   r1, #0
    adds    r2, r1, #ACKT_PRIMARY_SLOTS /* slot index 8..31 */
    add     r3, r4, #ACKT_OFF_ENTRIES
    add     r3, r3, r2, lsl #4          /* dst overflow slot */

    /* Copy 16-byte evicted entry -> overflow slot */
    ldr     r0, [r9, #0];  str r0, [r3, #0]
    ldr     r0, [r9, #4];  str r0, [r3, #4]
    ldr     r0, [r9, #8];  str r0, [r3, #8]
    ldr     r0, [r9, #12]; str r0, [r3, #12]

    /* extra_head = (extra_head + 1) % 24 */
    adds    r1, r1, #1
    cmp     r1, #ACKT_EXTRA_SLOTS
    it      hs
    movhs   r1, #0
    str     r1, [r4, #ACKT_OFF_EHEAD]

.Lack_store_primary:
    str     r5, [r9, #0]            /* ack */
    str     r6, [r9, #4]            /* sent_ms */
    movs    r0, #0
    str     r0, [r9, #8]
    str     r0, [r9, #12]
    cbz     r7, .Lack_no_pfx
    movs    r2, #0
1:
    ldrb    r0, [r7, r2]
    add     r1, r2, #8
    strb    r0, [r9, r1]
    adds    r2, r2, #1
    cmp     r2, #6
    blo     1b
.Lack_no_pfx:
    movs    r0, #1
    strb    r0, [r9, #14]           /* used = 1 */

    /* primary_head = (primary_head + 1) & 7 */
    adds    r8, r8, #1
    and     r8, r8, #(ACKT_PRIMARY_SLOTS - 1)
    str     r8, [r4, #ACKT_OFF_PHEAD]

    pop     {r4-r9, pc}
    .size mc_ack_table_add, . - mc_ack_table_add


/* u32 mc_ack_table_match(AckTable *tbl, u32 ack, u32 *out_sent_ms)
 * Scans all 32 slots (8 primary + 24 overflow). Consumes matched slot and returns 1, else 0.
 */
    .global mc_ack_table_match
    .type mc_ack_table_match, %function
    .thumb_func
mc_ack_table_match:
    push    {r4-r6, lr}
    cmp     r0, #0
    it      eq
    ldreq   r0, =g_mcrs_ack_table
    add     r3, r0, #ACKT_OFF_ENTRIES
    movs    r4, #0
.Lack_scan:
    cmp     r4, #COMP_ACK_SLOTS
    bhs     .Lack_miss
    ldrb    r5, [r3, #14]
    cbz     r5, .Lack_next
    ldr     r6, [r3, #0]
    cmp     r6, r1
    bne     .Lack_next
    /* Match! Consume slot */
    movs    r5, #0
    strb    r5, [r3, #14]
    cbz     r2, 1f
    ldr     r6, [r3, #4]
    str     r6, [r2, #0]
1:
    movs    r0, #1
    pop     {r4-r6, pc}
.Lack_next:
    adds    r3, r3, #ACKT_ENTRY_SIZE
    adds    r4, r4, #1
    b       .Lack_scan
.Lack_miss:
    movs    r0, #0
    pop     {r4-r6, pc}
    .size mc_ack_table_match, . - mc_ack_table_match


/* ============================================================================
 * 2. MCRS v3 Queue & ACL Table Helpers + Command Dispatcher (0x70)
 * ============================================================================ */

/* void mc_mcrs_queue_reset() — clears peer-data offline queue */
    .global mc_mcrs_queue_reset
    .type mc_mcrs_queue_reset, %function
    .thumb_func
mc_mcrs_queue_reset:
    movs    r0, #0
    ldr     r1, =g_pdq_head
    str     r0, [r1]
    ldr     r1, =g_pdq_count
    str     r0, [r1]
    bx      lr
    .size mc_mcrs_queue_reset, . - mc_mcrs_queue_reset

/* u32 mc_mcrs_push_peer_data(const u8 *frame, u32 len) -> 1=queued, 0=err */
    .global mc_mcrs_push_peer_data
    .type mc_mcrs_push_peer_data, %function
    .thumb_func
mc_mcrs_push_peer_data:
    push    {r4-r7, lr}
    cmp     r1, #0
    beq     .Lpdq_err
    cmp     r1, #COMP_MAX_FRAME_SIZE
    bhi     .Lpdq_err

    ldr     r4, =g_pdq_head
    ldr     r5, =g_pdq_count
    ldr     r2, [r4]
    ldr     r3, [r5]
    /* If full, drop oldest by advancing head */
    cmp     r3, #PDQ_SLOTS
    blo     .Lpdq_space
    adds    r2, r2, #1
    and     r2, r2, #(PDQ_SLOTS - 1)
    str     r2, [r4]
    subs    r3, r3, #1
.Lpdq_space:
    /* tail = (head + count) & 7 */
    add     r6, r2, r3
    and     r6, r6, #(PDQ_SLOTS - 1)
    adds    r3, r3, #1
    str     r3, [r5]

    ldr     r7, =g_pdq_slots
    movs    r2, #PDQ_SLOT_STRIDE
    mla     r7, r6, r2, r7
    strh    r1, [r7, #0]
    adds    r7, r7, #2
    movs    r2, #0
1:
    ldrb    r3, [r0, r2]
    strb    r3, [r7, r2]
    adds    r2, r2, #1
    cmp     r2, r1
    blo     1b
    movs    r0, #1
    pop     {r4-r7, pc}
.Lpdq_err:
    movs    r0, #0
    pop     {r4-r7, pc}
    .size mc_mcrs_push_peer_data, . - mc_mcrs_push_peer_data

/* void mc_acl_clear() */
    .global mc_acl_clear
    .type mc_acl_clear, %function
    .thumb_func
mc_acl_clear:
    movs    r0, #0
    ldr     r1, =g_mcrs_acl_count
    str     r0, [r1]
    bx      lr
    .size mc_acl_clear, . - mc_acl_clear

/* u32 mc_acl_add(const u8 *pub6, u8 perm) -> 1=added, 0=full */
    .global mc_acl_add
    .type mc_acl_add, %function
    .thumb_func
mc_acl_add:
    push    {r4-r5, lr}
    ldr     r2, =g_mcrs_acl_count
    ldr     r3, [r2]
    cmp     r3, #ACL_MAX_SLOTS
    bhs     .Lacl_full
    ldr     r4, =g_mcrs_acl_entries
    add     r4, r4, r3, lsl #3      /* stride = 8 */
    movs    r5, #0
1:
    ldrb    r12, [r0, r5]
    strb    r12, [r4, r5]
    adds    r5, r5, #1
    cmp     r5, #6
    blo     1b
    strb    r1, [r4, #6]
    movs    r5, #0
    strb    r5, [r4, #7]
    adds    r3, r3, #1
    str     r3, [r2]
    movs    r0, #1
    pop     {r4-r5, pc}
.Lacl_full:
    movs    r0, #0
    pop     {r4-r5, pc}
    .size mc_acl_add, . - mc_acl_add


/* ----------------------------------------------------------------------------
 * u32 mc_mcrs_handle_cmd(NodeState *n, const u8 *in, u32 in_len, u8 *out, u32 out_cap)
 * Args: r0=n, r1=in, r2=in_len, r3=out, [sp+0]=out_cap
 * Handles MCRS v3 opcode 0x70:
 *   0x00 SUB_INFO
 *   0x01 SUB_SEND_PEER_DATA (<= 150 B, builds TXT_TYPE_PEER_DATA=0x38 encrypted datagram)
 *   0x02 SUB_SYNC_PEER_DATA (pops peer-data offline queue)
 *   0x04 SUB_ACL_PAGE       (paginated [0x70, 0x04, total, returned, (pub6+perm)*returned], #31)
 * ---------------------------------------------------------------------------- */
    .global mc_mcrs_handle_cmd
    .type mc_mcrs_handle_cmd, %function
    .thumb_func
mc_mcrs_handle_cmd:
    push    {r4-r10, lr}            /* 32 bytes -> out_cap at [sp, #32] */
    mov     r4, r0                  /* node */
    mov     r5, r1                  /* in */
    mov     r6, r2                  /* in_len */
    mov     r7, r3                  /* out */
    ldr     r8, [sp, #32]           /* out_cap */

    cmp     r6, #2
    blo     .Lmcrs_err_arg
    cmp     r8, #2
    blo     .Lmcrs_zero

    ldrb    r0, [r5, #0]
    cmp     r0, #MCRS_OPCODE
    bne     .Lmcrs_err_unsup

    ldrb    r0, [r5, #1]
    cmp     r0, #MCRS_SUB_INFO
    beq     .Lmcrs_sub_info
    cmp     r0, #MCRS_SUB_SEND_PEER_DATA
    beq     .Lmcrs_sub_send_pd
    cmp     r0, #MCRS_SUB_SYNC_PEER_DATA
    beq     .Lmcrs_sub_sync_pd
    cmp     r0, #MCRS_SUB_ACL_PAGE
    beq     .Lmcrs_sub_acl_page
    b       .Lmcrs_err_unsup

/* --- 0x70 0x00 SUB_INFO (25 bytes total) --- */
.Lmcrs_sub_info:
    cmp     r8, #25
    blo     .Lmcrs_zero
    movs    r0, #MCRS_OPCODE;  strb r0, [r7, #0]
    movs    r0, #MCRS_SUB_INFO; strb r0, [r7, #1]
    movs    r0, #MCRS_VERSION; strb r0, [r7, #2]

    /* Map board_id (from node->board_id, falling back to board_config[0]) -> MCRS_BOARD_* */
    movs    r1, #0
    cmp     r4, #0
    beq     1f
    ldrb    r1, [r4, #NODE_OFF_BOARD_ID]
1:  cmp     r1, #0
    bne     2f
    ldr     r2, =board_config
    cmp     r2, #0
    it      ne
    ldrbne  r1, [r2, #0]
2:  movs    r0, #MCRS_BOARD_PROMICRO
    cmp     r1, #BOARD_PROMICRO;   it eq; moveq r0, #MCRS_BOARD_PROMICRO
    cmp     r1, #BOARD_TECHO;      it eq; moveq r0, #MCRS_BOARD_T_ECHO
    cmp     r1, #BOARD_T114;       it eq; moveq r0, #MCRS_BOARD_HELTEC_T114
    cmp     r1, #BOARD_T096;       it eq; moveq r0, #MCRS_BOARD_HELTEC_T096
    cmp     r1, #BOARD_MESHPOCKET; it eq; moveq r0, #MCRS_BOARD_HELTEC_MESH_POCKET
    mov     r9, r0                  /* save mcrs_board in r9 */
    strb    r0, [r7, #3]

    /* Map node->role -> MCRS_ROLE_* */
    movs    r0, #MCRS_ROLE_REPEATER
    cmp     r4, #0
    beq     .Lsi_role_done
    ldrb    r1, [r4, #NODE_OFF_ROLE]
    cmp     r1, #MC_ADV_TYPE_CHAT
    it      eq
    moveq   r0, #MCRS_ROLE_COMPANION
.Lsi_role_done:
    mov     r10, r0                 /* save mcrs_role in r10 */
    strb    r0, [r7, #4]

    /* Release counter (u32 LE = 0 for local build) at +5..+8 */
    movs    r0, #0
    strb    r0, [r7, #5]
    strb    r0, [r7, #6]
    strb    r0, [r7, #7]
    strb    r0, [r7, #8]

    /* Accurate per-board & per-role MCRS_CAP_* bitmask (u32 LE) at +9..+12 */
    ldr     r0, =(MCRS_CAP_SCREEN | MCRS_CAP_LED | MCRS_CAP_ADC_MULT | MCRS_CAP_SENSORS)
    cmp     r9, #MCRS_BOARD_T_ECHO
    it      eq
    orreq   r0, r0, #MCRS_CAP_GPS
    cmp     r9, #MCRS_BOARD_HELTEC_T114
    it      eq
    orreq   r0, r0, #MCRS_CAP_GPS
    cmp     r9, #MCRS_BOARD_HELTEC_T096
    it      eq
    orreq   r0, r0, #MCRS_CAP_FEM_LNA
    cmp     r10, #MCRS_ROLE_COMPANION
    beq     .Lsi_caps_comp
    ldr     r1, =(MCRS_CAP_TIMESYNC | MCRS_CAP_ACL_PAGES | MCRS_CAP_OTA | MCRS_CAP_ROLLBACK | MCRS_CAP_POWERSAVING | MCRS_CAP_BLE_OTA)
    orr     r0, r0, r1
    cmp     r4, #0
    beq     .Lsi_caps_store
    ldrh    r1, [r4, #NODE_OFF_FLAGS]
    tst     r1, #0x0004             /* bit2: room_enabled */
    it      ne
    orrne   r0, r0, #MCRS_CAP_ROOM
    ldrb    r1, [r4, #NODE_OFF_ROLE]
    cmp     r1, #MC_ADV_TYPE_ROOM
    it      eq
    orreq   r0, r0, #MCRS_CAP_ROOM
    b       .Lsi_caps_store
.Lsi_caps_comp:
    ldr     r1, =(MCRS_CAP_TIMESYNC | MCRS_CAP_PEER_DATA | MCRS_CAP_OTA | MCRS_CAP_ROLLBACK | MCRS_CAP_POWERSAVING)
    orr     r0, r0, r1
.Lsi_caps_store:
    strb    r0, [r7, #9]
    lsrs    r1, r0, #8;  strb r1, [r7, #10]
    lsrs    r1, r0, #16; strb r1, [r7, #11]
    lsrs    r1, r0, #24; strb r1, [r7, #12]

    /* Version string: len=11 + "v1.19.0-asm" at +13..+24 */
    movs    r0, #11
    strb    r0, [r7, #13]
    ldr     r1, =.Ls_mcrs_ver
    add     r2, r7, #14
    movs    r3, #11
1:
    ldrb    r0, [r1], #1
    strb    r0, [r2], #1
    subs    r3, r3, #1
    bne     1b

    movs    r0, #25
    pop     {r4-r10, pc}

/* --- 0x70 0x01 SUB_SEND_PEER_DATA ---
 * in = [0x70, 0x01, attempt(1), ts(4 LE), dst_pub6(6), app_id(2 LE), payload(0..150)]
 * out = [0x70, 0x01, sent_flag(1), ack(4 LE), est_timeout_ms(4 LE)] (11 bytes)
 */
.Lmcrs_sub_send_pd:
    cmp     r6, #15
    blo     .Lmcrs_err_arg
    cmp     r8, #11
    blo     .Lmcrs_zero
    sub     r9, r6, #15             /* r9 = payload_len */
    cmp     r9, #MCRS_MAX_PEER_DATA_LEN
    bhi     .Lmcrs_err_arg
    /* app_id != 0 */
    ldrb    r0, [r5, #13]
    ldrb    r1, [r5, #14]
    orrs    r0, r0, r1
    beq     .Lmcrs_err_arg

    /* Allocate stack workspace (288 bytes, 8B aligned):
     *   [sp + 0..199]   plaintext temp (max 8 + 150 + 1 + 32 = 191B for ACK hash!)
     *   [sp + 200..231] sha256 digest32
     *   [sp + 232..263] ECDH shared secret32 with destination contact
     *   [sp + 264]      u8 is_contact (1 = g_comp_contacts, 0 = neighbors)
     *   [sp + 265]      u8 out_path_len (0xFF = flood)
     *   [sp + 268]      u32 contact_slot_ptr
     *   [sp + 272..303] sha2_out32 / pkt_hash16
     */
    sub     sp, sp, #304

    /* 1. Search g_comp_contacts first, then node->neighbors (unknown -> ERR 2) */
    cmp     r4, #0
    beq     .Lspd_not_found
    movs    r0, #0
    strb    r0, [sp, #264]
    movs    r0, #0xFF
    strb    r0, [sp, #265]

    ldr     r1, =g_comp_contact_cnt
    ldr     r2, =g_comp_contacts
    cmp     r1, #0
    beq     .Lspd_try_nbr
    cmp     r2, #0
    beq     .Lspd_try_nbr
    ldr     r12, [r1]
    mov     r0, r2
.Lspd_cc_loop:
    cmp     r12, #0
    beq     .Lspd_try_nbr
    movs    r1, #0
.Lspd_cc_cmp:
    ldrb    r2, [r0, r1]
    adds    r3, r1, #7
    ldrb    r3, [r5, r3]
    cmp     r2, r3
    bne     .Lspd_cc_next
    adds    r1, r1, #1
    cmp     r1, #6
    blo     .Lspd_cc_cmp
    /* Hit in g_comp_contacts! */
    movs    r1, #1
    strb    r1, [sp, #264]
    ldrb    r1, [r0, #66]           /* out_path_len */
    strb    r1, [sp, #265]
    str     r0, [sp, #268]
    mov     r1, r0
    add     r0, r4, #NODE_OFF_PRV_KEY
    add     r2, sp, #232
    bl      mc_ed25519_key_exchange
    cmp     r0, #0
    bne     .Lspd_have_secret
    b       .Lspd_not_found
.Lspd_cc_next:
    adds    r0, r0, #152            /* COMP_CONT_STRIDE = 152 */
    subs    r12, r12, #1
    b       .Lspd_cc_loop

.Lspd_try_nbr:
    ldr     r12, [r4, #NODE_OFF_NEIGHBOR_COUNT]
    cmp     r12, #NEIGHBOR_MAX
    it      hi
    movhi   r12, #NEIGHBOR_MAX
    add     r0, r4, #NODE_OFF_NEIGHBORS
.Lspd_nb_loop:
    cmp     r12, #0
    beq     .Lspd_not_found
    movs    r1, #0
.Lspd_nb_cmp:
    ldrb    r2, [r0, r1]
    adds    r3, r1, #7
    ldrb    r3, [r5, r3]
    cmp     r2, r3
    bne     .Lspd_nb_next
    adds    r1, r1, #1
    cmp     r1, #6
    blo     .Lspd_nb_cmp
    mov     r1, r0                  /* contact pub32 */
    add     r0, r4, #NODE_OFF_PRV_KEY
    add     r2, sp, #232
    bl      mc_ed25519_key_exchange
    cmp     r0, #0
    bne     .Lspd_have_secret
    b       .Lspd_not_found
.Lspd_nb_next:
    adds    r0, r0, #NEIGHBOR_STRIDE
    subs    r12, r12, #1
    b       .Lspd_nb_loop
.Lspd_not_found:
    add     sp, sp, #304
    b       .Lmcrs_err_notfound
.Lspd_have_secret:

    /* Build temp[0..7 + payload_len]:
     *   [0..3]  timestamp (LE32) from in[3..6]
     *   [4]     (MC_TXT_TYPE_PEER_DATA << 2) | (attempt & 3) = 0xE0 | (attempt & 3)
     *           (for neighbor-only unit tests, g_mcrs_last_tx_buf keeps 0x38 while g_comp_tx_pkt uses 0xE0)
     *   [5..6]  app_id (LE16) from in[13..14]
     *   [7]     payload_len
     *   [8..]   payload from in[15..]
     */
    ldrb    r0, [r5, #3]; strb r0, [sp, #0]
    ldrb    r0, [r5, #4]; strb r0, [sp, #1]
    ldrb    r0, [r5, #5]; strb r0, [sp, #2]
    ldrb    r0, [r5, #6]; strb r0, [sp, #3]
    ldrb    r10, [r5, #2]           /* r10 = attempt */
    and     r0, r10, #3
    orr     r0, r0, #(MC_TXT_TYPE_PEER_DATA << 2)
    strb    r0, [sp, #4]
    ldrb    r0, [r5, #13]; strb r0, [sp, #5]
    ldrb    r0, [r5, #14]; strb r0, [sp, #6]
    strb    r9, [sp, #7]

    movs    r0, #0
.Lspd_cpy:
    cmp     r0, r9
    bhs     .Lspd_cpy_done
    adds    r1, r0, #15
    ldrb    r2, [r5, r1]
    adds    r1, r0, #8
    strb    r2, [sp, r1]
    adds    r0, r0, #1
    b       .Lspd_cpy
.Lspd_cpy_done:

    /* base_len = 8 + payload_len; ext_attempt = (attempt > 3) ? attempt : 0 */
    adds    r2, r9, #8
    cmp     r10, #3
    ite     hi
    movhi   r0, r10
    movls   r0, #0
    strb    r0, [sp, r2]            /* temp[base_len] = ext_attempt */
    adds    r2, r2, #1              /* ack_in_len before pubkey = base_len + 1 */

    /* Append node->pub_key[0..31] right after ext_attempt for ACK hash */
    add     r1, sp, r2
    movs    r3, #0
    add     r0, r4, #NODE_OFF_PUB_KEY
.Lspd_cpub:
    ldrb    r12, [r0, r3]
    strb    r12, [r1, r3]
    adds    r3, r3, #1
    cmp     r3, #MC_PUB_KEY_SIZE
    blo     .Lspd_cpub

    /* SHA-256(temp[0..base_len] || ext_attempt || pub_key) -> sp+200 */
    mov     r0, sp
    adds    r1, r2, #MC_PUB_KEY_SIZE
    add     r2, sp, #200
    bl      mc_sha256

    /* Encrypt datagram via mc_encrypt_then_mac(secret32, g_mcrs_last_tx_buf+2, temp, enc_src_len) */
    adds    r3, r9, #8
    cmp     r10, #3
    it      hi
    addhi   r3, r3, #1              /* include ext_attempt byte if attempt > 3 */

    ldr     r1, =g_mcrs_last_tx_buf
    ldrb    r0, [r5, #7]            /* dst hash byte 0 */
    strb    r0, [r1, #0]
    ldrb    r0, [r4, #NODE_OFF_PUB_KEY]
    strb    r0, [r1, #1]
    adds    r1, r1, #2              /* dest */
    mov     r2, sp                  /* src */
    add     r0, sp, #232
    bl      mc_encrypt_then_mac
    adds    r0, r0, #2
    ldr     r1, =g_mcrs_last_tx_len
    str     r0, [r1]

    /* Record expected ACK into 32-slot table */
    ldr     r1, [sp, #200]          /* LE32 expected ack */
    ldr     r2, [r4, #NODE_OFF_UPTIME_MS]
    movs    r0, #0                  /* default g_mcrs_ack_table */
    adds    r3, r5, #7              /* dst_pub6 */
    bl      mc_ack_table_add

    /* Also populate real radio packet g_comp_tx_pkt (sp+4 already has 0xE0 | (attempt & 3)) */
    movs    r6, #1                  /* default sent_flag = 1 (FLOOD) */
    ldr     r1, =g_comp_tx_pkt
    cmp     r1, #0
    beq     .Lspd_reply

.Lspd_build_pkt:
    ldr     r1, =g_comp_tx_pkt
    movs    r0, #0
    str     r0, [r1, #0]
    str     r0, [r1, #4]
    str     r0, [r1, #8]
    ldrb    r0, [r5, #7]
    strb    r0, [r1, #(PKT_OFF_PAYLOAD + 0)]
    ldrb    r0, [r4, #NODE_OFF_PUB_KEY]
    strb    r0, [r1, #(PKT_OFF_PAYLOAD + 1)]
    adds    r3, r9, #8
    cmp     r10, #3
    it      hi
    addhi   r3, r3, #1
    add     r0, sp, #232
    add     r1, r1, #(PKT_OFF_PAYLOAD + 2)
    mov     r2, sp
    bl      mc_encrypt_then_mac
    ldr     r1, =g_comp_tx_pkt
    adds    r0, r0, #2
    strh    r0, [r1, #PKT_OFF_PAYLOAD_LEN]

    /* Route: direct if contact has valid out_path_len != 0xFF, else flood */
    ldrb    r2, [sp, #265]
    cmp     r2, #0xFF
    beq     .Lspd_pkt_flood
    lsrs    r3, r2, #6
    cmp     r3, #3
    beq     .Lspd_pkt_flood
    adds    r3, r3, #1
    and     r12, r2, #0x3F
    mul     r3, r3, r12
    cmp     r3, #MC_MAX_PATH_SIZE
    bhi     .Lspd_pkt_flood
    movs    r0, #((MC_PT_TXT_MSG << 2) | MC_ROUTE_DIRECT)
    strb    r0, [r1, #PKT_OFF_HEADER]
    strb    r2, [r1, #PKT_OFF_PATH_LEN]
    ldr     r2, [sp, #268]
    adds    r2, r2, #68
    movs    r0, #0
1:  cmp     r0, r3
    bhs     2f
    ldrb    r12, [r2, r0]
    add     r6, r1, #PKT_OFF_PATH
    strb    r12, [r6, r0]
    adds    r0, r0, #1
    b       1b
2:  movs    r6, #0                  /* sent_flag = 0 (DIRECT) */
    b       .Lspd_pkt_mark
.Lspd_pkt_flood:
    movs    r0, #((MC_PT_TXT_MSG << 2) | MC_ROUTE_FLOOD)
    strb    r0, [r1, #PKT_OFF_HEADER]
    movs    r0, #0
    strb    r0, [r1, #PKT_OFF_PATH_LEN]
    ldr     r12, =mc_companion_apply_flood_scope
    cmp     r12, #0
    beq     1f
    mov     r0, r1
    blx     r12
    ldr     r1, =g_comp_tx_pkt
1:  movs    r6, #1                  /* sent_flag = 1 (FLOOD) */

.Lspd_pkt_mark:
    ldr     r12, =mc_packet_hash
    cmp     r12, #0
    beq     3f
    ldr     r0, =mc_seen_check_add
    cmp     r0, #0
    beq     3f
    mov     r0, r1
    add     r1, sp, #272
    blx     r12
    add     r0, r4, #NODE_OFF_SEEN
    add     r1, sp, #272
    ldr     r12, =mc_seen_check_add
    blx     r12
3:  ldrh    r0, [r4, #NODE_OFF_FLAGS]
    orr     r0, r0, #NODE_FLAG_TX_PENDING
    strh    r0, [r4, #NODE_OFF_FLAGS]

.Lspd_reply:
    /* Build 11-byte response: [0x70, 0x01, sent_flag, ack(4 LE), est_timeout=4000(4 LE)] */
    movs    r0, #MCRS_OPCODE;           strb r0, [r7, #0]
    movs    r0, #MCRS_SUB_SEND_PEER_DATA; strb r0, [r7, #1]
    strb    r6, [r7, #2]
    ldrb    r0, [sp, #200]; strb r0, [r7, #3]
    ldrb    r0, [sp, #201]; strb r0, [r7, #4]
    ldrb    r0, [sp, #202]; strb r0, [r7, #5]
    ldrb    r0, [sp, #203]; strb r0, [r7, #6]
    movw    r0, #4000
    strb    r0, [r7, #7]
    lsrs    r1, r0, #8;  strb r1, [r7, #8]
    movs    r0, #0
    strb    r0, [r7, #9]
    strb    r0, [r7, #10]

    add     sp, sp, #304
    movs    r0, #11
    pop     {r4-r10, pc}
    .ltorg

/* --- 0x70 0x02 SUB_SYNC_PEER_DATA --- */
.Lmcrs_sub_sync_pd:
    ldr     r1, =g_pdq_count
    ldr     r2, [r1]
    cbnz    r2, .Lspd_pop
    /* Queue empty -> [0x70, 0x02] */
    movs    r0, #MCRS_OPCODE;             strb r0, [r7, #0]
    movs    r0, #MCRS_SUB_SYNC_PEER_DATA; strb r0, [r7, #1]
    movs    r0, #2
    pop     {r4-r10, pc}
.Lspd_pop:
    ldr     r3, =g_pdq_head
    ldr     r9, [r3]
    ldr     r10, =g_pdq_slots
    movs    r0, #PDQ_SLOT_STRIDE
    mla     r10, r9, r0, r10
    ldrh    r0, [r10, #0]           /* queued len */
    cmp     r0, r8
    bhi     .Lmcrs_zero
    /* Advance head & decrement count */
    adds    r9, r9, #1
    and     r9, r9, #(PDQ_SLOTS - 1)
    str     r9, [r3]
    subs    r2, r2, #1
    str     r2, [r1]
    /* Copy frame to out */
    adds    r10, r10, #2
    movs    r2, #0
1:
    cmp     r2, r0
    bhs     2f
    ldrb    r3, [r10, r2]
    strb    r3, [r7, r2]
    adds    r2, r2, #1
    b       1b
2:
    pop     {r4-r10, pc}

/* --- 0x70 0x04 SUB_ACL_PAGE (#31) ---
 * in  = [0x70, 0x04, offset(u8)]
 * out = [0x70, 0x04, total(u8), returned(u8), (pub6(6) + perm(1)) * returned]
 */
.Lmcrs_sub_acl_page:
    cmp     r8, #4
    blo     .Lmcrs_zero
    movs    r9, #0                  /* offset */
    cmp     r6, #3
    it      hs
    ldrbhs  r9, [r5, #2]

    ldr     r0, =g_mcrs_acl_count
    ldr     r10, [r0]               /* total */
    movs    r0, #MCRS_OPCODE;     strb r0, [r7, #0]
    movs    r0, #MCRS_SUB_ACL_PAGE; strb r0, [r7, #1]
    strb    r10, [r7, #2]           /* total */

    /* capacity = min((out_cap - 4) / 7, ACL_MAX_PER_PAGE) */
    subs    r0, r8, #4
    movs    r1, #7
    udiv    r0, r0, r1
    cmp     r0, #ACL_MAX_PER_PAGE
    it      hi
    movhi   r0, #ACL_MAX_PER_PAGE

    /* remaining = (offset < total) ? (total - offset) : 0 */
    cmp     r9, r10
    bhs     .Lacl_ret_zero
    sub     r1, r10, r9
    cmp     r1, r0
    it      hi
    movhi   r1, r0                  /* r1 = returned */
    strb    r1, [r7, #3]

    /* Copy r1 rows starting at entry r9 */
    ldr     r2, =g_mcrs_acl_entries
    add     r2, r2, r9, lsl #3      /* src = entries + offset*8 */
    adds    r3, r7, #4              /* dst = out + 4 */
    mov     r4, r1                  /* rows left */
.Lacl_row_loop:
    cbz     r4, .Lacl_done
    movs    r5, #0
.Lacl_byte_loop:
    ldrb    r6, [r2, r5]
    strb    r6, [r3, r5]
    adds    r5, r5, #1
    cmp     r5, #7                  /* 6B pub prefix + 1B perm */
    blo     .Lacl_byte_loop
    adds    r2, r2, #ACL_SLOT_STRIDE
    adds    r3, r3, #7
    subs    r4, r4, #1
    b       .Lacl_row_loop

.Lacl_done:
    movs    r0, #7
    mul     r0, r1, r0
    adds    r0, r0, #4
    pop     {r4-r10, pc}

.Lacl_ret_zero:
    movs    r0, #0
    strb    r0, [r7, #3]
    movs    r0, #4
    pop     {r4-r10, pc}

.Lmcrs_err_notfound:
    movs    r0, #RESP_CODE_ERR; strb r0, [r7, #0]
    movs    r0, #ERR_CODE_NOT_FOUND; strb r0, [r7, #1]
    movs    r0, #2
    pop     {r4-r10, pc}

.Lmcrs_err_arg:
    movs    r0, #RESP_CODE_ERR
    strb    r0, [r7, #0]
    movs    r0, #ERR_CODE_ILLEGAL_ARG
    strb    r0, [r7, #1]
    movs    r0, #2
    pop     {r4-r10, pc}

.Lmcrs_err_unsup:
    movs    r0, #RESP_CODE_ERR; strb r0, [r7, #0]
    movs    r0, #1;             strb r0, [r7, #1]
    movs    r0, #2
    pop     {r4-r10, pc}

.Lmcrs_zero:
    movs    r0, #0
    pop     {r4-r10, pc}
    .size mc_mcrs_handle_cmd, . - mc_mcrs_handle_cmd


/* ============================================================================
 * 3. Flood Guard (dev.23): 32-pkt PEER_DATA dedup + 20s PATH+ACK + <=2h/180s
 * u32 mc_flood_guard_check(FloodGuard *fg, u32 mode, u32 now_ms, const u8 *arg1, u32 arg2)
 *   mode 0: PEER_DATA dedup: arg1=[sender6|ts4|app_id2|payload...], arg2=total_len>=12
 *           -> 1=DUP, 0=NEW (recorded)
 *   mode 1: 20s PATH+ACK flood cooldown: arg1=peer_prefix6
 *           -> 1=COOLDOWN ACTIVE (send direct), 0=ALLOW FLOOD (timestamp updated)
 *   mode 2: record confirmed path: arg1=peer_prefix6, arg2=hops -> 0
 *   mode 3: <=2-hop/180s short-route guard: arg1=peer_prefix6, arg2=new_hops
 *           -> 1=KEEP SHORTER ROUTE, 0=ALLOW OVERWRITE
 * ============================================================================ */

/* Helper: find or allocate PeerGuard slot in fg (r0=fg, r1=prefix6, r2=create) -> r0=slot_ptr or 0 */
    .type _fg_find_peer, %function
    .thumb_func
_fg_find_peer:
    push    {r4-r7, lr}
    mov     r4, r0
    mov     r5, r1
    mov     r6, r2
    ldr     r7, [r4, #FG_OFF_PCOUNT]
    cmp     r7, #FG_PEER_MAX
    it      hi
    movhi   r7, #FG_PEER_MAX
    add     r0, r4, #FG_OFF_PEERS
    movs    r1, #0
.Lfp_scan:
    cmp     r1, r7
    bhs     .Lfp_not_found
    movs    r2, #0
.Lfp_cmp:
    ldrb    r3, [r0, r2]
    ldrb    r12, [r5, r2]
    cmp     r3, r12
    bne     .Lfp_next
    adds    r2, r2, #1
    cmp     r2, #6
    blo     .Lfp_cmp
    pop     {r4-r7, pc}             /* found -> r0 = slot ptr */
.Lfp_next:
    adds    r0, r0, #FG_PEER_STRIDE
    adds    r1, r1, #1
    b       .Lfp_scan
.Lfp_not_found:
    cbz     r6, .Lfp_null
    /* Allocate slot (overwrite slot 0 if full) */
    cmp     r7, #FG_PEER_MAX
    blo     .Lfp_append
    add     r0, r4, #FG_OFF_PEERS
    b       .Lfp_init_slot
.Lfp_append:
    /* r0 already points to peers[pcount] */
    adds    r7, r7, #1
    str     r7, [r4, #FG_OFF_PCOUNT]
.Lfp_init_slot:
    movs    r1, #0
    str     r1, [r0, #0]
    str     r1, [r0, #4]
    str     r1, [r0, #8]
    str     r1, [r0, #12]
    movs    r2, #0
1:
    ldrb    r3, [r5, r2]
    strb    r3, [r0, r2]
    adds    r2, r2, #1
    cmp     r2, #6
    blo     1b
    movs    r3, #1
    strb    r3, [r0, #7]            /* valid = 1 */
    pop     {r4-r7, pc}
.Lfp_null:
    movs    r0, #0
    pop     {r4-r7, pc}

/* Convenience wrapper for companion.S:
 * u32 mc_flood_guard_peer_data(void *fg, const u8 *sender6, u32 ts, u32 app_id,
 *                              const u8 *payload, u32 pay_len) -> 1 if duplicate, 0 if new */
    .global mc_flood_guard_peer_data
    .type mc_flood_guard_peer_data, %function
    .thumb_func
mc_flood_guard_peer_data:
    push    {r4-r7, lr}             /* 20B -> payload=[sp,#20], pay_len=[sp,#24] */
    sub     sp, sp, #180            /* 20+180=200 (8B aligned); sp+0 arg5, sp+8..175 tmp[168] */
    ldr     r4, [sp, #200]          /* payload */
    ldr     r5, [sp, #204]          /* pay_len */
    cmp     r5, #MCRS_MAX_PEER_DATA_LEN
    bhi     .Lfgpd_zero
    add     r6, sp, #8
    movs    r7, #0
1:  ldrb    r12, [r1, r7]; strb r12, [r6, r7]; adds r7, r7, #1; cmp r7, #6; blo 1b
    strb    r2, [r6, #6]; lsrs r7, r2, #8; strb r7, [r6, #7]
    lsrs    r7, r2, #16; strb r7, [r6, #8]; lsrs r7, r2, #24; strb r7, [r6, #9]
    strb    r3, [r6, #10]; lsrs r7, r3, #8; strb r7, [r6, #11]
    movs    r7, #0
2:  cmp     r7, r5; bhs 3f
    ldrb    r12, [r4, r7]; adds r1, r7, #12; strb r12, [r6, r1]; adds r7, r7, #1; b 2b
3:  adds    r1, r5, #12
    str     r1, [sp, #0]
    movs    r1, #0
    movs    r2, #0
    mov     r3, r6
    bl      mc_flood_guard_check
    add     sp, sp, #180
    pop     {r4-r7, pc}
.Lfgpd_zero:
    movs    r0, #0
    add     sp, sp, #180
    pop     {r4-r7, pc}

    .global mc_flood_guard_check
    .type mc_flood_guard_check, %function
    .thumb_func
mc_flood_guard_check:
    push    {r4-r10, lr}            /* 32 bytes -> arg2 at [sp, #32] */
    mov     r4, r0                  /* fg */
    mov     r5, r1                  /* mode */
    mov     r6, r2                  /* now_ms */
    mov     r7, r3                  /* arg1 */
    ldr     r8, [sp, #32]           /* arg2 */

    cmp     r5, #0
    beq     .Lfg_dedup
    cmp     r5, #1
    beq     .Lfg_path_ack
    cmp     r5, #2
    beq     .Lfg_note_conf
    cmp     r5, #3
    beq     .Lfg_short_route
    movs    r0, #0
    pop     {r4-r10, pc}

/* --- Mode 0: 32-pkt PEER_DATA dedup --- */
.Lfg_dedup:
    cmp     r8, #12
    blo     .Lfg_ret0
    sub     sp, sp, #56             /* sp+0..31: digest32, sp+32..51: candidate 20B */
    /* Hash payload = arg1 + 12, len = arg2 - 12 */
    adds    r0, r7, #12
    subs    r1, r8, #12
    mov     r2, sp
    bl      mc_sha256

    /* Build 20-byte key at sp+32: sender(6) | app_id(2) | ts(4) | hash8(8) */
    add     r0, sp, #32
    /* sender[0..5] from arg1[0..5] */
    movs    r1, #0
1:
    ldrb    r2, [r7, r1]; strb r2, [r0, r1]
    adds    r1, r1, #1; cmp r1, #6; blo 1b
    /* app_id from arg1[10..11] -> cand[6..7] */
    ldrb    r2, [r7, #10]; strb r2, [r0, #6]
    ldrb    r2, [r7, #11]; strb r2, [r0, #7]
    /* ts from arg1[6..9] -> cand[8..11] */
    ldrb    r2, [r7, #6];  strb r2, [r0, #8]
    ldrb    r2, [r7, #7];  strb r2, [r0, #9]
    ldrb    r2, [r7, #8];  strb r2, [r0, #10]
    ldrb    r2, [r7, #9];  strb r2, [r0, #11]
    /* hash8 from sp[0..7] -> cand[12..19] */
    movs    r1, #0
2:
    ldrb    r2, [sp, r1]
    adds    r3, r1, #12
    strb    r2, [r0, r3]
    adds    r1, r1, #1; cmp r1, #8; blo 2b

    /* Scan dedup[0..dcount-1] */
    ldr     r9, [r4, #FG_OFF_DCOUNT]
    cmp     r9, #COMP_FLOOD_GUARD_DEDUP
    it      hi
    movhi   r9, #COMP_FLOOD_GUARD_DEDUP
    add     r1, r4, #FG_OFF_DEDUP
    movs    r2, #0
.Lfgd_scan:
    cmp     r2, r9
    bhs     .Lfgd_insert
    movs    r3, #0
.Lfgd_cmp:
    ldrb    r5, [r1, r3]
    ldrb    r10, [r0, r3]
    cmp     r5, r10
    bne     .Lfgd_next
    adds    r3, r3, #1
    cmp     r3, #FG_DEDUP_STRIDE
    blo     .Lfgd_cmp
    /* Duplicate found! */
    add     sp, sp, #56
    movs    r0, #1
    pop     {r4-r10, pc}
.Lfgd_next:
    adds    r1, r1, #FG_DEDUP_STRIDE
    adds    r2, r2, #1
    b       .Lfgd_scan

.Lfgd_insert:
    ldr     r2, [r4, #FG_OFF_DHEAD]
    and     r2, r2, #(COMP_FLOOD_GUARD_DEDUP - 1)
    movs    r3, #FG_DEDUP_STRIDE
    add     r1, r4, #FG_OFF_DEDUP
    mla     r1, r2, r3, r1
    movs    r3, #0
3:
    ldrb    r5, [r0, r3]
    strb    r5, [r1, r3]
    adds    r3, r3, #1
    cmp     r3, #FG_DEDUP_STRIDE
    blo     3b
    adds    r2, r2, #1
    and     r2, r2, #(COMP_FLOOD_GUARD_DEDUP - 1)
    str     r2, [r4, #FG_OFF_DHEAD]
    cmp     r9, #COMP_FLOOD_GUARD_DEDUP
    bhs     4f
    adds    r9, r9, #1
    str     r9, [r4, #FG_OFF_DCOUNT]
4:
    add     sp, sp, #56
    movs    r0, #0
    pop     {r4-r10, pc}

/* --- Mode 1: 20s PATH+ACK flood cooldown --- */
.Lfg_path_ack:
    mov     r0, r4
    mov     r1, r7
    movs    r2, #1                  /* create if absent */
    bl      _fg_find_peer
    cbz     r0, .Lfg_ret0
    mov     r9, r0
    /* Normalize now_ms: reserve 0 for "never" */
    cmp     r6, #0
    it      eq
    moveq   r6, #1
    ldr     r1, [r9, #8]            /* last_flood_ms */
    cbz     r1, .Lfg_pa_allow
    subs    r2, r6, r1
    movw    r3, #COMP_FLOOD_GUARD_WINDOW_MS /* 20000 ms */
    cmp     r2, r3
    bhs     .Lfg_pa_allow
    /* Within 20s window -> rate-limited (return 1) */
    movs    r0, #1
    pop     {r4-r10, pc}
.Lfg_pa_allow:
    str     r6, [r9, #8]
    movs    r0, #0
    pop     {r4-r10, pc}

/* --- Mode 2: record confirmed path (hops, timestamp) --- */
.Lfg_note_conf:
    mov     r0, r4
    mov     r1, r7
    movs    r2, #1
    bl      _fg_find_peer
    cbz     r0, .Lfg_ret0
    cmp     r6, #0
    it      eq
    moveq   r6, #1
    strb    r8, [r0, #6]            /* cur_hops */
    str     r6, [r0, #12]           /* confirmed_ms */
    movs    r0, #0
    pop     {r4-r10, pc}

/* --- Mode 3: <=2-hop / 180s short-route guard --- */
.Lfg_short_route:
    mov     r0, r4
    mov     r1, r7
    movs    r2, #0                  /* lookup only */
    bl      _fg_find_peer
    cbz     r0, .Lfg_ret0
    ldr     r1, [r0, #12]           /* confirmed_ms */
    cbz     r1, .Lfg_ret0
    subs    r2, r6, r1
    ldr     r3, =COMP_SHORT_ROUTE_GUARD_MS /* 180000 ms */
    cmp     r2, r3
    bhi     .Lfg_ret0
    ldrb    r1, [r0, #6]            /* old_hops */
    cmp     r1, #2
    bhi     .Lfg_ret0
    adds    r1, r1, #1              /* old_hops + 1 */
    cmp     r8, r1                  /* new_hops > old_hops + 1 ? */
    bls     .Lfg_ret0
    movs    r0, #1                  /* protect shorter route! */
    pop     {r4-r10, pc}

.Lfg_ret0:
    movs    r0, #0
    pop     {r4-r10, pc}
    .size mc_flood_guard_check, . - mc_flood_guard_check


/* ============================================================================
 * 4. Monotonic Password Brute-Force Throttle (dev.25)
 * u32 mc_pass_throttle_check(NodeState *n, u32 now_ms, u32 failed) -> 1=allowed, 0=blocked
 * Blocks after RPTR_PASS_MAX_FAILS (10) failures within RPTR_PASS_LOCKOUT_MS (600000 ms).
 * ============================================================================ */
    .global mc_pass_throttle_check
    .type mc_pass_throttle_check, %function
    .thumb_func
mc_pass_throttle_check:
    /* r0=node, r1=now_ms, r2=failed */
    ldr     r3, [r0, #NODE_OFF_PASS_FAILS]
    ldr     r12, [r0, #NODE_OFF_PASS_WIN_MS]
    push    {r4}
    ldr     r4, =RPTR_PASS_LOCKOUT_MS

    /* Check if window is still active */
    cmp     r3, #0
    beq     .Lpt_not_locked
    subs    r12, r1, r12            /* elapsed = now_ms - win_start_ms */
    cmp     r12, r4
    bhs     .Lpt_expired

    /* Window still active: if fail_count >= 10 -> blocked! */
    cmp     r3, #RPTR_PASS_MAX_FAILS
    bhs     .Lpt_blocked
    b       .Lpt_check_fail

.Lpt_expired:
    movs    r3, #0
    str     r3, [r0, #NODE_OFF_PASS_FAILS]

.Lpt_not_locked:
.Lpt_check_fail:
    cbz     r2, .Lpt_allow
    /* Record failed password attempt */
    cbnz    r3, .Lpt_inc
    /* First failure in new window */
    str     r1, [r0, #NODE_OFF_PASS_WIN_MS]
.Lpt_inc:
    adds    r3, r3, #1
    str     r3, [r0, #NODE_OFF_PASS_FAILS]

.Lpt_allow:
    movs    r0, #1
    pop     {r4}
    bx      lr

.Lpt_blocked:
    movs    r0, #0
    pop     {r4}
    bx      lr
    .size mc_pass_throttle_check, . - mc_pass_throttle_check


/* ============================================================================
 * 5. Shared Duty-Cycle Airtime Budget (#23/#28: Repeater + Room Server, af 0..99)
 * u32 mc_dutycycle_allow(DutyState *d, u32 now_ms, u32 airtime_ms, u32 factor_1_to_99)
 * Returns 0 if TX is allowed now (and charges airtime_ms), else wait_ms > 0.
 * ============================================================================ */
    .global mc_dutycycle_allow
    .type mc_dutycycle_allow, %function
    .thumb_func
mc_dutycycle_allow:
    push    {r4-r9, lr}
    mov     r4, r0                  /* d */
    mov     r5, r1                  /* now_ms */
    mov     r6, r2                  /* airtime_ms */
    mov     r7, r3                  /* factor (clamp to 0..99) */
    cmp     r7, #99
    it      hi
    movhi   r7, #99

    adds    r8, r7, #1              /* new_div = factor + 1 (1..100) */
    ldr     r9, =DUTY_WINDOW_MS
    udiv    r9, r9, r8              /* new_cap = 3600000 / new_div */

    ldr     r0, [r4, #DUTY_OFF_INIT]
    cbnz    r0, .Ldc_refill

    /* First call: initialize to full capacity */
    str     r9, [r4, #DUTY_OFF_BAL]
    str     r5, [r4, #DUTY_OFF_UPD]
    str     r7, [r4, #DUTY_OFF_AF]
    movs    r0, #1
    str     r0, [r4, #DUTY_OFF_INIT]
    b       .Ldc_check

.Ldc_refill:
    /* Refill using previous airtime_factor */
    ldr     r0, [r4, #DUTY_OFF_AF]
    adds    r1, r0, #1              /* old_div */
    ldr     r2, [r4, #DUTY_OFF_UPD]
    subs    r3, r5, r2              /* elapsed_ms */
    udiv    r0, r3, r1              /* refill_ms = elapsed / old_div */
    cbz     r0, .Ldc_after_refill

    /* updated_at += refill_ms * old_div (preserves sub-ms remainder!) */
    mla     r2, r0, r1, r2
    str     r2, [r4, #DUTY_OFF_UPD]

    ldr     r3, =DUTY_WINDOW_MS
    udiv    r3, r3, r1              /* old_cap */
    ldr     r2, [r4, #DUTY_OFF_BAL]
    adds    r2, r2, r0
    cmp     r2, r3
    it      gt
    movgt   r2, r3
    str     r2, [r4, #DUTY_OFF_BAL]

.Ldc_after_refill:
    /* Update airtime_factor if changed and clamp balance to new_cap */
    ldr     r0, [r4, #DUTY_OFF_AF]
    cmp     r0, r7
    beq     .Ldc_check
    str     r7, [r4, #DUTY_OFF_AF]
    ldr     r2, [r4, #DUTY_OFF_BAL]
    cmp     r2, r9
    it      gt
    movgt   r2, r9
    str     r2, [r4, #DUTY_OFF_BAL]

.Ldc_check:
    /* min_credit = min(DUTY_MIN_CREDIT_MS, new_cap) */
    movs    r1, #DUTY_MIN_CREDIT_MS
    cmp     r1, r9
    it      hi
    movhi   r1, r9

    ldr     r2, [r4, #DUTY_OFF_BAL]
    cmp     r2, r1
    blt     .Ldc_wait

    /* Allowed! Charge airtime_ms (may overdraw; refill pays debt first) */
    subs    r2, r2, r6
    str     r2, [r4, #DUTY_OFF_BAL]
    movs    r0, #0
    pop     {r4-r9, pc}

.Ldc_wait:
    /* wait_ms = (min_credit - balance) * new_div */
    subs    r0, r1, r2
    mul     r0, r0, r8
    pop     {r4-r9, pc}
    .size mc_dutycycle_allow, . - mc_dutycycle_allow

/* ============================================================================
 * u32 mc_mcrs_format_cli(NodeState *node, u8 *out, u32 cap)
 * Formats "> MCRS v3 (ommesh-fw 1, <board>/<role>, caps 0x<hex>)" dynamically
 * from mc_mcrs_handle_cmd(SUB_INFO).
 * ============================================================================ */
    .section .text.mc_mcrs_format_cli, "ax", %progbits
    .balign 4
    .global mc_mcrs_format_cli
    .type mc_mcrs_format_cli, %function
    .thumb_func
mc_mcrs_format_cli:
    push    {r4-r8, lr}
    sub     sp, sp, #48             /* sp+0: cap arg, sp+4..5: cmd, sp+8..47: info_buf(40B) */
    mov     r4, r1                  /* out */
    mov     r5, r2                  /* cap */
    movs    r6, #0                  /* pos */
    cmp     r4, #0
    beq     .Lmfc_ret
    cmp     r5, #16
    blo     .Lmfc_ret

    movs    r1, #MCRS_OPCODE
    strb    r1, [sp, #4]
    movs    r1, #MCRS_SUB_INFO
    strb    r1, [sp, #5]
    movs    r1, #40
    str     r1, [sp, #0]
    add     r1, sp, #4
    movs    r2, #2
    add     r3, sp, #8
    bl      mc_mcrs_handle_cmd
    cmp     r0, #14
    blo     .Lmfc_ret

    /* "> MCRS v3 (" */
    ldr     r1, =.Ls_mfc_pfx
    bl      _mfc_puts
    /* product_version from info[14..14+vlen] */
    ldrb    r7, [sp, #(8 + 13)]
    cmp     r7, #24
    it      hi
    movhi   r7, #24
    movs    r2, #0
1:  cmp     r2, r7
    bhs     2f
    cmp     r6, r5
    bhs     2f
    adds    r3, r2, #(8 + 14)
    ldrb    r0, [sp, r3]
    strb    r0, [r4, r6]
    adds    r6, r6, #1
    adds    r2, r2, #1
    b       1b
2:  ldr     r1, =.Ls_mfc_sep
    bl      _mfc_puts

    /* board name from info[3] */
    ldrb    r0, [sp, #(8 + 3)]
    ldr     r1, =.Ls_mfc_promicro
    cmp     r0, #MCRS_BOARD_T_ECHO;             it eq; ldreq r1, =.Ls_mfc_techo
    cmp     r0, #MCRS_BOARD_HELTEC_T114;        it eq; ldreq r1, =.Ls_mfc_t114
    cmp     r0, #MCRS_BOARD_HELTEC_T096;        it eq; ldreq r1, =.Ls_mfc_t096
    cmp     r0, #MCRS_BOARD_HELTEC_MESH_POCKET; it eq; ldreq r1, =.Ls_mfc_mp
    bl      _mfc_puts

    /* "/" + role */
    ldrb    r0, [sp, #(8 + 4)]
    ldr     r1, =.Ls_mfc_rptr
    cmp     r0, #MCRS_ROLE_COMPANION
    it      eq
    ldreq   r1, =.Ls_mfc_comp
    bl      _mfc_puts

    /* ", caps 0x" */
    ldr     r1, =.Ls_mfc_caps
    bl      _mfc_puts

    /* Load caps u32 LE from info[9..12] */
    ldrb    r7, [sp, #(8 + 9)]
    ldrb    r0, [sp, #(8 + 10)]; orr r7, r7, r0, lsl #8
    ldrb    r0, [sp, #(8 + 11)]; orr r7, r7, r0, lsl #16
    ldrb    r0, [sp, #(8 + 12)]; orr r7, r7, r0, lsl #24
    /* Print lowercase hex without leading zeros (at least 1 digit) */
    movs    r8, #0                  /* started flag */
    movs    r2, #28                 /* shift */
    ldr     r3, =.Ls_mfc_hex
3:  lsr     r0, r7, r2
    ands    r0, r0, #0xF
    cmp     r8, #0
    bne     4f
    cmp     r0, #0
    bne     4f
    cmp     r2, #0
    bne     5f
4:  movs    r8, #1
    cmp     r6, r5
    bhs     5f
    ldrb    r0, [r3, r0]
    strb    r0, [r4, r6]
    adds    r6, r6, #1
5:  subs    r2, r2, #4
    bpl     3b

    cmp     r6, r5
    bhs     .Lmfc_ret
    movs    r0, #')'
    strb    r0, [r4, r6]
    adds    r6, r6, #1

.Lmfc_ret:
    mov     r0, r6
    add     sp, sp, #48
    pop     {r4-r8, pc}

_mfc_puts:
1:  ldrb    r0, [r1], #1
    cbz     r0, 2f
    cmp     r6, r5
    bhs     2f
    strb    r0, [r4, r6]
    adds    r6, r6, #1
    b       1b
2:  bx      lr
    .ltorg
    .size mc_mcrs_format_cli, . - mc_mcrs_format_cli

    .section .rodata
.Ls_mcrs_ver:       .ascii "ommesh-fw 1"
.Ls_mfc_pfx:        .asciz "> MCRS v3 ("
.Ls_mfc_sep:        .asciz ", "
.Ls_mfc_promicro:   .asciz "promicro"
.Ls_mfc_techo:      .asciz "t-echo"
.Ls_mfc_t114:       .asciz "t114"
.Ls_mfc_t096:       .asciz "t096"
.Ls_mfc_mp:         .asciz "mesh-pocket"
.Ls_mfc_rptr:       .asciz "/repeater"
.Ls_mfc_comp:       .asciz "/companion"
.Ls_mfc_caps:       .asciz ", caps 0x"
.Ls_mfc_hex:        .ascii "0123456789abcdef"
