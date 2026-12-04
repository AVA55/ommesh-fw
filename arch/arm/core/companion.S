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
    .equ CMD_EXPORT_CONTACT_ID,        17
    .equ CMD_HAS_CONNECTION,           28
    .equ CMD_LOGOUT,                   29
    .equ CMD_SET_DEVICE_PIN,           37
    .equ CMD_SET_OTHER_PARAMS,         38
    .equ CMD_SEND_TELEMETRY_REQ,       39
    .equ CMD_GET_CUSTOM_VARS,          40
    .equ CMD_SET_CUSTOM_VAR,           41
    .equ CMD_GET_ADVERT_PATH,          42
    .equ CMD_GET_TUNING_PARAMS,        43
    .equ CMD_SET_FLOOD_SCOPE_KEY,      54
    .equ CMD_GET_STATS,                56
    .equ CMD_SET_AUTOADD_CONFIG,       58
    .equ CMD_GET_AUTOADD_CONFIG,       59
    .equ CMD_GET_ALLOWED_REPEAT_FREQ,  60
    .equ CMD_SET_PATH_HASH_MODE,       61
    .equ CMD_SET_DEFAULT_FLOOD_SCOPE,  63
    .equ CMD_GET_DEFAULT_FLOOD_SCOPE,  64
    .equ CMD_RUN_CLI_COMMAND,          66
    .equ RESP_CODE_CUSTOM_VARS,        21
    .equ RESP_CODE_TUNING_PARAMS,      23
    .equ RESP_CODE_STATS_V14,          24
    .equ RESP_CODE_AUTOADD_CFG,        25
    .equ RESP_CODE_REPEAT_FREQ,        26
    .equ RESP_CODE_CHANNEL_DATA_RECV,  27
    .equ RESP_CODE_DEFAULT_FLOOD_SCOPE, 28
    .equ RESP_CODE_CLI_REPLY,          29
    .equ PUSH_CODE_TELEM_RESP,         0x8B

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
g_comp_send_scope:      .space 16
g_comp_send_unscoped:   .byte 0
g_comp_hash_mode:       .byte 0
    .align 2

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

    .balign 4
    .global g_comp_ble_pin
g_comp_ble_pin:         .word 0
    .global g_comp_pin_dirty
g_comp_pin_dirty:       .word 0
    .global g_comp_name_dirty
g_comp_name_dirty:      .word 0
    .global g_comp_mcrs_base
g_comp_mcrs_base:      .word 0
    .global g_comp_mcrs_lent
g_comp_mcrs_lent:      .word 0
    .global g_comp_bonds_len
g_comp_bonds_len:       .word 0
    .global g_comp_bonds_buf
g_comp_bonds_buf:       .space 200
g_comp_autoadd_cfg:     .byte 0
g_comp_autoadd_hops:    .byte 64
    .global g_comp_ui_show_clock
g_comp_ui_show_clock:   .byte 0
    .global g_comp_ts_dirty
g_comp_ts_dirty:        .byte 0
    .balign 4
    .global g_comp_tz_sec
g_comp_tz_sec:          .word 0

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

/* Helper: apply path_hash_mode & regional TransportKey scope (send_flood_scoped) to Packet r0 */
    .type _cmp_apply_flood_scope, %function
    .thumb_func
