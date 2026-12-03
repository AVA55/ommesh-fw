/* ============================================================================
 * MeshCore Pure ARM Thumb-2 — Companion Binary Protocol v14 + Messaging & MCRS Loader
 * Input:  '<' (0x3C) + len_lo + len_hi + payload[0..len-1]
 * Output: '>' (0x3E) + len_lo + len_hi + resp[0..rlen-1]
 *
 * Full wire-compatible support for:
 *   - Group channels (CMD_GET_CHANNEL=31, CMD_SET_CHANNEL=32, CMD_SEND_CHANNEL_TXT_MSG=3)
 *   - Direct messages (CMD_SEND_TXT_MSG=2, X25519 ECDH, 32-slot expected ACK)
 *   - Contacts (CMD_GET_CONTACTS=4 iterator, CMD_ADD_UPDATE_CONTACT=9, CMD_REMOVE_CONTACT=15,
 *               CMD_GET_CONTACT_BY_KEY=30)
 *   - Offline RX queue (CMD_SYNC_NEXT_MESSAGE=10, V1/V3 message framing)
 *   - Over-the-air RX decryption (GRP_TXT, TXT_MSG, ADVERT, ACK) + auto-ACK
 *   - Read-only MCRS CompBlob + MCLG loader (Identity, Prefs, Channels, Clock, Contacts)
 * ============================================================================ */
    .syntax unified
    .cpu cortex-m4
    .thumb
    .include "meshcore_consts.inc"

    .equ CMD_REMOVE_CONTACT_ID,        15
    .equ CMD_SET_OTHER_PARAMS,         38
    .equ CMD_SET_DEFAULT_FLOOD_SCOPE,  63
    .equ CMD_GET_DEFAULT_FLOOD_SCOPE,  64
    .equ RESP_CODE_DEFAULT_FLOOD_SCOPE, 24

    .equ COMP_MAX_CHANNELS,            16
    .equ COMP_CHAN_STRIDE,             68   /* +0 used(1), +1 hash(1), +2 pad(2), +4 name(32), +36 secret(32) */

    .equ COMP_MAX_CONTACTS,            128
    .equ COMP_CONT_STRIDE,             152  /* +0 pub(32), +32 name(32), +64 type(1), +65 flags(1), +66 plen(1), +67 pad(1), +68 path(64), +132 adv_ts(4), +136 lastmod(4), +140 lat(4), +144 lon(4), +148 sync(4) */
    .equ COMP_CONT_DISK_LEN,           151

    .equ COMP_MSGQ_SLOTS,              8
    .equ COMP_MSGQ_STRIDE,             180  /* +0 u16 len, +2 u8 body[178] */

    .bss
    .align 2
g_comp_scope_name:      .space 32
g_comp_scope_key:       .space 16

    .global g_comp_app_ver
g_comp_app_ver:         .word 0
g_comp_ch_inited:       .word 0

    .global g_comp_channels
g_comp_channels:        .space (COMP_MAX_CHANNELS * COMP_CHAN_STRIDE)

    .global g_comp_contact_cnt
g_comp_contact_cnt:     .word 0
    .global g_comp_contact_iter
g_comp_contact_iter:    .word 0             /* 0 = inactive; >0 = (idx + 1) */
g_comp_contact_since:   .word 0
g_comp_contact_max_ts:  .word 0
    .global g_comp_contacts
g_comp_contacts:        .space (COMP_MAX_CONTACTS * COMP_CONT_STRIDE)

g_msgq_head:            .word 0
    .global g_msgq_count
g_msgq_count:           .word 0
g_msgq_slots:           .space (COMP_MSGQ_SLOTS * COMP_MSGQ_STRIDE)

    .global g_comp_tx_pkt
g_comp_tx_pkt:          .space PKT_STRUCT_SIZE

    .global g_last_msg_from
g_last_msg_from:        .space 32
    .global g_last_msg_text
g_last_msg_text:        .space 64

    .section .text.comp_helpers, "ax", %progbits

/* Helper: append single byte r0 to body (r8=body_base, r9=body_pos, r10=body_cap) */
    .type _cmp_put8, %function
    .thumb_func
_cmp_put8:
    cmp     r9, r10
    bhs     1f
    strb    r0, [r8, r9]
    add     r9, r9, #1
1:
    bx      lr

/* Helper: append LE16 r0 */
    .type _cmp_put16, %function
    .thumb_func
_cmp_put16:
    push    {r4, lr}
    mov     r4, r0
    bl      _cmp_put8
    lsrs    r0, r4, #8
    bl      _cmp_put8
    pop     {r4, pc}

/* Helper: append LE32 r0 */
    .type _cmp_put32, %function
    .thumb_func
_cmp_put32:
    push    {r4, lr}
    mov     r4, r0
    bl      _cmp_put8
    lsrs    r0, r4, #8
    bl      _cmp_put8
    lsrs    r0, r4, #16
    bl      _cmp_put8
    lsrs    r0, r4, #24
    bl      _cmp_put8
    pop     {r4, pc}

/* Helper: append r1 bytes from r0 */
    .type _cmp_put_bytes, %function
    .thumb_func
_cmp_put_bytes:
    push    {r4-r5, lr}
    mov     r4, r0
    mov     r5, r1
1:
    cbz     r5, 2f
    ldrb    r0, [r4], #1
    bl      _cmp_put8
    subs    r5, r5, #1
    b       1b
2:
    pop     {r4-r5, pc}

/* Helper: append NUL-term string r0 padded with NULs to fixed field width r1 */
    .type _cmp_put_padded, %function
    .thumb_func
_cmp_put_padded:
    push    {r4-r5, lr}
    mov     r4, r0
    mov     r5, r1
1:
    cbz     r5, 3f
    ldrb    r0, [r4]
    cbz     r0, 2f
    adds    r4, r4, #1
    bl      _cmp_put8
    subs    r5, r5, #1
    b       1b
2:
    movs    r0, #0
    bl      _cmp_put8
    subs    r5, r5, #1
    bne     2b
3:
    pop     {r4-r5, pc}

/* Helper: read LE32 at r0 */
    .type _cmp_get_u32, %function
    .thumb_func