_cmp_apply_flood_scope:
    push    {r4-r6, lr}
    sub     sp, sp, #208
    mov     r4, r0

    ldr     r0, =g_comp_hash_mode
    ldrb    r0, [r0]
    lsls    r0, r0, #6
    strb    r0, [r4, #PKT_OFF_PATH_LEN]

    ldr     r0, =g_comp_send_unscoped
    ldrb    r0, [r0]
    cmp     r0, #0
    bne     .Lcafs_done

    ldr     r5, =g_comp_send_scope
    ldr     r0, [r5, #0]
    ldr     r1, [r5, #4]
    orrs    r0, r0, r1
    ldr     r1, [r5, #8]
    orrs    r0, r0, r1
    ldr     r1, [r5, #12]
    orrs    r0, r0, r1
    bne     .Lcafs_have_key

    ldr     r5, =g_comp_scope_key
    ldr     r0, [r5, #0]
    ldr     r1, [r5, #4]
    orrs    r0, r0, r1
    ldr     r1, [r5, #8]
    orrs    r0, r0, r1
    ldr     r1, [r5, #12]
    orrs    r0, r0, r1
    beq     .Lcafs_done

.Lcafs_have_key:
    ldrb    r0, [r4, #PKT_OFF_HEADER]
    lsrs    r0, r0, #MC_PH_TYPE_SHIFT
    and     r0, r0, #MC_PH_TYPE_MASK
    strb    r0, [sp, #12]
    ldrh    r6, [r4, #PKT_OFF_PAYLOAD_LEN]
    cmp     r6, #MC_MAX_PACKET_PAYLOAD
    it      hi
    movhi   r6, #MC_MAX_PACKET_PAYLOAD
    movs    r1, #0
1:  cmp     r1, r6
    bhs     2f
    add     r2, r4, #PKT_OFF_PAYLOAD
    ldrb    r2, [r2, r1]
    add     r3, sp, #13
    strb    r2, [r3, r1]
    adds    r1, r1, #1
    b       1b
2:  add     r0, sp, #8
    str     r0, [sp, #0]
    movs    r0, #2
    str     r0, [sp, #4]
    mov     r0, r5
    movs    r1, #16
    add     r2, sp, #12
    adds    r3, r6, #1
    bl      mc_hmac_sha256

    ldrh    r0, [sp, #8]
    cmp     r0, #0
    it      eq
    moveq   r0, #1
    movw    r1, #0xFFFF
    cmp     r0, r1
    it      eq
    subeq   r0, r0, #1
    strh    r0, [r4, #PKT_OFF_TC0]
    movs    r0, #0
    strh    r0, [r4, #PKT_OFF_TC1]
    ldrb    r0, [r4, #PKT_OFF_HEADER]
    bic     r0, r0, #MC_PH_ROUTE_MASK
    strb    r0, [r4, #PKT_OFF_HEADER]

.Lcafs_done:
    add     sp, sp, #208
    pop     {r4-r6, pc}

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
    cmp     r0, #CMD_RESET_PATH
    beq     .Lcmd_reset_path
    cmp     r0, #CMD_HAS_CONNECTION
    beq     .Lcmp_ok
    cmp     r0, #CMD_LOGOUT
    beq     .Lcmp_ok
    cmp     r0, #CMD_SET_DEVICE_PIN
    beq     .Lcmd_set_pin
    cmp     r0, #CMD_GET_CUSTOM_VARS
    beq     .Lcmd_get_custom_vars
    cmp     r0, #CMD_SET_CUSTOM_VAR
    beq     .Lcmd_set_custom_var
    cmp     r0, #CMD_GET_TUNING_PARAMS
    beq     .Lcmd_get_tuning
    cmp     r0, #CMD_SET_FLOOD_SCOPE_KEY
    beq     .Lcmd_set_scope_key
    cmp     r0, #CMD_GET_STATS
    beq     .Lcmd_get_stats
    cmp     r0, #CMD_SET_AUTOADD_CONFIG
    beq     .Lcmd_set_autoadd
    cmp     r0, #CMD_GET_AUTOADD_CONFIG
    beq     .Lcmd_get_autoadd
    cmp     r0, #CMD_GET_ALLOWED_REPEAT_FREQ
    beq     .Lcmd_get_repeat_freq
    cmp     r0, #CMD_SET_PATH_HASH_MODE
    beq     .Lcmd_set_hash_mode
    cmp     r0, #CMD_SET_ADVERT_LATLON
    beq     .Lcmd_set_latlon
    cmp     r0, #CMD_REBOOT
    beq     .Lcmd_reboot
    cmp     r0, #CMD_SET_DEFAULT_FLOOD_SCOPE
    beq     .Lcmd_set_flood_scope
    cmp     r0, #CMD_GET_DEFAULT_FLOOD_SCOPE
    beq     .Lcmd_get_flood_scope
    cmp     r0, #CMD_EXPORT_CONTACT_ID
    beq     .Lcmd_export_contact
    cmp     r0, #CMD_SEND_TELEMETRY_REQ
    beq     .Lcmd_send_telem
    cmp     r0, #CMD_GET_ADVERT_PATH
    beq     .Lcmp_err_notfound
    cmp     r0, #CMD_RUN_CLI_COMMAND
    beq     .Lcmd_cli_cmd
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
    ldr     r0, =g_comp_ble_pin
    ldr     r0, [r0]
    cmp     r0, #0
    bne     2f
    ldrb    r1, [r4, #NODE_OFF_BOARD_ID]
    cmp     r1, #BOARD_PROMICRO
    it      eq
    ldreq   r0, =123456
2:  bl      _cmp_put32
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
    ldr     r0, =g_comp_hash_mode
    ldrb    r0, [r0]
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

    /* Apply path_hash_mode & regional TransportKey scope, then mark own packet seen */
    mov     r0, r6
    bl      _cmp_apply_flood_scope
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

    mov     r0, r6
    bl      _cmp_apply_flood_scope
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
    mov     r0, r4
    movs    r1, #TIME_CLOCK_APPROX
    bl      mc_timesync_note_set
    ldr     r1, =g_comp_ts_dirty
    movs    r0, #1
    strb    r0, [r1]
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
    ldr     r1, =g_comp_name_dirty
    movs    r0, #1
    str     r0, [r1]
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
    cmp     r1, #0
    beq     .Lcmp_finish
    movs    r1, #31
    bl      _cmp_put_padded
    ldr     r0, =g_comp_scope_key
    movs    r1, #16
    bl      _cmp_put_bytes
    b       .Lcmp_finish
    .ltorg

/* --- CMD_RESET_PATH (13): [13, pub32] -> reset out_path_len = 0xFF --- */
.Lcmd_reset_path:
    cmp     r6, #33
    blo     .Lcmp_err_arg
    ldr     r2, =g_comp_contact_cnt
    ldr     r2, [r2]
    ldr     r3, =g_comp_contacts
    movs    r12, #0
1:  cmp     r12, r2
    bhs     .Lcmp_ok
    movs    r0, #0
2:  adds    r1, r5, #1
    ldrb    r1, [r1, r0]
    push    {r2}
    ldrb    r2, [r3, r0]
    cmp     r1, r2
    pop     {r2}
    bne     3f
    adds    r0, r0, #1
    cmp     r0, #32
    blo     2b
    movs    r0, #0xFF
    strb    r0, [r3, #66]
    b       .Lcmp_ok
3:  add     r3, r3, #COMP_CONT_STRIDE
    adds    r12, r12, #1
    b       1b

/* --- CMD_SET_DEVICE_PIN (37): [37, pin_le32] --- */
.Lcmd_set_pin:
    cmp     r6, #5
    blo     .Lcmp_err_arg
    adds    r0, r5, #1
    bl      _cmp_get_u32
    cmp     r0, #0
    beq     1f
    ldr     r1, =100000
    cmp     r0, r1
    blo     .Lcmp_err_arg
    ldr     r1, =999999
    cmp     r0, r1
    bhi     .Lcmp_err_arg
1:  ldr     r1, =g_comp_ble_pin
    str     r0, [r1]
    ldr     r1, =g_comp_pin_dirty
    movs    r0, #1
    str     r0, [r1]
    b       .Lcmp_ok

/* --- CMD_GET_CUSTOM_VARS (40) -> [21, "gps:0,screen:manual,led:1,time_sync:<mode>"] --- */
.Lcmd_get_custom_vars:
    movs    r0, #RESP_CODE_CUSTOM_VARS
    bl      _cmp_put8
    ldr     r0, =.Ls_custom_vars
    movs    r1, #36                 /* "gps:0,screen:manual,led:1,time_sync:" */
    bl      _cmp_put_bytes
    bl      mc_timesync_get_mode
    cmp     r0, #TIME_MODE_OFF
    bne     1f
    ldr     r0, =.Ls_tsm_off
    movs    r1, #3
    bl      _cmp_put_bytes
    b       .Lcmp_finish
1:  cmp     r0, #TIME_MODE_AUTO
    bne     2f
    ldr     r0, =.Ls_tsm_auto
    movs    r1, #4
    bl      _cmp_put_bytes
    b       .Lcmp_finish
2:  ldr     r0, =.Ls_tsm_listen
    movs    r1, #6
    bl      _cmp_put_bytes
    b       .Lcmp_finish

/* --- CMD_SET_CUSTOM_VAR (41): [41, "key:val"] --- */
.Lcmd_set_custom_var:
    cmp     r6, #11                 /* [41, "time_sync:..."] */
    blo     .Lcmp_ok
    adds    r1, r5, #1
    ldr     r2, =.Ls_cv_ts_pfx      /* "time_sync:" (10B) */
    movs    r3, #0
1:  ldrb    r0, [r1, r3]
    ldrb    r12, [r2, r3]
    cmp     r0, r12
    bne     .Lcmp_ok
    adds    r3, r3, #1
    cmp     r3, #10
    blo     1b
    adds    r1, r5, #11             /* val ptr */
    subs    r2, r6, #11             /* val len */
2:  cmp     r2, #0
    beq     .Lcmp_ok
    subs    r3, r2, #1
    ldrb    r0, [r1, r3]
    cmp     r0, #0;   beq 3f
    cmp     r0, #' '; beq 3f
    b       4f
3:  subs    r2, r2, #1
    b       2b
4:  cmp     r2, #3
    bne     5f
    ldrb    r0, [r1, #0]; cmp r0, #'n'; bne 5f
    ldrb    r0, [r1, #1]; cmp r0, #'o'; bne 5f
    ldrb    r0, [r1, #2]; cmp r0, #'w'; bne 5f
    mov     r0, r4
    ldr     r1, =g_comp_tx_pkt
    bl      mc_timesync_build_req
    cmp     r0, #0
    beq     .Lcmp_ok
    mov     r0, r4
    ldr     r1, =g_comp_tx_pkt
    bl      _cmp_mark_own_pkt
    ldrh    r0, [r4, #NODE_OFF_FLAGS]
    orr     r0, r0, #NODE_FLAG_TX_PENDING
    strh    r0, [r4, #NODE_OFF_FLAGS]
    b       .Lcmp_ok
5:  ldrb    r0, [r1, #0]
    cmp     r0, #'0'; beq .Lcv_ts_off
    cmp     r0, #'2'; beq .Lcv_ts_auto
    cmp     r0, #'a'; beq .Lcv_ts_auto
    cmp     r0, #'o'
    bne     .Lcv_ts_listen
    cmp     r2, #3
    bne     .Lcv_ts_listen
    ldrb    r0, [r1, #1]
    cmp     r0, #'f'
    bne     .Lcv_ts_listen
.Lcv_ts_off:
    movs    r0, #TIME_MODE_OFF
    bl      mc_timesync_set_mode
    b       .Lcmp_ok
.Lcv_ts_auto:
    movs    r0, #TIME_MODE_AUTO
    bl      mc_timesync_set_mode
    b       .Lcmp_ok
.Lcv_ts_listen:
    movs    r0, #TIME_MODE_LISTEN
    bl      mc_timesync_set_mode
    b       .Lcmp_ok

/* --- CMD_GET_TUNING_PARAMS (43) -> [23, rx_delay_le32, airtime_le32] --- */
.Lcmd_get_tuning:
    movs    r0, #RESP_CODE_TUNING_PARAMS
    bl      _cmp_put8
    movs    r0, #0
    bl      _cmp_put32
    movs    r0, #0
    bl      _cmp_put32
    b       .Lcmp_finish

/* --- CMD_GET_STATS (56): [56, type] -> [24, type, ...] --- */
.Lcmd_get_stats:
    cmp     r6, #2
    blo     .Lcmp_err_arg
    ldrb    r5, [r5, #1]
    cmp     r5, #2
    bhi     .Lcmp_err_arg
    movs    r0, #RESP_CODE_STATS_V14
    bl      _cmp_put8
    mov     r0, r5
    bl      _cmp_put8
    cmp     r5, #0
    beq     .Lst_core
    cmp     r5, #1
    beq     .Lst_radio
    /* STATS_TYPE_PACKETS (2): 7 x u32 LE */
    ldr     r0, [r4, #NODE_OFF_RX_COUNT];  bl _cmp_put32
    ldr     r0, [r4, #NODE_OFF_TX_COUNT];  bl _cmp_put32
    ldr     r0, [r4, #NODE_OFF_TX_COUNT];  bl _cmp_put32
    movs    r0, #0;                        bl _cmp_put32
    ldr     r0, [r4, #NODE_OFF_RX_COUNT];  bl _cmp_put32
    movs    r0, #0;                        bl _cmp_put32
    ldr     r0, [r4, #NODE_OFF_ERR_COUNT]; bl _cmp_put32
    b       .Lcmp_finish
.Lst_core:
    ldrh    r0, [r4, #NODE_OFF_BATT_MV];   bl _cmp_put16
    ldr     r0, [r4, #NODE_OFF_UPTIME_MS]
    movw    r1, #1000
    udiv    r0, r0, r1
    bl      _cmp_put32
    movs    r0, #0;                        bl _cmp_put16
    movs    r0, #0;                        bl _cmp_put8
    b       .Lcmp_finish
.Lst_radio:
    movw    r0, #0xFF90                    /* -112 dBm i16 */
    bl      _cmp_put16
    movs    r0, #0xAA                      /* -86 dBm */
    bl      _cmp_put8
    ldrb    r0, [r4, #(NODE_OFF_NEIGHBORS + 36)]
    bl      _cmp_put8
    movs    r0, #0;                        bl _cmp_put32
    movs    r0, #0;                        bl _cmp_put32
    b       .Lcmp_finish

/* --- CMD_SET_AUTOADD_CONFIG (58) & CMD_GET_AUTOADD_CONFIG (59) --- */
.Lcmd_set_autoadd:
    cmp     r6, #2
    blo     .Lcmp_err_arg
    ldrb    r0, [r5, #1]
    ldr     r1, =g_comp_autoadd_cfg
    strb    r0, [r1]
    cmp     r6, #3
    blo     .Lcmp_ok
    ldrb    r0, [r5, #2]
    cmp     r0, #64; it hi; movhi r0, #64
    ldr     r1, =g_comp_autoadd_hops
    strb    r0, [r1]
    b       .Lcmp_ok

.Lcmd_get_autoadd:
    movs    r0, #RESP_CODE_AUTOADD_CFG
    bl      _cmp_put8
    ldr     r0, =g_comp_autoadd_cfg;  ldrb r0, [r0]; bl _cmp_put8
    ldr     r0, =g_comp_autoadd_hops; ldrb r0, [r0]; bl _cmp_put8
    b       .Lcmp_finish

/* --- CMD_GET_ALLOWED_REPEAT_FREQ (60) --- */
.Lcmd_get_repeat_freq:
    movs    r0, #RESP_CODE_REPEAT_FREQ
    bl      _cmp_put8
    ldr     r0, =433000; bl _cmp_put32
    ldr     r0, =435000; bl _cmp_put32
    ldr     r0, =868000; bl _cmp_put32
    ldr     r0, =870000; bl _cmp_put32
    ldr     r0, =902000; bl _cmp_put32
    ldr     r0, =928000; bl _cmp_put32
    b       .Lcmp_finish

/* --- CMD_SET_FLOOD_SCOPE_KEY (54) & CMD_SET_PATH_HASH_MODE (61) --- */
.Lcmd_set_scope_key:
    cmp     r6, #2
    blo     .Lcmp_err_arg
    ldrb    r0, [r5, #1]
    cmp     r0, #1
    beq     2f
    cmp     r0, #0
    bne     .Lcmp_err_arg
    ldr     r1, =g_comp_send_unscoped
    strb    r0, [r1]
    ldr     r1, =g_comp_send_scope
    cmp     r6, #18
    blo     1f
    movs    r2, #0
0:  adds    r3, r2, #2
    ldrb    r3, [r5, r3]
    strb    r3, [r1, r2]
    adds    r2, r2, #1
    cmp     r2, #16
    blo     0b
    b       .Lcmp_ok
1:  movs    r0, #0
    str     r0, [r1, #0]
    str     r0, [r1, #4]
    str     r0, [r1, #8]
    str     r0, [r1, #12]
    b       .Lcmp_ok
2:  ldr     r1, =g_comp_send_unscoped
    movs    r0, #1
    strb    r0, [r1]
    b       .Lcmp_ok

.Lcmd_set_hash_mode:
    cmp     r6, #3
    blo     .Lcmp_err_arg
    ldrb    r0, [r5, #1]
    cmp     r0, #0
    bne     .Lcmp_err_arg
    ldrb    r0, [r5, #2]
    cmp     r0, #3
    bhs     .Lcmp_err_arg
    ldr     r1, =g_comp_hash_mode
    strb    r0, [r1]
    b       .Lcmp_ok

/* --- CMD_EXPORT_CONTACT (17): self flood advert when len < 33 --- */
.Lcmd_export_contact:
    cmp     r6, #33
    bhs     .Lcmp_err_notfound
    sub     sp, sp, #528            /* Packet (264B) @ sp+0, raw[256] @ sp+264 */
    mov     r0, r4
    mov     r1, sp
    bl      mc_advert_build_packet
    mov     r0, sp
    add     r1, sp, #264
    bl      mc_packet_encode
    cmp     r0, #0
    ble     1f
    mov     r5, r0
    movs    r0, #RESP_CODE_EXPORT_CONTACT
    bl      _cmp_put8
    add     r0, sp, #264
    mov     r1, r5
    bl      _cmp_put_bytes
    add     sp, sp, #528
    b       .Lcmp_finish
1:  add     sp, sp, #528
    b       .Lcmp_err_notfound

/* --- CMD_SEND_TELEMETRY_REQ (39): self telemetry when len == 4 --- */
.Lcmd_send_telem:
    cmp     r6, #4
    bne     .Lcmp_err_notfound
    movs    r0, #PUSH_CODE_TELEM_RESP
    bl      _cmp_put8
    movs    r0, #0
    bl      _cmp_put8
    add     r0, r4, #NODE_OFF_PUB_KEY
    movs    r1, #6
    bl      _cmp_put_bytes
    movs    r0, #1                  /* LPP ch 1 */
    bl      _cmp_put8
    movs    r0, #116                /* LPP_VOLTAGE */
    bl      _cmp_put8
    ldrh    r0, [r4, #NODE_OFF_BATT_MV]
    adds    r0, r0, #5
    movs    r1, #10
    udiv    r5, r0, r1
    lsrs    r0, r5, #8
    bl      _cmp_put8
    mov     r0, r5
    bl      _cmp_put8
    b       .Lcmp_finish

/* --- CMD_RUN_CLI_COMMAND (66) -> [29, reply_text] --- */
.Lcmd_cli_cmd:
    movs    r0, #RESP_CODE_CLI_REPLY
    bl      _cmp_put8
    cmp     r6, #2
    blo     .Lccli_ok
    adds    r5, r5, #1              /* text ptr */
    subs    r6, r6, #1              /* text len */
1:  cmp     r6, #0
    beq     .Lccli_ok
    ldrb    r0, [r5]
    cmp     r0, #' '
    bne     2f
    adds    r5, r5, #1
    subs    r6, r6, #1
    b       1b
2:  cmp     r6, #0
    beq     .Lccli_ok
    subs    r1, r6, #1
    ldrb    r0, [r5, r1]
    cmp     r0, #0;    beq 3f
    cmp     r0, #'\r'; beq 3f
    cmp     r0, #'\n'; beq 3f
    cmp     r0, #' ';  beq 3f
    b       4f
3:  subs    r6, r6, #1
    b       2b
4:
    /* "time sync" */
    ldr     r1, =.Ls_ccli_tsync
    bl      _ccli_eq
    cbz     r0, .Lccli_chk_gts
    mov     r0, r4
    ldr     r1, =g_comp_tx_pkt
    bl      mc_timesync_build_req
    cbz     r0, .Lccli_no_gw
    mov     r0, r4
    ldr     r1, =g_comp_tx_pkt
    bl      _cmp_mark_own_pkt
    ldrh    r0, [r4, #NODE_OFF_FLAGS]
    orr     r0, r0, #NODE_FLAG_TX_PENDING
    strh    r0, [r4, #NODE_OFF_FLAGS]
    ldr     r0, =.Ls_ccli_asking
    movs    r1, #19
    bl      _cmp_put_bytes
    b       .Lcmp_finish
.Lccli_no_gw:
    ldr     r0, =.Ls_ccli_nogw
    movs    r1, #27
    bl      _cmp_put_bytes
    b       .Lcmp_finish

.Lccli_chk_gts:
    ldr     r1, =.Ls_ccli_gts
    bl      _ccli_eq
    cbz     r0, .Lccli_chk_sts
    movs    r0, #'>'; bl _cmp_put8
    movs    r0, #' '; bl _cmp_put8
    bl      mc_timesync_get_mode
    cmp     r0, #TIME_MODE_OFF;  beq 1f
    cmp     r0, #TIME_MODE_AUTO; beq 2f
    ldr     r0, =.Ls_tsm_listen; movs r1, #6; bl _cmp_put_bytes; b .Lcmp_finish
1:  ldr     r0, =.Ls_tsm_off;    movs r1, #3; bl _cmp_put_bytes; b .Lcmp_finish
2:  ldr     r0, =.Ls_tsm_auto;   movs r1, #4; bl _cmp_put_bytes; b .Lcmp_finish

.Lccli_chk_sts:
    ldr     r1, =.Ls_ccli_sts
    bl      _ccli_pfx
    cbz     r0, .Lccli_chk_gtst
    ldrb    r1, [r0, #0]
    cmp     r1, #'0'; beq 1f
    cmp     r1, #'2'; beq 2f
    cmp     r1, #'a'; beq 2f
    cmp     r1, #'o'
    bne     3f
    ldrb    r1, [r0, #1]
    cmp     r1, #'f'
    bne     3f
1:  movs    r0, #TIME_MODE_OFF;    bl mc_timesync_set_mode; b .Lccli_ok
2:  movs    r0, #TIME_MODE_AUTO;   bl mc_timesync_set_mode; b .Lccli_ok
3:  movs    r0, #TIME_MODE_LISTEN; bl mc_timesync_set_mode; b .Lccli_ok

.Lccli_chk_gtst:
    ldr     r1, =.Ls_ccli_gtst
    bl      _ccli_eq
    cbz     r0, .Lccli_chk_gsclk
    movs    r0, #'>'; bl _cmp_put8
    movs    r0, #' '; bl _cmp_put8
    bl      mc_timesync_get_clock_state
    cmp     r0, #TIME_CLOCK_TRUSTED; beq 1f
    cmp     r0, #TIME_CLOCK_APPROX;  beq 2f
    ldr     r0, =.Ls_ccli_unk;  movs r1, #8;  bl _cmp_put_bytes; b 3f
1:  ldr     r0, =.Ls_ccli_trst; movs r1, #8;  bl _cmp_put_bytes; b 3f
2:  ldr     r0, =.Ls_ccli_appx; movs r1, #12; bl _cmp_put_bytes
3:  ldr     r0, [r4, #NODE_OFF_RTC_SEC]
    bl      _cmp_put_dec_u32
    b       .Lcmp_finish

.Lccli_chk_gsclk:
    ldr     r1, =.Ls_ccli_gsclk
    bl      _ccli_eq
    cbz     r0, .Lccli_chk_ssclk
    movs    r0, #'>'; bl _cmp_put8
    movs    r0, #' '; bl _cmp_put8
    ldr     r1, =g_comp_ui_show_clock
    ldrb    r0, [r1]
    adds    r0, r0, #'0'
    bl      _cmp_put8
    b       .Lcmp_finish

.Lccli_chk_ssclk:
    ldr     r1, =.Ls_ccli_ssclk
    bl      _ccli_pfx
    cbz     r0, .Lccli_chk_stz
    ldrb    r0, [r0]
    subs    r0, r0, #'0'
    cmp     r0, #0
    ite     ne
    movne   r0, #1
    moveq   r0, #0
    ldr     r1, =g_comp_ui_show_clock
    strb    r0, [r1]
    mov     r5, r0
    ldr     r1, =g_comp_ts_dirty
    movs    r0, #1
    strb    r0, [r1]
    ldr     r0, =.Ls_ccli_now
    movs    r1, #6
    bl      _cmp_put_bytes
    adds    r0, r5, #'0'
    bl      _cmp_put8
    b       .Lcmp_finish

.Lccli_chk_stz:
    ldr     r1, =.Ls_ccli_stz
    bl      _ccli_pfx
    cbz     r0, .Lccli_ok
    sub     sp, sp, #24
    mov     r2, sp
    movs    r3, #0
1:  cmp     r3, #18; bhs 2f
    add     r12, r5, r6
    add     r1, r0, r3
    cmp     r1, r12; bhs 2f
    ldrb    r1, [r1]
    strb    r1, [r2, r3]
    adds    r3, r3, #1
    b       1b
2:  movs    r1, #0
    strb    r1, [r2, r3]
    mov     r0, r2
    bl      _mfl_parse_tz_sec
    add     sp, sp, #24
    ldr     r1, =g_comp_tz_sec
    str     r0, [r1]
    ldr     r1, =g_comp_ts_dirty
    movs    r0, #1
    strb    r0, [r1]

.Lccli_ok:
    movs    r0, #'O'
    bl      _cmp_put8
    movs    r0, #'K'
    bl      _cmp_put8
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

    /* Offer packet to Network Time Sync engine first (#time GRP_DATA beacons,
     * ADVERT FEAT1_TIME_SERVER, and pending ANON_REQ 0x1E RESPONSE / PATH+RESPONSE,
     * including when gateway is also a contact — meshcore-rs 62b4ab5). */
    mov     r0, r4
    mov     r1, r5
    bl      mc_timesync_rx_packet
    cmp     r0, #0
    beq     .Lrx_dispatch
    cmp     r0, #2
    bne     1f
    ldr     r1, =g_comp_ts_dirty
    movs    r2, #1
    strb    r2, [r1]
1:  cmp     r6, #MC_PT_RESPONSE
    beq     .Lrx_none
    cmp     r6, #MC_PT_PATH
    beq     .Lrx_none

.Lrx_dispatch:
    cmp     r6, #MC_PT_GRP_TXT
    beq     .Lrx_grp_txt
    cmp     r6, #MC_PT_GRP_DATA
    beq     .Lrx_grp_data
    cmp     r6, #MC_PT_TXT_MSG
    beq     .Lrx_txt_msg
    cmp     r6, #MC_PT_ADVERT
    beq     .Lrx_advert
    cmp     r6, #MC_PT_ACK
    beq     .Lrx_ack
    cmp     r6, #MC_PT_PATH
    beq     .Lrx_path
    b       .Lrx_none

/* --- 1b. Group Channel Binary Data (MC_PT_GRP_DATA = 0x06) --- */
.Lrx_grp_data:
    ldrh    r7, [r5, #PKT_OFF_PAYLOAD_LEN]
    cmp     r7, #19
    blo     .Lrx_none
    ldrb    r8, [r5, #PKT_OFF_PAYLOAD]
    ldr     r9, =g_comp_channels
    movs    r10, #0
.Lrx_gd_loop:
    cmp     r10, #COMP_MAX_CHANNELS
    bhs     .Lrx_none
    ldrb    r0, [r9, #0]
    cbz     r0, .Lrx_gd_next
    ldrb    r0, [r9, #1]
    cmp     r0, r8
    bne     .Lrx_gd_next
    adds    r0, r9, #36
    add     r1, sp, #64
    add     r2, r5, #(PKT_OFF_PAYLOAD + 1)
    subs    r3, r7, #1
    bl      mc_mac_then_decrypt
    cmp     r0, #3
    blt     .Lrx_gd_next
    add     r1, sp, #64
    ldrb    r2, [r1, #2]
    subs    r0, r0, #3
    cmp     r2, r0
    bhi     .Lrx_gd_next
    cmp     r2, #160
    bhi     .Lrx_gd_next
    add     r6, sp, #248
    movs    r0, #RESP_CODE_CHANNEL_DATA_RECV; strb r0, [r6, #0]
    ldrb    r0, [r5, #PKT_OFF_SNR];           strb r0, [r6, #1]
    movs    r0, #0;                           strb r0, [r6, #2]
                                              strb r0, [r6, #3]
    strb    r10, [r6, #4]
    ldrb    r0, [r5, #PKT_OFF_HEADER]
    and     r0, r0, #MC_PH_ROUTE_MASK
    cmp     r0, #1
    ite     ls
    ldrbls  r0, [r5, #PKT_OFF_PATH_LEN]
    movhi   r0, #0xFF
    strb    r0, [r6, #5]
    adds    r3, r2, #3
    movs    r12, #0
1:  cmp     r12, r3
    bhs     2f
    ldrb    r0, [r1, r12]
    adds    r7, r12, #6
    strb    r0, [r6, r7]
    adds    r12, r12, #1
    b       1b
2:  adds    r1, r3, #6
    mov     r0, r6
    bl      mc_companion_push_msg
    b       .Lrx_emit_msg_waiting
.Lrx_gd_next:
    add     r9, r9, #COMP_CHAN_STRIDE
    adds    r10, r10, #1
    b       .Lrx_gd_loop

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

/* --- 4. Delivery ACK Received (MC_PT_ACK = 0x03) & Return PATH+ACK (MC_PT_PATH = 0x08) --- */
.Lrx_ack:
    ldrh    r0, [r5, #PKT_OFF_PAYLOAD_LEN]
    cmp     r0, #4
    blo     .Lrx_none
    add     r0, r5, #PKT_OFF_PAYLOAD
    bl      _cmp_get_u32
    mov     r6, r0                  /* ack u32 */
.Lrx_ack_match:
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

.Lrx_path:
    ldrh    r7, [r5, #PKT_OFF_PAYLOAD_LEN]
    cmp     r7, #20                 /* 2B hashes + 2B mac + >=16B block */
    blo     .Lrx_none
    ldrb    r0, [r5, #(PKT_OFF_PAYLOAD + 0)]
    ldrb    r1, [r4, #NODE_OFF_PUB_KEY]
    cmp     r0, r1
    bne     .Lrx_none

    ldrb    r8, [r5, #(PKT_OFF_PAYLOAD + 1)] /* src_hash */
    ldr     r9, =g_comp_contact_cnt
    ldr     r9, [r9]
    ldr     r0, [r4, #NODE_OFF_NEIGHBOR_COUNT]
    add     r11, r9, r0
    movs    r10, #0
.Lrx_path_loop:
    cmp     r10, r11
    bhs     .Lrx_none
    cmp     r10, r9
    bhs     .Lrx_path_nbr
    ldr     r0, =g_comp_contacts
    movs    r1, #COMP_CONT_STRIDE
    mla     r6, r10, r1, r0
    ldrb    r0, [r6, #0]
    cmp     r0, r8
    bne     .Lrx_path_next
    mov     r1, r6
    b       .Lrx_path_try
.Lrx_path_nbr:
    sub     r0, r10, r9
    movs    r1, #NEIGHBOR_STRIDE
    add     r6, r4, #NODE_OFF_NEIGHBORS
    mla     r6, r0, r1, r6
    ldrb    r0, [r6, #0]
    cmp     r0, r8
    bne     .Lrx_path_next
    mov     r1, r6
.Lrx_path_try:
    movs    r2, #0
1:  ldrb    r0, [r1, r2]; add r3, sp, #32; strb r0, [r3, r2]; adds r2, r2, #1; cmp r2, #32; blo 1b
    add     r0, r4, #NODE_OFF_PRV_KEY
    add     r1, sp, #32
    mov     r2, sp
    bl      mc_ed25519_key_exchange
    cmp     r0, #0
    beq     .Lrx_path_next
    mov     r0, sp
    add     r1, sp, #64
    add     r2, r5, #(PKT_OFF_PAYLOAD + 2)
    subs    r3, r7, #2
    bl      mc_mac_then_decrypt
    cmp     r0, #2
    blt     .Lrx_path_next

    /* Decrypted PATH payload at sp+64 of length r0: [path_len, path..., extra_type, extra...] */
    mov     r8, r0                  /* dec_len */
    add     r7, sp, #64
    ldrb    r1, [r7, #0]            /* path_len */
    lsrs    r2, r1, #6
    cmp     r2, #3
    beq     .Lrx_none
    adds    r2, r2, #1              /* hash_size */
    and     r3, r1, #MC_PATH_HASH_COUNT_MASK
    mul     r2, r2, r3              /* path_bytes */
    cmp     r2, #MC_MAX_PATH_SIZE
    bhi     .Lrx_none
    adds    r3, r2, #1              /* k = 1 + path_bytes */
    cmp     r3, r8
    bhs     .Lrx_none

    /* Update contact's out_path_len & out_path if sender is in g_comp_contacts */
    cmp     r10, r9
    bhs     3f
    strb    r1, [r6, #66]
    movs    r0, #0
2:  cmp     r0, r2
    bhs     3f
    adds    r12, r0, #1
    ldrb    r12, [r7, r12]
    adds    r1, r6, #68
    strb    r12, [r1, r0]
    adds    r0, r0, #1
    b       2b
3:
    /* Check embedded extra_type == MC_PT_ACK (3) with >= 4B extra */
    ldrb    r0, [r7, r3]
    and     r0, r0, #0x0F
    cmp     r0, #MC_PT_ACK
    bne     .Lrx_path_upd_only
    adds    r3, r3, #1
    adds    r0, r3, #4
    cmp     r0, r8
    bhi     .Lrx_path_upd_only
    add     r0, r7, r3
    bl      _cmp_get_u32
    mov     r6, r0
    b       .Lrx_ack_match

.Lrx_path_upd_only:
    cmp     r10, r9
    bhs     .Lrx_none
    ldr     r0, [sp, #432]
    cmp     r0, #0
    beq     .Lrx_none
    movs    r1, #COMP_FRAME_OUT;         strb r1, [r0, #0]
    movs    r1, #33;                     strb r1, [r0, #1]
    movs    r1, #0;                      strb r1, [r0, #2]
    movs    r1, #PUSH_CODE_PATH_UPDATED; strb r1, [r0, #3]
    movs    r2, #0
4:  ldrb    r3, [r6, r2]; adds r12, r0, #4; strb r3, [r12, r2]; adds r2, r2, #1; cmp r2, #32; blo 4b
    movs    r0, #36
    b       .Lrx_ret

.Lrx_path_next:
    adds    r10, r10, #1
    b       .Lrx_path_loop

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
    /* Teach TimeSync any contact pubkey matching a heard #time beacon prefix */
    mov     r0, r7
    bl      mc_timesync_learn_pub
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
 * Read-Only MCRS CompBlob, MCRS-LNT Rescue & Contact Ring Loader
 * u32 mc_companion_load_mcrs_flash(NodeState *node, const FlashOps *fl,
 *                                  u8 *scratch_4k, u32 *out_fem_lna)
 * Supports:
 *   - Board-aware regions:
 *       * t096 / mesh-pocket: aside=(0x92000, 0xA000), comp=(0x9C000, 0x38000)
 *       * promicro / t114:    aside=[(0xD1000, 0x5000),(0xED000, 0x7000)],
 *                             comp=(0x8F000, 0x42000) + fallback 0x9C000
 *       * t-echo:             comp=(0x10000 QSPI / 0x9C000 fallback)
 *   - MCRS-LNT lent-partition rescue (MCRR records + TAG_CONTACTS zero-run unpack)
 *   - CompBlob::Clock 8-byte journal scan ([epoch, !epoch] from +24..+4096)
 *   - CompBlob::Prefs ota_root= / ota_owner= -> g_comp_ota_policy (ReleasePolicy)
 *   - CompBlob::Layout == "ring" (+0x14000) vs table (+0x28000) MCLG contacts
 * Returns 1 if Identity was loaded, 0 otherwise. Strictly READ-ONLY!
 * ============================================================================ */
    .section .bss.comp_ota_pol, "aw", %nobits
    .balign 4
    .global g_comp_ota_policy
g_comp_ota_policy:  .space 24
g_comp_ota_roots:   .space 128
g_comp_ota_owners:  .space 128
g_comp_lnt_rec:     .space 160

    .section .text.mc_companion_load_mcrs_flash, "ax", %progbits
    .global mc_companion_load_mcrs_flash
    .type mc_companion_load_mcrs_flash, %function
    .thumb_func
mc_companion_load_mcrs_flash:
    push    {r4-r11, lr}
    /* 36 + 76 = 112B (8B aligned):
     *   sp+0:  arg5
     *   sp+8:  temp FlashOps (24B)
     *   sp+32: data_addr (u32)
     *   sp+36: comp_base
     *   sp+40: comp_size
     *   sp+44: aside0_base
     *   sp+48: aside0_end
     *   sp+52: aside1_base
     *   sp+56: aside1_end
     *   sp+60: is_ring
     *   sp+64: fallback_base
     */
    sub     sp, sp, #76
    mov     r4, r0                  /* node */
    mov     r5, r1                  /* fl */
    mov     r6, r2                  /* scratch_4k */
    mov     r7, r3                  /* out_fem_lna */
    movs    r8, #0                  /* got_identity = 0 */

    /* Reset g_comp_ota_policy */
    ldr     r0, =g_comp_ota_policy
    ldr     r1, =g_comp_ota_roots
    str     r1, [r0, #0]
    movs    r1, #0
    str     r1, [r0, #4]            /* roots_count = 0 */
    ldr     r2, =g_comp_ota_owners
    str     r2, [r0, #8]
    str     r1, [r0, #12]           /* owners_count = 0 */
    str     r1, [r0, #16]
    movs    r2, #MCRS_ROLE_COMPANION
    strb    r2, [r0, #17]
    str     r1, [r0, #20]
    ldr     r0, =g_comp_ble_pin;   str r1, [r0]
    ldr     r0, =g_comp_bonds_len; str r1, [r0]
    ldr     r0, =g_comp_mcrs_base; str r1, [r0]
    ldr     r0, =g_comp_mcrs_lent; str r1, [r0]

    bl      mc_companion_init_channels

    /* Select board-specific layout */
    movs    r0, #0
    str     r0, [sp, #60]           /* is_ring = 0 */
    str     r0, [sp, #64]           /* fallback_base = 0 */
    ldrb    r0, [r4, #NODE_OFF_BOARD_ID]
    cmp     r0, #BOARD_T096
    beq     .Lmfl_brd_t096
    cmp     r0, #BOARD_MESHPOCKET
    beq     .Lmfl_brd_t096
    cmp     r0, #BOARD_TECHO
    beq     .Lmfl_brd_techo

    /* promicro / t114: aside=[(0xD1000,0x5000),(0xED000,0x7000)], comp=0x8F000 (fallback 0x9C000) */
    ldr     r0, =0x0008F000; str r0, [sp, #36]
    ldr     r0, =0x00042000; str r0, [sp, #40]
    ldr     r0, =0x000D1000; str r0, [sp, #44]
    ldr     r0, =0x000D6000; str r0, [sp, #48]
    ldr     r0, =0x000ED000; str r0, [sp, #52]
    ldr     r0, =0x000F4000; str r0, [sp, #56]
    ldr     r0, =0x0009C000; str r0, [sp, #64]
    b       .Lmfl_chk_lnt

.Lmfl_brd_t096:
    ldr     r0, =0x0009C000; str r0, [sp, #36]
    ldr     r0, =0x00038000; str r0, [sp, #40]
    ldr     r0, =0x00092000; str r0, [sp, #44]
    ldr     r0, =0x0009C000; str r0, [sp, #48]
    movs    r0, #0
    str     r0, [sp, #52]
    str     r0, [sp, #56]
    b       .Lmfl_chk_lnt

.Lmfl_brd_techo:
    /* t-echo QSPI companion @ 0x01000000 (mapped) or 0x0009C000 internal fallback */
    ldr     r0, =0x01010000; str r0, [sp, #36]
    ldr     r0, =0x00070000; str r0, [sp, #40]
    movs    r0, #0
    str     r0, [sp, #44]
    str     r0, [sp, #48]
    str     r0, [sp, #52]
    str     r0, [sp, #56]
    ldr     r0, =0x0009C000; str r0, [sp, #64]

/* ---- Step A: Check MCRS-LNT lent-partition rescue area FIRST ---- */
.Lmfl_chk_lnt:
    ldr     r9, [sp, #44]           /* aside0_base */
    cmp     r9, #0
    beq     .Lmfl_direct

    mov     r0, sp
    movs    r1, #0
    mov     r2, r6
    movs    r3, #16
    bl      _mfl_lnt_read
    cmp     r0, #0
    bne     .Lmfl_direct

    /* Verify "MCRS-LNT" (0x5352434D, 0x544E4C2D LE) */
    mov     r0, r6
    bl      _cmp_get_u32
    ldr     r1, =0x5352434D
    cmp     r0, r1
    bne     .Lmfl_direct
    adds    r0, r6, #4
    bl      _cmp_get_u32
    ldr     r1, =0x544E4C2D
    cmp     r0, r1
    bne     .Lmfl_direct

    /* Virtual two-piece capacity = (aside0_end - aside0_base) + (aside1_end - aside1_base) */
    ldr     r0, [sp, #48]
    ldr     r1, [sp, #44]
    subs    r10, r0, r1
    ldr     r0, [sp, #56]
    ldr     r1, [sp, #52]
    subs    r0, r0, r1
    add     r10, r10, r0            /* r10 = total virtual capacity */
    movs    r9, #16                 /* r9 = virtual offset at */

.Lmfl_lnt_loop:
    adds    r0, r9, #12
    cmp     r0, r10
    bhi     .Lmfl_lnt_done

    mov     r0, sp
    mov     r1, r9
    add     r2, sp, #8              /* 12B hdr in sp+8..19 */
    movs    r3, #12
    bl      _mfl_lnt_read
    cmp     r0, #0
    bne     .Lmfl_lnt_done

    add     r0, sp, #8
    bl      _cmp_get_u32
    ldr     r1, =0x5252434D         /* "MCRR" */
    cmp     r0, r1
    bne     .Lmfl_lnt_done

    ldrh    r2, [sp, #14]           /* dlen (0..65535) */
    adds    r0, r2, #15
    bic     r0, r0, #3              /* rec_size = 12 + align4(dlen) */
    adds    r1, r9, r0
    cmp     r1, r10
    bhi     .Lmfl_lnt_done

    /* Verify streaming IEEE CRC-32 over virtual [r9+12 .. r9+12+dlen) == [sp,#16] */
    mov     r0, sp
    adds    r1, r9, #12
    mov     r2, r2                  /* dlen */
    bl      _mfl_lnt_crc32
    ldr     r1, [sp, #16]
    cmp     r0, r1
    bne     .Lmfl_lnt_adv

    ldrb    r0, [sp, #12]           /* tag */
    ldrb    r1, [sp, #13]           /* key */
    ldrh    r2, [sp, #14]           /* dlen */
    cmp     r0, #2
    beq     .Lmfl_lnt_contacts
    cmp     r0, #1
    bne     .Lmfl_lnt_adv

.Lmfl_lnt_blob:
    cmp     r2, #3584
    bhi     .Lmfl_lnt_adv
    cmp     r2, #0
    beq     1f
    mov     r0, sp
    adds    r1, r9, #12
    mov     r3, r2
    mov     r2, r6
    bl      _mfl_lnt_read
    cmp     r0, #0
    bne     .Lmfl_lnt_adv
    ldrb    r1, [sp, #13]
    ldrh    r2, [sp, #14]
1:  cmp     r1, #0                  /* CompBlob::Identity */
    bne     2f
    cmp     r2, #96
    bne     .Lmfl_lnt_adv
    mov     r0, r6
    bl      _mfl_apply_id
    movs    r8, #1
    b       .Lmfl_lnt_adv
2:  cmp     r1, #1                  /* CompBlob::Prefs */
    bne     3f
    mov     r0, r2
    bl      _mfl_apply_prefs
    b       .Lmfl_lnt_adv
3:  cmp     r1, #2                  /* CompBlob::Channels */
    bne     4f
    mov     r0, r2
    bl      _mfl_apply_channels
    b       .Lmfl_lnt_adv
4:  cmp     r1, #3                  /* CompBlob::Clock */
    bne     5f
    cmp     r2, #4
    blt     .Lmfl_lnt_adv
    mov     r0, r6
    bl      _cmp_get_u32
    adds    r0, r0, #1
    ldr     r1, [r4, #NODE_OFF_RTC_SEC]
    cmp     r0, r1
    it      hi
    strhi   r0, [r4, #NODE_OFF_RTC_SEC]
    b       .Lmfl_lnt_adv
5:  cmp     r1, #4                  /* CompBlob::Bonds */
    bne     .Lmfl_lnt_adv
    cmp     r2, #200
    it      hi
    movhi   r2, #200
    ldr     r0, =g_comp_bonds_len
    str     r2, [r0]
    ldr     r0, =g_comp_bonds_buf
    movs    r1, #0
6:  cmp     r1, r2
    bhs     .Lmfl_lnt_adv
    ldrb    r3, [r6, r1]
    strb    r3, [r0, r1]
    adds    r1, r1, #1
    b       6b

.Lmfl_lnt_contacts:
    /* Stream zero-run contacts record of ANY u16 length (even >3584B & spanning aside0->aside1!) */
    mov     r0, sp
    adds    r1, r9, #12
    mov     r2, r2                  /* dlen */
    bl      _mfl_lnt_stream_contacts

.Lmfl_lnt_adv:
    ldrh    r2, [sp, #14]
    adds    r0, r2, #15
    bic     r0, r0, #3
    add     r9, r9, r0
    b       .Lmfl_lnt_loop

.Lmfl_lnt_done:
    cmp     r8, #1
    bne     .Lmfl_direct
    ldr     r0, =g_comp_mcrs_lent
    movs    r1, #1
    str     r1, [r0]
    b       .Lmfl_done

/* ---- Step B: Direct COMPANION_REGION CompBlob + Clock Journal + MCLG ---- */
.Lmfl_direct:
    ldr     r9, [sp, #36]           /* comp_base */

    /* 1. CompBlob::Identity (base + 0x0000 / +0x1000) */
    movs    r0, #128
    str     r0, [sp, #0]
    mov     r0, r5
    mov     r1, r9
    add     r2, r9, #0x1000
    mov     r3, r6
    bl      mc_storage_load_pair_safe
    cmp     r0, #96
    beq     .Lmfl_id_ok

    /* Try fallback_base (e.g. 0x9C000 on promicro/t114/t-echo) if primary empty */
    ldr     r0, [sp, #64]
    cmp     r0, #0
    beq     .Lmfl_done
    mov     r9, r0
    str     r9, [sp, #36]
    ldr     r0, =0x00038000
    str     r0, [sp, #40]
    movs    r0, #0
    str     r0, [sp, #64]
    movs    r0, #128
    str     r0, [sp, #0]
    mov     r0, r5
    mov     r1, r9
    add     r2, r9, #0x1000
    mov     r3, r6
    bl      mc_storage_load_pair_safe
    cmp     r0, #96
    bne     .Lmfl_done

.Lmfl_id_ok:
    ldr     r0, =g_comp_mcrs_base
    str     r9, [r0]
    mov     r0, r6
    bl      _mfl_apply_id
    movs    r8, #1

    /* 2. CompBlob::Clock + 8-byte journal scan (base + 0x6000 / +0x7000) */
    add     r0, r9, #0x6000
    bl      _mfl_load_clock_journal

    /* 3. CompBlob::Prefs (base + 0x2000 / +0x3000) */
    movw    r0, #3072
    str     r0, [sp, #0]
    mov     r0, r5
    add     r1, r9, #0x2000
    add     r2, r9, #0x3000
    mov     r3, r6
    bl      mc_storage_load_pair_safe
    cmp     r0, #0
    ble     .Lmfl_dir_ch
    bl      _mfl_apply_prefs

.Lmfl_dir_ch:
    /* 4. CompBlob::Channels (base + 0x4000 / +0x5000) */
    movw    r0, #3072
    str     r0, [sp, #0]
    mov     r0, r5
    add     r1, r9, #0x4000
    add     r2, r9, #0x5000
    mov     r3, r6
    bl      mc_storage_load_pair_safe
    cmp     r0, #65
    blt     .Lmfl_dir_layout
    bl      _mfl_apply_channels

.Lmfl_dir_layout:
    /* 4b. CompBlob::Bonds (base + 0x8000 / +0x9000) */
    movw    r0, #256
    str     r0, [sp, #0]
    mov     r0, r5
    add     r1, r9, #0x8000
    add     r2, r9, #0x9000
    mov     r3, r6
    bl      mc_storage_load_pair_safe
    cmp     r0, #50
    blt     .Lmfl_dir_lay2
    cmp     r0, #200
    it      gt
    movgt   r0, #200
    ldr     r1, =g_comp_bonds_len
    str     r0, [r1]
    ldr     r1, =g_comp_bonds_buf
    movs    r2, #0
1:  cmp     r2, r0
    bhs     .Lmfl_dir_lay2
    ldrb    r3, [r6, r2]
    strb    r3, [r1, r2]
    adds    r2, r2, #1
    b       1b

.Lmfl_dir_lay2:
    /* 5. CompBlob::Layout (base + 0xA000 / +0xB000): "ring" -> log at +0x14000, else +0x28000 */
    movs    r0, #32
    str     r0, [sp, #0]
    mov     r0, r5
    add     r1, r9, #0xA000
    add     r2, r9, #0xB000
    mov     r3, r6
    bl      mc_storage_load_pair_safe
    cmp     r0, #4
    bne     .Lmfl_try_log_table
    mov     r0, r6
    bl      _cmp_get_u32
    ldr     r1, =0x676E6972         /* "ring" LE */
    cmp     r0, r1
    bne     .Lmfl_try_log_table

    /* Ring layout: MCLG starts at base + 0x14000 */
    ldr     r1, [sp, #40]
    cmp     r1, #0x14000
    bls     .Lmfl_done
    add     r0, r9, #0x14000
    sub     r1, r1, #0x14000
    bl      _mfl_load_mclg
    cmp     r0, #0
    bne     .Lmfl_done

.Lmfl_try_log_table:
    /* Table layout (or fallback): MCLG starts at base + 0x28000 (or 0xA8000 on legacy) */
    ldr     r1, [sp, #40]
    cmp     r1, #0x28000
    bls     .Lmfl_done
    add     r0, r9, #0x28000
    sub     r1, r1, #0x28000
    bl      _mfl_load_mclg

.Lmfl_done:
    mov     r0, r8
    add     sp, sp, #76
    pop     {r4-r11, pc}
    .ltorg

/* ---- Internal Helper: Copy 96B Identity [prv64 || pub32] at r0 into NodeState r4 ---- */
    .type _mfl_apply_id, %function
    .thumb_func
_mfl_apply_id:
    movs    r1, #0
1:  ldrb    r2, [r0, r1]
    strb    r2, [r4, r1]
    adds    r1, r1, #1
    cmp     r1, #64
    blo     1b
    movs    r1, #0
    add     r3, r4, #NODE_OFF_PUB_KEY
2:  adds    r2, r1, #64
    ldrb    r2, [r0, r2]
    strb    r2, [r3, r1]
    adds    r1, r1, #1
    cmp     r1, #32
    blo     2b
    bx      lr

/* ---- Internal Helper: Two-piece MCRS-LNT virtual reader (frame=r0, at=r1, dst=r2, len=r3) -> 0=ok ---- */
    .type _mfl_lnt_read, %function
    .thumb_func
_mfl_lnt_read:
    push    {r4, r6-r11, lr}
    mov     r4, r0                  /* frame */
    mov     r6, r1                  /* at */
    mov     r7, r2                  /* dst */
    mov     r8, r3                  /* rem_len */
    ldr     r9, [r4, #44]           /* a0 */
    ldr     r0, [r4, #48]
    subs    r10, r0, r9             /* n0 */
.Llr_loop:
    cmp     r8, #0
    beq     .Llr_ok
    cmp     r6, r10
    bhs     .Llr_p1
    adds    r1, r9, r6              /* phys = a0 + at */
    subs    r3, r10, r6             /* avail = n0 - at */
    b       .Llr_do
.Llr_p1:
    ldr     r0, [r4, #52]           /* a1 */
    ldr     r2, [r4, #56]
    subs    r2, r2, r0              /* n1 */
    subs    r11, r6, r10            /* off1 = at - n0 */
    cmp     r11, r2
    bhs     .Llr_err
    adds    r1, r0, r11             /* phys = a1 + off1 */
    subs    r3, r2, r11             /* avail = n1 - off1 */
.Llr_do:
    cmp     r3, r8
    it      hi
    movhi   r3, r8                  /* chunk = min(rem_len, avail) */
    mov     r11, r3
    ldr     r0, [r5, #12]           /* fl->ctx */
    mov     r2, r7
    ldr     r12, [r5, #0]
    blx     r12
    cmp     r0, #0
    bne     .Llr_err
    add     r6, r6, r11
    add     r7, r7, r11
    sub     r8, r8, r11
    b       .Llr_loop
.Llr_ok:
    movs    r0, #0
    pop     {r4, r6-r11, pc}
.Llr_err:
    movs    r0, #1
    pop     {r4, r6-r11, pc}

/* ---- Internal Helper: Streaming IEEE CRC-32 over MCRS-LNT (frame=r0, at=r1, len=r2) -> r0 ---- */
    .type _mfl_lnt_crc32, %function
    .thumb_func
_mfl_lnt_crc32:
    push    {r4, r7-r11, lr}
    mov     r7, r0                  /* frame */
    mov     r8, r1                  /* at */
    mov     r9, r2                  /* rem */
    mvn     r10, #0                 /* crc = 0xFFFFFFFF */
    ldr     r11, =0xEDB88320
.Llcr_ch:
    cmp     r9, #0
    beq     .Llcr_done
    mov     r3, r9
    cmp     r3, #2048
    it      hi
    movhi   r3, #2048
    mov     r4, r3                  /* chunk */
    mov     r0, r7
    mov     r1, r8
    mov     r2, r6                  /* scratch_4k */
    bl      _mfl_lnt_read
    cmp     r0, #0
    bne     .Llcr_done
    add     r8, r8, r4
    sub     r9, r9, r4
    mov     r0, r6
1:  cmp     r4, #0
    beq     .Llcr_ch
    ldrb    r1, [r0], #1
    eor     r10, r10, r1
    movs    r2, #8
2:  lsrs    r10, r10, #1
    bcc     3f
    eor     r10, r10, r11
3:  subs    r2, r2, #1
    bne     2b
    subs    r4, r4, #1
    b       1b
.Llcr_done:
    mvn     r0, r10
    pop     {r4, r7-r11, pc}

/* ---- Internal Helper: Stream & unpack MCRS-LNT zero-run contacts (frame=r0, at=r1, len=r2) ---- */
    .type _mfl_lnt_stream_contacts, %function
    .thumb_func
_mfl_lnt_stream_contacts:
    push    {r4-r11, lr}
    sub     sp, sp, #16
    str     r0, [sp, #0]            /* frame */
    str     r1, [sp, #4]            /* at */
    str     r2, [sp, #8]            /* rem */
    str     r6, [sp, #12]           /* scratch_4k */
    ldr     r6, =g_comp_lnt_rec     /* 151B accumulator (expected in r6 by _mfl_commit_one_contact!) */
    movs    r7, #0                  /* fill */
    movs    r8, #0                  /* contact_idx */
    movs    r9, #0                  /* expect_run */

.Lulc_chunk:
    ldr     r0, [sp, #8]
    cmp     r0, #0
    beq     .Lulc_done
    mov     r3, r0
    cmp     r3, #2048
    it      hi
    movhi   r3, #2048
    mov     r11, r3                 /* chunk_len */
    ldr     r0, [sp, #0]
    ldr     r1, [sp, #4]
    ldr     r2, [sp, #12]
    bl      _mfl_lnt_read
    cmp     r0, #0
    bne     .Lulc_done
    ldr     r1, [sp, #4]
    add     r1, r1, r11
    str     r1, [sp, #4]
    ldr     r0, [sp, #8]
    sub     r0, r0, r11
    str     r0, [sp, #8]

    ldr     r4, [sp, #12]           /* in_ptr */
.Lulc_in:
    cmp     r11, #0
    beq     .Lulc_chunk
    ldrb    r0, [r4], #1
    subs    r11, r11, #1
    cmp     r9, #0
    bne     .Lulc_run
    cmp     r0, #0
    bne     .Lulc_emit1
    movs    r9, #1
    b       .Lulc_in

.Lulc_run:
    movs    r9, #0
    mov     r10, r0
.Lulc_zloop:
    cmp     r10, #0
    beq     .Lulc_in
    movs    r0, #0
    strb    r0, [r6, r7]
    adds    r7, r7, #1
    cmp     r7, #COMP_CONT_DISK_LEN
    blo     1f
    bl      _mfl_commit_one_contact
    movs    r7, #0
1:  subs    r10, r10, #1
    b       .Lulc_zloop

.Lulc_emit1:
    strb    r0, [r6, r7]
    adds    r7, r7, #1
    cmp     r7, #COMP_CONT_DISK_LEN
    blo     .Lulc_in
    bl      _mfl_commit_one_contact
    movs    r7, #0
    b       .Lulc_in

.Lulc_done:
    ldr     r0, =g_comp_contact_cnt
    str     r8, [r0]
    add     sp, sp, #16
    pop     {r4-r11, pc}

    .type _mfl_commit_one_contact, %function
    .thumb_func
_mfl_commit_one_contact:
    cmp     r8, #COMP_MAX_CONTACTS
    bhs     9f
    ldr     r0, =g_comp_contacts
    movs    r1, #COMP_CONT_STRIDE
    mla     r0, r8, r1, r0
    movs    r1, #0
1:  ldrb    r2, [r6, r1]; strb r2, [r0, r1]; adds r1, r1, #1; cmp r1, #67; blo 1b
    movs    r2, #0; strb r2, [r0, #63]; strb r2, [r0, #67]
    movs    r1, #0
2:  adds    r2, r1, #67; ldrb r2, [r6, r2]; adds r3, r1, #68; strb r2, [r0, r3]
    adds    r1, r1, #1; cmp r1, #64; blo 2b
    movs    r1, #0
3:  adds    r2, r1, #131; ldrb r2, [r6, r2]; adds r3, r1, #132; strb r2, [r0, r3]
    adds    r1, r1, #1; cmp r1, #20; blo 3b
    adds    r8, r8, #1
9:  bx      lr

/* ---- Internal Helper: Load CompBlob::Clock + scan 8B journal at pair base r0 ---- */
    .type _mfl_load_clock_journal, %function
    .thumb_func
_mfl_load_clock_journal:
    push    {r4-r10, lr}
    sub     sp, sp, #16
    mov     r7, r0                  /* addr0; addr1 = r7 + 0x1000 */
    movs    r0, #32
    str     r0, [sp, #0]
    mov     r0, r5
    mov     r1, r7
    add     r2, r7, #0x1000
    mov     r3, r6
    bl      mc_storage_load_pair_safe
    cmp     r0, #4
    blt     .Lcj_out
    mov     r8, r0                  /* payload len (4 or 8) */
    mov     r0, r6
    bl      _cmp_get_u32
    mov     r9, r0                  /* checkpoint epoch */

    cmp     r8, #8
    bne     .Lcj_set

    /* Find which of r7 or r7+0x1000 holds the newer valid MCRS Clock header */
    mov     r10, r7
    ldr     r0, [r5, #12]
    mov     r1, r7
    mov     r2, r6
    movs    r3, #24
    ldr     r12, [r5, #0]
    blx     r12
    mov     r0, r6
    bl      _cmp_get_u32
    ldr     r1, =0x5352434D
    cmp     r0, r1
    ite     eq
    ldreq   r8, [r6, #4]
    movne   r8, #0

    ldr     r0, [r5, #12]
    add     r1, r7, #0x1000
    mov     r2, r6
    movs    r3, #24
    ldr     r12, [r5, #0]
    blx     r12
    mov     r0, r6
    bl      _cmp_get_u32
    ldr     r1, =0x5352434D
    cmp     r0, r1
    bne     .Lcj_scan_start
    ldr     r0, [r6, #4]            /* seq1 */
    cmp     r8, #0
    beq     1f
    subs    r1, r0, r8
    cmp     r1, #0
    ble     .Lcj_scan_start
1:  add     r10, r7, #0x1000

.Lcj_scan_start:
    /* Read full 4KB active clock page into r6 and scan [24..4096) in 8B steps */
    ldr     r0, [r5, #12]
    mov     r1, r10
    mov     r2, r6
    movw    r3, #4096
    ldr     r12, [r5, #0]
    blx     r12
    cmp     r0, #0
    bne     .Lcj_set

    movs    r7, #24
.Lcj_jloop:
    cmp     r7, #4096
    bhs     .Lcj_set
    ldr     r0, [r6, r7]
    adds    r1, r7, #4
    ldr     r1, [r6, r1]
    adds    r2, r0, #1
    BNE     1f
    adds    r2, r1, #1
    beq     .Lcj_set                /* [0xFFFFFFFF, 0xFFFFFFFF] -> end of journal */
1:  mvn     r2, r0
    cmp     r1, r2
    it      eq
    moveq   r9, r0
    adds    r7, r7, #8
    b       .Lcj_jloop

.Lcj_set:
    adds    r0, r9, #1
    ldr     r1, [r4, #NODE_OFF_RTC_SEC]
    cmp     r0, r1
    it      hi
    strhi   r0, [r4, #NODE_OFF_RTC_SEC]
.Lcj_out:
    add     sp, sp, #16
    pop     {r4-r10, pc}
    .ltorg

/* ---- Internal Helper: Apply Prefs buffer at r6 of length r0 ---- */
    .type _mfl_apply_prefs, %function
    .thumb_func
_mfl_apply_prefs:
    push    {r8-r11, lr}
    movs    r1, #0
    strb    r1, [r6, r0]
    mov     r9, r6

.Lmfl_line:
    ldrb    r0, [r9]
    cmp     r0, #0
    beq     .Lmfl_prefs_out
    cmp     r0, #'\r'; beq .Lmfl_skip1
    cmp     r0, #'\n'; beq .Lmfl_skip1

    mov     r10, r9
1:  ldrb    r0, [r10]
    cbz     r0, 2f
    cmp     r0, #'\r'; beq 2f
    cmp     r0, #'\n'; beq 2f
    adds    r10, r10, #1
    b       1b
2:  mov     r11, r10
    cbz     r0, 3f
    movs    r1, #0
    strb    r1, [r10]
    adds    r11, r10, #1
3:
    ldr     r1, =.Lk_name;      bl _mfl_match_pfx; cmp r0, #0; bne .Lmfl_k_name
    ldr     r1, =.Lk_freq;      bl _mfl_match_pfx; cmp r0, #0; bne .Lmfl_k_freq
    ldr     r1, =.Lk_bw;        bl _mfl_match_pfx; cmp r0, #0; bne .Lmfl_k_bw
    ldr     r1, =.Lk_sf;        bl _mfl_match_pfx; cmp r0, #0; bne .Lmfl_k_sf
    ldr     r1, =.Lk_cr;        bl _mfl_match_pfx; cmp r0, #0; bne .Lmfl_k_cr
    ldr     r1, =.Lk_tx;        bl _mfl_match_pfx; cmp r0, #0; bne .Lmfl_k_tx
    ldr     r1, =.Lk_rxgain;    bl _mfl_match_pfx; cmp r0, #0; bne .Lmfl_k_rxgain
    ldr     r1, =.Lk_femgain;   bl _mfl_match_pfx; cmp r0, #0; bne .Lmfl_k_femgain
    ldr     r1, =.Lk_pin;       bl _mfl_match_pfx; cmp r0, #0; bne .Lmfl_k_pin
    ldr     r1, =.Lk_hash_mode; bl _mfl_match_pfx; cmp r0, #0; bne .Lmfl_k_hash_mode
    ldr     r1, =.Lk_defs_nm;   bl _mfl_match_pfx; cmp r0, #0; bne .Lmfl_k_defs_nm
    ldr     r1, =.Lk_defs_key;  bl _mfl_match_pfx; cmp r0, #0; bne .Lmfl_k_defs_key
    ldr     r1, =.Lk_ota_root;  bl _mfl_match_pfx; cmp r0, #0; bne .Lmfl_k_ota_root
    ldr     r1, =.Lk_ota_owner; bl _mfl_match_pfx; cmp r0, #0; bne .Lmfl_k_ota_owner
    ldr     r1, =.Lk_tz_off;    bl _mfl_match_pfx; cmp r0, #0; bne .Lmfl_k_tz_off
    ldr     r1, =.Lk_show_clk;  bl _mfl_match_pfx; cmp r0, #0; bne .Lmfl_k_show_clk
    ldr     r1, =.Lk_time_sync; bl _mfl_match_pfx; cmp r0, #0; bne .Lmfl_k_time_sync
    ldr     r1, =.Lk_time_key;  bl _mfl_match_pfx; cmp r0, #0; bne .Lmfl_k_time_key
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
    ldr     r1, =1000000
    bl      _mfl_parse_scaled
    ldr     r1, =150000000
    cmp     r0, r1; blo .Lmfl_next_line
    ldr     r1, =2500000000
    cmp     r0, r1; bhi .Lmfl_next_line
    str     r0, [r4, #(NODE_OFF_RADIO + RCFG_OFF_FREQ_HZ)]
    b       .Lmfl_next_line

.Lmfl_k_bw:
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
    cmp     r7, #0
    beq     .Lmfl_next_line
    ands    r0, r0, #1
    str     r0, [r7]
    b       .Lmfl_next_line

.Lmfl_k_pin:
    movs    r1, #1
    bl      _mfl_parse_scaled
    ldr     r1, =999999
    cmp     r0, r1
    bhi     .Lmfl_next_line
    ldr     r1, =g_comp_ble_pin
    str     r0, [r1]
    b       .Lmfl_next_line

.Lmfl_k_hash_mode:
    movs    r1, #1
    bl      _mfl_parse_scaled
    cmp     r0, #2
    bhi     .Lmfl_next_line
    ldr     r1, =g_comp_hash_mode
    strb    r0, [r1]
    b       .Lmfl_next_line

.Lmfl_k_defs_nm:
    ldr     r2, =g_comp_scope_name
    movs    r3, #0
1:  cmp     r3, #31; bhs 2f
    ldrb    r1, [r0, r3]; cbz r1, 2f
    strb    r1, [r2, r3]; adds r3, r3, #1; b 1b
2:  movs    r1, #0; strb r1, [r2, r3]
    b       .Lmfl_next_line

.Lmfl_k_defs_key:
    mov     r2, r0
    ldr     r3, =g_comp_scope_key
    movs    r1, #0
1:  cmp     r1, #16; bhs .Lmfl_next_line
    ldrb    r0, [r2, #0]
    push    {r1-r3}
    bl      _mfl_hex_nib
    pop     {r1-r3}
    cmp     r0, #0; blt .Lmfl_next_line
    lsls    r12, r0, #4
    ldrb    r0, [r2, #1]
    push    {r1-r3, r12}
    bl      _mfl_hex_nib
    pop     {r1-r3, r12}
    cmp     r0, #0; blt .Lmfl_next_line
    orrs    r12, r12, r0
    strb    r12, [r3, r1]
    adds    r2, r2, #2
    adds    r1, r1, #1
    b       1b

.Lmfl_k_ota_root:
    ldr     r1, =g_comp_ota_roots
    bl      _mfl_parse_fps
    ldr     r1, =g_comp_ota_policy
    str     r0, [r1, #4]
    b       .Lmfl_next_line

.Lmfl_k_ota_owner:
    ldr     r1, =g_comp_ota_owners
    bl      _mfl_parse_fps
    ldr     r1, =g_comp_ota_policy
    str     r0, [r1, #12]
    b       .Lmfl_next_line

.Lmfl_k_tz_off:
    bl      _mfl_parse_tz_sec
    ldr     r1, =g_comp_tz_sec
    str     r0, [r1]
    b       .Lmfl_next_line

.Lmfl_k_show_clk:
    movs    r1, #1
    bl      _mfl_parse_scaled
    cmp     r0, #0
    ite     ne
    movne   r0, #1
    moveq   r0, #0
    ldr     r1, =g_comp_ui_show_clock
    strb    r0, [r1]
    b       .Lmfl_next_line

.Lmfl_k_time_sync:
    movs    r1, #1
    bl      _mfl_parse_scaled
    bl      mc_timesync_set_mode
    b       .Lmfl_next_line

.Lmfl_k_time_key:
    sub     sp, sp, #32
    mov     r2, r0
    mov     r3, sp
    movs    r1, #0
1:  cmp     r1, #32; bhs 2f
    ldrb    r0, [r2, #0]
    push    {r1-r3}
    bl      _mfl_hex_nib
    pop     {r1-r3}
    cmp     r0, #0; blt 3f
    lsls    r12, r0, #4
    ldrb    r0, [r2, #1]
    push    {r1-r3, r12}
    bl      _mfl_hex_nib
    pop     {r1-r3, r12}
    cmp     r0, #0; blt 3f
    orrs    r12, r12, r0
    strb    r12, [r3, r1]
    adds    r2, r2, #2
    adds    r1, r1, #1
    b       1b
2:  mov     r0, sp
    bl      mc_timesync_set_key
3:  add     sp, sp, #32

.Lmfl_next_line:
    mov     r9, r11
    b       .Lmfl_line
.Lmfl_skip1:
    adds    r9, r9, #1
    b       .Lmfl_line
.Lmfl_prefs_out:
    pop     {r8-r11, pc}
    .ltorg

/* ---- Internal Helper: Parse comma-separated 64-hex SHA-256 fingerprints at r0 -> r1 (max 4) ---- */
    .type _mfl_parse_fps, %function
    .thumb_func
_mfl_parse_fps:
    push    {r4-r7, lr}
    mov     r4, r0                  /* str */
    mov     r5, r1                  /* dst */
    movs    r6, #0                  /* count */
.Lpfp_item:
    cmp     r6, #4
    bhs     .Lpfp_done
    movs    r7, #0                  /* byte_idx 0..31 */
.Lpfp_byte:
    cmp     r7, #32
    bhs     .Lpfp_item_ok
    ldrb    r0, [r4, #0]
    bl      _mfl_hex_nib
    cmp     r0, #0
    blt     .Lpfp_done
    lsls    r2, r0, #4
    ldrb    r0, [r4, #1]
    bl      _mfl_hex_nib
    cmp     r0, #0
    blt     .Lpfp_done
    orrs    r2, r2, r0
    strb    r2, [r5, r7]
    adds    r4, r4, #2
    adds    r7, r7, #1
    b       .Lpfp_byte
.Lpfp_item_ok:
    adds    r5, r5, #32
    adds    r6, r6, #1
    ldrb    r0, [r4]
    cmp     r0, #','
    bne     .Lpfp_done
    adds    r4, r4, #1
    b       .Lpfp_item
.Lpfp_done:
    mov     r0, r6
    pop     {r4-r7, pc}

    .type _mfl_hex_nib, %function
    .thumb_func
_mfl_hex_nib:
    subs    r1, r0, #'0'
    cmp     r1, #9
    bls     1f
    orr     r0, r0, #0x20
    subs    r1, r0, #'a'
    cmp     r1, #5
    bhi     2f
    adds    r1, r1, #10
1:  mov     r0, r1
    bx      lr
2:  mov     r0, #-1
    bx      lr

/* ---- Internal Helper: Apply N * 65B Channels at r6 of length r0 ---- */
    .type _mfl_apply_channels, %function
    .thumb_func
_mfl_apply_channels:
    push    {r8-r10, lr}
    mov     r9, r0
    movs    r10, #0
1:  adds    r0, r10, #65
    cmp     r0, r9
    bhi     2f
    add     r1, r6, r10
    ldrb    r0, [r1, #0]
    adds    r2, r1, #33
    adds    r1, r1, #1
    movs    r3, #32
    bl      mc_companion_set_channel
    adds    r10, r10, #65
    b       1b
2:  pop     {r8-r10, pc}

/* ---- Internal Helper: Load MCLG contact log at (base=r0, size=r1) -> count ---- */
    .type _mfl_load_mclg, %function
    .thumb_func
_mfl_load_mclg:
    push    {r8-r11, lr}
    sub     sp, sp, #32
    ldr     r2, [r5, #0];  str r2, [sp, #0]
    ldr     r2, [r5, #4];  str r2, [sp, #4]
    ldr     r2, [r5, #8];  str r2, [sp, #8]
    ldr     r2, [r5, #12]; str r2, [sp, #12]
    str     r0, [sp, #16]           /* base */
    str     r1, [sp, #20]           /* size */

    mov     r0, sp
    add     r1, sp, #24             /* &data_addr */
    bl      mc_log_find_latest_addr
    cmp     r0, #COMP_CONT_DISK_LEN
    blt     .Lmclg_zero

    mov     r9, r0
    ldr     r10, [sp, #24]
    movs    r8, #0                  /* contact_idx (used by _mfl_commit_one_contact) */
.Lmclg_loop:
    cmp     r9, #COMP_CONT_DISK_LEN
    blo     .Lmclg_set
    cmp     r8, #COMP_MAX_CONTACTS
    bhs     .Lmclg_set

    ldr     r0, [r5, #12]
    mov     r1, r10
    mov     r2, r6
    movs    r3, #152
    ldr     r12, [r5, #0]
    blx     r12
    cmp     r0, #0
    bne     .Lmclg_set

    bl      _mfl_commit_one_contact
    adds    r10, r10, #COMP_CONT_DISK_LEN
    subs    r9, r9, #COMP_CONT_DISK_LEN
    b       .Lmclg_loop

.Lmclg_set:
    ldr     r0, =g_comp_contact_cnt
    str     r8, [r0]
    mov     r0, r8
    add     sp, sp, #32
    pop     {r8-r11, pc}
.Lmclg_zero:
    movs    r0, #0
    add     sp, sp, #32
    pop     {r8-r11, pc}
    .ltorg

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


/* Parse signed fractional timezone hours (e.g. "6", "5.5", "5.75", "-3.5") -> seconds (i32) */
    .type _mfl_parse_tz_sec, %function
    .thumb_func
_mfl_parse_tz_sec:
    push    {r4-r6, lr}
    mov     r4, r0
    movs    r5, #0
    ldrb    r0, [r4]
    cmp     r0, #'-'
    bne     1f
    movs    r5, #1
    adds    r4, r4, #1
    b       2f
1:  cmp     r0, #'+'
    it      eq
    addeq   r4, r4, #1
2:  mov     r0, r4
    movw    r1, #3600
    bl      _mfl_parse_scaled
    ldr     r1, =50400
    cmp     r0, r1
    it      hi
    movhi   r0, r1
    cbz     r5, 3f
    rsbs    r0, r0, #0
3:  pop     {r4-r6, pc}

/* Lookup 32B contact pub_key by 6B prefix (r0=prefix6, r1=out_pub32) -> 1=found, 0=not found */
    .section .text.mc_companion_find_pub_by_prefix6, "ax", %progbits
    .global mc_companion_find_pub_by_prefix6
    .type mc_companion_find_pub_by_prefix6, %function
    .thumb_func
mc_companion_find_pub_by_prefix6:
    push    {r4-r6, lr}
    ldr     r2, =g_comp_contact_cnt
    ldr     r2, [r2]
    ldr     r3, =g_comp_contacts
    movs    r4, #0
.Lcfp_lp:
    cmp     r4, r2
    bhs     .Lcfp_nf
    movs    r5, #0
1:  ldrb    r6, [r3, r5]
    ldrb    r12, [r0, r5]
    cmp     r6, r12
    bne     .Lcfp_nxt
    adds    r5, r5, #1
    cmp     r5, #6
    blo     1b
    movs    r5, #0
2:  ldrb    r6, [r3, r5]
    strb    r6, [r1, r5]
    adds    r5, r5, #1
    cmp     r5, #32
    blo     2b
    movs    r0, #1
    pop     {r4-r6, pc}
.Lcfp_nxt:
    add     r3, r3, #COMP_CONT_STRIDE
    adds    r4, r4, #1
    b       .Lcfp_lp
.Lcfp_nf:
    movs    r0, #0
    pop     {r4-r6, pc}
    .size mc_companion_find_pub_by_prefix6, . - mc_companion_find_pub_by_prefix6

/* CLI string helpers for CMD_RUN_CLI_COMMAND (r5=cmd, r6=len) */
    .section .text.comp_helpers, "ax", %progbits
    .type _ccli_eq, %function
    .thumb_func
_ccli_eq:
    movs    r2, #0
1:  ldrb    r3, [r1, r2]
    cbz     r3, 2f
    cmp     r2, r6
    bhs     3f
    ldrb    r12, [r5, r2]
    cmp     r12, r3
    bne     3f
    adds    r2, r2, #1
    b       1b
2:  cmp     r2, r6
    bne     3f
    movs    r0, #1
    bx      lr
3:  movs    r0, #0
    bx      lr

    .type _ccli_pfx, %function
    .thumb_func
_ccli_pfx:
    movs    r2, #0
1:  ldrb    r3, [r1, r2]
    cbz     r3, 2f
    cmp     r2, r6
    bhs     3f
    ldrb    r12, [r5, r2]
    cmp     r12, r3
    bne     3f
    adds    r2, r2, #1
    b       1b
2:  add     r0, r5, r2
    bx      lr
3:  movs    r0, #0
    bx      lr

    .type _cmp_put_dec_u32, %function
    .thumb_func
_cmp_put_dec_u32:
    push    {r4-r6, lr}
    sub     sp, sp, #16
    mov     r4, sp
    movs    r5, #0
    movs    r6, #10
    cbnz    r0, 1f
    movs    r0, #'0'
    bl      _cmp_put8
    b       3f
1:  udiv    r1, r0, r6
    mls     r2, r1, r6, r0
    adds    r2, r2, #'0'
    strb    r2, [r4, r5]
    adds    r5, r5, #1
    mov     r0, r1
    cmp     r0, #0
    bne     1b
2:  subs    r5, r5, #1
    ldrb    r0, [r4, r5]
    bl      _cmp_put8
    cmp     r5, #0
    bne     2b
3:  add     sp, sp, #16
    pop     {r4-r6, pc}

/* Weak fallbacks when mcrs_ext.S / region_room.S / storage_fs.S are not linked */
    .section .text.mc_mcrs_weak, "ax", %progbits
    .weak mc_storage_load_pair_safe
    .weak mc_log_find_latest_addr
    .weak mc_mcrs_handle_cmd
    .type mc_mcrs_handle_cmd, %function
    .thumb_func
mc_mcrs_handle_cmd:
    movs    r0, #0
    bx      lr
    .size mc_mcrs_handle_cmd, . - mc_mcrs_handle_cmd

    .weak mc_timesync_rx_packet
    .type mc_timesync_rx_packet, %function
    .thumb_func
mc_timesync_rx_packet:
    movs    r0, #0
    bx      lr

    .weak mc_timesync_build_req
    .type mc_timesync_build_req, %function
    .thumb_func
mc_timesync_build_req:
    movs    r0, #0
    bx      lr

    .weak mc_timesync_note_set
    .type mc_timesync_note_set, %function
    .thumb_func
mc_timesync_note_set:
    bx      lr

    .weak mc_timesync_get_mode
    .type mc_timesync_get_mode, %function
    .thumb_func
mc_timesync_get_mode:
    movs    r0, #TIME_MODE_LISTEN
    bx      lr

    .weak mc_timesync_set_mode
    .type mc_timesync_set_mode, %function
    .thumb_func
mc_timesync_set_mode:
    bx      lr

    .weak mc_timesync_get_clock_state
    .type mc_timesync_get_clock_state, %function
    .thumb_func
mc_timesync_get_clock_state:
    movs    r0, #TIME_CLOCK_UNKNOWN
    bx      lr

    .weak mc_timesync_set_key
    .type mc_timesync_set_key, %function
    .thumb_func
mc_timesync_set_key:
    bx      lr

    .weak mc_timesync_learn_pub
    .type mc_timesync_learn_pub, %function
    .thumb_func
mc_timesync_learn_pub:
    bx      lr

    .section .rodata
    .align 2
.Ls_cmp_build:  .asciz "2026-12-04"
#if defined(TARGET_BOARD_PROMICRO)
.Ls_cmp_mfr:    .asciz "ProMicro (MeshCore ASM)"
#elif defined(TARGET_BOARD_T_ECHO)
.Ls_cmp_mfr:    .asciz "T-Echo (MeshCore ASM)"
#elif defined(TARGET_BOARD_T096)
.Ls_cmp_mfr:    .asciz "Heltec-T096 (MeshCore ASM)"
#elif defined(TARGET_BOARD_T114)
.Ls_cmp_mfr:    .asciz "Heltec-T114 (MeshCore ASM)"
#elif defined(TARGET_BOARD_MESH_POCKET)
.Ls_cmp_mfr:    .asciz "MeshPocket (MeshCore ASM)"
#else
.Ls_cmp_mfr:    .asciz "MeshCore ASM"
#endif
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
.Lk_pin:        .asciz "pin="
.Lk_hash_mode:  .asciz "hash_mode="
.Lk_defs_nm:    .asciz "defs_nm="
.Lk_defs_key:   .asciz "defs_key="
.Lk_ota_root:   .asciz "ota_root="
.Lk_ota_owner:  .asciz "ota_owner="
.Lk_tz_off:     .asciz "tz_offset="
.Lk_show_clk:   .asciz "ui_show_clock="
.Lk_time_sync:  .asciz "time_sync="
.Lk_time_key:   .asciz "time_key="
.Ls_custom_vars:.asciz "gps:0,screen:manual,led:1,time_sync:"
.Ls_cv_ts_pfx:  .asciz "time_sync:"
.Ls_tsm_off:    .asciz "off"
.Ls_tsm_listen: .asciz "listen"
.Ls_tsm_auto:   .asciz "auto"
.Ls_ccli_tsync: .asciz "time sync"
.Ls_ccli_asking:.asciz "OK - asking gateway"
.Ls_ccli_nogw:  .asciz "Error: no gateway heard yet"
.Ls_ccli_gts:   .asciz "get time.sync"
.Ls_ccli_sts:   .asciz "set time.sync "
.Ls_ccli_gtst:  .asciz "get time.status"
.Ls_ccli_unk:   .asciz "unknown "
.Ls_ccli_trst:  .asciz "trusted "
.Ls_ccli_appx:  .asciz "approximate "
.Ls_ccli_gsclk: .asciz "get ui.show_clock"
.Ls_ccli_ssclk: .asciz "set ui.show_clock "
.Ls_ccli_now:   .asciz "> now "
.Ls_ccli_stz:   .asciz "set tz.offset "