_cmp_get_u32:
    ldrb    r1, [r0, #0]
    ldrb    r2, [r0, #1]
    orr     r1, r1, r2, lsl #8
    ldrb    r2, [r0, #2]
    orr     r1, r1, r2, lsl #16
    ldrb    r2, [r0, #3]
    orr     r0, r1, r2, lsl #24
    bx      lr

/* Helper: mark outgoing packet in node->seen so repeater echoes are ignored */
    .type _cmp_mark_own_pkt, %function
    .thumb_func
_cmp_mark_own_pkt:
    /* r0 = node, r1 = pkt */
    push    {r4, lr}
    sub     sp, sp, #16
    mov     r4, r0
    mov     r0, r1
    mov     r1, sp
    bl      mc_packet_hash
    add     r0, r4, #NODE_OFF_SEEN
    mov     r1, sp
    bl      mc_seen_check_add
    add     sp, sp, #16
    pop     {r4, pc}

/* ----------------------------------------------------------------------------
 * Channel Table Management
 * void mc_companion_set_channel(u32 idx, const u8 *name, const u8 *key, u32 key_len)
 * ---------------------------------------------------------------------------- */
    .global mc_companion_set_channel
    .type mc_companion_set_channel, %function
    .thumb_func
mc_companion_set_channel:
    push    {r4-r8, lr}             /* 24 bytes */
    sub     sp, sp, #32             /* 32B sha256 out; 56B total (8B aligned) */
    cmp     r0, #COMP_MAX_CHANNELS
    bhs     .Lcsc_done
    mov     r4, r0                  /* idx */
    mov     r5, r1                  /* name */
    mov     r6, r2                  /* key */
    mov     r7, r3                  /* key_len */

    ldr     r8, =g_comp_channels
    movs    r0, #COMP_CHAN_STRIDE
    mla     r8, r4, r0, r8          /* r8 = slot */

    /* Zero entire 68B slot */
    movs    r0, #0
    movs    r1, #0
1:
    str     r0, [r8, r1]
    adds    r1, r1, #4
    cmp     r1, #COMP_CHAN_STRIDE
    blo     1b

    /* Copy name up to NUL, max 31 bytes */
    cmp     r5, #0
    beq     .Lcsc_done
    movs    r1, #0
2:
    cmp     r1, #31
    bhs     3f
    ldrb    r0, [r5, r1]
    cbz     r0, 3f
    adds    r2, r8, #4
    strb    r0, [r2, r1]
    adds    r1, r1, #1
    b       2b
3:
    cmp     r1, #0
    beq     .Lcsc_done              /* empty name -> unused slot */

    /* Copy min(key_len, 32) bytes to slot+36 */
    cmp     r7, #32
    it      hi
    movhi   r7, #32
    movs    r1, #0
4:
    cmp     r1, r7
    bhs     5f
    ldrb    r0, [r6, r1]
    adds    r2, r8, #36
    strb    r0, [r2, r1]
    adds    r1, r1, #1
    b       4b
5:
    /* Determine key_len for hash: 16 if secret[16..31] == 0, else 32 (companion.rs:378) */
    adds    r2, r8, #52             /* secret + 16 */
    movs    r1, #0
    movs    r3, #0
6:
    ldr     r0, [r2, r1]
    orrs    r3, r3, r0
    adds    r1, r1, #4
    cmp     r1, #16
    blo     6b

    cmp     r3, #0
    ite     eq
    moveq   r1, #16
    movne   r1, #32
    adds    r0, r8, #36             /* secret */
    mov     r2, sp
    bl      mc_sha256

    ldrb    r0, [sp, #0]
    strb    r0, [r8, #1]            /* slot->hash */
    movs    r0, #1
    strb    r0, [r8, #0]            /* slot->used = 1 */

.Lcsc_done:
    add     sp, sp, #32
    pop     {r4-r8, pc}
    .size mc_companion_set_channel, . - mc_companion_set_channel

/* Ensure default slot 0 = "Public" is initialized */
    .global mc_companion_init_channels
    .type mc_companion_init_channels, %function
    .thumb_func
mc_companion_init_channels:
    push    {r4, lr}
    ldr     r4, =g_comp_ch_inited
    ldr     r0, [r4]
    cbnz    r0, 1f
    movs    r0, #1
    str     r0, [r4]
    movs    r0, #0
    ldr     r1, =.Ls_pub_name
    ldr     r2, =.Lb_pub_psk
    movs    r3, #16
    bl      mc_companion_set_channel
1:
    pop     {r4, pc}
    .size mc_companion_init_channels, . - mc_companion_init_channels

/* ----------------------------------------------------------------------------
 * Offline Message Queue Helpers
 * ---------------------------------------------------------------------------- */
    .global mc_companion_push_msg
    .type mc_companion_push_msg, %function
    .thumb_func
mc_companion_push_msg:
    /* r0 = body_ptr, r1 = body_len */
    push    {r4-r7, lr}
    cmp     r1, #0
    beq     .Lmpsh_done
    cmp     r1, #COMP_MAX_FRAME_SIZE
    it      hi
    movhi   r1, #COMP_MAX_FRAME_SIZE

    ldr     r4, =g_msgq_head
    ldr     r5, =g_msgq_count
    ldr     r2, [r4]
    ldr     r3, [r5]
    cmp     r3, #COMP_MSGQ_SLOTS
    blo     1f
    /* Full: drop oldest */
    adds    r2, r2, #1
    and     r2, r2, #(COMP_MSGQ_SLOTS - 1)
    str     r2, [r4]
    subs    r3, r3, #1
1:
    adds    r6, r2, r3
    and     r6, r6, #(COMP_MSGQ_SLOTS - 1)
    adds    r3, r3, #1
    str     r3, [r5]

    ldr     r7, =g_msgq_slots
    movs    r2, #COMP_MSGQ_STRIDE
    mla     r7, r6, r2, r7
    strh    r1, [r7, #0]
    adds    r7, r7, #2
    movs    r2, #0
2:
    ldrb    r3, [r0, r2]
    strb    r3, [r7, r2]
    adds    r2, r2, #1
    cmp     r2, r1
    blo     2b

.Lmpsh_done:
    pop     {r4-r7, pc}
    .size mc_companion_push_msg, . - mc_companion_push_msg

    .global mc_companion_pop_msg
    .type mc_companion_pop_msg, %function
    .thumb_func
mc_companion_pop_msg:
    /* r0 = out_body -> returns len (0 if empty) */
    push    {r4-r6, lr}
    ldr     r4, =g_msgq_count
    ldr     r1, [r4]
    cbz     r1, .Lmpop_empty

    ldr     r5, =g_msgq_head
    ldr     r2, [r5]
    ldr     r6, =g_msgq_slots
    movs    r3, #COMP_MSGQ_STRIDE
    mla     r6, r2, r3, r6

    adds    r2, r2, #1
    and     r2, r2, #(COMP_MSGQ_SLOTS - 1)
    str     r2, [r5]
    subs    r1, r1, #1
    str     r1, [r4]

    ldrh    r1, [r6, #0]
    adds    r6, r6, #2
    movs    r2, #0
1:
    cmp     r2, r1
    bhs     2f
    ldrb    r3, [r6, r2]
    strb    r3, [r0, r2]
    adds    r2, r2, #1
    b       1b
2:
    mov     r0, r1
    pop     {r4-r6, pc}
.Lmpop_empty:
    movs    r0, #0
    pop     {r4-r6, pc}
    .size mc_companion_pop_msg, . - mc_companion_pop_msg

/* ----------------------------------------------------------------------------
 * Contact Lookup Helper
 * i32 _comp_lookup_peer(const NodeState *node, const u8 *pfx, u32 pfx_len,
 *                       u8 *out_pub32, u8 *out_name32)
 * Searches g_comp_contacts first, then node->neighbors. Returns 1 if found, 0 else.
 * ---------------------------------------------------------------------------- */
    .type _comp_lookup_peer, %function
    .thumb_func
_comp_lookup_peer:
    push    {r4-r10, lr}
    mov     r4, r0                  /* node */
    mov     r5, r1                  /* pfx */
    mov     r6, r2                  /* pfx_len */
    mov     r7, r3                  /* out_pub32 */
    ldr     r8, [sp, #32]           /* out_name32 (may be 0) */

    /* 1. Search g_comp_contacts[0..cnt-1] */
    ldr     r9, =g_comp_contact_cnt
    ldr     r9, [r9]
    ldr     r10, =g_comp_contacts
    movs    r3, #0
.Lclp_c_loop:
    cmp     r3, r9
    bhs     .Lclp_try_nbr
    movs    r2, #0
1:
    cmp     r2, r6
    bhs     .Lclp_c_hit
    ldrb    r0, [r10, r2]
    ldrb    r1, [r5, r2]
    cmp     r0, r1
    bne     .Lclp_c_next
    adds    r2, r2, #1
    b       1b
.Lclp_c_hit:
    movs    r2, #0
2:
    ldrb    r0, [r10, r2]
    strb    r0, [r7, r2]
    adds    r2, r2, #1
    cmp     r2, #32
    blo     2b
    cmp     r8, #0
    beq     .Lclp_ok
    adds    r1, r10, #32
    movs    r2, #0
3:
    ldrb    r0, [r1, r2]
    strb    r0, [r8, r2]
    adds    r2, r2, #1
    cmp     r2, #32
    blo     3b
    b       .Lclp_ok
.Lclp_c_next:
    add     r10, r10, #COMP_CONT_STRIDE
    adds    r3, r3, #1
    b       .Lclp_c_loop

.Lclp_try_nbr:
    /* 2. Search node->neighbors[0..neighbor_count-1] */
    ldr     r9, [r4, #NODE_OFF_NEIGHBOR_COUNT]
    cmp     r9, #NEIGHBOR_MAX
    it      hi
    movhi   r9, #NEIGHBOR_MAX
    add     r10, r4, #NODE_OFF_NEIGHBORS
    movs    r3, #0
.Lclp_n_loop:
    cmp     r3, r9
    bhs     .Lclp_miss
    movs    r2, #0
1:
    cmp     r2, r6
    bhs     .Lclp_n_hit
    ldrb    r0, [r10, r2]
    ldrb    r1, [r5, r2]
    cmp     r0, r1
    bne     .Lclp_n_next
    adds    r2, r2, #1
    b       1b
.Lclp_n_hit:
    movs    r2, #0
2:
    ldrb    r0, [r10, r2]
    strb    r0, [r7, r2]
    adds    r2, r2, #1
    cmp     r2, #32
    blo     2b
    cmp     r8, #0
    beq     .Lclp_ok
    movs    r0, #0
    strb    r0, [r8, #0]
    b       .Lclp_ok
.Lclp_n_next:
    add     r10, r10, #NEIGHBOR_STRIDE
    adds    r3, r3, #1
    b       .Lclp_n_loop

.Lclp_ok:
    movs    r0, #1
    pop     {r4-r10, pc}
.Lclp_miss:
    movs    r0, #0
    pop     {r4-r10, pc}


/* ----------------------------------------------------------------------------
 * u32 mc_companion_handle_frame(NodeState *node, const u8 *in_frame, u32 in_len,
 *                               u8 *out_frame, u32 out_cap)
 * Args: r0=node, r1=in_frame, r2=in_len, r3=out_frame, [sp+0]=out_cap
 * Returns total output frame length (3 + resp_body_len), or 0 on bad framing.
 * ---------------------------------------------------------------------------- */
    .section .text.mc_companion_handle_frame, "ax", %progbits
    .global mc_companion_handle_frame
    .type mc_companion_handle_frame, %function
    .thumb_func
mc_companion_handle_frame:
    push    {r4-r10, lr}            /* 32 bytes -> out_cap at [sp, #32] */
    mov     r4, r0                  /* r4 = node */
    mov     r5, r1                  /* r5 = in_frame */
    mov     r6, r2                  /* r6 = in_len */
    mov     r7, r3                  /* r7 = out_frame */
    ldr     r10, [sp, #32]          /* r10 = out_cap */

    /* Need at least 4 bytes input ('<', lo, hi, cmd) and 4 bytes output cap */
    cmp     r6, #4
    blo     .Lcmp_bad
    cmp     r10, #4
    blo     .Lcmp_bad

    /* Verify framing marker '<' (0x3C) */
    ldrb    r0, [r5, #0]
    cmp     r0, #COMP_FRAME_IN
    bne     .Lcmp_bad

    /* Read payload length (LE16); Phase 2 #49: reject frames > COMP_MAX_FRAME_SIZE (176) */
    ldrb    r0, [r5, #1]
    ldrb    r1, [r5, #2]
    orr     r1, r0, r1, lsl #8      /* r1 = plen */
    cmp     r1, #0
    beq     .Lcmp_bad
    cmp     r1, #COMP_MAX_FRAME_SIZE
    bhi     .Lcmp_bad
    adds    r2, r1, #3
    cmp     r2, r6
    bhi     .Lcmp_bad

    /* Advance r5 to payload start, r6 = plen */
    adds    r5, r5, #3
    mov     r6, r1

    /* Ensure default Public channel is ready */
    bl      mc_companion_init_channels

    /* Output body starts at out_frame + 3; body_cap = out_cap - 3 */
    add     r8, r7, #3
    movs    r9, #0                  /* body_pos = 0 */
    sub     r10, r10, #3

    /* Dispatch on cmd = payload[0] */
    ldrb    r0, [r5, #0]

    cmp     r0, #CMD_APP_START
    beq     .Lcmd_app_start
    cmp     r0, #CMD_SEND_TXT_MSG
    beq     .Lcmd_send_txt
    cmp     r0, #CMD_SEND_CHANNEL_TXT_MSG
    beq     .Lcmd_send_chan_txt
    cmp     r0, #CMD_DEVICE_QUERY
    beq     .Lcmd_device_query
    cmp     r0, #CMD_GET_DEVICE_TIME
    beq     .Lcmd_get_time
    cmp     r0, #CMD_SET_DEVICE_TIME
    beq     .Lcmd_set_time
    cmp     r0, #CMD_SET_ADVERT_NAME
    beq     .Lcmd_set_name
    cmp     r0, #CMD_ADD_UPDATE_CONTACT
    beq     .Lcmd_add_contact
    cmp     r0, #CMD_REMOVE_CONTACT_ID
    beq     .Lcmd_rem_contact
    cmp     r0, #CMD_GET_CONTACT_BY_KEY
    beq     .Lcmd_get_contact_key
    cmp     r0, #CMD_SET_RADIO_PARAMS
    beq     .Lcmd_set_radio
    cmp     r0, #CMD_SET_RADIO_TX_POWER
    beq     .Lcmd_set_tx
    cmp     r0, #CMD_SEND_SELF_ADVERT
    beq     .Lcmd_send_advert
    cmp     r0, #CMD_GET_CONTACTS
    beq     .Lcmd_get_contacts
    cmp     r0, #CMD_SYNC_NEXT_MESSAGE
    beq     .Lcmd_sync_msg
    cmp     r0, #CMD_GET_BATT_AND_STORAGE
    beq     .Lcmd_get_batt
    cmp     r0, #CMD_EXPORT_PRIVATE_KEY
    beq     .Lcmd_export_prv
    cmp     r0, #CMD_GET_CHANNEL
    beq     .Lcmd_get_channel
    cmp     r0, #CMD_SET_CHANNEL
    beq     .Lcmd_set_channel
    cmp     r0, #CMD_SET_OTHER_PARAMS
    beq     .Lcmp_ok
    cmp     r0, #CMD_SET_TUNING_PARAMS
    beq     .Lcmp_ok
    cmp     r0, #CMD_SET_ADVERT_LATLON
    beq     .Lcmd_set_latlon
    cmp     r0, #CMD_REBOOT
    beq     .Lcmd_reboot
    cmp     r0, #CMD_SET_DEFAULT_FLOOD_SCOPE
    beq     .Lcmd_set_flood_scope
    cmp     r0, #CMD_GET_DEFAULT_FLOOD_SCOPE
    beq     .Lcmd_get_flood_scope
    cmp     r0, #MCRS_OPCODE
    beq     .Lcmd_mcrs

    /* Unsupported command -> [RESP_CODE_ERR, 1] */
.Lcmp_err_unsup:
    movs    r0, #RESP_CODE_ERR
    bl      _cmp_put8
    movs    r0, #1
    bl      _cmp_put8
    b       .Lcmp_finish

/* --- CMD_DEVICE_QUERY (22) -> RESP_CODE_DEVICE_INFO (13) --- */
.Lcmd_device_query:
    cmp     r6, #2
    blo     1f
    ldrb    r0, [r5, #1]
    ldr     r1, =g_comp_app_ver
    str     r0, [r1]
1:
    movs    r0, #RESP_CODE_DEVICE_INFO
    bl      _cmp_put8
    movs    r0, #14                 /* protocol/firmware ver code (v14) */
    bl      _cmp_put8
    movs    r0, #(COMP_MAX_CONTACTS / 2)
    bl      _cmp_put8
    movs    r0, #COMP_MAX_CHANNELS
    bl      _cmp_put8
    ldr     r0, =123456             /* default BLE PIN */
    bl      _cmp_put32
    ldr     r0, =.Ls_cmp_build
    movs    r1, #12
    bl      _cmp_put_padded
    ldr     r0, =.Ls_cmp_mfr
    movs    r1, #40
    bl      _cmp_put_padded
    ldr     r0, =.Ls_cmp_fw
    movs    r1, #20
    bl      _cmp_put_padded
    ldrh    r0, [r4, #NODE_OFF_FLAGS]
    ands    r0, r0, #1              /* repeat_enabled */
    bl      _cmp_put8
    movs    r0, #0                  /* path_hash_mode = 0 (1-byte) */
    bl      _cmp_put8
    b       .Lcmp_finish

/* --- CMD_APP_START (1) -> RESP_CODE_SELF_INFO (5) --- */
.Lcmd_app_start:
    movs    r0, #0
    ldr     r1, =g_comp_contact_iter
    str     r0, [r1]                /* stop any left-over contacts iterator */
    movs    r0, #RESP_CODE_SELF_INFO
    bl      _cmp_put8
    ldrb    r0, [r4, #NODE_OFF_ROLE]
    cbnz    r0, 1f
    movs    r0, #MC_ADV_TYPE_CHAT
1:
    bl      _cmp_put8
    ldrb    r0, [r4, #(NODE_OFF_RADIO + RCFG_OFF_TX_POWER)]
    bl      _cmp_put8
    movs    r0, #22                 /* max tx power */
    bl      _cmp_put8
    add     r0, r4, #NODE_OFF_PUB_KEY
    movs    r1, #MC_PUB_KEY_SIZE
    bl      _cmp_put_bytes
    ldr     r0, [r4, #NODE_OFF_LAT]
    bl      _cmp_put32
    ldr     r0, [r4, #NODE_OFF_LON]
    bl      _cmp_put32
    movs    r0, #0                  /* multi_acks */
    bl      _cmp_put8
    movs    r0, #0                  /* advert_loc_policy */
    bl      _cmp_put8
    movs    r0, #0                  /* telemetry_modes */
    bl      _cmp_put8
    movs    r0, #0                  /* manual_add_contacts */
    bl      _cmp_put8
    /* freq_khz = freq_hz / 1000 */
    ldr     r0, [r4, #(NODE_OFF_RADIO + RCFG_OFF_FREQ_HZ)]
    movw    r1, #1000
    udiv    r0, r0, r1
    bl      _cmp_put32
    /* bw_hz */
    ldr     r0, [r4, #(NODE_OFF_RADIO + RCFG_OFF_BW_HZ)]
    bl      _cmp_put32
    ldrb    r0, [r4, #(NODE_OFF_RADIO + RCFG_OFF_SF)]
    bl      _cmp_put8
    ldrb    r0, [r4, #(NODE_OFF_RADIO + RCFG_OFF_CR)]
    bl      _cmp_put8
    /* node_name (NUL-terminated, max 31 bytes) */
    add     r5, r4, #NODE_OFF_NAME
    movs    r6, #0
.Las_name:
    cmp     r6, #31
    bhs     .Lcmp_finish
    ldrb    r0, [r5, r6]
    cmp     r0, #0
    beq     .Lcmp_finish
    bl      _cmp_put8
    adds    r6, r6, #1
    b       .Las_name

/* --- CMD_GET_CHANNEL (31) -> RESP_CODE_CHANNEL_INFO (18) + idx(1) + name(32) + key(16) --- */
.Lcmd_get_channel:
    cmp     r6, #2
    blo     .Lcmp_err_arg
    ldrb    r1, [r5, #1]
    cmp     r1, #COMP_MAX_CHANNELS
    bhs     .Lcmp_err_notfound
    movs    r0, #RESP_CODE_CHANNEL_INFO
    bl      _cmp_put8
    ldrb    r0, [r5, #1]
    bl      _cmp_put8
    ldrb    r1, [r5, #1]
    ldr     r2, =g_comp_channels
    movs    r3, #COMP_CHAN_STRIDE
    mla     r5, r1, r3, r2          /* r5 = channel slot */
    adds    r0, r5, #4              /* name[32] */
    movs    r1, #32
    bl      _cmp_put_padded
    adds    r0, r5, #36             /* secret[0..15] */
    movs    r1, #16
    bl      _cmp_put_bytes
    b       .Lcmp_finish

/* --- CMD_SET_CHANNEL (32) -> [32, idx, name32, key16] --- */
.Lcmd_set_channel:
    cmp     r6, #66
    bhs     .Lcmp_err_unsup         /* 256-bit keys unsupported per cmd.rs:620 */
    cmp     r6, #50
    blo     .Lcmp_err_arg
    ldrb    r0, [r5, #1]
    cmp     r0, #COMP_MAX_CHANNELS
    bhs     .Lcmp_err_notfound
    adds    r1, r5, #2              /* name32 */
    adds    r2, r5, #34             /* key16 */
    movs    r3, #16
    bl      mc_companion_set_channel
    b       .Lcmp_ok

/* --- CMD_SEND_CHANNEL_TXT_MSG (3): [3, txt_type, chan_idx, ts_le32, text...] --- */
.Lcmd_send_chan_txt:
    cmp     r6, #7
    blo     .Lcmp_err_arg
    ldrb    r0, [r5, #1]            /* txt_type */
    cmp     r0, #0
    bne     .Lcmp_err_unsup
    ldrb    r1, [r5, #2]            /* chan_idx */
    cmp     r1, #COMP_MAX_CHANNELS
    bhs     .Lcmp_err_notfound

    ldr     r2, =g_comp_channels
    movs    r3, #COMP_CHAN_STRIDE
    mla     r2, r1, r3, r2          /* r2 = slot */
    ldrb    r0, [r2, #0]            /* slot->used */
    cmp     r0, #0
    beq     .Lcmp_err_notfound

    /* Build plaintext on stack (184B aligned): [ts4 | 0 | "<node_name>: <text>"] */
    sub     sp, sp, #184
    str     r2, [sp, #176]          /* save slot ptr on stack */
    adds    r0, r5, #3
    bl      _cmp_get_u32
    cbnz    r0, 1f
    ldr     r0, [r4, #NODE_OFF_RTC_SEC]
1:
    strb    r0, [sp, #0]
    lsrs    r1, r0, #8;  strb r1, [sp, #1]
    lsrs    r1, r0, #16; strb r1, [sp, #2]
    lsrs    r1, r0, #24; strb r1, [sp, #3]
    movs    r0, #0
    strb    r0, [sp, #4]            /* TXT_TYPE_PLAIN = 0 */

    movs    r3, #5                  /* pos in plaintext */
    add     r1, r4, #NODE_OFF_NAME
2:
    cmp     r3, #36                 /* 5 + 31 */
    bhs     3f
    ldrb    r0, [r1], #1
    cbz     r0, 3f
    strb    r0, [sp, r3]
    adds    r3, r3, #1
    b       2b
3:
    movs    r0, #':'
    strb    r0, [sp, r3]; adds r3, r3, #1
    movs    r0, #' '
    strb    r0, [sp, r3]; adds r3, r3, #1

    /* Copy message text from r5+7 .. r5+r6, stopping at NUL or pos == 165 (5 + 160) */
    movs    r1, #7
4:
    cmp     r1, r6
    bhs     5f
    cmp     r3, #165
    bhs     5f
    ldrb    r0, [r5, r1]
    cbz     r0, 5f
    strb    r0, [sp, r3]
    adds    r3, r3, #1
    adds    r1, r1, #1
    b       4b
5:
    /* Encrypt into g_comp_tx_pkt */
    ldr     r5, [sp, #176]          /* r5 = channel slot */
    ldr     r6, =g_comp_tx_pkt
    movs    r0, #0
    str     r0, [r6, #0]
    str     r0, [r6, #4]
    str     r0, [r6, #8]
    movs    r0, #((MC_PT_GRP_TXT << 2) | MC_ROUTE_FLOOD)
    strb    r0, [r6, #PKT_OFF_HEADER]
    movs    r0, #0
    strb    r0, [r6, #PKT_OFF_PATH_LEN]

    ldrb    r0, [r5, #1]            /* slot->hash */
    strb    r0, [r6, #PKT_OFF_PAYLOAD]

    adds    r0, r5, #36             /* secret32 */
    add     r1, r6, #(PKT_OFF_PAYLOAD + 1)
    mov     r2, sp
    /* r3 = plaintext len */
    bl      mc_encrypt_then_mac
    adds    r0, r0, #1
    strh    r0, [r6, #PKT_OFF_PAYLOAD_LEN]

    add     sp, sp, #184

    /* Mark own packet seen so repeater echoes are dropped */
    mov     r0, r4
    mov     r1, r6
    bl      _cmp_mark_own_pkt

    /* Flag pending TX packet for main loop */
    ldrh    r0, [r4, #NODE_OFF_FLAGS]
    orr     r0, r0, #NODE_FLAG_TX_PENDING
    strh    r0, [r4, #NODE_OFF_FLAGS]
    b       .Lcmp_ok

/* --- CMD_SEND_TXT_MSG (2): [2, txt_type, attempt, ts4, prefix6, text...] --- */
.Lcmd_send_txt:
    cmp     r6, #14
    blo     .Lcmp_err_arg
    ldrb    r0, [r5, #1]            /* txt_type */
    cmp     r0, #0
    beq     1f
    cmp     r0, #1
    beq     1f
    cmp     r0, #3
    beq     1f
    b       .Lcmp_err_unsup
1:
    /* Stack scratch (288B, 8B aligned):
     *   sp+0..7     arg5
     *   sp+8..39    peer_pub32
     *   sp+40..71   secret32
     *   sp+72..103  sha_out32
     *   sp+104..287 temp[184]
     */
    sub     sp, sp, #288
    movs    r0, #0
    str     r0, [sp, #0]            /* out_name32 = NULL */
    mov     r0, r4
    adds    r1, r5, #7              /* prefix6 */
    movs    r2, #6
    add     r3, sp, #8              /* peer_pub32 */
    bl      _comp_lookup_peer
    cmp     r0, #0
    beq     .Lsnd_txt_nf

    /* Derive ECDH shared secret: mc_ed25519_key_exchange(node->prv64, peer_pub32, secret32) */
    add     r0, r4, #NODE_OFF_PRV_KEY
    add     r1, sp, #8
    add     r2, sp, #40
    bl      mc_ed25519_key_exchange
    cmp     r0, #0
    beq     .Lsnd_txt_full

    /* Build plaintext at sp+104: [ts4 | (txt_type<<2)|(attempt&3) | text] */
    adds    r0, r5, #3
    bl      _cmp_get_u32
    cbnz    r0, 2f
    ldr     r0, [r4, #NODE_OFF_RTC_SEC]
2:
    add     r2, sp, #104
    strb    r0, [r2, #0]
    lsrs    r1, r0, #8;  strb r1, [r2, #1]
    lsrs    r1, r0, #16; strb r1, [r2, #2]
    lsrs    r1, r0, #24; strb r1, [r2, #3]

    ldrb    r0, [r5, #1]            /* txt_type */
    ldrb    r1, [r5, #2]            /* attempt */
    and     r1, r1, #3
    orr     r0, r1, r0, lsl #2
    strb    r0, [r2, #4]

    movs    r3, #5                  /* temp_len */
    movs    r1, #13
3:
    cmp     r1, r6
    bhs     4f
    cmp     r3, #163
    bhs     4f
    ldrb    r0, [r5, r1]
    cbz     r0, 4f
    strb    r0, [r2, r3]
    adds    r3, r3, #1
    adds    r1, r1, #1
    b       3b
4:
    /* Compute expected ACK = SHA256(temp[0..r3] || self_pub[0..32])[0..3] if txt_type == 0 */
    str     r3, [sp, #4]            /* save temp_len on stack (r12 is caller-saved!) */
    ldrb    r0, [r5, #1]
    cmp     r0, #0
    bne     .Lsnd_txt_noack

    ldr     r2, [sp, #4]            /* temp_len */
    sub     sp, sp, #112            /* 108B sha256 ctx + 4B pad */
    push    {r2, r3}                /* save temp_len + 8B align */
    mov     r0, sp
    adds    r0, r0, #8
    bl      mc_sha256_init
    pop     {r2, r3}
    mov     r0, sp
    add     r1, sp, #(112 + 104)
    bl      mc_sha256_update
    mov     r0, sp
    add     r1, r4, #NODE_OFF_PUB_KEY
    movs    r2, #32
    bl      mc_sha256_update
    mov     r0, sp
    add     r1, sp, #(112 + 72)     /* sha_out32 */
    bl      mc_sha256_final
    add     sp, sp, #112

    add     r0, sp, #72
    bl      _cmp_get_u32
    mov     r5, r0                  /* r5 = expected_ack u32 */

    /* Record expected ACK in 32-slot table */
    movs    r0, #0
    mov     r1, r5
    ldr     r2, [r4, #NODE_OFF_UPTIME_MS]
    add     r3, sp, #8              /* peer_pub32 */
    bl      mc_ack_table_add
    b       .Lsnd_txt_enc

.Lsnd_txt_noack:
    movs    r5, #0

.Lsnd_txt_enc:
    ldr     r6, =g_comp_tx_pkt
    movs    r0, #0
    str     r0, [r6, #0]
    str     r0, [r6, #4]
    str     r0, [r6, #8]
    movs    r0, #((MC_PT_TXT_MSG << 2) | MC_ROUTE_FLOOD)
    strb    r0, [r6, #PKT_OFF_HEADER]
    movs    r0, #0
    strb    r0, [r6, #PKT_OFF_PATH_LEN]

    ldrb    r0, [sp, #8]            /* dest_hash = peer_pub[0] */
    strb    r0, [r6, #(PKT_OFF_PAYLOAD + 0)]
    ldrb    r0, [r4, #NODE_OFF_PUB_KEY] /* src_hash = self_pub[0] */
    strb    r0, [r6, #(PKT_OFF_PAYLOAD + 1)]

    add     r0, sp, #40             /* secret32 */
    add     r1, r6, #(PKT_OFF_PAYLOAD + 2)
    add     r2, sp, #104            /* temp */
    ldr     r3, [sp, #4]            /* temp_len */
    bl      mc_encrypt_then_mac
    adds    r0, r0, #2
    strh    r0, [r6, #PKT_OFF_PAYLOAD_LEN]

    mov     r0, r4
    mov     r1, r6
    bl      _cmp_mark_own_pkt

    ldrh    r0, [r4, #NODE_OFF_FLAGS]
    orr     r0, r0, #NODE_FLAG_TX_PENDING
    strh    r0, [r4, #NODE_OFF_FLAGS]

    add     sp, sp, #288

    /* Reply: [RESP_CODE_SENT (6), 0 (flood), expected_ack (4), est_timeout_ms (4)] */
    movs    r0, #RESP_CODE_SENT
    bl      _cmp_put8
    movs    r0, #0
    bl      _cmp_put8
    mov     r0, r5
    bl      _cmp_put32
    movw    r0, #5000
    bl      _cmp_put32
    b       .Lcmp_finish

.Lsnd_txt_nf:
    add     sp, sp, #288
    b       .Lcmp_err_notfound
.Lsnd_txt_full:
    add     sp, sp, #288
    movs    r0, #RESP_CODE_ERR
    bl      _cmp_put8
    movs    r0, #3                  /* ERR_CODE_TABLE_FULL */
    bl      _cmp_put8
    b       .Lcmp_finish

/* --- CMD_GET_DEVICE_TIME (5) -> RESP_CODE_CURR_TIME (9) + u32 LE --- */
.Lcmd_get_time:
    movs    r0, #RESP_CODE_CURR_TIME
    bl      _cmp_put8
    ldr     r0, [r4, #NODE_OFF_RTC_SEC]
    bl      _cmp_put32
    b       .Lcmp_finish

/* --- CMD_SET_DEVICE_TIME (6) -> RESP_CODE_OK (0) --- */
.Lcmd_set_time:
    cmp     r6, #5
    blo     .Lcmp_err_arg
    adds    r0, r5, #1
    bl      _cmp_get_u32
    str     r0, [r4, #NODE_OFF_RTC_SEC]
    b       .Lcmp_ok

/* --- CMD_SET_ADVERT_LATLON (14) -> RESP_CODE_OK (0) --- */
.Lcmd_set_latlon:
    cmp     r6, #9
    blo     .Lcmp_err_arg
    adds    r0, r5, #1
    bl      _cmp_get_u32
    str     r0, [r4, #NODE_OFF_LAT]
    adds    r0, r5, #5
    bl      _cmp_get_u32
    str     r0, [r4, #NODE_OFF_LON]
    b       .Lcmp_ok

/* --- CMD_SET_ADVERT_NAME (8) -> RESP_CODE_OK (0) --- */
.Lcmd_set_name:
    cmp     r6, #2
    blo     .Lcmp_err_arg
    subs    r2, r6, #1
    cmp     r2, #31
    it      hi
    movhi   r2, #31
    add     r3, r4, #NODE_OFF_NAME
    adds    r1, r5, #1
    movs    r0, #0
.Lsn_loop:
    cmp     r0, r2
    bhs     .Lsn_end
    ldrb    r6, [r1, r0]
    cbz     r6, .Lsn_end
    strb    r6, [r3, r0]
    adds    r0, r0, #1
    b       .Lsn_loop
.Lsn_end:
    movs    r6, #0
    strb    r6, [r3, r0]
    b       .Lcmp_ok

/* --- CMD_SET_RADIO_PARAMS (11) --- */
.Lcmd_set_radio:
    cmp     r6, #11
    blo     .Lcmp_err_arg
    adds    r0, r5, #1
    bl      _cmp_get_u32            /* freq_khz */
    ldr     r1, =150000
    cmp     r0, r1
    blo     .Lcmp_err_arg
    ldr     r1, =2500000
    cmp     r0, r1
    bhi     .Lcmp_err_arg
    mov     r12, r0                 /* save freq_khz */

    adds    r0, r5, #5
    bl      _cmp_get_u32            /* bw_hz */
    movw    r1, #7000
    cmp     r0, r1
    blo     .Lcmp_err_arg
    ldr     r1, =500000
    cmp     r0, r1
    bhi     .Lcmp_err_arg
    mov     r2, r0                  /* bw_hz */

    ldrb    r3, [r5, #9]            /* sf */
    cmp     r3, #5
    blo     .Lcmp_err_arg
    cmp     r3, #12
    bhi     .Lcmp_err_arg

    ldrb    r6, [r5, #10]           /* cr */
    cmp     r6, #5
    blo     .Lcmp_err_arg
    cmp     r6, #8
    bhi     .Lcmp_err_arg

    /* Store params: freq_hz = freq_khz * 1000 */
    movw    r1, #1000
    mul     r0, r12, r1
    str     r0, [r4, #(NODE_OFF_RADIO + RCFG_OFF_FREQ_HZ)]
    str     r2, [r4, #(NODE_OFF_RADIO + RCFG_OFF_BW_HZ)]
    strb    r3, [r4, #(NODE_OFF_RADIO + RCFG_OFF_SF)]
    strb    r6, [r4, #(NODE_OFF_RADIO + RCFG_OFF_CR)]
    cmp     r3, #8
    ite     ls
    movls   r0, #32
    movhi   r0, #16
    strh    r0, [r4, #(NODE_OFF_RADIO + RCFG_OFF_PREAMBLE)]
    ldrh    r0, [r4, #NODE_OFF_FLAGS]
    orr     r0, r0, #NODE_FLAG_RADIO_DIRTY
    strh    r0, [r4, #NODE_OFF_FLAGS]
    b       .Lcmp_ok

/* --- CMD_SET_RADIO_TX_POWER (12) --- */
.Lcmd_set_tx:
    cmp     r6, #2
    blo     .Lcmp_err_arg
    ldrsb   r0, [r5, #1]
    cmp     r0, #-9
    blt     .Lcmp_err_arg
    cmp     r0, #22
    bgt     .Lcmp_err_arg
    strb    r0, [r4, #(NODE_OFF_RADIO + RCFG_OFF_TX_POWER)]
    ldrh    r0, [r4, #NODE_OFF_FLAGS]
    orr     r0, r0, #NODE_FLAG_RADIO_DIRTY
    strh    r0, [r4, #NODE_OFF_FLAGS]
    b       .Lcmp_ok

/* --- CMD_SEND_SELF_ADVERT (7) --- */
.Lcmd_send_advert:
    ldrh    r0, [r4, #NODE_OFF_FLAGS]
    orr     r0, r0, #NODE_FLAG_ADVERT
    strh    r0, [r4, #NODE_OFF_FLAGS]
    b       .Lcmp_ok

/* --- CMD_GET_CONTACTS (4) -> RESP_CODE_CONTACTS_START (2) + u32 count (+ async iterator) --- */
.Lcmd_get_contacts:
    movs    r0, #0
    cmp     r6, #5
    blo     1f
    adds    r0, r5, #1
    bl      _cmp_get_u32
1:
    ldr     r1, =g_comp_contact_since
    str     r0, [r1]
    movs    r0, #0
    ldr     r1, =g_comp_contact_max_ts
    str     r0, [r1]
    movs    r0, #1                  /* start at idx 0 -> iter = 1 */
    ldr     r1, =g_comp_contact_iter
    str     r0, [r1]

    movs    r0, #RESP_CODE_CONTACTS_START
    bl      _cmp_put8
    ldr     r0, =g_comp_contact_cnt
    ldr     r0, [r0]
    bl      _cmp_put32
    b       .Lcmp_finish

/* --- CMD_ADD_UPDATE_CONTACT (9): [9, pub32, type, flags, plen, path64, name32, ts4...] --- */
.Lcmd_add_contact:
    cmp     r6, #36
    blo     .Lcmp_err_arg
    /* Find existing slot by 32B pubkey or append */
    ldr     r1, =g_comp_contact_cnt
    ldr     r2, [r1]
    ldr     r3, =g_comp_contacts
    movs    r12, #0
.Lac_scan:
    cmp     r12, r2
    bhs     .Lac_new
    movs    r0, #0
1:
    adds    r1, r5, #1
    ldrb    r1, [r1, r0]
    push    {r2}
    ldrb    r2, [r3, r0]
    cmp     r1, r2
    pop     {r2}
    bne     .Lac_next
    adds    r0, r0, #1
    cmp     r0, #32
    blo     1b
    b       .Lac_fill
.Lac_next:
    add     r3, r3, #COMP_CONT_STRIDE
    adds    r12, r12, #1
    b       .Lac_scan
.Lac_new:
    cmp     r2, #COMP_MAX_CONTACTS
    blo     1f
    /* Overwrite last slot if full */
    ldr     r3, =g_comp_contacts + ((COMP_MAX_CONTACTS - 1) * COMP_CONT_STRIDE)
    b       .Lac_zero
1:
    adds    r2, r2, #1
    ldr     r1, =g_comp_contact_cnt
    str     r2, [r1]
.Lac_zero:
    movs    r0, #0
    movs    r1, #0
2:  str     r0, [r3, r1]; adds r1, r1, #4; cmp r1, #COMP_CONT_STRIDE; blo 2b
.Lac_fill:
    /* Copy pubkey[32] */
    movs    r0, #0
3:  adds    r1, r5, #1; ldrb r1, [r1, r0]; strb r1, [r3, r0]; adds r0, r0, #1; cmp r0, #32; blo 3b
    ldrb    r0, [r5, #33]; strb r0, [r3, #64]   /* adv_type */
    ldrb    r0, [r5, #34]; strb r0, [r3, #65]   /* flags */
    ldrb    r0, [r5, #35]; strb r0, [r3, #66]   /* out_path_len */
    cmp     r6, #100
    blo     5f
    movs    r0, #0
4:  adds    r1, r5, #36; ldrb r1, [r1, r0]; adds r2, r3, #68; strb r1, [r2, r0]
    adds    r0, r0, #1; cmp r0, #64; blo 4b
5:
    cmp     r6, #132
    blo     7f
    movs    r0, #0
6:  adds    r1, r5, #100; ldrb r1, [r1, r0]; adds r2, r3, #32; strb r1, [r2, r0]
    adds    r0, r0, #1; cmp r0, #31; blo 6b
    movs    r1, #0; strb r1, [r3, #63]
7:
    ldr     r0, [r4, #NODE_OFF_RTC_SEC]
    str     r0, [r3, #136]          /* lastmod */
    b       .Lcmp_ok

/* --- CMD_REMOVE_CONTACT (15) --- */
.Lcmd_rem_contact:
    cmp     r6, #33
    blo     .Lcmp_err_arg
    ldr     r1, =g_comp_contact_cnt
    ldr     r2, [r1]
    ldr     r3, =g_comp_contacts
    movs    r12, #0
.Lrc_scan:
    cmp     r12, r2
    bhs     .Lcmp_err_notfound
    movs    r0, #0
1:
    adds    r1, r5, #1
    ldrb    r1, [r1, r0]
    push    {r2}
    ldrb    r2, [r3, r0]
    cmp     r1, r2
    pop     {r2}
    bne     .Lrc_next
    adds    r0, r0, #1
    cmp     r0, #32
    blo     1b
    /* Shift remaining slots down */
    subs    r2, r2, #1
    ldr     r1, =g_comp_contact_cnt
    str     r2, [r1]
.Lrc_shift:
    cmp     r12, r2
    bhs     .Lcmp_ok
    add     r1, r3, #COMP_CONT_STRIDE
    movs    r0, #0
2:  ldr     r6, [r1, r0]; str r6, [r3, r0]; adds r0, r0, #4; cmp r0, #COMP_CONT_STRIDE; blo 2b
    mov     r3, r1
    adds    r12, r12, #1
    b       .Lrc_shift
.Lrc_next:
    add     r3, r3, #COMP_CONT_STRIDE
    adds    r12, r12, #1
    b       .Lrc_scan

/* --- CMD_GET_CONTACT_BY_KEY (30) --- */
.Lcmd_get_contact_key:
    cmp     r6, #33
    blo     .Lcmp_err_arg
    ldr     r2, =g_comp_contact_cnt
    ldr     r2, [r2]
    ldr     r3, =g_comp_contacts
    movs    r12, #0
.Lgck_scan:
    cmp     r12, r2
    bhs     .Lcmp_err_notfound
    movs    r0, #0
1:
    adds    r1, r5, #1
    ldrb    r1, [r1, r0]
    push    {r2}
    ldrb    r2, [r3, r0]
    cmp     r1, r2
    pop     {r2}
    bne     .Lgck_next
    adds    r0, r0, #1
    cmp     r0, #32
    blo     1b
    mov     r5, r3
    movs    r0, #RESP_CODE_CONTACT
    bl      _cmp_put8
    mov     r0, r5; movs r1, #32; bl _cmp_put_bytes
    ldrb    r0, [r5, #64]; bl _cmp_put8
    ldrb    r0, [r5, #65]; bl _cmp_put8
    ldrb    r0, [r5, #66]; bl _cmp_put8
    adds    r0, r5, #68; movs r1, #64; bl _cmp_put_bytes
    adds    r0, r5, #32; movs r1, #32; bl _cmp_put_bytes
    ldr     r0, [r5, #132]; bl _cmp_put32
    ldr     r0, [r5, #140]; bl _cmp_put32
    ldr     r0, [r5, #144]; bl _cmp_put32
    ldr     r0, [r5, #136]; bl _cmp_put32
    b       .Lcmp_finish
.Lgck_next:
    add     r3, r3, #COMP_CONT_STRIDE
    adds    r12, r12, #1
    b       .Lgck_scan

/* --- CMD_SYNC_NEXT_MESSAGE (10) -> pop from RX queue or RESP_CODE_NO_MORE_MSGS (10) --- */
.Lcmd_sync_msg:
    mov     r0, r8
    bl      mc_companion_pop_msg
    cmp     r0, #0
    beq     1f
    mov     r9, r0
    b       .Lcmp_finish
1:
    movs    r0, #RESP_CODE_NO_MORE_MSGS
    bl      _cmp_put8
    b       .Lcmp_finish

/* --- CMD_GET_BATT_AND_STORAGE (20) -> RESP_CODE_BATT_STORAGE (12) + mv(2) + used(4) + total(4) --- */
.Lcmd_get_batt:
    movs    r0, #RESP_CODE_BATT_STORAGE
    bl      _cmp_put8
    ldrh    r0, [r4, #NODE_OFF_BATT_MV]
    bl      _cmp_put16
    movs    r0, #4                  /* used_kb */
    bl      _cmp_put32
    movs    r0, #64                 /* total_kb */
    bl      _cmp_put32
    b       .Lcmp_finish

/* --- CMD_EXPORT_PRIVATE_KEY (23) -> RESP_CODE_PRIVATE_KEY (14) + prv64 --- */
.Lcmd_export_prv:
    movs    r0, #RESP_CODE_PRIVATE_KEY
    bl      _cmp_put8
    add     r0, r4, #NODE_OFF_PRV_KEY
    movs    r1, #MC_PRV_KEY_SIZE
    bl      _cmp_put_bytes
    b       .Lcmp_finish

/* --- CMD_REBOOT (19) --- */
.Lcmd_reboot:
    ldrh    r0, [r4, #NODE_OFF_FLAGS]
    orr     r0, r0, #NODE_FLAG_REBOOT
    strh    r0, [r4, #NODE_OFF_FLAGS]
    b       .Lcmp_ok

/* --- CMD_SET_DEFAULT_FLOOD_SCOPE (63) — Phase 2 #57 --- */
.Lcmd_set_flood_scope:
    cmp     r6, #1
    beq     .Lsfs_clear
    cmp     r6, #48                 /* 1 + 31 + 16 */
    blo     .Lcmp_err_arg
    adds    r1, r5, #1
    movs    r2, #0
.Lsfs_scan:
    cmp     r2, #31
    bhs     .Lcmp_err_arg
    ldrb    r0, [r1, r2]
    cbz     r0, .Lsfs_got_len
    adds    r2, r2, #1
    b       .Lsfs_scan
.Lsfs_got_len:
    cmp     r2, #0
    beq     .Lcmp_err_arg
    ldr     r3, =g_comp_scope_name
    movs    r0, #0
.Lsfs_cpy_name:
    ldrb    r12, [r1, r0]
    strb    r12, [r3, r0]
    adds    r0, r0, #1
    cmp     r0, r2
    blo     .Lsfs_cpy_name
    movs    r12, #0
    strb    r12, [r3, r2]
    ldr     r3, =g_comp_scope_key
    adds    r1, r5, #32
    movs    r0, #0
.Lsfs_cpy_key:
    ldrb    r12, [r1, r0]
    strb    r12, [r3, r0]
    adds    r0, r0, #1
    cmp     r0, #16
    blo     .Lsfs_cpy_key
    b       .Lcmp_ok

.Lsfs_clear:
    ldr     r3, =g_comp_scope_name
    movs    r0, #0
    strb    r0, [r3, #0]
    ldr     r3, =g_comp_scope_key
    str     r0, [r3, #0]
    str     r0, [r3, #4]
    str     r0, [r3, #8]
    str     r0, [r3, #12]
    b       .Lcmp_ok

/* --- CMD_GET_DEFAULT_FLOOD_SCOPE (64) --- */
.Lcmd_get_flood_scope:
    movs    r0, #RESP_CODE_DEFAULT_FLOOD_SCOPE
    bl      _cmp_put8
    ldr     r0, =g_comp_scope_name
    ldrb    r1, [r0, #0]
    cbz     r1, .Lcmp_finish
    movs    r1, #31
    bl      _cmp_put_padded
    ldr     r0, =g_comp_scope_key
    movs    r1, #16
    bl      _cmp_put_bytes
    b       .Lcmp_finish

/* --- MCRS_OPCODE (0x70) -> dispatch to mc_mcrs_handle_cmd --- */
.Lcmd_mcrs:
    sub     sp, sp, #8
    str     r10, [sp, #0]
    mov     r0, r4
    mov     r1, r5
    mov     r2, r6
    mov     r3, r8
    bl      mc_mcrs_handle_cmd
    add     sp, sp, #8
    cmp     r0, #0
    beq     .Lcmp_err_unsup
    mov     r9, r0
    b       .Lcmp_finish

.Lcmp_ok:
    movs    r0, #RESP_CODE_OK
    bl      _cmp_put8
    b       .Lcmp_finish

.Lcmp_err_notfound:
    movs    r0, #RESP_CODE_ERR
    bl      _cmp_put8
    movs    r0, #2                  /* ERR_CODE_NOT_FOUND */
    bl      _cmp_put8
    b       .Lcmp_finish

.Lcmp_err_arg:
    movs    r0, #RESP_CODE_ERR
    bl      _cmp_put8
    movs    r0, #2                  /* preserve existing ERR_CODE for illegal arg tests */
    bl      _cmp_put8

.Lcmp_finish:
    movs    r0, #COMP_FRAME_OUT
    strb    r0, [r7, #0]
    strb    r9, [r7, #1]
    lsrs    r0, r9, #8
    strb    r0, [r7, #2]
    add     r0, r9, #3
    pop     {r4-r10, pc}

.Lcmp_bad:
    movs    r0, #0
    pop     {r4-r10, pc}
    .size mc_companion_handle_frame, . - mc_companion_handle_frame
    .ltorg


/* ============================================================================
 * u32 mc_companion_poll_iter_frame(u8 *out_frame)
 * Streams one RESP_CODE_CONTACT (3) or final RESP_CODE_END_OF_CONTACTS (4) frame
 * when CMD_GET_CONTACTS iterator is active. Returns total frame bytes (0 if idle).
 * ============================================================================ */
    .section .text.mc_companion_poll_iter_frame, "ax", %progbits
    .global mc_companion_poll_iter_frame
    .type mc_companion_poll_iter_frame, %function
    .thumb_func
mc_companion_poll_iter_frame:
    push    {r4-r10, lr}
    ldr     r4, =g_comp_contact_iter
    ldr     r5, [r4]
    cmp     r5, #0
    beq     .Lpif_idle
    mov     r7, r0                  /* out_frame */
    add     r8, r7, #3
    movs    r9, #0
    movs    r10, #200

    subs    r5, r5, #1              /* r5 = idx */
    ldr     r6, =g_comp_contact_cnt
    ldr     r6, [r6]
.Lpif_loop:
    cmp     r5, r6
    bhs     .Lpif_end
    ldr     r0, =g_comp_contacts
    movs    r1, #COMP_CONT_STRIDE
    mla     r0, r5, r1, r0          /* slot */
    ldr     r1, [r0, #136]          /* lastmod */
    ldr     r2, =g_comp_contact_since
    ldr     r2, [r2]
    cmp     r1, r2
    bhi     .Lpif_emit
    /* If lastmod == 0 and since == 0, still emit */
    orrs    r3, r1, r2
    beq     .Lpif_emit
    adds    r5, r5, #1
    b       .Lpif_loop

.Lpif_emit:
    mov     r6, r0                  /* slot */
    adds    r5, r5, #2              /* next iter = (idx + 1) + 1 */
    str     r5, [r4]

    ldr     r2, =g_comp_contact_max_ts
    ldr     r3, [r2]
    cmp     r1, r3
    it      hi
    strhi   r1, [r2]

    movs    r0, #RESP_CODE_CONTACT; bl _cmp_put8
    mov     r0, r6; movs r1, #32; bl _cmp_put_bytes
    ldrb    r0, [r6, #64]; bl _cmp_put8
    ldrb    r0, [r6, #65]; bl _cmp_put8
    ldrb    r0, [r6, #66]; bl _cmp_put8
    adds    r0, r6, #68; movs r1, #64; bl _cmp_put_bytes
    adds    r0, r6, #32; movs r1, #32; bl _cmp_put_bytes
    ldr     r0, [r6, #132]; bl _cmp_put32
    ldr     r0, [r6, #140]; bl _cmp_put32
    ldr     r0, [r6, #144]; bl _cmp_put32
    ldr     r0, [r6, #136]; bl _cmp_put32
    b       .Lpif_wrap

.Lpif_end:
    movs    r0, #0
    str     r0, [r4]
    movs    r0, #RESP_CODE_END_OF_CONTACTS
    bl      _cmp_put8
    ldr     r0, =g_comp_contact_max_ts
    ldr     r0, [r0]
    bl      _cmp_put32

.Lpif_wrap:
    movs    r0, #COMP_FRAME_OUT
    strb    r0, [r7, #0]
    strb    r9, [r7, #1]
    lsrs    r0, r9, #8
    strb    r0, [r7, #2]
    adds    r0, r9, #3
    pop     {r4-r10, pc}

.Lpif_idle:
    movs    r0, #0
    pop     {r4-r10, pc}
    .size mc_companion_poll_iter_frame, . - mc_companion_poll_iter_frame


/* ============================================================================
 * Over-The-Air RX Decryption, Offline Queueing & Auto-ACK
 * u32 mc_companion_rx_packet(NodeState *node, const Packet *pkt,
 *                            u8 *out_push_frame, Packet *out_ack_pkt)
 * Returns push_frame byte length (0 if none). Sets out_ack_pkt->payload_len > 0 if ACK needed.
 * ============================================================================ */
    .section .text.mc_companion_rx_packet, "ax", %progbits
    .global mc_companion_rx_packet
    .type mc_companion_rx_packet, %function
    .thumb_func
mc_companion_rx_packet:
    push    {r4-r11, lr}            /* 36 bytes */
    /* Stack layout (460 bytes -> 36+460=496, 8B aligned):
     *   sp+0..31    secret32 / sha_out32
     *   sp+32..63   peer_pub32
     *   sp+64..247  plain_buf[184]
     *   sp+248..431 msg_body[184]
     *   sp+432..459 saved ptrs (out_push, out_ack)
     */
    sub     sp, sp, #460
    mov     r4, r0                  /* node */
    mov     r5, r1                  /* pkt */
    str     r2, [sp, #432]          /* out_push_frame */
    str     r3, [sp, #436]          /* out_ack_pkt */
    cbz     r3, 1f
    movs    r0, #0
    strh    r0, [r3, #PKT_OFF_PAYLOAD_LEN]
1:
    bl      mc_companion_init_channels

    ldrb    r6, [r5, #PKT_OFF_HEADER]
    lsrs    r6, r6, #MC_PH_TYPE_SHIFT
    ands    r6, r6, #MC_PH_TYPE_MASK

    cmp     r6, #MC_PT_GRP_TXT
    beq     .Lrx_grp_txt
    cmp     r6, #MC_PT_TXT_MSG
    beq     .Lrx_txt_msg
    cmp     r6, #MC_PT_ADVERT
    beq     .Lrx_advert
    cmp     r6, #MC_PT_ACK
    beq     .Lrx_ack
    b       .Lrx_none

/* --- 1. Group Channel Text Message (MC_PT_GRP_TXT = 0x05) --- */
.Lrx_grp_txt:
    ldrh    r7, [r5, #PKT_OFF_PAYLOAD_LEN]
    cmp     r7, #19                 /* 1B hash + 2B mac + >=16B block */
    blo     .Lrx_none

    ldrb    r8, [r5, #PKT_OFF_PAYLOAD] /* chan_hash */
    ldr     r9, =g_comp_channels
    movs    r10, #0                 /* idx = 0..15 */

.Lrx_gt_loop:
    cmp     r10, #COMP_MAX_CHANNELS
    bhs     .Lrx_none
    ldrb    r0, [r9, #0]            /* used */
    cmp     r0, #0
    beq     .Lrx_gt_next
    ldrb    r0, [r9, #1]            /* hash */
    cmp     r0, r8
    bne     .Lrx_gt_next

    /* Try mac_then_decrypt(slot->secret, plain_buf, payload+1, payload_len-1) */
    adds    r0, r9, #36
    add     r1, sp, #64
    add     r2, r5, #(PKT_OFF_PAYLOAD + 1)
    subs    r3, r7, #1
    bl      mc_mac_then_decrypt
    cmp     r0, #5
    blt     .Lrx_gt_next

    /* Check plain_buf[4] >> 2 == 0 (TXT_TYPE_PLAIN) */
    add     r1, sp, #64
    ldrb    r2, [r1, #4]
    lsrs    r2, r2, #2
    cmp     r2, #0
    bne     .Lrx_gt_next

    /* Decrypted! Format offline message into sp+248 */
    mov     r11, r0                 /* dec_len */
    add     r6, sp, #248            /* out body */
    movs    r7, #0                  /* pos */

    ldr     r0, =g_comp_app_ver
    ldr     r0, [r0]
    cmp     r0, #3
    blo     .Lrx_gt_v1
    movs    r0, #RESP_CODE_CHANNEL_MSG_V3; strb r0, [r6, #0]
    ldrb    r0, [r5, #PKT_OFF_SNR];        strb r0, [r6, #1]
    movs    r0, #0;                        strb r0, [r6, #2]
                                           strb r0, [r6, #3]
    movs    r7, #4
    b       .Lrx_gt_common
.Lrx_gt_v1:
    movs    r0, #RESP_CODE_CHANNEL_MSG_RX; strb r0, [r6, #0]
    movs    r7, #1

.Lrx_gt_common:
    strb    r10, [r6, r7]; adds r7, r7, #1  /* channel_idx */
    /* path_len if flood (route <= 1), else 0xFF */
    ldrb    r0, [r5, #PKT_OFF_HEADER]
    and     r0, r0, #MC_PH_ROUTE_MASK
    cmp     r0, #1
    ite     ls
    ldrbls  r0, [r5, #PKT_OFF_PATH_LEN]
    movhi   r0, #0xFF
    strb    r0, [r6, r7]; adds r7, r7, #1
    movs    r0, #0
    strb    r0, [r6, r7]; adds r7, r7, #1   /* TXT_TYPE_PLAIN */

    /* Copy 4-byte sender timestamp */
    add     r1, sp, #64
    movs    r2, #0
1:  ldrb    r0, [r1, r2]; strb r0, [r6, r7]; adds r7, r7, #1; adds r2, r2, #1; cmp r2, #4; blo 1b

    /* Copy text from plain_buf[5..dec_len) up to NUL, also save to g_last_msg_text */
    ldr     r3, =g_last_msg_text
    movs    r12, #0
    movs    r2, #5
2:
    cmp     r2, r11
    bhs     3f
    cmp     r7, #COMP_MAX_FRAME_SIZE
    bhs     3f
    ldrb    r0, [r1, r2]
    cbz     r0, 3f
    strb    r0, [r6, r7]
    adds    r7, r7, #1
    cmp     r12, #63
    bhs     22f
    strb    r0, [r3, r12]
    adds    r12, r12, #1
22:
    adds    r2, r2, #1
    b       2b
3:
    movs    r0, #0
    strb    r0, [r3, r12]

    /* Copy channel name to g_last_msg_from */
    ldr     r3, =g_last_msg_from
    adds    r2, r9, #4
    movs    r1, #0
4:  ldrb    r0, [r2, r1]; strb r0, [r3, r1]; adds r1, r1, #1; cmp r1, #32; blo 4b

    mov     r0, r6
    mov     r1, r7
    bl      mc_companion_push_msg
    b       .Lrx_emit_msg_waiting

.Lrx_gt_next:
    add     r9, r9, #COMP_CHAN_STRIDE
    adds    r10, r10, #1
    b       .Lrx_gt_loop

/* --- 2. Direct Text Message (MC_PT_TXT_MSG = 0x02) --- */
.Lrx_txt_msg:
    ldrh    r7, [r5, #PKT_OFF_PAYLOAD_LEN]
    cmp     r7, #20                 /* 2B hashes + 2B mac + >=16B block */
    blo     .Lrx_none

    /* Verify dest_hash == self_pub[0] */
    ldrb    r0, [r5, #(PKT_OFF_PAYLOAD + 0)]
    ldrb    r1, [r4, #NODE_OFF_PUB_KEY]
    cmp     r0, r1
    bne     .Lrx_none

    ldrb    r8, [r5, #(PKT_OFF_PAYLOAD + 1)] /* src_hash */

    /* Scan g_comp_contacts + node->neighbors for peers where pub[0] == src_hash */
    ldr     r9, =g_comp_contact_cnt
    ldr     r9, [r9]
    ldr     r0, [r4, #NODE_OFF_NEIGHBOR_COUNT]
    add     r11, r9, r0             /* total candidates */
    movs    r10, #0

.Lrx_dm_loop:
    cmp     r10, r11
    bhs     .Lrx_none
    cmp     r10, r9
    bhs     .Lrx_dm_from_nbr
    ldr     r0, =g_comp_contacts
    movs    r1, #COMP_CONT_STRIDE
    mla     r6, r10, r1, r0         /* contact slot */
    ldrb    r0, [r6, #0]
    cmp     r0, r8
    bne     .Lrx_dm_next
    mov     r1, r6                  /* peer_pub ptr */
    b       .Lrx_dm_try

.Lrx_dm_from_nbr:
    sub     r0, r10, r9
    movs    r1, #NEIGHBOR_STRIDE
    add     r6, r4, #NODE_OFF_NEIGHBORS
    mla     r6, r0, r1, r6
    ldrb    r0, [r6, #0]
    cmp     r0, r8
    bne     .Lrx_dm_next
    mov     r1, r6

.Lrx_dm_try:
    /* Copy peer_pub to sp+32 */
    movs    r2, #0
1:  ldrb    r0, [r1, r2]; add r3, sp, #32; strb r0, [r3, r2]; adds r2, r2, #1; cmp r2, #32; blo 1b

    add     r0, r4, #NODE_OFF_PRV_KEY
    add     r1, sp, #32
    mov     r2, sp                  /* secret32 at sp+0 */
    bl      mc_ed25519_key_exchange
    cmp     r0, #0
    beq     .Lrx_dm_next

    mov     r0, sp                  /* secret32 */
    add     r1, sp, #64             /* plain_buf */
    add     r2, r5, #(PKT_OFF_PAYLOAD + 2)
    subs    r3, r7, #2
    bl      mc_mac_then_decrypt
    cmp     r0, #5
    blt     .Lrx_dm_next

    /* Matched peer & decrypted! */
    mov     r8, r0                  /* dec_len */
    add     r1, sp, #64
    ldrb    r2, [r1, #4]
    lsrs    r2, r2, #2              /* txt_type */
    cmp     r2, #MC_TXT_TYPE_PEER_DATA
    beq     .Lrx_dm_peer_data
    cmp     r2, #0
    beq     .Lrx_dm_plain
    cmp     r2, #1
    beq     .Lrx_dm_plain
    b       .Lrx_none

.Lrx_dm_peer_data:
    add     r0, sp, #64
    mov     r1, r8
    bl      mc_mcrs_push_peer_data
    ldr     r0, [sp, #432]
    cmp     r0, #0
    beq     .Lrx_none
    movs    r1, #COMP_FRAME_OUT; strb r1, [r0, #0]
    movs    r1, #2;              strb r1, [r0, #1]
    movs    r1, #0;              strb r1, [r0, #2]
    movs    r1, #MCRS_PUSH_OPCODE; strb r1, [r0, #3]
    movs    r1, #MCRS_SUB_PEER_DATA_WAITING; strb r1, [r0, #4]
    movs    r0, #5
    b       .Lrx_ret

.Lrx_dm_plain:
    /* Format RESP_CODE_CONTACT_MSG_RX (7) or V3 (16) */
    add     r6, sp, #248
    movs    r7, #0
    ldr     r0, =g_comp_app_ver
    ldr     r0, [r0]
    cmp     r0, #3
    blo     1f
    movs    r0, #RESP_CODE_CONTACT_MSG_V3; strb r0, [r6, #0]
    ldrb    r0, [r5, #PKT_OFF_SNR];        strb r0, [r6, #1]
    movs    r0, #0;                        strb r0, [r6, #2]
                                           strb r0, [r6, #3]
    movs    r7, #4
    b       2f
1:
    movs    r0, #RESP_CODE_CONTACT_MSG_RX; strb r0, [r6, #0]
    movs    r7, #1
2:
    /* 6-byte sender pubkey prefix */
    add     r1, sp, #32
    movs    r3, #0
3:  ldrb    r0, [r1, r3]; strb r0, [r6, r7]; adds r7, r7, #1; adds r3, r3, #1; cmp r3, #6; blo 3b

    ldrb    r0, [r5, #PKT_OFF_HEADER]
    and     r0, r0, #MC_PH_ROUTE_MASK
    cmp     r0, #1
    ite     ls
    ldrbls  r0, [r5, #PKT_OFF_PATH_LEN]
    movhi   r0, #0xFF
    strb    r0, [r6, r7]; adds r7, r7, #1
    strb    r2, [r6, r7]; adds r7, r7, #1   /* txt_type */

    /* 4-byte timestamp */
    add     r1, sp, #64
    movs    r3, #0
4:  ldrb    r0, [r1, r3]; strb r0, [r6, r7]; adds r7, r7, #1; adds r3, r3, #1; cmp r3, #4; blo 4b

    /* Copy text up to NUL */
    ldr     r3, =g_last_msg_text
    movs    r12, #0
    movs    r11, #5
5:
    cmp     r11, r8
    bhs     6f
    cmp     r7, #COMP_MAX_FRAME_SIZE
    bhs     6f
    ldrb    r0, [r1, r11]
    cbz     r0, 6f
    strb    r0, [r6, r7]
    adds    r7, r7, #1
    cmp     r12, #63
    bhs     55f
    strb    r0, [r3, r12]
    adds    r12, r12, #1
55:
    adds    r11, r11, #1
    b       5b
6:
    movs    r0, #0
    strb    r0, [r3, r12]

    ldr     r3, =g_last_msg_from
    movs    r0, #'D'; strb r0, [r3, #0]
    movs    r0, #'M'; strb r0, [r3, #1]
    movs    r0, #0;   strb r0, [r3, #2]

    mov     r0, r6
    mov     r1, r7
    bl      mc_companion_push_msg

    /* Build auto-ACK packet if txt_type == 0 and out_ack_pkt != NULL:
     * ack = SHA256(plain_buf[0 .. r11] || sender_pub[0..32])[0..3] (companion.rs:1820) */
    add     r1, sp, #64
    ldrb    r2, [r1, #4]
    lsrs    r2, r2, #2
    cmp     r2, #0
    bne     .Lrx_emit_msg_waiting
    ldr     r6, [sp, #436]          /* out_ack_pkt */
    cmp     r6, #0
    beq     .Lrx_emit_msg_waiting

    sub     sp, sp, #112
    mov     r0, sp
    bl      mc_sha256_init
    mov     r0, sp
    add     r1, sp, #(112 + 64)
    mov     r2, r11                 /* 5 + text_len */
    bl      mc_sha256_update
    mov     r0, sp
    add     r1, sp, #(112 + 32)     /* sender_pub32 */
    movs    r2, #32
    bl      mc_sha256_update
    mov     r0, sp
    add     r1, sp, #112            /* sha_out at old sp+0 */
    bl      mc_sha256_final
    add     sp, sp, #112

    movs    r0, #0
    str     r0, [r6, #0]
    str     r0, [r6, #4]
    str     r0, [r6, #8]
    movs    r0, #((MC_PT_ACK << 2) | MC_ROUTE_FLOOD)
    strb    r0, [r6, #PKT_OFF_HEADER]
    movs    r0, #0
    strb    r0, [r6, #PKT_OFF_PATH_LEN]
    movs    r0, #4
    strh    r0, [r6, #PKT_OFF_PAYLOAD_LEN]
    ldr     r0, [sp, #0]
    str     r0, [r6, #PKT_OFF_PAYLOAD]

    mov     r0, r4
    mov     r1, r6
    bl      _cmp_mark_own_pkt
    b       .Lrx_emit_msg_waiting

.Lrx_dm_next:
    adds    r10, r10, #1
    b       .Lrx_dm_loop

/* --- 3. Advert Received (MC_PT_ADVERT = 0x04) --- */
.Lrx_advert:
    ldrh    r0, [r5, #PKT_OFF_PAYLOAD_LEN]
    cmp     r0, #101
    blo     .Lrx_none
    /* Upsert contact into g_comp_contacts + emit PUSH_CODE_ADVERT (0x80) */
    mov     r0, r4
    mov     r1, r5
    bl      mc_companion_upsert_advert

    ldr     r0, [sp, #432]
    cmp     r0, #0
    beq     .Lrx_none
    movs    r1, #COMP_FRAME_OUT;   strb r1, [r0, #0]
    movs    r1, #33;               strb r1, [r0, #1]
    movs    r1, #0;                strb r1, [r0, #2]
    movs    r1, #PUSH_CODE_ADVERT; strb r1, [r0, #3]
    add     r1, r5, #PKT_OFF_PAYLOAD
    movs    r2, #0
1:  ldrb    r3, [r1, r2]; adds r6, r0, #4; strb r3, [r6, r2]; adds r2, r2, #1; cmp r2, #32; blo 1b
    movs    r0, #36
    b       .Lrx_ret

/* --- 4. Delivery ACK Received (MC_PT_ACK = 0x03) --- */
.Lrx_ack:
    ldrh    r0, [r5, #PKT_OFF_PAYLOAD_LEN]
    cmp     r0, #4
    blo     .Lrx_none
    add     r0, r5, #PKT_OFF_PAYLOAD
    bl      _cmp_get_u32
    mov     r6, r0                  /* ack u32 */
    movs    r0, #0
    mov     r1, r6
    mov     r2, sp                  /* &sent_ms */
    bl      mc_ack_table_match
    cmp     r0, #1
    bne     .Lrx_none

    ldr     r0, [sp, #432]
    cmp     r0, #0
    beq     .Lrx_none
    ldr     r2, [r4, #NODE_OFF_UPTIME_MS]
    ldr     r3, [sp, #0]
    subs    r2, r2, r3              /* rtt_ms */

    movs    r1, #COMP_FRAME_OUT;           strb r1, [r0, #0]
    movs    r1, #9;                        strb r1, [r0, #1]
    movs    r1, #0;                        strb r1, [r0, #2]
    movs    r1, #PUSH_CODE_SEND_CONFIRMED; strb r1, [r0, #3]
    strb    r6, [r0, #4]
    lsrs    r1, r6, #8;  strb r1, [r0, #5]
    lsrs    r1, r6, #16; strb r1, [r0, #6]
    lsrs    r1, r6, #24; strb r1, [r0, #7]
    strb    r2, [r0, #8]
    lsrs    r1, r2, #8;  strb r1, [r0, #9]
    lsrs    r1, r2, #16; strb r1, [r0, #10]
    lsrs    r1, r2, #24; strb r1, [r0, #11]
    movs    r0, #12
    b       .Lrx_ret

.Lrx_emit_msg_waiting:
    ldr     r0, [sp, #432]
    cbz     r0, .Lrx_none
    movs    r1, #COMP_FRAME_OUT;        strb r1, [r0, #0]
    movs    r1, #1;                     strb r1, [r0, #1]
    movs    r1, #0;                     strb r1, [r0, #2]
    movs    r1, #PUSH_CODE_MSG_WAITING; strb r1, [r0, #3]
    movs    r0, #4
    b       .Lrx_ret

.Lrx_none:
    movs    r0, #0
.Lrx_ret:
    add     sp, sp, #460
    pop     {r4-r11, pc}
    .size mc_companion_rx_packet, . - mc_companion_rx_packet
    .ltorg


/* Upsert contact from verified MC_PT_ADVERT packet */
    .section .text.mc_companion_upsert_advert, "ax", %progbits
    .global mc_companion_upsert_advert
    .type mc_companion_upsert_advert, %function
    .thumb_func
mc_companion_upsert_advert:
    push    {r4-r9, lr}
    mov     r4, r0                  /* node */
    mov     r5, r1                  /* pkt */
    ldrh    r6, [r5, #PKT_OFF_PAYLOAD_LEN]
    cmp     r6, #101
    blo     .Luadv_done

    add     r7, r5, #PKT_OFF_PAYLOAD /* pubkey32 */
    ldr     r8, =g_comp_contact_cnt
    ldr     r2, [r8]
    ldr     r9, =g_comp_contacts
    movs    r3, #0
.Luadv_scan:
    cmp     r3, r2
    bhs     .Luadv_new
    movs    r0, #0
1:
    ldrb    r1, [r7, r0]
    ldrb    r12, [r9, r0]
    cmp     r1, r12
    bne     .Luadv_next
    adds    r0, r0, #1
    cmp     r0, #32
    blo     1b
    b       .Luadv_fill
.Luadv_next:
    add     r9, r9, #COMP_CONT_STRIDE
    adds    r3, r3, #1
    b       .Luadv_scan

.Luadv_new:
    cmp     r2, #COMP_MAX_CONTACTS
    bhs     .Luadv_done
    adds    r2, r2, #1
    str     r2, [r8]
    movs    r0, #0
    movs    r1, #0
2:  str     r0, [r9, r1]; adds r1, r1, #4; cmp r1, #COMP_CONT_STRIDE; blo 2b
    movs    r0, #0xFF
    strb    r0, [r9, #66]           /* out_path_len = OUT_PATH_UNKNOWN */
    movs    r0, #0
3:  ldrb    r1, [r7, r0]; strb r1, [r9, r0]; adds r0, r0, #1; cmp r0, #32; blo 3b

.Luadv_fill:
    /* Parse app_data starting at payload[100] */
    adds    r0, r7, #32
    bl      _cmp_get_u32
    str     r0, [r9, #132]          /* last_adv_ts */
    ldr     r0, [r4, #NODE_OFF_RTC_SEC]
    str     r0, [r9, #136]          /* lastmod */

    ldrb    r8, [r7, #100]          /* app_data flags */
    and     r0, r8, #0x0F
    strb    r0, [r9, #64]           /* adv_type */

    movs    r3, #101                /* offset into payload */
    tst     r8, #MC_ADV_LATLON_MASK
    beq     1f
    adds    r0, r3, #8
    cmp     r0, r6
    bhi     .Luadv_done
    adds    r0, r7, r3
    bl      _cmp_get_u32
    str     r0, [r9, #140]          /* lat */
    adds    r0, r7, r3
    adds    r0, r0, #4
    bl      _cmp_get_u32
    str     r0, [r9, #144]          /* lon */
    adds    r3, r3, #8
1:
    tst     r8, #MC_ADV_FEAT1_MASK
    it      ne
    addne   r3, r3, #2
    tst     r8, #MC_ADV_FEAT2_MASK
    it      ne
    addne   r3, r3, #2
    tst     r8, #MC_ADV_NAME_MASK
    beq     .Luadv_done
    cmp     r3, r6
    bhs     .Luadv_done

    /* Copy advert name up to 31 bytes */
    movs    r1, #0
2:
    cmp     r3, r6
    bhs     3f
    cmp     r1, #31
    bhs     3f
    ldrb    r0, [r7, r3]
    cbz     r0, 3f
    adds    r2, r9, #32
    strb    r0, [r2, r1]
    adds    r1, r1, #1
    adds    r3, r3, #1
    b       2b
3:
    adds    r2, r9, #32
    movs    r0, #0
    strb    r0, [r2, r1]

.Luadv_done:
    pop     {r4-r9, pc}
    .size mc_companion_upsert_advert, . - mc_companion_upsert_advert


/* ============================================================================
 * Read-Only MCRS CompBlob & Contact Ring Loader (nRF52840 0x9C000..0xD9FFF)
 * u32 mc_companion_load_mcrs_flash(NodeState *node, const FlashOps *fl,
 *                                  u8 *scratch_4k, u32 *out_fem_lna)
 * Returns 1 if CompBlob::Identity was loaded, 0 otherwise.
 * Strictly READ-ONLY: zero flash writes or erases!
 * ============================================================================ */
    .section .text.mc_companion_load_mcrs_flash, "ax", %progbits
    .global mc_companion_load_mcrs_flash
    .type mc_companion_load_mcrs_flash, %function
    .thumb_func
mc_companion_load_mcrs_flash:
    push    {r4-r11, lr}            /* 36 bytes */
    sub     sp, sp, #44             /* sp+0: arg5, sp+8..31: temp FlashOps, sp+32: addr; 80B (8B aligned) */
    mov     r4, r0                  /* node */
    mov     r5, r1                  /* fl */
    mov     r6, r2                  /* scratch_4k */
    mov     r7, r3                  /* out_fem_lna */
    movs    r8, #0                  /* got_identity = 0 */

    bl      mc_companion_init_channels

    /* 1. CompBlob::Identity (0x9C000 / 0x9D000): 64B prv + 32B pub */
    movs    r0, #128
    str     r0, [sp, #0]
    mov     r0, r5
    ldr     r1, =0x0009C000
    ldr     r2, =0x0009D000
    mov     r3, r6
    bl      mc_storage_load_pair_safe
    cmp     r0, #96
    bne     .Lmfl_clock
    movs    r1, #0
1:  ldrb    r2, [r6, r1]; strb r2, [r4, r1]; adds r1, r1, #1; cmp r1, #64; blo 1b
    movs    r1, #0
2:  adds    r3, r1, #64; ldrb r2, [r6, r3]; add r0, r4, #NODE_OFF_PUB_KEY; strb r2, [r0, r1]
    adds    r1, r1, #1; cmp r1, #32; blo 2b
    movs    r8, #1

.Lmfl_clock:
    /* 2. CompBlob::Clock (0xA2000 / 0xA3000): u32 LE epoch */
    movs    r0, #32
    str     r0, [sp, #0]
    mov     r0, r5
    ldr     r1, =0x000A2000
    ldr     r2, =0x000A3000
    mov     r3, r6
    bl      mc_storage_load_pair_safe
    cmp     r0, #4
    blt     .Lmfl_prefs
    mov     r0, r6
    bl      _cmp_get_u32
    adds    r0, r0, #1
    ldr     r1, [r4, #NODE_OFF_RTC_SEC]
    cmp     r0, r1
    it      hi
    strhi   r0, [r4, #NODE_OFF_RTC_SEC]

.Lmfl_prefs:
    /* 3. CompBlob::Prefs (0x9E000 / 0x9F000): key=value UTF-8 lines */
    movw    r0, #3072
    str     r0, [sp, #0]
    mov     r0, r5
    ldr     r1, =0x0009E000
    ldr     r2, =0x0009F000
    mov     r3, r6
    bl      mc_storage_load_pair_safe
    cmp     r0, #0
    ble     .Lmfl_channels
    movs    r1, #0
    strb    r1, [r6, r0]            /* NUL-terminate */
    mov     r9, r6                  /* line cursor */

.Lmfl_line:
    ldrb    r0, [r9]
    cmp     r0, #0
    beq     .Lmfl_channels
    /* Skip leading \r / \n */
    cmp     r0, #'\r'; beq .Lmfl_skip1
    cmp     r0, #'\n'; beq .Lmfl_skip1

    /* Find end of line (r10) */
    mov     r10, r9
1:
    ldrb    r0, [r10]
    cbz     r0, 2f
    cmp     r0, #'\r'; beq 2f
    cmp     r0, #'\n'; beq 2f
    adds    r10, r10, #1
    b       1b
2:
    /* Temporarily NUL-terminate at r10; save next ptr in r11 */
    mov     r11, r10
    cbz     r0, 3f
    movs    r1, #0
    strb    r1, [r10]
    adds    r11, r10, #1
3:
    /* Match known keys at r9 */
    ldr     r1, =.Lk_name;     bl _mfl_match_pfx; cmp r0, #0; bne .Lmfl_k_name
    ldr     r1, =.Lk_freq;     bl _mfl_match_pfx; cmp r0, #0; bne .Lmfl_k_freq
    ldr     r1, =.Lk_bw;       bl _mfl_match_pfx; cmp r0, #0; bne .Lmfl_k_bw
    ldr     r1, =.Lk_sf;       bl _mfl_match_pfx; cmp r0, #0; bne .Lmfl_k_sf
    ldr     r1, =.Lk_cr;       bl _mfl_match_pfx; cmp r0, #0; bne .Lmfl_k_cr
    ldr     r1, =.Lk_tx;       bl _mfl_match_pfx; cmp r0, #0; bne .Lmfl_k_tx
    ldr     r1, =.Lk_rxgain;   bl _mfl_match_pfx; cmp r0, #0; bne .Lmfl_k_rxgain
    ldr     r1, =.Lk_femgain;  bl _mfl_match_pfx; cmp r0, #0; bne .Lmfl_k_femgain
    b       .Lmfl_next_line

.Lmfl_k_name:
    ldrb    r1, [r0]
    cmp     r1, #0
    beq     .Lmfl_next_line
    add     r2, r4, #NODE_OFF_NAME
    movs    r3, #0
1:  cmp     r3, #31; bhs 2f
    ldrb    r1, [r0, r3]; cbz r1, 2f
    strb    r1, [r2, r3]; adds r3, r3, #1; b 1b
2:  movs    r1, #0; strb r1, [r2, r3]
    b       .Lmfl_next_line

.Lmfl_k_freq:
    /* Parse MHz decimal -> exact Hz (scale = 1,000,000) */
    ldr     r1, =1000000
    bl      _mfl_parse_scaled
    ldr     r1, =150000000
    cmp     r0, r1; blo .Lmfl_next_line
    ldr     r1, =2500000000
    cmp     r0, r1; bhi .Lmfl_next_line
    str     r0, [r4, #(NODE_OFF_RADIO + RCFG_OFF_FREQ_HZ)]
    b       .Lmfl_next_line

.Lmfl_k_bw:
    /* Parse kHz decimal -> exact Hz (scale = 1,000) */
    movw    r1, #1000
    bl      _mfl_parse_scaled
    movw    r1, #7000
    cmp     r0, r1; blo .Lmfl_next_line
    ldr     r1, =500000
    cmp     r0, r1; bhi .Lmfl_next_line
    str     r0, [r4, #(NODE_OFF_RADIO + RCFG_OFF_BW_HZ)]
    b       .Lmfl_next_line

.Lmfl_k_sf:
    movs    r1, #1
    bl      _mfl_parse_scaled
    cmp     r0, #5;  blo .Lmfl_next_line
    cmp     r0, #12; bhi .Lmfl_next_line
    strb    r0, [r4, #(NODE_OFF_RADIO + RCFG_OFF_SF)]
    cmp     r0, #8
    ite     ls
    movls   r1, #32
    movhi   r1, #16
    strh    r1, [r4, #(NODE_OFF_RADIO + RCFG_OFF_PREAMBLE)]
    b       .Lmfl_next_line

.Lmfl_k_cr:
    movs    r1, #1
    bl      _mfl_parse_scaled
    cmp     r0, #5; blo .Lmfl_next_line
    cmp     r0, #8; bhi .Lmfl_next_line
    strb    r0, [r4, #(NODE_OFF_RADIO + RCFG_OFF_CR)]
    b       .Lmfl_next_line

.Lmfl_k_tx:
    bl      _mfl_parse_i32
    cmp     r0, #-9; blt .Lmfl_next_line
    cmp     r0, #22; bgt .Lmfl_next_line
    strb    r0, [r4, #(NODE_OFF_RADIO + RCFG_OFF_TX_POWER)]
    b       .Lmfl_next_line

.Lmfl_k_rxgain:
    movs    r1, #1
    bl      _mfl_parse_scaled
    ldrb    r1, [r4, #(NODE_OFF_RADIO + RCFG_OFF_FLAGS)]
    cmp     r0, #0
    ite     ne
    orrne   r1, r1, #0x01
    biceq   r1, r1, #0x01
    strb    r1, [r4, #(NODE_OFF_RADIO + RCFG_OFF_FLAGS)]
    b       .Lmfl_next_line

.Lmfl_k_femgain:
    movs    r1, #1
    bl      _mfl_parse_scaled
    cbz     r7, .Lmfl_next_line
    ands    r0, r0, #1
    str     r0, [r7]

.Lmfl_next_line:
    mov     r9, r11
    b       .Lmfl_line
.Lmfl_skip1:
    adds    r9, r9, #1
    b       .Lmfl_line

.Lmfl_channels:
    /* 4. CompBlob::Channels (0xA0000 / 0xA1000): N * 65B [idx(1), name(32), secret(32)] */
    movw    r0, #3072
    str     r0, [sp, #0]
    mov     r0, r5
    ldr     r1, =0x000A0000
    ldr     r2, =0x000A1000
    mov     r3, r6
    bl      mc_storage_load_pair_safe
    cmp     r0, #65
    blt     .Lmfl_contacts
    mov     r9, r0                  /* total bytes */
    movs    r10, #0                 /* offset */
1:
    adds    r0, r10, #65
    cmp     r0, r9
    bhi     .Lmfl_contacts
    add     r1, r6, r10
    ldrb    r0, [r1, #0]            /* idx */
    adds    r2, r1, #33             /* secret32 */
    adds    r1, r1, #1              /* name32 */
    movs    r3, #32
    bl      mc_companion_set_channel
    adds    r10, r10, #65
    b       1b

.Lmfl_contacts:
    /* 5. Companion MCLG Contacts Log (0xA8000..0xD9FFF): 151-byte ContactInfo records */
    ldr     r0, [r5, #0];  str r0, [sp, #8]     /* read fn */
    ldr     r0, [r5, #4];  str r0, [sp, #12]    /* write fn */
    ldr     r0, [r5, #8];  str r0, [sp, #16]    /* erase fn */
    ldr     r0, [r5, #12]; str r0, [sp, #20]    /* ctx */
    ldr     r0, =0x000A8000; str r0, [sp, #24]  /* base */
    ldr     r0, =0x00032000; str r0, [sp, #28]  /* size (up to 0xDA000) */

    add     r0, sp, #8
    add     r1, sp, #32             /* &data_addr */
    bl      mc_log_find_latest_addr
    cmp     r0, #COMP_CONT_DISK_LEN
    blt     .Lmfl_done

    mov     r9, r0                  /* rem bytes */
    ldr     r10, [sp, #32]          /* flash addr */
    movs    r11, #0                 /* contact idx */
.Lmfl_cloop:
    cmp     r9, #COMP_CONT_DISK_LEN
    blo     .Lmfl_cdone
    cmp     r11, #COMP_MAX_CONTACTS
    bhs     .Lmfl_cdone

    ldr     r0, [r5, #12]           /* ctx */
    mov     r1, r10                 /* addr */
    mov     r2, r6                  /* scratch (read 152B aligned) */
    movs    r3, #152
    ldr     r12, [r5, #0]
    blx     r12
    cbnz    r0, .Lmfl_cdone

    ldr     r0, =g_comp_contacts
    movs    r1, #COMP_CONT_STRIDE
    mla     r0, r11, r1, r0         /* dst slot */

    /* Unpack 151B disk record -> 152B aligned RAM slot:
     * +0..66 (67B: pub32, name32, type, flags, plen) -> +0..66
     * +67..130 (64B: out_path) -> +68..131
     * +131..150 (20B: adv_ts, lastmod, lat, lon, sync) -> +132..151 */
    movs    r1, #0
1:  ldrb    r2, [r6, r1]; strb r2, [r0, r1]; adds r1, r1, #1; cmp r1, #67; blo 1b
    movs    r2, #0; strb r2, [r0, #31+32]       /* ensure name[31]=0 */
                    strb r2, [r0, #67]
    movs    r1, #0
2:  adds    r2, r1, #67; ldrb r2, [r6, r2]; adds r3, r1, #68; strb r2, [r0, r3]
    adds    r1, r1, #1; cmp r1, #64; blo 2b
    movs    r1, #0
3:  adds    r2, r1, #131; ldrb r2, [r6, r2]; adds r3, r1, #132; strb r2, [r0, r3]
    adds    r1, r1, #1; cmp r1, #20; blo 3b

    adds    r10, r10, #COMP_CONT_DISK_LEN
    subs    r9, r9, #COMP_CONT_DISK_LEN
    adds    r11, r11, #1
    b       .Lmfl_cloop

.Lmfl_cdone:
    ldr     r0, =g_comp_contact_cnt
    str     r11, [r0]

.Lmfl_done:
    mov     r0, r8
    add     sp, sp, #44
    pop     {r4-r11, pc}

/* Match prefix r1 against line r9 -> returns value ptr in r0 (or 0 if no match) */
    .type _mfl_match_pfx, %function
    .thumb_func
_mfl_match_pfx:
    mov     r0, r9
1:
    ldrb    r2, [r1], #1
    cbz     r2, 2f
    ldrb    r3, [r0], #1
    cmp     r2, r3
    beq     1b
    movs    r0, #0
2:
    bx      lr

/* Parse unsigned decimal with optional fractional digits at r0, scaled by r1 -> r0 */
    .type _mfl_parse_scaled, %function
    .thumb_func
_mfl_parse_scaled:
    push    {r4-r6, lr}
    mov     r4, r0                  /* str */
    mov     r5, r1                  /* scale */
    movs    r0, #0                  /* int_part */
    movs    r6, #10
1:
    ldrb    r2, [r4]
    subs    r3, r2, #'0'
    cmp     r3, #9
    bhi     2f
    mla     r0, r0, r6, r3
    adds    r4, r4, #1
    b       1b
2:
    mul     r0, r0, r5              /* total = int_part * scale */
    cmp     r2, #'.'
    bne     4f
    adds    r4, r4, #1
3:
    udiv    r5, r5, r6              /* scale /= 10 */
    cbz     r5, 4f
    ldrb    r2, [r4], #1
    subs    r3, r2, #'0'
    cmp     r3, #9
    bhi     4f
    mla     r0, r3, r5, r0
    b       3b
4:
    pop     {r4-r6, pc}

/* Parse signed decimal integer at r0 -> r0 */
    .type _mfl_parse_i32, %function
    .thumb_func
_mfl_parse_i32:
    mov     r1, r0
    movs    r0, #0
    movs    r2, #0                  /* neg */
    ldrb    r3, [r1]
    cmp     r3, #'-'
    bne     1f
    movs    r2, #1
    adds    r1, r1, #1
1:
    ldrb    r3, [r1], #1
    subs    r3, r3, #'0'
    cmp     r3, #9
    bhi     2f
    add     r0, r0, r0, lsl #2
    lsls    r0, r0, #1
    adds    r0, r0, r3
    b       1b
2:
    cbz     r2, 3f
    rsbs    r0, r0, #0
3:
    bx      lr
    .size mc_companion_load_mcrs_flash, . - mc_companion_load_mcrs_flash


/* Weak fallback when mcrs_ext.S is not linked */
    .section .text.mc_mcrs_weak, "ax", %progbits
    .weak mc_mcrs_handle_cmd
    .type mc_mcrs_handle_cmd, %function
    .thumb_func
mc_mcrs_handle_cmd:
    movs    r0, #0
    bx      lr
    .size mc_mcrs_handle_cmd, . - mc_mcrs_handle_cmd

    .section .rodata
    .align 2
.Ls_cmp_build:  .asciz "2026-12-04"
.Ls_cmp_mfr:    .asciz "MeshCore ASM"
.Ls_cmp_fw:     .asciz "v1.18.0-asm"
.Ls_pub_name:   .asciz "Public"
.Lb_pub_psk:    .byte 0x8b, 0x33, 0x87, 0xe9, 0xc5, 0xcd, 0xea, 0x6a
                .byte 0xc9, 0xe5, 0xed, 0xba, 0xa1, 0x15, 0xcd, 0x72

.Lk_name:       .asciz "name="
.Lk_freq:       .asciz "freq="
.Lk_bw:         .asciz "bw="
.Lk_sf:         .asciz "sf="
.Lk_cr:         .asciz "cr="
.Lk_tx:         .asciz "tx="
.Lk_rxgain:     .asciz "rxgain="
.Lk_femgain:    .asciz "fem_rxgain="
