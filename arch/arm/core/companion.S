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
#include "proto_consts.inc"
#include "ui_consts.inc"
    .equ RESP_CODE_STATS_V14,          24
    .equ RESP_CODE_AUTOADD_CFG,        25
    .equ RESP_CODE_REPEAT_FREQ,        26
    .equ PUSH_CODE_TELEM_RESP,         0x8B


    .equ COMP_MAX_CONTACTS,            128

    .equ COMP_MSGQ_SLOTS,              32
    .equ COMP_CONN_STRIDE,             36   /* +0 pub32, +32 last_act(4) */

    .section .bss.comp_core, "aw", %nobits
    .balign 4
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

    .section .bss.comp_contacts, "aw", %nobits
    .balign 4
    .global g_comp_contact_cnt
g_comp_contact_cnt:     .word 0
    .global g_comp_contact_iter
g_comp_contact_iter:    .word 0             /* 0 = inactive; >0 = (idx + 1) */
g_comp_contact_since:   .word 0
g_comp_contact_max_ts:  .word 0
    .global g_comp_contacts
g_comp_contacts:        .space (COMP_MAX_CONTACTS * COMP_CONT_STRIDE)

    .section .bss.comp_msgq, "aw", %nobits
    .balign 4
g_msgq_head:            .word 0
    .global g_msgq_count
g_msgq_count:           .word 0
g_msgq_slots:           .space (COMP_MSGQ_SLOTS * COMP_MSGQ_STRIDE)

    .global g_comp_tx_pkt
g_comp_tx_pkt:          .space PKT_STRUCT_SIZE

    .section .bss.comp_ui, "aw", %nobits
    .balign 4
    .global g_ui_msg_count
g_ui_msg_count:         .word 0
    .global g_ui_msg_ring
g_ui_msg_ring:          .space (UI_MSG_RING_SLOTS * UI_MSG_SLOT_STRIDE)
    .global g_last_msg_from
g_last_msg_from:        .space 32
    .global g_last_msg_text
g_last_msg_text:        .space 68
    .global g_last_msg_ts
g_last_msg_ts:          .word 0

    .section .bss.comp_state, "aw", %nobits
    .balign 4
g_comp_last_unique_ts:  .word 0
g_comp_rx_delay_ms:     .word 0
g_comp_airtime_milli:   .word 0
g_comp_pending_login:   .word 0
g_comp_pending_status:  .word 0
g_comp_pending_telem:   .word 0
g_comp_pending_disc:    .word 0
g_comp_pending_req:     .word 0
g_comp_conn_cnt:        .word 0
g_comp_conns:           .space (COMP_MAX_CONNS * COMP_CONN_STRIDE)
g_comp_adv_path_cnt:    .word 0
g_comp_adv_paths:       .space (COMP_MAX_ADV_PATHS * COMP_ADV_PATH_STRIDE)
g_comp_blob_cnt:        .word 0
g_comp_blobs:           .space (COMP_MAX_BLOBS * COMP_BLOB_STRIDE)
g_comp_sign_len:        .word 0
g_comp_sign_buf:        .space COMP_MAX_SIGN_LEN
g_comp_fg_state:        .space 912
g_comp_sign_active:     .byte 0
g_comp_manual_add:      .byte 0
    .section .data.comp_defaults, "aw", %progbits
g_comp_telem_modes:     .byte 0x02
g_comp_led_en:          .byte 1
g_comp_buzzer_en:       .byte 1
    .global g_comp_screen_mode
g_comp_screen_mode:     .byte 0
g_comp_autoadd_hops:    .byte 64
    .section .bss.comp_state, "aw", %nobits
    .global g_comp_screen_dirty
g_comp_screen_dirty:    .byte 0
g_comp_loc_policy:      .byte 0
g_comp_multi_acks:      .byte 0
g_comp_fg_en:           .byte 0
    .global g_comp_gps_en
g_comp_gps_en:          .byte 0
g_comp_fw_auto:         .byte 0
g_comp_fw_chan:         .byte 0
    .global g_ui_ota_chk
g_ui_ota_chk:           .byte 0
    .global g_ui_adv_feedback
g_ui_adv_feedback:      .byte 0

    .balign 4
g_ota_chk_ctx:          .space 64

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

/* Helper: monotonic unique timestamp u32 _cmp_unique_ts(const NodeState *node) */
    .type _cmp_unique_ts, %function
    .thumb_func
_cmp_unique_ts:
    ldr     r0, [r0, #NODE_OFF_RTC_SEC]
    ldr     r1, =g_comp_last_unique_ts
    ldr     r2, [r1]
    cmp     r0, r2
    it      ls
    addls   r0, r2, #1
    str     r0, [r1]
    bx      lr

/* Helper: validate encoded path_len (r0) -> r0 = path_bytes (0..64), r1 = valid (1/0) */
    .type _cmp_path_bytes, %function
    .thumb_func
_cmp_path_bytes:
    lsrs    r1, r0, #6
    cmp     r1, #3
    beq     1f
    adds    r1, r1, #1
    and     r2, r0, #MC_PATH_HASH_COUNT_MASK
    mul     r0, r1, r2
    cmp     r0, #MC_MAX_PATH_SIZE
    bhi     1f
    movs    r1, #1
    bx      lr
1:  movs    r0, #0
    movs    r1, #0
    bx      lr

/* Helper: clear pending request tags */
    .type _cmp_clear_pending_reqs, %function
    .thumb_func
_cmp_clear_pending_reqs:
    movs    r0, #0
    ldr     r1, =g_comp_pending_login;  str r0, [r1]
    ldr     r1, =g_comp_pending_status; str r0, [r1]
    ldr     r1, =g_comp_pending_telem;  str r0, [r1]
    ldr     r1, =g_comp_pending_disc;   str r0, [r1]
    ldr     r1, =g_comp_pending_req;    str r0, [r1]
    bx      lr

/* Helper: format "#XXXX" from 2-byte prefix r0 into dst32 r1 */
    .type _cmp_fmt_short_hex, %function
    .thumb_func
_cmp_fmt_short_hex:
    push    {r4-r5, lr}
    ldr     r4, =.Ls_hex_upper
    movs    r2, #'#'; strb r2, [r1, #0]
    ldrb    r2, [r0, #0]
    lsrs    r3, r2, #4; ldrb r3, [r4, r3]; strb r3, [r1, #1]
    ands    r2, r2, #15; ldrb r3, [r4, r2]; strb r3, [r1, #2]
    ldrb    r2, [r0, #1]
    lsrs    r3, r2, #4; ldrb r3, [r4, r3]; strb r3, [r1, #3]
    ands    r2, r2, #15; ldrb r3, [r4, r2]; strb r3, [r1, #4]
    movs    r2, #0; strb r2, [r1, #5]
    pop     {r4-r5, pc}

/* void mc_companion_record_ui_msg(u32 ts_sec, const u8 *from, const u8 *text, u32 text_len)
 * Records ONLY real human chat messages (GRP_TXT plain & TXT_MSG plain/signed) into
 * g_ui_msg_ring[4] (104B stride: +0 ts, +4 from[32], +36 text[68]), g_ui_msg_count, and g_last_msg_*. */
    .global mc_companion_record_ui_msg
    .type mc_companion_record_ui_msg, %function
    .thumb_func
mc_companion_record_ui_msg:
    push    {r4-r8, lr}
    mov     r4, r0                  /* ts_sec */
    mov     r5, r1                  /* from */
    mov     r6, r2                  /* text */
    mov     r7, r3                  /* text_len */

    ldr     r0, =g_last_msg_ts
    str     r4, [r0]

    ldr     r0, =g_ui_msg_count
    ldr     r1, [r0]
    and     r2, r1, #(UI_MSG_RING_SLOTS - 1)
    movs    r3, #UI_MSG_SLOT_STRIDE
    ldr     r8, =g_ui_msg_ring
    mla     r8, r2, r3, r8          /* r8 = ring slot */

    /* Zero 104B slot first */
    movs    r2, #0
    movs    r3, #0
1:  str     r2, [r8, r3]
    adds    r3, r3, #4
    cmp     r3, #UI_MSG_SLOT_STRIDE
    blo     1b

    str     r4, [r8, #0]            /* slot.ts_sec */

    /* Copy from[0..31) to slot+4 and g_last_msg_from */
    ldr     r4, =g_last_msg_from
    movs    r2, #0
2:  cmp     r2, #31
    bhs     3f
    cmp     r5, #0
    beq     3f
    ldrb    r3, [r5, r2]
    cbz     r3, 3f
    strb    r3, [r4, r2]
    adds    r12, r8, #4
    strb    r3, [r12, r2]
    adds    r2, r2, #1
    b       2b
3:  movs    r3, #0
    strb    r3, [r4, r2]
    adds    r12, r8, #4
    strb    r3, [r12, r2]

    /* Copy text[0..text_len) up to NUL: max 63 to g_last_msg_text, max 67 to slot+36 */
    ldr     r4, =g_last_msg_text
    movs    r2, #0
4:  cmp     r2, r7
    bhs     5f
    cmp     r2, #67
    bhs     5f
    ldrb    r3, [r6, r2]
    cbz     r3, 5f
    adds    r12, r8, #36
    strb    r3, [r12, r2]
    cmp     r2, #63
    it      lo
    strblo  r3, [r4, r2]
    adds    r2, r2, #1
    b       4b
5:  movs    r3, #0
    adds    r12, r8, #36
    strb    r3, [r12, r2]
    cmp     r2, #63
    ite     lo
    strblo  r3, [r4, r2]
    strbhs  r3, [r4, #63]

    /* Publish new count AFTER slot is populated */
    adds    r1, r1, #1
    str     r1, [r0]
    pop     {r4-r8, pc}
    .size mc_companion_record_ui_msg, . - mc_companion_record_ui_msg
    .ltorg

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
    .global mc_companion_apply_flood_scope
    .type mc_companion_apply_flood_scope, %function
    .thumb_func
mc_companion_apply_flood_scope:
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
 * Contact Lookup, Routing, Blob & Connection Helpers
 * ---------------------------------------------------------------------------- */

/* i32 _comp_lookup_peer_slot(const NodeState *node, const u8 *pfx, u32 pfx_len,
 *                            u8 *out_pub32, u8 *out_name32, u8 **out_slot_ptr)
 * Searches g_comp_contacts first (sets *out_slot_ptr = slot, returns 1),
 * then node->neighbors (*out_slot_ptr = 0, returns 2). Returns 0 if not found.
 */
    .type _comp_lookup_peer_slot, %function
    .thumb_func
_comp_lookup_peer_slot:
    push    {r4-r11, lr}            /* 36 bytes -> out_name32=[sp,#36], out_slot_ptr=[sp,#40] */
    mov     r4, r0                  /* node */
    mov     r5, r1                  /* pfx */
    mov     r6, r2                  /* pfx_len */
    mov     r7, r3                  /* out_pub32 */
    ldr     r8, [sp, #36]           /* out_name32 */
    ldr     r11, [sp, #40]          /* out_slot_ptr */
    cmp     r11, #0
    it      ne
    movne   r0, #0
    it      ne
    strne   r0, [r11]

    /* 1. Search g_comp_contacts[0..cnt-1] */
    ldr     r9, =g_comp_contact_cnt
    ldr     r9, [r9]
    ldr     r10, =g_comp_contacts
    movs    r3, #0
.Lclps_c_loop:
    cmp     r3, r9
    bhs     .Lclps_try_nbr
    movs    r2, #0
1:  cmp     r2, r6
    bhs     .Lclps_c_hit
    ldrb    r0, [r10, r2]
    ldrb    r1, [r5, r2]
    cmp     r0, r1
    bne     .Lclps_c_next
    adds    r2, r2, #1
    b       1b
.Lclps_c_hit:
    cmp     r11, #0
    it      ne
    strne   r10, [r11]
    movs    r2, #0
2:  ldrb    r0, [r10, r2]
    strb    r0, [r7, r2]
    adds    r2, r2, #1
    cmp     r2, #32
    blo     2b
    cmp     r8, #0
    beq     .Lclps_ret1
    adds    r1, r10, #32
    ldrb    r0, [r1, #0]
    cmp     r0, #0
    beq     .Lclps_fmt_hex
    movs    r2, #0
3:  ldrb    r0, [r1, r2]
    strb    r0, [r8, r2]
    adds    r2, r2, #1
    cmp     r2, #32
    blo     3b
    b       .Lclps_ret1
.Lclps_c_next:
    add     r10, r10, #COMP_CONT_STRIDE
    adds    r3, r3, #1
    b       .Lclps_c_loop

.Lclps_try_nbr:
    /* 2. Search node->neighbors[0..neighbor_count-1] */
    ldr     r9, [r4, #NODE_OFF_NEIGHBOR_COUNT]
    cmp     r9, #NEIGHBOR_MAX
    it      hi
    movhi   r9, #NEIGHBOR_MAX
    add     r10, r4, #NODE_OFF_NEIGHBORS
    movs    r3, #0
.Lclps_n_loop:
    cmp     r3, r9
    bhs     .Lclps_miss
    movs    r2, #0
1:  cmp     r2, r6
    bhs     .Lclps_n_hit
    ldrb    r0, [r10, r2]
    ldrb    r1, [r5, r2]
    cmp     r0, r1
    bne     .Lclps_n_next
    adds    r2, r2, #1
    b       1b
.Lclps_n_hit:
    movs    r2, #0
2:  ldrb    r0, [r10, r2]
    strb    r0, [r7, r2]
    adds    r2, r2, #1
    cmp     r2, #32
    blo     2b
    cmp     r8, #0
    beq     .Lclps_ret2
    mov     r0, r7
    mov     r1, r8
    bl      _cmp_fmt_short_hex
    b       .Lclps_ret2
.Lclps_n_next:
    add     r10, r10, #NEIGHBOR_STRIDE
    adds    r3, r3, #1
    b       .Lclps_n_loop

.Lclps_fmt_hex:
    mov     r0, r7
    mov     r1, r8
    bl      _cmp_fmt_short_hex
.Lclps_ret1:
    movs    r0, #1
    pop     {r4-r11, pc}
.Lclps_ret2:
    movs    r0, #2
    pop     {r4-r11, pc}
.Lclps_miss:
    movs    r0, #0
    pop     {r4-r11, pc}

/* Legacy 5-arg wrapper _comp_lookup_peer */
    .type _comp_lookup_peer, %function
    .thumb_func
_comp_lookup_peer:
    push    {r4, lr}
    sub     sp, sp, #8
    ldr     r4, [sp, #16]
    str     r4, [sp, #0]
    movs    r4, #0
    str     r4, [sp, #4]
    bl      _comp_lookup_peer_slot
    cmp     r0, #0
    it      ne
    movne   r0, #1
    add     sp, sp, #8
    pop     {r4, pc}

/* Route g_comp_tx_pkt (already populated with payload_type<<2 in header & payload) to contact:
 * u32 _cmp_route_to_contact(NodeState *node, Packet *pkt, const u8 *slot_or_null)
 * Returns sent_flag: 0 = DIRECT (slot != NULL && valid out_path_len != 0xFF), 1 = FLOOD.
 * Marks packet seen in node->seen and sets NODE_FLAG_TX_PENDING. */
    .type _cmp_route_to_contact, %function
    .thumb_func
_cmp_route_to_contact:
    push    {r4-r7, lr}
    sub     sp, sp, #4
    mov     r4, r0                  /* node */
    mov     r5, r1                  /* pkt */
    mov     r6, r2                  /* slot */

    cmp     r6, #0
    beq     .Lcrtc_flood
    ldrb    r7, [r6, #66]           /* out_path_len */
    cmp     r7, #OUT_PATH_UNKNOWN
    beq     .Lcrtc_flood
    mov     r0, r7
    bl      _cmp_path_bytes         /* r0 = bytes, r1 = valid */
    cmp     r1, #0
    beq     .Lcrtc_flood

    /* Direct route along slot->out_path[0..r0] */
    ldrb    r1, [r5, #PKT_OFF_HEADER]
    bic     r1, r1, #MC_PH_ROUTE_MASK
    orr     r1, r1, #MC_ROUTE_DIRECT
    strb    r1, [r5, #PKT_OFF_HEADER]
    strb    r7, [r5, #PKT_OFF_PATH_LEN]
    movs    r1, #0
1:  cmp     r1, r0
    bhs     2f
    adds    r2, r6, #68
    ldrb    r2, [r2, r1]
    adds    r3, r5, #PKT_OFF_PATH
    strb    r2, [r3, r1]
    adds    r1, r1, #1
    b       1b
2:  movs    r7, #0                  /* sent_flag = 0 (Sent::Direct) */
    b       .Lcrtc_mark

.Lcrtc_flood:
    ldrb    r1, [r5, #PKT_OFF_HEADER]
    bic     r1, r1, #MC_PH_ROUTE_MASK
    orr     r1, r1, #MC_ROUTE_FLOOD
    strb    r1, [r5, #PKT_OFF_HEADER]
    movs    r1, #0
    strb    r1, [r5, #PKT_OFF_PATH_LEN]
    mov     r0, r5
    bl      _cmp_apply_flood_scope
    movs    r7, #1                  /* sent_flag = 1 (Sent::Flood) */

.Lcrtc_mark:
    mov     r0, r4
    mov     r1, r5
    bl      _cmp_mark_own_pkt
    ldrh    r0, [r4, #NODE_OFF_FLAGS]
    orr     r0, r0, #NODE_FLAG_TX_PENDING
    strh    r0, [r4, #NODE_OFF_FLAGS]
    mov     r0, r7
    add     sp, sp, #4
    pop     {r4-r7, pc}

/* Store raw flood advert blob: void _cmp_blob_put(const u8 *pub32, const u8 *raw, u32 len) */
    .type _cmp_blob_put, %function
    .thumb_func
_cmp_blob_put:
    push    {r4-r7, lr}
    cmp     r2, #0
    beq     .Lcbp_done
    cmp     r2, #226
    it      hi
    movhi   r2, #226
    ldr     r3, =g_comp_blob_cnt
    ldr     r4, [r3]
    ldr     r5, =g_comp_blobs
    movs    r6, #0
.Lcbp_scan:
    cmp     r6, r4
    bhs     .Lcbp_add
    movs    r7, #0
1:  ldrb    r12, [r5, r7]
    push    {r2}
    ldrb    r2, [r0, r7]
    cmp     r12, r2
    pop     {r2}
    bne     .Lcbp_next
    adds    r7, r7, #1
    cmp     r7, #32
    blo     1b
    b       .Lcbp_write
.Lcbp_next:
    add     r5, r5, #COMP_BLOB_STRIDE
    adds    r6, r6, #1
    b       .Lcbp_scan
.Lcbp_add:
    cmp     r4, #COMP_MAX_BLOBS
    bhs     .Lcbp_ovw0
    adds    r6, r4, #1
    str     r6, [r3]
    b       .Lcbp_cp_key
.Lcbp_ovw0:
    ldr     r5, =g_comp_blobs
.Lcbp_cp_key:
    movs    r7, #0
2:  ldrb    r12, [r0, r7]
    strb    r12, [r5, r7]
    adds    r7, r7, #1
    cmp     r7, #32
    blo     2b
.Lcbp_write:
    strh    r2, [r5, #32]
    adds    r5, r5, #34
    movs    r7, #0
3:  cmp     r7, r2
    bhs     .Lcbp_done
    ldrb    r12, [r1, r7]
    strb    r12, [r5, r7]
    adds    r7, r7, #1
    b       3b
.Lcbp_done:
    pop     {r4-r7, pc}

/* Lookup raw advert blob: u32 _cmp_blob_get(const u8 *pub32, const u8 **out_ptr) -> len (0 if none) */
    .type _cmp_blob_get, %function
    .thumb_func
_cmp_blob_get:
    push    {r4-r6, lr}
    ldr     r2, =g_comp_blob_cnt
    ldr     r2, [r2]
    ldr     r3, =g_comp_blobs
    movs    r4, #0
.Lcbg_scan:
    cmp     r4, r2
    bhs     .Lcbg_miss
    movs    r5, #0
1:  ldrb    r6, [r3, r5]
    ldrb    r12, [r0, r5]
    cmp     r6, r12
    bne     .Lcbg_next
    adds    r5, r5, #1
    cmp     r5, #32
    blo     1b
    ldrh    r0, [r3, #32]
    adds    r3, r3, #34
    str     r3, [r1]
    pop     {r4-r6, pc}
.Lcbg_next:
    add     r3, r3, #COMP_BLOB_STRIDE
    adds    r4, r4, #1
    b       .Lcbg_scan
.Lcbg_miss:
    movs    r0, #0
    pop     {r4-r6, pc}
    .ltorg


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
    cmp     r0, #CMD_SEND_CHANNEL_DATA
    beq     .Lcmd_send_chan_data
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
    cmp     r0, #CMD_SHARE_CONTACT
    beq     .Lcmd_share_contact
    cmp     r0, #CMD_IMPORT_CONTACT
    beq     .Lcmd_import_contact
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
    cmp     r0, #CMD_IMPORT_PRIVATE_KEY
    beq     .Lcmd_import_prv
    cmp     r0, #CMD_SEND_RAW_DATA
    beq     .Lcmd_send_raw_data
    cmp     r0, #CMD_SEND_LOGIN
    beq     .Lcmd_send_login
    cmp     r0, #CMD_SEND_STATUS_REQ
    beq     .Lcmd_send_status_req
    cmp     r0, #CMD_HAS_CONNECTION
    beq     .Lcmd_has_conn
    cmp     r0, #CMD_LOGOUT
    beq     .Lcmd_logout
    cmp     r0, #CMD_GET_CHANNEL
    beq     .Lcmd_get_channel
    cmp     r0, #CMD_SET_CHANNEL
    beq     .Lcmd_set_channel
    cmp     r0, #CMD_SIGN_START
    beq     .Lcmd_sign_start
    cmp     r0, #CMD_SIGN_DATA
    beq     .Lcmd_sign_data
    cmp     r0, #CMD_SIGN_FINISH
    beq     .Lcmd_sign_finish
    cmp     r0, #CMD_SEND_TRACE_PATH
    beq     .Lcmd_send_trace
    cmp     r0, #CMD_SET_OTHER_PARAMS
    beq     .Lcmd_set_other_params
    cmp     r0, #CMD_SET_TUNING_PARAMS
    beq     .Lcmd_set_tuning
    cmp     r0, #CMD_RESET_PATH
    beq     .Lcmd_reset_path
    cmp     r0, #CMD_SET_DEVICE_PIN
    beq     .Lcmd_set_pin
    cmp     r0, #CMD_GET_CUSTOM_VARS
    beq     .Lcmd_get_custom_vars
    cmp     r0, #CMD_SET_CUSTOM_VAR
    beq     .Lcmd_set_custom_var
    cmp     r0, #CMD_GET_TUNING_PARAMS
    beq     .Lcmd_get_tuning
    cmp     r0, #CMD_SEND_BINARY_REQ
    beq     .Lcmd_send_bin_req
    cmp     r0, #CMD_FACTORY_RESET
    beq     .Lcmd_factory_reset
    cmp     r0, #CMD_SEND_PATH_DISCOVERY_REQ
    beq     .Lcmd_send_path_disc
    cmp     r0, #CMD_SET_FLOOD_SCOPE_KEY
    beq     .Lcmd_set_scope_key
    cmp     r0, #CMD_SEND_CONTROL_DATA
    beq     .Lcmd_send_ctrl_data
    cmp     r0, #CMD_GET_STATS
    beq     .Lcmd_get_stats
    cmp     r0, #CMD_SEND_ANON_REQ
    beq     .Lcmd_send_anon_req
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
    beq     .Lcmd_get_adv_path
    cmp     r0, #CMD_SEND_RAW_PACKET
    beq     .Lcmd_send_raw_pkt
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
    ldr     r1, =g_comp_multi_acks;  ldrb r0, [r1]; bl _cmp_put8
    ldr     r1, =g_comp_loc_policy;  ldrb r0, [r1]; bl _cmp_put8
    ldr     r1, =g_comp_telem_modes; ldrb r0, [r1]; bl _cmp_put8
    ldr     r1, =g_comp_manual_add;  ldrb r0, [r1]; bl _cmp_put8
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
    .ltorg

/* --- CMD_SEND_CHANNEL_DATA (62): [62, idx, path_len, opt path..., dt_le16, payload...] --- */
.Lcmd_send_chan_data:
    cmp     r6, #5                  /* min: [62, idx, 0xFF, dt_lo, dt_hi] */
    blo     .Lcmp_err_illegal
    ldrb    r1, [r5, #1]            /* chan_idx */
    ldrb    r2, [r5, #2]            /* path_len */
    movs    r3, #0                  /* path_bytes = 0 */
    cmp     r2, #OUT_PATH_UNKNOWN
    beq     .Lscd_plen_ok
    mov     r0, r2
    push    {r1, r2}
    bl      _cmp_path_bytes         /* r0 = path_bytes, r1 = valid */
    mov     r3, r0
    mov     r12, r1
    pop     {r1, r2}
    cmp     r12, #0
    beq     .Lcmp_err_illegal
.Lscd_plen_ok:
    adds    r12, r3, #5             /* 3 + path_bytes + 2 (data_type) */
    cmp     r6, r12
    blo     .Lcmp_err_illegal

    /* Read data_type_le16 at r5 + 3 + path_bytes; 0 is reserved -> ILLEGAL_ARG */
    adds    r0, r5, #3
    add     r0, r0, r3
    ldrb    r12, [r0, #0]
    push    {r1, r2, r3}
    ldrb    r1, [r0, #1]
    orr     r12, r12, r1, lsl #8
    pop     {r1, r2, r3}
    cmp     r12, #0
    beq     .Lcmp_err_illegal

    /* Check payload_len <= MAX_GROUP_DATA_LENGTH (165) */
    adds    r0, r3, #5
    subs    r0, r6, r0              /* r0 = payload_len */
    cmp     r0, #MAX_GROUP_DATA_LENGTH
    bhi     .Lcmp_err_illegal

    /* Check channel idx & slot->used */
    cmp     r1, #COMP_MAX_CHANNELS
    bhs     .Lcmp_err_notfound
    push    {r0, r2, r3, r12}
    ldr     r2, =g_comp_channels
    movs    r3, #COMP_CHAN_STRIDE
    mla     r2, r1, r3, r2          /* r2 = slot */
    ldrb    r1, [r2, #0]
    cmp     r1, #0
    bne     .Lscd_have_ch
    pop     {r0, r2, r3, r12}
    b       .Lcmp_err_notfound

.Lscd_have_ch:
    /* Stack: [r0=pay_len, r2_orig=path_len, r3_orig=path_bytes, r12=data_type]; r2 = ch_slot */
    mov     r1, r2                  /* r1 = ch_slot */
    pop     {r0, r2, r3, r12}
    /* Allocate 184B plaintext scratch on stack: [dt_lo, dt_hi, pay_len_u8, payload...] */
    sub     sp, sp, #184
    str     r1, [sp, #172]          /* ch_slot */
    str     r2, [sp, #176]          /* path_len */
    str     r3, [sp, #180]          /* path_bytes */

    strb    r12, [sp, #0]
    lsr     r1, r12, #8
    strb    r1, [sp, #1]
    strb    r0, [sp, #2]

    adds    r1, r5, #5
    add     r1, r1, r3              /* payload src */
    movs    r2, #0
1:  cmp     r2, r0
    bhs     2f
    ldrb    r12, [r1, r2]
    adds    r3, r2, #3
    strb    r12, [sp, r3]
    adds    r2, r2, #1
    b       1b
2:  adds    r3, r0, #3              /* plain_len = 3 + payload_len */

    ldr     r1, [sp, #172]          /* ch_slot */
    ldr     r6, =g_comp_tx_pkt
    movs    r0, #0
    str     r0, [r6, #0]
    str     r0, [r6, #4]
    str     r0, [r6, #8]
    ldrb    r0, [r1, #1]            /* ch.hash */
    strb    r0, [r6, #PKT_OFF_PAYLOAD]

    adds    r0, r1, #36             /* ch.secret */
    add     r1, r6, #(PKT_OFF_PAYLOAD + 1)
    mov     r2, sp
    bl      mc_encrypt_then_mac
    adds    r0, r0, #1
    strh    r0, [r6, #PKT_OFF_PAYLOAD_LEN]

    ldr     r2, [sp, #176]          /* path_len */
    ldr     r3, [sp, #180]          /* path_bytes */
    add     sp, sp, #184

    cmp     r2, #OUT_PATH_UNKNOWN
    beq     .Lscd_flood
    movs    r0, #((MC_PT_GRP_DATA << 2) | MC_ROUTE_DIRECT)
    strb    r0, [r6, #PKT_OFF_HEADER]
    strb    r2, [r6, #PKT_OFF_PATH_LEN]
    movs    r0, #0
3:  cmp     r0, r3
    bhs     .Lscd_mark
    adds    r1, r5, #3
    ldrb    r1, [r1, r0]
    adds    r2, r6, #PKT_OFF_PATH
    strb    r1, [r2, r0]
    adds    r0, r0, #1
    b       3b

.Lscd_flood:
    movs    r0, #((MC_PT_GRP_DATA << 2) | MC_ROUTE_FLOOD)
    strb    r0, [r6, #PKT_OFF_HEADER]
    movs    r0, #0
    strb    r0, [r6, #PKT_OFF_PATH_LEN]
    mov     r0, r6
    bl      _cmp_apply_flood_scope

.Lscd_mark:
    mov     r0, r4
    mov     r1, r6
    bl      _cmp_mark_own_pkt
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
    /* Stack scratch (304B, 8B aligned):
     *   sp+0..7     arg5/arg6
     *   sp+8..39    peer_pub32
     *   sp+40..71   secret32
     *   sp+72..103  sha_out32
     *   sp+104..287 temp[184]
     *   sp+288      u32 temp_len
     *   sp+292      u32 contact_slot_ptr
     *   sp+296      u32 expected_ack
     */
    sub     sp, sp, #304
    movs    r0, #0
    str     r0, [sp, #0]            /* out_name32 = NULL */
    add     r0, sp, #292
    str     r0, [sp, #4]            /* &contact_slot_ptr */
    mov     r0, r4
    adds    r1, r5, #7              /* prefix6 */
    movs    r2, #6
    add     r3, sp, #8              /* peer_pub32 */
    bl      _comp_lookup_peer_slot
    cmp     r0, #0
    beq     .Lsnd_txt_nf

    /* Measure C-string length of text at r5[13..r6) and enforce MAX_TEXT_LEN = 160 (158 if plain & attempt>3) */
    movs    r3, #0
    movs    r1, #13
2:  cmp     r1, r6
    bhs     3f
    ldrb    r0, [r5, r1]
    cbz     r0, 3f
    adds    r3, r3, #1
    adds    r1, r1, #1
    b       2b
3:  cmp     r3, #160
    bhi     .Lsnd_txt_full
    ldrb    r0, [r5, #1]            /* txt_type */
    cmp     r0, #0
    bne     4f
    ldrb    r1, [r5, #2]            /* attempt */
    cmp     r1, #3
    bls     4f
    cmp     r3, #158
    bhi     .Lsnd_txt_full
4:  str     r3, [sp, #288]          /* text_len */

    /* Derive ECDH shared secret: mc_ed25519_key_exchange(node->prv64, peer_pub32, secret32) */
    add     r0, r4, #NODE_OFF_PRV_KEY
    add     r1, sp, #8
    add     r2, sp, #40
    bl      mc_ed25519_key_exchange
    cmp     r0, #0
    beq     .Lsnd_txt_full

    /* Timestamp: for txt_type == 0 use frame ts (or rtc_sec if 0); for CLI_DATA/CLI_COMMAND use _cmp_unique_ts! */
    ldrb    r0, [r5, #1]
    cmp     r0, #0
    bne     .Lsnd_txt_uniq_ts
    adds    r0, r5, #3
    bl      _cmp_get_u32
    cbnz    r0, .Lsnd_txt_have_ts
    ldr     r0, [r4, #NODE_OFF_RTC_SEC]
    b       .Lsnd_txt_have_ts
.Lsnd_txt_uniq_ts:
    mov     r0, r4
    bl      _cmp_unique_ts
.Lsnd_txt_have_ts:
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

    ldr     r3, [sp, #288]          /* text_len */
    movs    r1, #0
5:  cmp     r1, r3
    bhs     6f
    adds    r0, r5, #13
    ldrb    r0, [r0, r1]
    adds    r12, r1, #5
    strb    r0, [r2, r12]
    adds    r1, r1, #1
    b       5b
6:  adds    r3, r3, #5              /* base temp_len = 5 + text_len */
    str     r3, [sp, #288]

    /* Compute expected ACK = SHA256(temp[0..5+text_len] || self_pub[0..32])[0..3] if txt_type == 0 */
    ldrb    r0, [r5, #1]
    cmp     r0, #0
    bne     .Lsnd_txt_noack

    sub     sp, sp, #112            /* 108B sha256 ctx + 4B pad */
    mov     r0, sp
    bl      mc_sha256_init
    mov     r0, sp
    add     r1, sp, #(112 + 104)
    ldr     r2, [sp, #(112 + 288)]
    bl      mc_sha256_update
    mov     r0, sp
    add     r1, r4, #NODE_OFF_PUB_KEY
    movs    r2, #32
    bl      mc_sha256_update
    mov     r0, sp
    add     r1, sp, #(112 + 72)     /* sha_out32 */
    bl      mc_sha256_final
    add     sp, sp, #112

    /* If attempt > 3 on TXT_TYPE_PLAIN, append [0, attempt] AFTER hashing (cmd.rs:909-912)! */
    ldrb    r1, [r5, #2]
    cmp     r1, #3
    bls     7f
    ldr     r3, [sp, #288]
    add     r2, sp, #104
    movs    r0, #0
    strb    r0, [r2, r3]
    adds    r3, r3, #1
    strb    r1, [r2, r3]
    adds    r3, r3, #1
    str     r3, [sp, #288]
7:
    add     r0, sp, #72
    bl      _cmp_get_u32
    str     r0, [sp, #296]          /* expected_ack */

    /* Record expected ACK in 32-slot table */
    mov     r1, r0
    movs    r0, #0
    ldr     r2, [r4, #NODE_OFF_UPTIME_MS]
    add     r3, sp, #8              /* peer_pub32 */
    bl      mc_ack_table_add
    b       .Lsnd_txt_enc

.Lsnd_txt_noack:
    movs    r0, #0
    str     r0, [sp, #296]

.Lsnd_txt_enc:
    ldr     r6, =g_comp_tx_pkt
    movs    r0, #0
    str     r0, [r6, #0]
    str     r0, [r6, #4]
    str     r0, [r6, #8]
    movs    r0, #(MC_PT_TXT_MSG << 2)
    strb    r0, [r6, #PKT_OFF_HEADER]

    ldrb    r0, [sp, #8]            /* dest_hash = peer_pub[0] */
    strb    r0, [r6, #(PKT_OFF_PAYLOAD + 0)]
    ldrb    r0, [r4, #NODE_OFF_PUB_KEY] /* src_hash = self_pub[0] */
    strb    r0, [r6, #(PKT_OFF_PAYLOAD + 1)]

    add     r0, sp, #40             /* secret32 */
    add     r1, r6, #(PKT_OFF_PAYLOAD + 2)
    add     r2, sp, #104            /* temp */
    ldr     r3, [sp, #288]          /* temp_len */
    bl      mc_encrypt_then_mac
    adds    r0, r0, #2
    strh    r0, [r6, #PKT_OFF_PAYLOAD_LEN]

    mov     r0, r4
    mov     r1, r6
    ldr     r2, [sp, #292]          /* contact_slot_ptr (NULL if neighbor) */
    bl      _cmp_route_to_contact   /* r0 = sent_flag (1=flood, 0=direct) */
    mov     r6, r0
    ldr     r5, [sp, #296]          /* expected_ack */
    add     sp, sp, #304

    /* Reply: [RESP_CODE_SENT (6), sent_flag (1=flood, 0=direct), expected_ack (4), est_timeout_ms (4)] */
    movs    r0, #RESP_CODE_SENT
    bl      _cmp_put8
    mov     r0, r6
    bl      _cmp_put8
    mov     r0, r5
    bl      _cmp_put32
    movw    r0, #5000
    bl      _cmp_put32
    b       .Lcmp_finish

.Lsnd_txt_nf:
    add     sp, sp, #304
    b       .Lcmp_err_notfound
.Lsnd_txt_full:
    add     sp, sp, #304
    b       .Lcmp_err_full
    .ltorg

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

/* --- CMD_SEND_SELF_ADVERT (7): [7, opt_is_flood] --- */
.Lcmd_send_advert:
    movs    r2, #0
    cmp     r6, #2
    blo     1f
    ldrb    r0, [r5, #1]
    cmp     r0, #1
    it      eq
    moveq   r2, #1
1:  push    {r2}
    mov     r0, r4
    ldr     r1, =g_comp_tx_pkt
    bl      mc_advert_build_packet
    pop     {r2}
    ldr     r1, =g_comp_tx_pkt
    cmp     r2, #0
    beq     .Lsadv_zero_hop
    movs    r0, #((MC_PT_ADVERT << 2) | MC_ROUTE_FLOOD)
    strb    r0, [r1, #PKT_OFF_HEADER]
    movs    r0, #0
    strb    r0, [r1, #PKT_OFF_PATH_LEN]
    mov     r0, r1
    bl      _cmp_apply_flood_scope
    b       .Lsadv_mark
.Lsadv_zero_hop:
    movs    r0, #((MC_PT_ADVERT << 2) | MC_ROUTE_DIRECT)
    strb    r0, [r1, #PKT_OFF_HEADER]
    movs    r0, #0
    strb    r0, [r1, #PKT_OFF_PATH_LEN]
    strh    r0, [r1, #PKT_OFF_TC0]
    strh    r0, [r1, #PKT_OFF_TC1]
.Lsadv_mark:
    mov     r0, r4
    ldr     r1, =g_comp_tx_pkt
    bl      _cmp_mark_own_pkt
    ldrh    r0, [r4, #NODE_OFF_FLAGS]
    orr     r0, r0, #NODE_FLAG_TX_PENDING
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

/* --- CMD_GET_CUSTOM_VARS (40) -> [21, "gps:X,screen:...,led:X,flood_guard:X,time_sync:<mode>"] --- */
.Lcmd_get_custom_vars:
    movs    r0, #RESP_CODE_CUSTOM_VARS
    bl      _cmp_put8
    ldr     r0, =.Ls_cv_gps
    movs    r1, #4
    bl      _cmp_put_bytes
    ldr     r0, =g_comp_gps_en; ldrb r0, [r0]; adds r0, r0, #'0'; bl _cmp_put8
    ldr     r0, =.Ls_cv_scr
    movs    r1, #8
    bl      _cmp_put_bytes
    ldr     r0, =g_comp_screen_mode; ldrb r0, [r0]
    cmp     r0, #0; beq .Lgcv_s_auto
    cmp     r0, #2; beq .Lgcv_s_off
    ldr     r0, =.Ls_cv_manual; movs r1, #6; bl _cmp_put_bytes; b .Lgcv_led
.Lgcv_s_auto:
    ldr     r0, =.Ls_tsm_auto; movs r1, #4; bl _cmp_put_bytes; b .Lgcv_led
.Lgcv_s_off:
    ldr     r0, =.Ls_tsm_off;  movs r1, #3; bl _cmp_put_bytes
.Lgcv_led:
    ldr     r0, =.Ls_cv_led; movs r1, #5; bl _cmp_put_bytes
    ldr     r0, =g_comp_led_en; ldrb r0, [r0]; adds r0, r0, #'0'; bl _cmp_put8
    ldr     r0, =.Ls_cv_fg;  movs r1, #13; bl _cmp_put_bytes
    ldr     r0, =g_comp_fg_en; ldrb r0, [r0]; adds r0, r0, #'0'; bl _cmp_put8
    ldr     r0, =.Ls_cv_ts;  movs r1, #11; bl _cmp_put_bytes
    bl      mc_timesync_get_mode
    cmp     r0, #TIME_MODE_OFF
    bne     1f
    ldr     r0, =.Ls_tsm_off; movs r1, #3; bl _cmp_put_bytes; b .Lcmp_finish
1:  cmp     r0, #TIME_MODE_AUTO
    bne     2f
    ldr     r0, =.Ls_tsm_auto; movs r1, #4; bl _cmp_put_bytes; b .Lcmp_finish
2:  ldr     r0, =.Ls_tsm_listen; movs r1, #6; bl _cmp_put_bytes
    b       .Lcmp_finish

/* --- CMD_SET_CUSTOM_VAR (41): [41, "key:val"] --- */
.Lcmd_set_custom_var:
    cmp     r6, #4
    blo     .Lcmp_err_illegal
    adds    r1, r5, #1              /* key start */
    subs    r2, r6, #1              /* total len */
    /* Find ':' separator */
    movs    r3, #0
1:  cmp     r3, r2
    bhs     .Lcmp_ok
    ldrb    r0, [r1, r3]
    cmp     r0, #':'
    beq     2f
    adds    r3, r3, #1
    b       1b
2:  /* r1 = key (len r3), val = r1 + r3 + 1 (len = r2 - r3 - 1) */
    adds    r12, r3, #1
    add     r0, r1, r12             /* val_ptr */
    subs    r2, r2, r12             /* val_len */
    /* Trim trailing NUL/spaces on val */
3:  cmp     r2, #0
    beq     4f
    subs    r12, r2, #1
    push    {r3}
    ldrb    r3, [r0, r12]
    cmp     r3, #0;   it ne; cmpne r3, #' '
    pop     {r3}
    bne     4f
    subs    r2, r2, #1
    b       3b
4:
    /* gps:0/1 */
    cmp     r3, #3
    bne     .Lscv_chk_led
    ldrb    r12, [r1, #0]; cmp r12, #'g'; bne .Lscv_chk_led
    ldrb    r12, [r1, #1]; cmp r12, #'p'; bne .Lscv_chk_led
    ldrb    r12, [r1, #2]; cmp r12, #'s'; bne .Lscv_chk_led
    movs    r3, #0
    cmp     r2, #0
    beq     5f
    ldrb    r12, [r0, #0]
    cmp     r12, #'1'; it eq; moveq r3, #1
5:  ldr     r1, =g_comp_gps_en; strb r3, [r1]
    b       .Lcmp_ok

.Lscv_chk_led:
    cmp     r3, #3
    bne     .Lscv_chk_scr
    ldrb    r12, [r1, #0]; cmp r12, #'l'; bne .Lscv_chk_scr
    ldrb    r12, [r1, #1]; cmp r12, #'e'; bne .Lscv_chk_scr
    ldrb    r12, [r1, #2]; cmp r12, #'d'; bne .Lscv_chk_scr
    cmp     r2, #0; beq .Lcmp_err_illegal
    ldrb    r12, [r0, #0]
    cmp     r12, #'1'; beq .Lscv_led1
    cmp     r12, #'0'; beq .Lscv_led0
    cmp     r12, #'o'; bne .Lcmp_err_illegal
    cmp     r2, #2;    blo .Lcmp_err_illegal
    ldrb    r12, [r0, #1]
    cmp     r12, #'n'; beq .Lscv_led1
    cmp     r12, #'f'; beq .Lscv_led0
    b       .Lcmp_err_illegal
.Lscv_led1:
    ldr     r1, =g_comp_led_en; movs r0, #1; strb r0, [r1]; b .Lcmp_ok
.Lscv_led0:
    ldr     r1, =g_comp_led_en; movs r0, #0; strb r0, [r1]; b .Lcmp_ok

.Lscv_chk_scr:
    cmp     r3, #6
    bne     .Lscv_chk_fg
    ldrb    r12, [r1, #0]; cmp r12, #'s'; bne .Lscv_chk_fg
    ldrb    r12, [r1, #1]; cmp r12, #'c'; bne .Lscv_chk_fg
    cmp     r2, #0; beq .Lcmp_err_illegal
    ldrb    r12, [r0, #0]
    cmp     r12, #'a'; beq .Lscv_scr0
    cmp     r12, #'1'; beq .Lscv_scr0
    cmp     r12, #'0'; beq .Lscv_scr2
    cmp     r12, #'m'; beq .Lscv_scr1
    cmp     r12, #'o'; bne .Lcmp_err_illegal
    cmp     r2, #2;    blo .Lcmp_err_illegal
    ldrb    r12, [r0, #1]
    cmp     r12, #'n'; beq .Lscv_scr0
    cmp     r12, #'f'; beq .Lscv_scr2
    b       .Lcmp_err_illegal
.Lscv_scr1:
    movs    r0, #1; b .Lscv_scr_store
.Lscv_scr0:
    movs    r0, #0; b .Lscv_scr_store
.Lscv_scr2:
    movs    r0, #2
.Lscv_scr_store:
    ldr     r1, =g_comp_screen_mode; strb r0, [r1]
    ldr     r1, =g_comp_screen_dirty; movs r0, #1; strb r0, [r1]
    b       .Lcmp_ok

.Lscv_chk_fg:
    cmp     r3, #11
    bne     .Lscv_chk_ts
    ldrb    r12, [r1, #0]; cmp r12, #'f'; bne .Lscv_chk_ts
    ldrb    r12, [r1, #6]; cmp r12, #'g'; bne .Lscv_chk_ts
    cmp     r2, #0; beq .Lcmp_err_illegal
    ldrb    r12, [r0, #0]
    cmp     r12, #'1'; beq .Lscv_fg1
    cmp     r12, #'0'; beq .Lscv_fg0
    cmp     r12, #'o'; bne .Lcmp_err_illegal
    cmp     r2, #2;    blo .Lcmp_err_illegal
    ldrb    r12, [r0, #1]
    cmp     r12, #'n'; beq .Lscv_fg1
    cmp     r12, #'f'; beq .Lscv_fg0
    b       .Lcmp_err_illegal
.Lscv_fg1:
    ldr     r1, =g_comp_fg_en; movs r0, #1; strb r0, [r1]; b .Lcmp_ok
.Lscv_fg0:
    ldr     r1, =g_comp_fg_en; movs r0, #0; strb r0, [r1]; b .Lcmp_ok

.Lscv_chk_ts:
    cmp     r3, #9
    bne     .Lcmp_ok
    ldrb    r12, [r1, #0]; cmp r12, #'t'; bne .Lcmp_ok
    ldrb    r12, [r1, #4]; cmp r12, #'_'; bne .Lcmp_ok
    mov     r1, r0                  /* val_ptr */
    cmp     r2, #3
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
5:  cmp     r2, #0
    beq     .Lcmp_err_illegal
    ldrb    r0, [r1, #0]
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
    movs    r0, #TIME_MODE_OFF;    bl mc_timesync_set_mode; b .Lcmp_ok
.Lcv_ts_auto:
    movs    r0, #TIME_MODE_AUTO;   bl mc_timesync_set_mode; b .Lcmp_ok
.Lcv_ts_listen:
    movs    r0, #TIME_MODE_LISTEN; bl mc_timesync_set_mode; b .Lcmp_ok
    .ltorg

/* --- CMD_SET_TUNING_PARAMS (21) & CMD_GET_TUNING_PARAMS (43) --- */
.Lcmd_set_tuning:
    cmp     r6, #9
    blo     .Lcmp_err_arg
    adds    r0, r5, #1; bl _cmp_get_u32
    ldr     r1, =g_comp_rx_delay_ms; str r0, [r1]
    adds    r0, r5, #5; bl _cmp_get_u32
    ldr     r1, =g_comp_airtime_milli; str r0, [r1]
    b       .Lcmp_ok

.Lcmd_get_tuning:
    movs    r0, #RESP_CODE_TUNING_PARAMS
    bl      _cmp_put8
    ldr     r0, =g_comp_rx_delay_ms;   ldr r0, [r0]; bl _cmp_put32
    ldr     r0, =g_comp_airtime_milli; ldr r0, [r0]; bl _cmp_put32
    b       .Lcmp_finish

/* --- CMD_SET_OTHER_PARAMS (38): [38, manual_add, opt telem, opt loc, opt multi_acks] --- */
.Lcmd_set_other_params:
    cmp     r6, #2
    blo     .Lcmp_err_arg
    ldrb    r0, [r5, #1]; ands r0, r0, #1
    ldr     r1, =g_comp_manual_add; strb r0, [r1]
    cmp     r6, #3; blo .Lcmp_ok
    ldrb    r0, [r5, #2]
    ldr     r1, =g_comp_telem_modes; strb r0, [r1]
    cmp     r6, #4; blo .Lcmp_ok
    ldrb    r0, [r5, #3]
    ldr     r1, =g_comp_loc_policy; strb r0, [r1]
    cmp     r6, #5; blo .Lcmp_ok
    ldrb    r0, [r5, #4]; ands r0, r0, #1
    ldr     r1, =g_comp_multi_acks; strb r0, [r1]
    b       .Lcmp_ok

/* --- CMD_GET_STATS (56): [56, type] -> [24, type, ...] --- */
.Lcmd_get_stats:
    cmp     r6, #2
    blo     .Lcmp_err_arg
    ldrb    r5, [r5, #1]
    cmp     r5, #2
    bhi     .Lcmp_err_illegal
    movs    r0, #RESP_CODE_STATS_V14
    bl      _cmp_put8
    mov     r0, r5
    bl      _cmp_put8
    cmp     r5, #0
    beq     .Lst_core
    cmp     r5, #1
    beq     .Lst_radio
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
    movw    r0, #0xFF90
    bl      _cmp_put16
    movs    r0, #0xAA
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
    .ltorg

/* --- CMD_SHARE_CONTACT (16): [16, pub32] -> re-flood stored raw advert --- */
.Lcmd_share_contact:
    cmp     r6, #33
    blo     .Lcmp_err_illegal
    sub     sp, sp, #8
    adds    r0, r5, #1
    mov     r1, sp
    bl      _cmp_blob_get
    cmp     r0, #0
    beq     .Lshc_nf
    mov     r1, r0
    ldr     r0, [sp, #0]
    ldr     r2, =g_comp_tx_pkt
    bl      mc_packet_parse
    cmp     r0, #0
    beq     .Lshc_nf
    add     sp, sp, #8
    ldr     r1, =g_comp_tx_pkt
    movs    r0, #((MC_PT_ADVERT << 2) | MC_ROUTE_FLOOD)
    strb    r0, [r1, #PKT_OFF_HEADER]
    movs    r0, #0
    strb    r0, [r1, #PKT_OFF_PATH_LEN]
    strh    r0, [r1, #PKT_OFF_TC0]
    strh    r0, [r1, #PKT_OFF_TC1]
    mov     r0, r1
    bl      _cmp_apply_flood_scope
    mov     r0, r4
    ldr     r1, =g_comp_tx_pkt
    bl      _cmp_mark_own_pkt
    ldrh    r0, [r4, #NODE_OFF_FLAGS]
    orr     r0, r0, #NODE_FLAG_TX_PENDING
    strh    r0, [r4, #NODE_OFF_FLAGS]
    b       .Lcmp_ok
.Lshc_nf:
    add     sp, sp, #8
    b       .Lcmp_err_notfound

/* --- CMD_EXPORT_CONTACT (17): self (<33B) or contact (>=33B) --- */
.Lcmd_export_contact:
    cmp     r6, #33
    blo     .Lexp_self
    sub     sp, sp, #8
    adds    r0, r5, #1
    mov     r1, sp
    bl      _cmp_blob_get
    cmp     r0, #0
    beq     .Lexp_nf
    mov     r5, r0
    movs    r0, #RESP_CODE_EXPORT_CONTACT
    bl      _cmp_put8
    ldr     r0, [sp, #0]
    mov     r1, r5
    bl      _cmp_put_bytes
    add     sp, sp, #8
    b       .Lcmp_finish
.Lexp_nf:
    add     sp, sp, #8
    b       .Lcmp_err_notfound

.Lexp_self:
    sub     sp, sp, #528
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

/* --- CMD_IMPORT_CONTACT (18): [18, raw_advert...] --- */
.Lcmd_import_contact:
    cmp     r6, #2
    blo     .Lcmp_err_illegal
    sub     sp, sp, #528            /* Packet (264B) @ sp+0, canon_raw[256] @ sp+264 */
    adds    r0, r5, #1
    subs    r1, r6, #1
    mov     r2, sp
    bl      mc_packet_parse
    cmp     r0, #0
    beq     .Limc_bad
    ldrb    r0, [sp, #PKT_OFF_HEADER]
    lsrs    r0, r0, #MC_PH_TYPE_SHIFT
    and     r0, r0, #MC_PH_TYPE_MASK
    cmp     r0, #MC_PT_ADVERT
    bne     .Limc_bad
    mov     r0, sp
    bl      mc_advert_verify_packet
    cmp     r0, #1
    bne     .Limc_bad

    /* Canonicalize as 0-hop flood advert for share/export blob */
    movs    r0, #((MC_PT_ADVERT << 2) | MC_ROUTE_FLOOD)
    strb    r0, [sp, #PKT_OFF_HEADER]
    movs    r0, #0
    strb    r0, [sp, #PKT_OFF_PATH_LEN]
    strh    r0, [sp, #PKT_OFF_TC0]
    strh    r0, [sp, #PKT_OFF_TC1]
    mov     r0, sp
    add     r1, sp, #264
    bl      mc_packet_encode
    cmp     r0, #0
    ble     1f
    mov     r2, r0
    add     r0, sp, #PKT_OFF_PAYLOAD
    add     r1, sp, #264
    bl      _cmp_blob_put
1:  mov     r0, r4
    mov     r1, sp
    bl      mc_companion_upsert_advert
    add     sp, sp, #528
    b       .Lcmp_ok
.Limc_bad:
    add     sp, sp, #528
    b       .Lcmp_err_illegal
    .ltorg

/* --- CMD_IMPORT_PRIVATE_KEY (24): [24, prv64] --- */
.Lcmd_import_prv:
    cmp     r6, #65
    blo     .Lcmp_err_arg
    ldrb    r0, [r5, #1]
    ands    r0, r0, #7
    bne     .Lcmp_err_illegal
    ldrb    r0, [r5, #32]
    and     r0, r0, #0xC0
    cmp     r0, #0x40
    bne     .Lcmp_err_illegal
    movs    r0, #0
1:  adds    r1, r5, #1
    ldrb    r1, [r1, r0]
    strb    r1, [r4, r0]
    adds    r0, r0, #1
    cmp     r0, #64
    blo     1b
    add     r0, r4, #NODE_OFF_PRV_KEY
    add     r1, r4, #NODE_OFF_PUB_KEY
    bl      mc_ed25519_derive_pub
    b       .Lcmp_ok

/* --- CMD_SEND_RAW_DATA (25): [25, path_len, path..., payload(>=4B)] --- */
.Lcmd_send_raw_data:
    cmp     r6, #6
    blo     .Lcmp_err_illegal
    ldrb    r2, [r5, #1]            /* path_len */
    mov     r0, r2
    push    {r2}
    bl      _cmp_path_bytes         /* r0=path_bytes, r1=valid */
    pop     {r2}
    cmp     r1, #0
    beq     .Lcmp_err_unsup         /* flood unsupported on RAW_DATA per cmd.rs:481 */
    adds    r3, r0, #2              /* payload start offset in frame */
    adds    r1, r3, #4
    cmp     r6, r1
    blo     .Lcmp_err_illegal       /* min 4B payload */
    subs    r1, r6, r3              /* pay_len */
    cmp     r1, #MC_MAX_PACKET_PAYLOAD
    bhi     .Lcmp_err_full

    ldr     r12, =g_comp_tx_pkt
    push    {r4}
    movs    r4, #0
    str     r4, [r12, #0]
    str     r4, [r12, #4]
    str     r4, [r12, #8]
    movs    r4, #((MC_PT_RAW_CUSTOM << 2) | MC_ROUTE_DIRECT)
    strb    r4, [r12, #PKT_OFF_HEADER]
    strb    r2, [r12, #PKT_OFF_PATH_LEN]
    strh    r1, [r12, #PKT_OFF_PAYLOAD_LEN]
    movs    r4, #0
1:  cmp     r4, r0
    bhs     2f
    adds    r2, r5, #2
    ldrb    r2, [r2, r4]
    push    {r0}
    add     r0, r12, #PKT_OFF_PATH
    strb    r2, [r0, r4]
    pop     {r0}
    adds    r4, r4, #1
    b       1b
2:  movs    r4, #0
3:  cmp     r4, r1
    bhs     4f
    add     r2, r5, r3
    ldrb    r2, [r2, r4]
    push    {r0}
    add     r0, r12, #PKT_OFF_PAYLOAD
    strb    r2, [r0, r4]
    pop     {r0}
    adds    r4, r4, #1
    b       3b
4:  pop     {r4}
    mov     r0, r4
    ldr     r1, =g_comp_tx_pkt
    bl      _cmp_mark_own_pkt
    ldrh    r0, [r4, #NODE_OFF_FLAGS]
    orr     r0, r0, #NODE_FLAG_TX_PENDING
    strh    r0, [r4, #NODE_OFF_FLAGS]
    b       .Lcmp_ok

/* --- CMD_HAS_CONNECTION (28) & CMD_LOGOUT (29) --- */
.Lcmd_has_conn:
    cmp     r6, #33
    blo     .Lcmp_err_arg
    ldr     r2, =g_comp_conn_cnt
    ldr     r2, [r2]
    ldr     r3, =g_comp_conns
    movs    r12, #0
.Lhc_loop:
    cmp     r12, r2
    bhs     .Lcmp_err_notfound
    movs    r0, #0
1:  adds    r1, r5, #1
    ldrb    r1, [r1, r0]
    push    {r2}
    ldrb    r2, [r3, r0]
    cmp     r1, r2
    pop     {r2}
    bne     2f
    adds    r0, r0, #1
    cmp     r0, #32
    blo     1b
    b       .Lcmp_ok
2:  add     r3, r3, #COMP_CONN_STRIDE
    adds    r12, r12, #1
    b       .Lhc_loop

.Lcmd_logout:
    cmp     r6, #33
    blo     .Lcmp_err_arg
    ldr     r1, =g_comp_conn_cnt
    ldr     r2, [r1]
    ldr     r3, =g_comp_conns
    movs    r12, #0
.Llo_loop:
    cmp     r12, r2
    bhs     .Lcmp_ok
    movs    r0, #0
1:  adds    r1, r5, #1
    ldrb    r1, [r1, r0]
    push    {r2}
    ldrb    r2, [r3, r0]
    cmp     r1, r2
    pop     {r2}
    bne     3f
    adds    r0, r0, #1
    cmp     r0, #32
    blo     1b
    subs    r2, r2, #1
    ldr     r1, =g_comp_conn_cnt
    str     r2, [r1]
2:  cmp     r12, r2
    bhs     .Lcmp_ok
    add     r1, r3, #COMP_CONN_STRIDE
    movs    r0, #0
4:  ldr     r6, [r1, r0]; str r6, [r3, r0]; adds r0, r0, #4; cmp r0, #COMP_CONN_STRIDE; blo 4b
    mov     r3, r1
    adds    r12, r12, #1
    b       2b
3:  add     r3, r3, #COMP_CONN_STRIDE
    adds    r12, r12, #1
    b       .Llo_loop
    .ltorg

/* --- CMD_SEND_LOGIN (26) & CMD_SEND_ANON_REQ (57) ---
 * Both send MC_PT_ANON_REQ: [dest_hash(1), self_pub(32), EtM(secret32, [ts4, payload...])] */
.Lcmd_send_login:
    cmp     r6, #33
    blo     .Lcmp_err_arg
    subs    r0, r6, #33
    cmp     r0, #15
    bhi     .Lcmp_err_illegal
    movs    r12, #1                 /* is_login = 1 */
    b       .Lanon_common

.Lcmd_send_anon_req:
    cmp     r6, #34
    blo     .Lcmp_err_arg
    subs    r0, r6, #33
    cmp     r0, #130
    bhi     .Lcmp_err_full
    movs    r12, #0                 /* is_login = 0 */

.Lanon_common:
    /* Stack 272B: sp+0..7 args, sp+8..39 peer_pub, sp+40..71 secret32,
     * sp+72..239 plain[168], sp+240 slot_ptr, sp+244 is_login, sp+248 ts4, sp+252 plain_len */
    sub     sp, sp, #272
    str     r12, [sp, #244]
    movs    r0, #0
    str     r0, [sp, #0]
    add     r0, sp, #240
    str     r0, [sp, #4]
    mov     r0, r4
    adds    r1, r5, #1
    movs    r2, #32
    add     r3, sp, #8
    bl      _comp_lookup_peer_slot
    cmp     r0, #0
    bne     .Lanon_got_peer
    ldr     r0, [sp, #244]
    cmp     r0, #0
    bne     .Lanon_nf               /* CMD_SEND_LOGIN requires existing contact */
    /* CMD_SEND_ANON_REQ: copy pub32 from frame[1..33] directly, slot_ptr = NULL (0-hop direct) */
    movs    r0, #0
    str     r0, [sp, #240]
    movs    r1, #0
1:  adds    r2, r5, #1
    ldrb    r2, [r2, r1]
    add     r3, sp, #8
    strb    r2, [r3, r1]
    adds    r1, r1, #1
    cmp     r1, #32
    blo     1b

.Lanon_got_peer:
    add     r0, r4, #NODE_OFF_PRV_KEY
    add     r1, sp, #8
    add     r2, sp, #40
    bl      mc_ed25519_key_exchange
    cmp     r0, #0
    beq     .Lanon_full

    mov     r0, r4
    bl      _cmp_unique_ts
    str     r0, [sp, #248]
    add     r2, sp, #72
    strb    r0, [r2, #0]
    lsrs    r1, r0, #8;  strb r1, [r2, #1]
    lsrs    r1, r0, #16; strb r1, [r2, #2]
    lsrs    r1, r0, #24; strb r1, [r2, #3]

    subs    r3, r6, #33             /* extra_len */
    ldr     r0, [sp, #244]          /* is_login */
    movs    r1, #0
2:  cmp     r1, r3
    bhs     3f
    adds    r12, r5, #33
    ldrb    r12, [r12, r1]
    cmp     r0, #0
    beq     22f
    cmp     r12, #0
    beq     3f                      /* stop password at NUL on login */
22: adds    r2, sp, #76
    strb    r12, [r2, r1]
    adds    r1, r1, #1
    b       2b
3:  adds    r1, r1, #4
    str     r1, [sp, #252]

    ldr     r6, =g_comp_tx_pkt
    movs    r0, #0
    str     r0, [r6, #0]; str r0, [r6, #4]; str r0, [r6, #8]
    movs    r0, #(MC_PT_ANON_REQ << 2)
    strb    r0, [r6, #PKT_OFF_HEADER]
    ldrb    r0, [sp, #8]
    strb    r0, [r6, #(PKT_OFF_PAYLOAD + 0)]
    movs    r1, #0
4:  add     r2, r4, #NODE_OFF_PUB_KEY
    ldrb    r0, [r2, r1]
    add     r2, r6, #(PKT_OFF_PAYLOAD + 1)
    strb    r0, [r2, r1]
    adds    r1, r1, #1
    cmp     r1, #32
    blo     4b

    add     r0, sp, #40
    add     r1, r6, #(PKT_OFF_PAYLOAD + 33)
    add     r2, sp, #72
    ldr     r3, [sp, #252]
    bl      mc_encrypt_then_mac
    adds    r0, r0, #33
    strh    r0, [r6, #PKT_OFF_PAYLOAD_LEN]

    ldr     r2, [sp, #240]
    cmp     r2, #0
    bne     5f
    ldr     r0, [sp, #244]
    cmp     r0, #0
    bne     5f
    /* Transient ANON_REQ to non-contact defaults to zero-hop direct (cmd.rs:515) */
    movs    r0, #((MC_PT_ANON_REQ << 2) | MC_ROUTE_DIRECT)
    strb    r0, [r6, #PKT_OFF_HEADER]
    movs    r0, #0
    strb    r0, [r6, #PKT_OFF_PATH_LEN]
    mov     r0, r4; mov r1, r6; bl _cmp_mark_own_pkt
    ldrh    r0, [r4, #NODE_OFF_FLAGS]; orr r0, r0, #NODE_FLAG_TX_PENDING; strh r0, [r4, #NODE_OFF_FLAGS]
    movs    r5, #0
    b       6f
5:  mov     r0, r4
    mov     r1, r6
    bl      _cmp_route_to_contact
    mov     r5, r0
6:
    bl      _cmp_clear_pending_reqs
    ldr     r0, [sp, #244]
    cmp     r0, #0
    beq     7f
    add     r0, sp, #8
    bl      _cmp_get_u32
    ldr     r1, =g_comp_pending_login
    str     r0, [r1]
    mov     r6, r0
    b       8f
7:  ldr     r6, [sp, #248]
    ldr     r1, =g_comp_pending_req
    str     r6, [r1]
8:  add     sp, sp, #272
    movs    r0, #RESP_CODE_SENT; bl _cmp_put8
    mov     r0, r5;              bl _cmp_put8
    mov     r0, r6;              bl _cmp_put32
    movw    r0, #5000;           bl _cmp_put32
    b       .Lcmp_finish
.Lanon_nf:
    add     sp, sp, #272
    b       .Lcmp_err_notfound
.Lanon_full:
    add     sp, sp, #272
    b       .Lcmp_err_full
    .ltorg

/* --- Encrypted MC_PT_REQ Senders:
 *   CMD_SEND_STATUS_REQ (27):         [27, pub32]
 *   CMD_SEND_TELEMETRY_REQ (39):      [39, 0,0,0] (self) or [39, r0,r1,r2, pub32] (remote)
 *   CMD_SEND_BINARY_REQ (50):         [50, pub32, req_data...]
 *   CMD_SEND_PATH_DISCOVERY_REQ (52): [52, 0, pub32] --- */
.Lcmd_send_status_req:
    cmp     r6, #33
    blo     .Lcmp_err_arg
    adds    r1, r5, #1              /* pub32 */
    movs    r2, #1                  /* kind = 1 (STATUS) */
    b       .Lsreq_common

.Lcmd_send_telem:
    cmp     r6, #4
    beq     .Lstelem_self
    cmp     r6, #36
    blo     .Lcmp_err_illegal
    adds    r1, r5, #4              /* pub32 */
    movs    r2, #2                  /* kind = 2 (TELEM) */
    b       .Lsreq_common

.Lstelem_self:
    movs    r0, #PUSH_CODE_TELEM_RESP; bl _cmp_put8
    movs    r0, #0;                    bl _cmp_put8
    add     r0, r4, #NODE_OFF_PUB_KEY; movs r1, #6; bl _cmp_put_bytes
    movs    r0, #1;                    bl _cmp_put8
    movs    r0, #116;                  bl _cmp_put8
    ldrh    r0, [r4, #NODE_OFF_BATT_MV]
    adds    r0, r0, #5
    movs    r1, #10
    udiv    r5, r0, r1
    lsrs    r0, r5, #8;                bl _cmp_put8
    mov     r0, r5;                    bl _cmp_put8
    b       .Lcmp_finish

.Lcmd_send_bin_req:
    cmp     r6, #34
    blo     .Lcmp_err_arg
    subs    r0, r6, #33
    cmp     r0, #160
    bhi     .Lcmp_err_full
    adds    r1, r5, #1              /* pub32 */
    movs    r2, #3                  /* kind = 3 (BINARY) */
    b       .Lsreq_common

.Lcmd_send_path_disc:
    cmp     r6, #34
    blo     .Lcmp_err_illegal
    ldrb    r0, [r5, #1]
    cmp     r0, #0
    bne     .Lcmp_err_illegal
    adds    r1, r5, #2              /* pub32 */
    movs    r2, #4                  /* kind = 4 (PATH_DISCOVERY) */

.Lsreq_common:
    /* Stack 272B: sp+0..7 args, sp+8..39 peer_pub, sp+40..71 secret32,
     * sp+72..243 plain[172], sp+244 slot_ptr, sp+248 kind, sp+252 ts4, sp+256 plain_len */
    sub     sp, sp, #272
    str     r2, [sp, #248]
    movs    r0, #0
    str     r0, [sp, #0]
    add     r0, sp, #244
    str     r0, [sp, #4]
    mov     r0, r4
    movs    r2, #32
    add     r3, sp, #8
    bl      _comp_lookup_peer_slot
    cmp     r0, #0
    beq     .Lsreq_nf

    add     r0, r4, #NODE_OFF_PRV_KEY
    add     r1, sp, #8
    add     r2, sp, #40
    bl      mc_ed25519_key_exchange
    cmp     r0, #0
    beq     .Lsreq_full

    mov     r0, r4
    bl      _cmp_unique_ts
    str     r0, [sp, #252]
    add     r2, sp, #72
    strb    r0, [r2, #0]
    lsrs    r1, r0, #8;  strb r1, [r2, #1]
    lsrs    r1, r0, #16; strb r1, [r2, #2]
    lsrs    r1, r0, #24; strb r1, [r2, #3]

    ldr     r1, [sp, #248]          /* kind */
    cmp     r1, #1
    beq     .Lsreq_mk_status
    cmp     r1, #2
    beq     .Lsreq_mk_telem
    cmp     r1, #3
    beq     .Lsreq_mk_bin
    /* kind == 4: PATH_DISCOVERY -> [ts4, 0x03, 0xFE, 0,0,0, rand4] (13B) */
    movs    r3, #REQ_TYPE_GET_TELEMETRY; strb r3, [r2, #4]
    movs    r3, #0xFE;                   strb r3, [r2, #5]
    movs    r3, #0
    strb    r3, [r2, #6]; strb r3, [r2, #7]; strb r3, [r2, #8]
    eor     r0, r0, #0x5A
    str     r0, [r2, #9]
    movs    r3, #13
    b       .Lsreq_enc

.Lsreq_mk_status:
    movs    r3, #REQ_TYPE_GET_STATUS; strb r3, [r2, #4]
    eor     r0, r0, #0xA5
    str     r0, [r2, #5]
    movs    r3, #9
    b       .Lsreq_enc

.Lsreq_mk_telem:
    movs    r3, #REQ_TYPE_GET_TELEMETRY; strb r3, [r2, #4]
    movs    r3, #0
    strb    r3, [r2, #5]; strb r3, [r2, #6]; strb r3, [r2, #7]; strb r3, [r2, #8]
    eor     r0, r0, #0x3C
    str     r0, [r2, #9]
    movs    r3, #13
    b       .Lsreq_enc

.Lsreq_mk_bin:
    subs    r3, r6, #33
    movs    r1, #0
1:  cmp     r1, r3
    bhs     2f
    adds    r12, r5, #33
    ldrb    r12, [r12, r1]
    adds    r0, sp, #76
    strb    r12, [r0, r1]
    adds    r1, r1, #1
    b       1b
2:  adds    r3, r3, #4

.Lsreq_enc:
    str     r3, [sp, #256]
    ldr     r6, =g_comp_tx_pkt
    movs    r0, #0
    str     r0, [r6, #0]; str r0, [r6, #4]; str r0, [r6, #8]
    movs    r0, #(MC_PT_REQ << 2)
    strb    r0, [r6, #PKT_OFF_HEADER]
    ldrb    r0, [sp, #8]
    strb    r0, [r6, #(PKT_OFF_PAYLOAD + 0)]
    ldrb    r0, [r4, #NODE_OFF_PUB_KEY]
    strb    r0, [r6, #(PKT_OFF_PAYLOAD + 1)]
    add     r0, sp, #40
    add     r1, r6, #(PKT_OFF_PAYLOAD + 2)
    add     r2, sp, #72
    ldr     r3, [sp, #256]
    bl      mc_encrypt_then_mac
    adds    r0, r0, #2
    strh    r0, [r6, #PKT_OFF_PAYLOAD_LEN]

    /* Route: PATH_DISCOVERY forces flood (slot_ptr = NULL), others use contact out_path */
    ldr     r2, [sp, #244]
    ldr     r0, [sp, #248]
    cmp     r0, #4
    it      eq
    moveq   r2, #0
    mov     r0, r4
    mov     r1, r6
    bl      _cmp_route_to_contact
    mov     r5, r0                  /* sent_flag */

    bl      _cmp_clear_pending_reqs
    ldr     r6, [sp, #252]          /* ts4 tag */
    ldr     r0, [sp, #248]
    cmp     r0, #1; beq .Lsreq_p_st
    cmp     r0, #2; beq .Lsreq_p_tl
    cmp     r0, #3; beq .Lsreq_p_bn
    ldr     r1, =g_comp_pending_disc; str r6, [r1]; b .Lsreq_done
.Lsreq_p_st:
    add     r0, sp, #8; bl _cmp_get_u32
    ldr     r1, =g_comp_pending_status; str r0, [r1]; b .Lsreq_done
.Lsreq_p_tl:
    ldr     r1, =g_comp_pending_telem; str r6, [r1]; b .Lsreq_done
.Lsreq_p_bn:
    ldr     r1, =g_comp_pending_req;   str r6, [r1]
.Lsreq_done:
    add     sp, sp, #272
    movs    r0, #RESP_CODE_SENT; bl _cmp_put8
    mov     r0, r5;              bl _cmp_put8
    mov     r0, r6;              bl _cmp_put32
    movw    r0, #5000;           bl _cmp_put32
    b       .Lcmp_finish
.Lsreq_nf:
    add     sp, sp, #272
    b       .Lcmp_err_notfound
.Lsreq_full:
    add     sp, sp, #272
    b       .Lcmp_err_full
    .ltorg

/* --- CMD_SIGN_START (33), CMD_SIGN_DATA (34), CMD_SIGN_FINISH (35) --- */
.Lcmd_sign_start:
    movs    r0, #0
    ldr     r1, =g_comp_sign_len; str r0, [r1]
    movs    r0, #1
    ldr     r1, =g_comp_sign_active; strb r0, [r1]
    movs    r0, #RESP_CODE_SIGN_START; bl _cmp_put8
    movs    r0, #0;                    bl _cmp_put8
    movw    r0, #COMP_MAX_SIGN_LEN;    bl _cmp_put32
    b       .Lcmp_finish

.Lcmd_sign_data:
    cmp     r6, #2
    blo     .Lcmp_err_arg
    ldr     r1, =g_comp_sign_active
    ldrb    r0, [r1]
    cmp     r0, #0
    beq     .Lcmp_err_badstate
    ldr     r2, =g_comp_sign_len
    ldr     r3, [r2]
    subs    r0, r6, #1
    adds    r12, r3, r0
    cmp     r12, #COMP_MAX_SIGN_LEN
    bhi     .Lcmp_err_full
    str     r12, [r2]
    ldr     r2, =g_comp_sign_buf
    add     r2, r2, r3
    adds    r5, r5, #1
    movs    r1, #0
1:  cmp     r1, r0
    bhs     .Lcmp_ok
    ldrb    r3, [r5, r1]
    strb    r3, [r2, r1]
    adds    r1, r1, #1
    b       1b

.Lcmd_sign_finish:
    ldr     r1, =g_comp_sign_active
    ldrb    r0, [r1]
    cmp     r0, #0
    beq     .Lcmp_err_badstate
    movs    r0, #0
    strb    r0, [r1]
    sub     sp, sp, #72             /* sp+0 arg5, sp+8..71 sig64 */
    add     r0, sp, #8
    str     r0, [sp, #0]
    add     r0, r4, #NODE_OFF_PRV_KEY
    add     r1, r4, #NODE_OFF_PUB_KEY
    ldr     r2, =g_comp_sign_buf
    ldr     r3, =g_comp_sign_len
    ldr     r3, [r3]
    bl      mc_ed25519_sign
    movs    r0, #RESP_CODE_SIGNATURE
    bl      _cmp_put8
    add     r0, sp, #8
    movs    r1, #64
    bl      _cmp_put_bytes
    add     sp, sp, #72
    b       .Lcmp_finish

/* --- CMD_SEND_TRACE_PATH (36): [36, tag4, auth4, flags, path_hashes...] --- */
.Lcmd_send_trace:
    cmp     r6, #11                 /* need >= 1 hash byte (cmd.rs:655 len > 10) */
    blo     .Lcmp_err_illegal
    subs    r2, r6, #10             /* path_bytes */
    cmp     r2, #(MC_MAX_PACKET_PAYLOAD - 9)
    bhi     .Lcmp_err_illegal
    ldrb    r3, [r5, #9]            /* flags */
    and     r0, r3, #3              /* path_sz */
    movs    r1, #1
    lsls    r1, r1, r0              /* hash_size = 1 << path_sz */
    subs    r12, r1, #1
    tst     r2, r12
    bne     .Lcmp_err_illegal
    lsrs    r1, r2, r0              /* hop_count */
    cmp     r1, #63
    bhi     .Lcmp_err_illegal

    adds    r0, r5, #1
    bl      _cmp_get_u32
    mov     r12, r0                 /* save tag4 */

    ldr     r1, =g_comp_tx_pkt
    movs    r0, #0
    str     r0, [r1, #0]; str r0, [r1, #4]; str r0, [r1, #8]
    movs    r0, #((MC_PT_TRACE << 2) | MC_ROUTE_DIRECT)
    strb    r0, [r1, #PKT_OFF_HEADER]
    movs    r0, #0
    strb    r0, [r1, #PKT_OFF_PATH_LEN]
    subs    r2, r6, #1              /* 9 + path_bytes */
    strh    r2, [r1, #PKT_OFF_PAYLOAD_LEN]
    movs    r3, #0
1:  cmp     r3, r2
    bhs     2f
    adds    r0, r5, #1
    ldrb    r0, [r0, r3]
    push    {r2}
    add     r2, r1, #PKT_OFF_PAYLOAD
    strb    r0, [r2, r3]
    pop     {r2}
    adds    r3, r3, #1
    b       1b
2:  push    {r12}
    mov     r0, r4
    bl      _cmp_mark_own_pkt
    pop     {r5}                    /* tag4 */
    ldrh    r0, [r4, #NODE_OFF_FLAGS]
    orr     r0, r0, #NODE_FLAG_TX_PENDING
    strh    r0, [r4, #NODE_OFF_FLAGS]
    movs    r0, #RESP_CODE_SENT; bl _cmp_put8
    movs    r0, #0;              bl _cmp_put8
    mov     r0, r5;              bl _cmp_put32
    movw    r0, #5000;           bl _cmp_put32
    b       .Lcmp_finish

/* --- CMD_GET_ADVERT_PATH (42): [42, rsvd, pub32] --- */
.Lcmd_get_adv_path:
    cmp     r6, #34
    blo     .Lcmp_err_arg
    ldr     r2, =g_comp_adv_path_cnt
    ldr     r2, [r2]
    ldr     r3, =g_comp_adv_paths
    movs    r12, #0
.Lgap_loop:
    cmp     r12, r2
    bhs     .Lcmp_err_notfound
    movs    r0, #0
1:  adds    r1, r5, #2
    ldrb    r1, [r1, r0]
    push    {r2}
    ldrb    r2, [r3, r0]
    cmp     r1, r2
    pop     {r2}
    bne     2f
    adds    r0, r0, #1
    cmp     r0, #7
    blo     1b
    mov     r5, r3
    movs    r0, #RESP_CODE_ADVERT_PATH; bl _cmp_put8
    ldr     r0, [r5, #8];               bl _cmp_put32
    ldrb    r0, [r5, #7];               bl _cmp_put8
    ldrb    r0, [r5, #7]
    bl      _cmp_path_bytes
    mov     r1, r0
    adds    r0, r5, #12
    bl      _cmp_put_bytes
    b       .Lcmp_finish
2:  add     r3, r3, #COMP_ADV_PATH_STRIDE
    adds    r12, r12, #1
    b       .Lgap_loop

/* --- CMD_FACTORY_RESET (51): [51, "reset"] --- */
.Lcmd_factory_reset:
    cmp     r6, #6
    blo     .Lcmp_err_illegal
    ldrb    r0, [r5, #1]; cmp r0, #'r'; bne .Lcmp_err_illegal
    ldrb    r0, [r5, #2]; cmp r0, #'e'; bne .Lcmp_err_illegal
    ldrb    r0, [r5, #3]; cmp r0, #'s'; bne .Lcmp_err_illegal
    ldrb    r0, [r5, #4]; cmp r0, #'e'; bne .Lcmp_err_illegal
    ldrb    r0, [r5, #5]; cmp r0, #'t'; bne .Lcmp_err_illegal
    movs    r0, #0
    ldr     r1, =g_comp_contact_cnt; str r0, [r1]
    ldr     r1, =g_msgq_count;       str r0, [r1]
    ldr     r1, =g_msgq_head;        str r0, [r1]
    ldr     r1, =g_comp_conn_cnt;    str r0, [r1]
    ldr     r1, =g_comp_ch_inited;   str r0, [r1]
    bl      mc_companion_init_channels
    ldrh    r0, [r4, #NODE_OFF_FLAGS]
    orr     r0, r0, #NODE_FLAG_REBOOT
    strh    r0, [r4, #NODE_OFF_FLAGS]
    b       .Lcmp_ok

/* --- CMD_SEND_CONTROL_DATA (55): [55, ctl_type(>=0x80), payload...] --- */
.Lcmd_send_ctrl_data:
    cmp     r6, #2
    blo     .Lcmp_err_illegal
    ldrb    r0, [r5, #1]
    tst     r0, #0x80
    beq     .Lcmp_err_unsup
    subs    r2, r6, #1
    cmp     r2, #MC_MAX_PACKET_PAYLOAD
    bhi     .Lcmp_err_full
    ldr     r1, =g_comp_tx_pkt
    movs    r0, #0
    str     r0, [r1, #0]; str r0, [r1, #4]; str r0, [r1, #8]
    movs    r0, #((MC_PT_CONTROL << 2) | MC_ROUTE_DIRECT)
    strb    r0, [r1, #PKT_OFF_HEADER]
    movs    r0, #0
    strb    r0, [r1, #PKT_OFF_PATH_LEN]
    strh    r2, [r1, #PKT_OFF_PAYLOAD_LEN]
    movs    r3, #0
1:  cmp     r3, r2
    bhs     2f
    adds    r0, r5, #1
    ldrb    r0, [r0, r3]
    add     r12, r1, #PKT_OFF_PAYLOAD
    strb    r0, [r12, r3]
    adds    r3, r3, #1
    b       1b
2:  mov     r0, r4
    bl      _cmp_mark_own_pkt
    ldrh    r0, [r4, #NODE_OFF_FLAGS]
    orr     r0, r0, #NODE_FLAG_TX_PENDING
    strh    r0, [r4, #NODE_OFF_FLAGS]
    b       .Lcmp_ok

/* --- CMD_SEND_RAW_PACKET (65): [65, priority, raw_wire_pkt...] --- */
.Lcmd_send_raw_pkt:
    cmp     r6, #4
    blo     .Lcmp_err_illegal
    adds    r0, r5, #2
    subs    r1, r6, #2
    ldr     r2, =g_comp_tx_pkt
    bl      mc_packet_parse
    cmp     r0, #0
    beq     .Lcmp_err_illegal
    mov     r0, r4
    ldr     r1, =g_comp_tx_pkt
    bl      _cmp_mark_own_pkt
    ldrh    r0, [r4, #NODE_OFF_FLAGS]
    orr     r0, r0, #NODE_FLAG_TX_PENDING
    strh    r0, [r4, #NODE_OFF_FLAGS]
    b       .Lcmp_ok
    .ltorg

/* --- CMD_RUN_CLI_COMMAND (66) -> [29, opt "xx|", reply_text] --- */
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
    /* Companion CLI prefix protocol: if len > 4 && cmd[2] == '|', echo cmd[0..3] & strip! */
    cmp     r6, #4
    bls     .Lccli_dispatch
    ldrb    r0, [r5, #2]
    cmp     r0, #'|'
    bne     .Lccli_dispatch
    ldrb    r0, [r5, #0]; bl _cmp_put8
    ldrb    r0, [r5, #1]; bl _cmp_put8
    movs    r0, #'|';     bl _cmp_put8
    adds    r5, r5, #3
    subs    r6, r6, #3
5:  cmp     r6, #0
    beq     .Lccli_ok
    ldrb    r0, [r5]
    cmp     r0, #' '
    bne     .Lccli_dispatch
    adds    r5, r5, #1
    subs    r6, r6, #1
    b       5b

.Lccli_dispatch:
    /* "ver" */
    ldr     r1, =.Ls_ccli_ver
    bl      _ccli_eq
    cmp     r0, #0
    beq     .Lccli_chk_board
    ldr     r0, =.Ls_cmp_fw
    movs    r1, #11
    bl      _cmp_put_bytes
    b       .Lcmp_finish

.Lccli_chk_board:
    ldr     r1, =.Ls_ccli_board
    bl      _ccli_eq
    cmp     r0, #0
    beq     .Lccli_chk_gfg
    ldr     r0, =.Ls_cmp_mfr
    movs    r1, #12
    bl      _cmp_put_bytes
    b       .Lcmp_finish

.Lccli_chk_gfg:
    ldr     r1, =.Ls_ccli_gfg
    bl      _ccli_eq
    cmp     r0, #0
    beq     .Lccli_chk_sfg
    movs    r0, #'>'; bl _cmp_put8
    movs    r0, #' '; bl _cmp_put8
    ldr     r1, =g_comp_fg_en; ldrb r0, [r1]
    cmp     r0, #0
    beq     1f
    ldr     r0, =.Ls_ccli_on; movs r1, #2; bl _cmp_put_bytes; b .Lcmp_finish
1:  ldr     r0, =.Ls_tsm_off; movs r1, #3; bl _cmp_put_bytes; b .Lcmp_finish

.Lccli_chk_sfg:
    ldr     r1, =.Ls_ccli_sfg
    bl      _ccli_pfx
    cmp     r0, #0
    beq     .Lccli_chk_tsync
    ldrb    r1, [r0]
    movs    r2, #0
    cmp     r1, #'1'; it eq; moveq r2, #1
    cmp     r1, #'o'
    bne     1f
    ldrb    r1, [r0, #1]
    cmp     r1, #'n'; it eq; moveq r2, #1
1:  ldr     r1, =g_comp_fg_en
    strb    r2, [r1]
    b       .Lccli_ok

.Lccli_chk_tsync:
    /* "time sync" */
    ldr     r1, =.Ls_ccli_tsync
    bl      _ccli_eq
    cmp     r0, #0
    beq     .Lccli_chk_gts
    mov     r0, r4
    ldr     r1, =g_comp_tx_pkt
    bl      mc_timesync_build_req
    cmp     r0, #0
    beq     .Lccli_no_gw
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
    cmp     r0, #0
    beq     .Lccli_chk_sts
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
    cmp     r0, #0
    beq     .Lccli_chk_gtst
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
    cmp     r0, #0
    beq     .Lccli_chk_gsclk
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
    cmp     r0, #0
    beq     .Lccli_chk_ssclk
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
    cmp     r0, #0
    beq     .Lccli_chk_stz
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
    ldr     r1, =.Ls_ccli_gscr
    bl      _ccli_eq
    cmp     r0, #0
    beq     .Lccli_chk_sscr
    movs    r0, #'>'; bl _cmp_put8
    movs    r0, #' '; bl _cmp_put8
    ldr     r1, =g_comp_screen_mode
    ldrb    r0, [r1]
    cmp     r0, #1; beq 1f
    cmp     r0, #2; beq 2f
    ldr     r0, =.Ls_tsm_auto;  movs r1, #4; bl _cmp_put_bytes; b .Lcmp_finish
1:  ldr     r0, =.Ls_cv_manual; movs r1, #6; bl _cmp_put_bytes; b .Lcmp_finish
2:  ldr     r0, =.Ls_tsm_off;   movs r1, #3; bl _cmp_put_bytes; b .Lcmp_finish

.Lccli_chk_sscr:
    ldr     r1, =.Ls_ccli_sscr
    bl      _ccli_pfx
    cmp     r0, #0
    beq     .Lccli_chk_stz_real
    ldrb    r1, [r0, #0]
    movs    r2, #0
    cmp     r1, #'a'; beq 3f
    cmp     r1, #'1'; beq 3f
    cmp     r1, #'m'; it eq; moveq r2, #1; beq 3f
    cmp     r1, #'0'; it eq; moveq r2, #2; beq 3f
    cmp     r1, #'o'; bne .Lccli_ok
    ldrb    r1, [r0, #1]
    cmp     r1, #'n'; beq 3f
    movs    r2, #2
3:  ldr     r1, =g_comp_screen_mode; strb r2, [r1]
    ldr     r1, =g_comp_screen_dirty; movs r0, #1; strb r0, [r1]
    b       .Lccli_ok

.Lccli_chk_stz_real:
    ldr     r1, =.Ls_ccli_stz
    bl      _ccli_pfx
    cmp     r0, #0
    beq     .Lccli_ok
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
    cmp     r6, #2
    blo     .Lcmp_err_illegal
    ldrb    r0, [r5, #1]
    cmp     r0, #MCRS_SUB_SEND_PEER_DATA
    bne     1f
    cmp     r6, #15
    blo     .Lcmp_err_illegal
    cmp     r6, #(15 + MCRS_MAX_PEER_DATA_LEN)
    bhi     .Lcmp_err_illegal
    ldrb    r0, [r5, #13]
    ldrb    r1, [r5, #14]
    orrs    r0, r0, r1
    beq     .Lcmp_err_illegal
1:  sub     sp, sp, #8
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

.Lcmp_err_full:
    movs    r0, #RESP_CODE_ERR
    bl      _cmp_put8
    movs    r0, #ERR_CODE_TABLE_FULL
    bl      _cmp_put8
    b       .Lcmp_finish

.Lcmp_err_badstate:
    movs    r0, #RESP_CODE_ERR
    bl      _cmp_put8
    movs    r0, #ERR_CODE_BAD_STATE
    bl      _cmp_put8
    b       .Lcmp_finish

.Lcmp_err_illegal:
    movs    r0, #RESP_CODE_ERR
    bl      _cmp_put8
    movs    r0, #ERR_CODE_ILLEGAL_ARG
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
    /* Stack layout (500 bytes -> 36+500=536, 8B aligned):
     *   sp+0..31    secret32 / sha_out32
     *   sp+32..63   peer_pub32
     *   sp+64..247  plain_buf[184]
     *   sp+248..431 msg_body[184]
     *   sp+432      out_push_frame
     *   sp+436      out_ack_pkt
     *   sp+440..471 peer_name32[32]
     *   sp+472      peer_contact_slot (NULL if neighbor)
     *   sp+476      scratch0 / sender_ts
     *   sp+480      scratch1 / txt_type
     *   sp+484      scratch2 / ext_attempt
     */
    sub     sp, sp, #500
    mov     r4, r0                  /* node */
    mov     r5, r1                  /* pkt */
    str     r2, [sp, #432]          /* out_push_frame */
    str     r3, [sp, #436]          /* out_ack_pkt */
    cmp     r3, #0
    beq     1f
    movs    r0, #0
    strh    r0, [r3, #PKT_OFF_PAYLOAD_LEN]
1:
    bl      mc_companion_init_channels

    ldrb    r6, [r5, #PKT_OFF_HEADER]
    lsrs    r6, r6, #MC_PH_TYPE_SHIFT
    ands    r6, r6, #MC_PH_TYPE_MASK

    /* Offer packet to Network Time Sync engine first (#time GRP_DATA beacons,
     * ADVERT FEAT1_TIME_SERVER, and pending ANON_REQ 0x1E RESPONSE / PATH+RESPONSE). */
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
    cmp     r6, #MC_PT_GRP_TXT;    beq .Lrx_grp_txt
    cmp     r6, #MC_PT_GRP_DATA;   beq .Lrx_grp_data
    cmp     r6, #MC_PT_TXT_MSG;    beq .Lrx_txt_msg
    cmp     r6, #MC_PT_ADVERT;     beq .Lrx_advert
    cmp     r6, #MC_PT_ACK;        beq .Lrx_ack
    cmp     r6, #MC_PT_PATH;       beq .Lrx_path
    cmp     r6, #MC_PT_REQ;        beq .Lrx_req
    cmp     r6, #MC_PT_RESPONSE;   beq .Lrx_response
    cmp     r6, #MC_PT_TRACE;      beq .Lrx_trace
    cmp     r6, #MC_PT_CONTROL;    beq .Lrx_control
    cmp     r6, #MC_PT_RAW_CUSTOM; beq .Lrx_raw_custom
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
    cmp     r0, #0
    beq     .Lrx_gd_next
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
    ldrb    r2, [r1, #2]            /* data_len */
    subs    r0, r0, #3
    cmp     r2, r0
    bhi     .Lrx_gd_next
    cmp     r2, #MAX_CHANNEL_DATA_LENGTH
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
    adds    r3, r2, #3              /* dt(2) + len(1) + payload(data_len) */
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
    cmp     r7, #19
    blo     .Lrx_none
    ldrb    r8, [r5, #PKT_OFF_PAYLOAD]
    ldr     r9, =g_comp_channels
    movs    r10, #0
.Lrx_gt_loop:
    cmp     r10, #COMP_MAX_CHANNELS
    bhs     .Lrx_none
    ldrb    r0, [r9, #0]
    cmp     r0, #0
    beq     .Lrx_gt_next
    ldrb    r0, [r9, #1]
    cmp     r0, r8
    bne     .Lrx_gt_next

    adds    r0, r9, #36
    add     r1, sp, #64
    add     r2, r5, #(PKT_OFF_PAYLOAD + 1)
    subs    r3, r7, #1
    bl      mc_mac_then_decrypt
    cmp     r0, #5
    blt     .Lrx_gt_next

    add     r1, sp, #64
    ldrb    r2, [r1, #4]
    lsrs    r2, r2, #2
    cmp     r2, #0
    bne     .Lrx_gt_next

    mov     r11, r0                 /* dec_len */
    add     r6, sp, #248
    movs    r7, #0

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
    strb    r10, [r6, r7]; adds r7, r7, #1
    ldrb    r0, [r5, #PKT_OFF_HEADER]
    and     r0, r0, #MC_PH_ROUTE_MASK
    cmp     r0, #1
    ite     ls
    ldrbls  r0, [r5, #PKT_OFF_PATH_LEN]
    movhi   r0, #0xFF
    strb    r0, [r6, r7]; adds r7, r7, #1
    movs    r0, #0
    strb    r0, [r6, r7]; adds r7, r7, #1

    add     r1, sp, #64
    movs    r2, #0
1:  ldrb    r0, [r1, r2]; strb r0, [r6, r7]; adds r7, r7, #1; adds r2, r2, #1; cmp r2, #4; blo 1b

    movs    r2, #5
2:  cmp     r2, r11
    bhs     3f
    cmp     r7, #COMP_MAX_FRAME_SIZE
    bhs     3f
    ldrb    r0, [r1, r2]
    cmp     r0, #0
    beq     3f
    strb    r0, [r6, r7]
    adds    r7, r7, #1
    adds    r2, r2, #1
    b       2b
3:  subs    r3, r2, #5              /* text_len */
    ldr     r0, [r4, #NODE_OFF_RTC_SEC]
    cmp     r0, #0
    bne     4f
    add     r0, sp, #64
    push    {r3}
    bl      _cmp_get_u32
    pop     {r3}
4:  adds    r1, r9, #4              /* chan->name */
    add     r2, sp, #(64 + 5)       /* text_ptr */
    bl      mc_companion_record_ui_msg

    mov     r0, r6
    mov     r1, r7
    bl      mc_companion_push_msg
    b       .Lrx_emit_msg_waiting

.Lrx_gt_next:
    add     r9, r9, #COMP_CHAN_STRIDE
    adds    r10, r10, #1
    b       .Lrx_gt_loop
    .ltorg

/* --- 2. Direct Text / CLI / Reaction / Signed / PeerData (MC_PT_TXT_MSG = 0x02) --- */
.Lrx_txt_msg:
    mov     r0, sp
    movs    r1, #5
    bl      _rx_decrypt_peer_dg
    cmp     r0, #5
    blt     .Lrx_none
    mov     r8, r0                  /* dec_len */
    add     r0, sp, #64
    bl      _cmp_get_u32
    str     r0, [sp, #476]          /* sender_ts */
    add     r1, sp, #64
    ldrb    r2, [r1, #4]
    lsrs    r2, r2, #2              /* txt_type */
    str     r2, [sp, #480]

    cmp     r2, #MC_TXT_TYPE_PEER_DATA
    beq     .Lrx_dm_peer_data
    cmp     r2, #MC_TXT_TYPE_SIGNED_PLAIN
    beq     .Lrx_dm_signed
    cmp     r2, #MC_TXT_TYPE_PLAIN
    beq     .Lrx_dm_text
    cmp     r2, #MC_TXT_TYPE_CLI_DATA
    beq     .Lrx_dm_text
    cmp     r2, #MC_TXT_TYPE_CLI_COMMAND
    beq     .Lrx_dm_text
    b       .Lrx_none

/* --- 2a. MCRS PEER_DATA (txt_type == 0x38, wire flags == 0xE0 | (attempt & 3)) --- */
.Lrx_dm_peer_data:
    cmp     r8, #8
    blt     .Lrx_none
    add     r1, sp, #64
    ldrb    r0, [r1, #5]
    ldrb    r2, [r1, #6]
    orr     r0, r0, r2, lsl #8      /* app_id */
    cmp     r0, #0
    beq     .Lrx_none
    ldrb    r9, [r1, #7]            /* pay_len */
    cmp     r9, #MCRS_MAX_PEER_DATA_LEN
    bhi     .Lrx_none
    adds    r2, r9, #8
    cmp     r2, r8
    bhi     .Lrx_none

    /* ext_attempt = (8 + pay_len < dec_len) ? plain_buf[8 + pay_len] : 0 */
    movs    r3, #0
    cmp     r2, r8
    it      lo
    ldrblo  r3, [r1, r2]
    str     r3, [sp, #484]

    /* Update contact lastmod if known */
    ldr     r3, [sp, #472]
    cmp     r3, #0
    beq     1f
    ldr     r2, [r4, #NODE_OFF_RTC_SEC]
    str     r2, [r3, #136]
1:
    /* Optional FloodGuard PEER_DATA dedup when g_comp_fg_en != 0 */
    ldr     r2, =g_comp_fg_en
    ldrb    r2, [r2]
    cmp     r2, #0
    beq     .Lrx_pd_queue
    sub     sp, sp, #16
    add     r2, sp, #(16 + 64 + 8)
    str     r2, [sp, #0]
    str     r9, [sp, #4]
    mov     r3, r0                  /* app_id */
    ldr     r0, =g_comp_fg_state
    add     r1, sp, #(16 + 32)      /* peer_pub[0..6] */
    ldr     r2, [sp, #(16 + 476)]   /* sender_ts */
    bl      mc_flood_guard_peer_data
    add     sp, sp, #16
    cmp     r0, #0
    bne     .Lrx_pd_ack             /* duplicate -> still ACK, skip re-queueing! */

.Lrx_pd_queue:
    /* Build 17 + pay_len SUB_SYNC_PEER_DATA frame in sp+248 */
    add     r6, sp, #248
    movs    r0, #MCRS_OPCODE;             strb r0, [r6, #0]
    movs    r0, #MCRS_SUB_SYNC_PEER_DATA; strb r0, [r6, #1]
    ldrb    r0, [r5, #PKT_OFF_SNR];       strb r0, [r6, #2]
    add     r1, sp, #32
    movs    r2, #0
2:  ldrb    r0, [r1, r2]; adds r3, r2, #3; strb r0, [r6, r3]; adds r2, r2, #1; cmp r2, #6; blo 2b
    ldrb    r0, [r5, #PKT_OFF_HEADER]
    and     r0, r0, #MC_PH_ROUTE_MASK
    cmp     r0, #1
    ite     ls
    ldrbls  r0, [r5, #PKT_OFF_PATH_LEN]
    movhi   r0, #0xFF
    strb    r0, [r6, #9]
    add     r1, sp, #64
    movs    r2, #0
3:  ldrb    r0, [r1, r2]; adds r3, r2, #10; strb r0, [r6, r3]; adds r2, r2, #1; cmp r2, #4; blo 3b
    adds    r2, r9, #3              /* app_id(2) + len(1) + pay(pay_len) */
    movs    r3, #0
4:  cmp     r3, r2
    bhs     5f
    adds    r0, r3, #5
    ldrb    r0, [r1, r0]
    adds    r12, r3, #14
    strb    r0, [r6, r12]
    adds    r3, r3, #1
    b       4b
5:  mov     r0, r6
    adds    r1, r9, #17
    bl      mc_mcrs_push_peer_data

.Lrx_pd_ack:
    /* Build auto-ACK = SHA256(plain_buf[0..8+pay_len] || [ext_attempt] || peer_pub32)[0..4] */
    sub     sp, sp, #112
    mov     r0, sp
    bl      mc_sha256_init
    mov     r0, sp
    add     r1, sp, #(112 + 64)
    adds    r2, r9, #8
    bl      mc_sha256_update
    mov     r0, sp
    add     r1, sp, #(112 + 484)    /* &ext_attempt (low byte) */
    movs    r2, #1
    bl      mc_sha256_update
    mov     r0, sp
    add     r1, sp, #(112 + 32)     /* peer_pub32 */
    movs    r2, #32
    bl      mc_sha256_update
    mov     r0, sp
    add     r1, sp, #(112 + 476)    /* store 32B hash? No! Use sp+80 inside sha_ctx? Use msg_body sp+(112+248)! */
    add     r1, sp, #(112 + 248)
    bl      mc_sha256_final
    add     sp, sp, #112

    mov     r0, sp
    movs    r1, #MC_PT_ACK
    add     r2, sp, #248
    movs    r3, #4
    bl      _rx_build_return_pkt

    ldr     r0, [sp, #432]
    cmp     r0, #0
    beq     .Lrx_none
    movs    r1, #COMP_FRAME_OUT;            strb r1, [r0, #0]
    movs    r1, #2;                         strb r1, [r0, #1]
    movs    r1, #0;                         strb r1, [r0, #2]
    movs    r1, #MCRS_PUSH_OPCODE;          strb r1, [r0, #3]
    movs    r1, #MCRS_SUB_PEER_DATA_WAITING; strb r1, [r0, #4]
    movs    r0, #5
    b       .Lrx_ret

/* --- 2b. Signed Plain Text (txt_type == 2) --- */
.Lrx_dm_signed:
    cmp     r8, #9
    blt     .Lrx_none
    movs    r10, #9                 /* text_start = 9 (extra4 at 5..9) */
    b       .Lrx_dm_format

/* --- 2c. Plain (0), CLI_DATA / Reaction (1), CLI_COMMAND (3) --- */
.Lrx_dm_text:
    movs    r10, #5                 /* text_start = 5 */

.Lrx_dm_format:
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
1:  movs    r0, #RESP_CODE_CONTACT_MSG_RX; strb r0, [r6, #0]
    movs    r7, #1
2:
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
    ldr     r2, [sp, #480]          /* txt_type */
    strb    r2, [r6, r7]; adds r7, r7, #1

    add     r1, sp, #64
    movs    r3, #0
4:  ldrb    r0, [r1, r3]; strb r0, [r6, r7]; adds r7, r7, #1; adds r3, r3, #1; cmp r3, #4; blo 4b

    /* Optional 4B signature prefix for SIGNED_PLAIN (r10 == 9) */
    cmp     r10, #9
    bne     5f
    movs    r3, #5
44: ldrb    r0, [r1, r3]; strb r0, [r6, r7]; adds r7, r7, #1; adds r3, r3, #1; cmp r3, #9; blo 44b
5:
    mov     r11, r10
6:  cmp     r11, r8
    bhs     7f
    cmp     r7, #COMP_MAX_FRAME_SIZE
    bhs     7f
    ldrb    r0, [r1, r11]
    cmp     r0, #0
    beq     7f
    strb    r0, [r6, r7]
    adds    r7, r7, #1
    adds    r11, r11, #1
    b       6b
7:
    mov     r0, r6
    mov     r1, r7
    bl      mc_companion_push_msg

    /* Update UI message history & auto-ACK ONLY for human chat (txt_type == 0 or 2)! */
    ldr     r2, [sp, #480]
    cmp     r2, #MC_TXT_TYPE_PLAIN
    beq     .Lrx_dm_chat_ui
    cmp     r2, #MC_TXT_TYPE_SIGNED_PLAIN
    beq     .Lrx_dm_chat_ui
    b       .Lrx_emit_msg_waiting

.Lrx_dm_chat_ui:
    ldr     r3, [sp, #472]
    cmp     r3, #0
    beq     1f
    ldr     r0, [r4, #NODE_OFF_RTC_SEC]
    str     r0, [r3, #136]
1:  ldr     r0, [r4, #NODE_OFF_RTC_SEC]
    cmp     r0, #0
    it      eq
    ldreq   r0, [sp, #476]
    add     r1, sp, #440            /* peer_name32 */
    add     r2, sp, #64
    add     r2, r2, r10             /* text start */
    subs    r3, r11, r10            /* text_len */
    bl      mc_companion_record_ui_msg

    /* Compute ACK = SHA256(plain_buf[0..r11] || (signed ? self_pub32 : peer_pub32))[0..4] */
    sub     sp, sp, #112
    mov     r0, sp
    bl      mc_sha256_init
    mov     r0, sp
    add     r1, sp, #(112 + 64)
    mov     r2, r11
    bl      mc_sha256_update
    ldr     r2, [sp, #(112 + 480)]
    cmp     r2, #MC_TXT_TYPE_SIGNED_PLAIN
    ite     eq
    addeq   r1, r4, #NODE_OFF_PUB_KEY
    addne   r1, sp, #(112 + 32)
    mov     r0, sp
    movs    r2, #32
    bl      mc_sha256_update
    mov     r0, sp
    add     r1, sp, #(112 + 248)
    bl      mc_sha256_final
    add     sp, sp, #112

    mov     r0, sp
    movs    r1, #MC_PT_ACK
    add     r2, sp, #248
    movs    r3, #4
    bl      _rx_build_return_pkt
    b       .Lrx_emit_msg_waiting
    .ltorg

/* --- 3. Advert Received (MC_PT_ADVERT = 0x04) --- */
.Lrx_advert:
    ldrh    r0, [r5, #PKT_OFF_PAYLOAD_LEN]
    cmp     r0, #101
    blo     .Lrx_none

    /* Record inbound AdvertPath (pfx7, path_len, recv_ts, path) in g_comp_adv_paths */
    ldrb    r0, [r5, #PKT_OFF_PATH_LEN]
    bl      _cmp_path_bytes
    cmp     r1, #0
    beq     .Lrx_adv_blob
    mov     r8, r0                  /* path_bytes */
    add     r7, r5, #PKT_OFF_PAYLOAD
    ldr     r1, =g_comp_adv_path_cnt
    ldr     r2, [r1]
    ldr     r3, =g_comp_adv_paths
    movs    r6, #0
.Lrx_ap_scan:
    cmp     r6, r2
    bhs     .Lrx_ap_new
    movs    r0, #0
1:  ldrb    r12, [r7, r0]; ldrb r9, [r3, r0]; cmp r12, r9; bne 2f
    adds    r0, r0, #1; cmp r0, #7; blo 1b
    b       .Lrx_ap_fill
2:  add     r3, r3, #COMP_ADV_PATH_STRIDE
    adds    r6, r6, #1
    b       .Lrx_ap_scan
.Lrx_ap_new:
    cmp     r2, #COMP_MAX_ADV_PATHS
    bhs     .Lrx_ap_ovw
    adds    r6, r2, #1
    str     r6, [r1]
    b       .Lrx_ap_fill
.Lrx_ap_ovw:
    ldr     r3, =g_comp_adv_paths
.Lrx_ap_fill:
    movs    r0, #0
3:  ldrb    r12, [r7, r0]; strb r12, [r3, r0]; adds r0, r0, #1; cmp r0, #7; blo 3b
    ldrb    r0, [r5, #PKT_OFF_PATH_LEN]; strb r0, [r3, #7]
    ldr     r0, [r4, #NODE_OFF_RTC_SEC]; str  r0, [r3, #8]
    movs    r0, #0
4:  cmp     r0, r8; bhs .Lrx_adv_blob
    add     r1, r5, #PKT_OFF_PATH; ldrb r12, [r1, r0]
    adds    r1, r3, #12; strb r12, [r1, r0]
    adds    r0, r0, #1; b 4b

.Lrx_adv_blob:
    /* Store canonical flood raw advert in g_comp_blobs for CMD_SHARE/EXPORT_CONTACT */
    sub     sp, sp, #272
    movs    r0, #0
1:  ldr     r1, [r5, r0]; str r1, [sp, r0]; adds r0, r0, #4; cmp r0, #PKT_STRUCT_SIZE; blo 1b
    movs    r0, #((MC_PT_ADVERT << 2) | MC_ROUTE_FLOOD)
    strb    r0, [sp, #PKT_OFF_HEADER]
    movs    r0, #0
    strh    r0, [sp, #PKT_OFF_TC0]
    strh    r0, [sp, #PKT_OFF_TC1]
    mov     r0, sp
    add     r1, sp, #(4 + 248)      /* reuse msg_body above! sp_orig+248 = sp+272+248 = sp+520 */
    add     r1, sp, #(272 + 248)
    bl      mc_packet_encode
    add     sp, sp, #272
    cmp     r0, #0
    ble     2f
    mov     r2, r0
    add     r0, r5, #PKT_OFF_PAYLOAD
    add     r1, sp, #248
    bl      _cmp_blob_put
2:
    /* Check manual_add_contacts: if manual & not already in contacts -> emit PUSH_CODE_NEW_ADVERT (0x8A) */
    ldr     r0, =g_comp_manual_add
    ldrb    r0, [r0]
    ands    r0, r0, #1
    beq     .Lrx_adv_auto
    /* Check if already in g_comp_contacts */
    movs    r0, #0; str r0, [sp, #0]; add r0, sp, #472; str r0, [sp, #4]
    mov     r0, r4; add r1, r5, #PKT_OFF_PAYLOAD; movs r2, #32; add r3, sp, #32
    bl      _comp_lookup_peer_slot
    cmp     r0, #1
    beq     .Lrx_adv_auto
    /* Check autoadd_cfg bit for adv_type */
    add     r7, r5, #PKT_OFF_PAYLOAD
    ldrb    r1, [r7, #100]
    and     r1, r1, #0x0F
    ldr     r2, =g_comp_autoadd_cfg; ldrb r2, [r2]
    cmp     r1, #1; bne 31f; tst r2, #2; bne .Lrx_adv_auto; b .Lrx_adv_new_push
31: cmp     r1, #2; bne 32f; tst r2, #4; bne .Lrx_adv_auto; b .Lrx_adv_new_push
32: cmp     r1, #3; bne 33f; tst r2, #8; bne .Lrx_adv_auto; b .Lrx_adv_new_push
33: cmp     r1, #4; bne .Lrx_adv_new_push; tst r2, #16; bne .Lrx_adv_auto

.Lrx_adv_new_push:
    /* Emit PUSH_CODE_NEW_ADVERT (0x8A) contact frame (148B body -> 151B wrapped) */
    ldr     r6, [sp, #432]
    cmp     r6, #0
    beq     .Lrx_none
    movs    r0, #0
1:  str     r0, [r6, r0]; adds r0, r0, #4; cmp r0, #156; blo 1b
    movs    r0, #COMP_FRAME_OUT;       strb r0, [r6, #0]
    movs    r0, #148;                  strb r0, [r6, #1]
    movs    r0, #0;                    strb r0, [r6, #2]
    movs    r0, #PUSH_CODE_NEW_ADVERT; strb r0, [r6, #3]
    add     r7, r5, #PKT_OFF_PAYLOAD
    movs    r0, #0
2:  ldrb    r1, [r7, r0]; adds r2, r6, #4; strb r1, [r2, r0]; adds r0, r0, #1; cmp r0, #32; blo 2b
    ldrb    r8, [r7, #100]
    and     r0, r8, #0x0F; strb r0, [r6, #36]   /* adv_type */
    movs    r0, #0xFF;     strb r0, [r6, #38]   /* out_path_len */
    adds    r0, r7, #32; bl _cmp_get_u32
    adds    r1, r6, #135
    strb    r0, [r1, #0]; lsrs r2, r0, #8; strb r2, [r1, #1]
    lsrs    r2, r0, #16; strb r2, [r1, #2]; lsrs r2, r0, #24; strb r2, [r1, #3]
    ldr     r0, [r4, #NODE_OFF_RTC_SEC]
    adds    r1, r6, #147
    strb    r0, [r1, #0]; lsrs r2, r0, #8; strb r2, [r1, #1]
    lsrs    r2, r0, #16; strb r2, [r1, #2]; lsrs r2, r0, #24; strb r2, [r1, #3]
    /* Parse optional lat/lon & name into r6+139..146 and r6+103..134 */
    ldrh    r9, [r5, #PKT_OFF_PAYLOAD_LEN]
    movs    r3, #101
    tst     r8, #MC_ADV_LATLON_MASK
    beq     3f
    adds    r0, r3, #8; cmp r0, r9; bhi 5f
    movs    r0, #0
22: adds    r1, r7, r3; ldrb r1, [r1, r0]; adds r2, r6, #139; strb r1, [r2, r0]; adds r0, r0, #1; cmp r0, #8; blo 22b
    adds    r3, r3, #8
3:  tst     r8, #MC_ADV_FEAT1_MASK; it ne; addne r3, r3, #2
    tst     r8, #MC_ADV_FEAT2_MASK; it ne; addne r3, r3, #2
    tst     r8, #MC_ADV_NAME_MASK;  beq 5f
    movs    r1, #0
4:  cmp     r3, r9; bhs 5f; cmp r1, #31; bhs 5f
    ldrb    r0, [r7, r3]; cmp r0, #0; beq 5f
    adds    r2, r6, #103; strb r0, [r2, r1]
    adds    r1, r1, #1; adds r3, r3, #1; b 4b
5:  movs    r0, #151
    b       .Lrx_ret

.Lrx_adv_auto:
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
    .ltorg

/* --- 4. Delivery ACK Received (MC_PT_ACK = 0x03) --- */
.Lrx_ack:
    ldrh    r0, [r5, #PKT_OFF_PAYLOAD_LEN]
    cmp     r0, #4
    blo     .Lrx_none
    add     r0, r5, #PKT_OFF_PAYLOAD
    bl      _cmp_get_u32
    mov     r6, r0
.Lrx_ack_match:
    movs    r0, #0
    mov     r1, r6
    mov     r2, sp
    bl      mc_ack_table_match
    cmp     r0, #1
    bne     .Lrx_none

    ldr     r0, [sp, #432]
    cmp     r0, #0
    beq     .Lrx_none
    ldr     r2, [r4, #NODE_OFF_UPTIME_MS]
    ldr     r3, [sp, #0]
    subs    r2, r2, r3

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

/* --- 5. Encrypted Request (MC_PT_REQ = 0x00): Telemetry (0x03) & MCRS SUB_INFO (0x70,0x00) --- */
.Lrx_req:
    mov     r0, sp
    movs    r1, #5
    bl      _rx_decrypt_peer_dg
    cmp     r0, #5
    blt     .Lrx_none
    mov     r8, r0                  /* dec_len */
    add     r7, sp, #64
    ldrb    r0, [r7, #4]            /* req_type */
    cmp     r0, #REQ_TYPE_GET_TELEMETRY
    beq     .Lrx_req_telem
    cmp     r0, #MCRS_OPCODE
    beq     .Lrx_req_mcrs
    b       .Lrx_none

.Lrx_req_telem:
    /* Check base telemetry mode in g_comp_telem_modes (bits 0..1: 0=deny, 1=flags, 2=allow_all) */
    ldr     r0, =g_comp_telem_modes; ldrb r0, [r0]
    ands    r0, r0, #3
    beq     .Lrx_none
    cmp     r0, #2
    beq     1f
    ldr     r1, [sp, #472]
    cmp     r1, #0; beq .Lrx_none
    ldrb    r1, [r1, #65]           /* contact flags */
    tst     r1, #2
    beq     .Lrx_none
1:  /* Check requester inverse mask: if (data[5] & 1) != 0, base perm masked out */
    cmp     r8, #6
    blo     2f
    ldrb    r0, [r7, #5]
    tst     r0, #1
    bne     .Lrx_none
2:  /* Build reply in msg_body (sp+248): [sender_ts(4), LPP_ch1(1), LPP_VOLT(116), hi, lo] */
    add     r6, sp, #248
    ldr     r0, [r7, #0]; str r0, [r6, #0]
    movs    r0, #1;       strb r0, [r6, #4]
    movs    r0, #116;     strb r0, [r6, #5]
    ldrh    r0, [r4, #NODE_OFF_BATT_MV]
    adds    r0, r0, #5; movs r1, #10; udiv r0, r0, r1
    lsrs    r1, r0, #8;   strb r1, [r6, #6]
    strb    r0, [r6, #7]
    mov     r0, sp
    movs    r1, #MC_PT_RESPONSE
    mov     r2, r6
    movs    r3, #8
    bl      _rx_build_return_pkt
    b       .Lrx_none

.Lrx_req_mcrs:
    cmp     r8, #6
    blo     .Lrx_none
    ldrb    r0, [r7, #5]
    cmp     r0, #MCRS_SUB_INFO
    bne     .Lrx_none
    add     r6, sp, #248
    ldr     r0, [r7, #0]; str r0, [r6, #0]
    sub     sp, sp, #8
    movs    r0, #64; str r0, [sp, #0]
    mov     r0, r4
    add     r1, sp, #(8 + 64 + 4)   /* [0x70, 0x00] */
    movs    r2, #2
    adds    r3, r6, #4
    bl      mc_mcrs_handle_cmd
    add     sp, sp, #8
    cmp     r0, #0
    beq     .Lrx_none
    adds    r3, r0, #4
    mov     r0, sp
    movs    r1, #MC_PT_RESPONSE
    mov     r2, r6
    bl      _rx_build_return_pkt
    b       .Lrx_none
    .ltorg

/* --- 6. Encrypted Response (MC_PT_RESPONSE = 0x01) --- */
.Lrx_response:
    mov     r0, r4
    mov     r1, r5
    bl      mc_companion_ota_check_rx
    cmp     r0, #0
    bne     .Lrx_none
    mov     r0, sp
    movs    r1, #4
    bl      _rx_decrypt_peer_dg
    cmp     r0, #4
    blt     .Lrx_none
    add     r1, sp, #64             /* data */
    mov     r2, r0                  /* data_len */
    b       .Lrx_handle_resp_data

/* Shared handler: r1 = decrypted response data, r2 = len, peer_pub32 at sp+32 */
.Lrx_handle_resp_data:
    mov     r7, r1
    mov     r8, r2
    mov     r0, r7
    bl      _cmp_get_u32
    mov     r9, r0                  /* tag4 */
    add     r0, sp, #32
    bl      _cmp_get_u32
    mov     r10, r0                 /* prefix4 */

    ldr     r6, [sp, #432]          /* out_push_frame */
    cmp     r6, #0
    beq     .Lrx_none

    /* 1. Pending login match (prefix4 == g_comp_pending_login) */
    ldr     r1, =g_comp_pending_login
    ldr     r0, [r1]
    cmp     r0, #0
    beq     .Lrx_rsp_chk_status
    cmp     r0, r10
    bne     .Lrx_rsp_chk_status
    movs    r0, #0; str r0, [r1]

    cmp     r8, #6
    blo     .Lrx_rsp_chk_srv_login
    ldrb    r0, [r7, #4]; cmp r0, #'O'; bne .Lrx_rsp_chk_srv_login
    ldrb    r0, [r7, #5]; cmp r0, #'K'; bne .Lrx_rsp_chk_srv_login
    /* Legacy repeater "OK" login */
    mov     r0, sp; bl _rx_record_conn
    movs    r0, #COMP_FRAME_OUT;          strb r0, [r6, #0]
    movs    r0, #8;                       strb r0, [r6, #1]
    movs    r0, #0;                       strb r0, [r6, #2]
    movs    r0, #PUSH_CODE_LOGIN_SUCCESS; strb r0, [r6, #3]
    movs    r0, #0;                       strb r0, [r6, #4]
    add     r1, sp, #32; movs r2, #0
1:  ldrb    r0, [r1, r2]; adds r3, r2, #5; strb r0, [r6, r3]; adds r2, r2, #1; cmp r2, #6; blo 1b
    movs    r0, #11
    b       .Lrx_ret

.Lrx_rsp_chk_srv_login:
    cmp     r8, #5
    blo     .Lrx_rsp_login_fail
    ldrb    r0, [r7, #4]
    cmp     r0, #0                  /* RESP_SERVER_LOGIN_OK == 0 */
    bne     .Lrx_rsp_login_fail
    mov     r0, sp; bl _rx_record_conn
    movs    r0, #COMP_FRAME_OUT;          strb r0, [r6, #0]
    movs    r0, #14;                      strb r0, [r6, #1]
    movs    r0, #0;                       strb r0, [r6, #2]
    movs    r0, #PUSH_CODE_LOGIN_SUCCESS; strb r0, [r6, #3]
    movs    r0, #0; cmp r8, #7; it hs; ldrbhs r0, [r7, #6]
    strb    r0, [r6, #4]
    add     r1, sp, #32; movs r2, #0
1:  ldrb    r0, [r1, r2]; adds r3, r2, #5; strb r0, [r6, r3]; adds r2, r2, #1; cmp r2, #6; blo 1b
    strb    r9, [r6, #11]; lsrs r0, r9, #8; strb r0, [r6, #12]
    lsrs    r0, r9, #16; strb r0, [r6, #13]; lsrs r0, r9, #24; strb r0, [r6, #14]
    movs    r0, #0; cmp r8, #8;  it hs; ldrbhs r0, [r7, #7];  strb r0, [r6, #15]
    movs    r0, #0; cmp r8, #13; it hs; ldrbhs r0, [r7, #12]; strb r0, [r6, #16]
    movs    r0, #17
    b       .Lrx_ret

.Lrx_rsp_login_fail:
    movs    r0, #COMP_FRAME_OUT;       strb r0, [r6, #0]
    movs    r0, #8;                    strb r0, [r6, #1]
    movs    r0, #0;                    strb r0, [r6, #2]
    movs    r0, #PUSH_CODE_LOGIN_FAIL; strb r0, [r6, #3]
    movs    r0, #0;                    strb r0, [r6, #4]
    add     r1, sp, #32; movs r2, #0
1:  ldrb    r0, [r1, r2]; adds r3, r2, #5; strb r0, [r6, r3]; adds r2, r2, #1; cmp r2, #6; blo 1b
    movs    r0, #11
    b       .Lrx_ret

.Lrx_rsp_chk_status:
    cmp     r8, #5
    blo     .Lrx_rsp_bin_raw
    ldr     r1, =g_comp_pending_status
    ldr     r0, [r1]
    cmp     r0, #0;   beq .Lrx_rsp_chk_telem
    cmp     r0, r10;  bne .Lrx_rsp_chk_telem
    movs    r0, #0;   str r0, [r1]
    movs    r12, #PUSH_CODE_STATUS_RESPONSE
    b       .Lrx_rsp_pfx6_tail

.Lrx_rsp_chk_telem:
    ldr     r1, =g_comp_pending_telem
    ldr     r0, [r1]
    cmp     r0, #0;   beq .Lrx_rsp_chk_req
    cmp     r0, r9;   bne .Lrx_rsp_chk_req
    movs    r0, #0;   str r0, [r1]
    movs    r12, #PUSH_CODE_TELEM_RESP

.Lrx_rsp_pfx6_tail:
    subs    r2, r8, #4
    cmp     r2, #168; it hi; movhi r2, #168
    adds    r1, r2, #8
    movs    r0, #COMP_FRAME_OUT; strb r0, [r6, #0]
    strb    r1, [r6, #1]
    movs    r0, #0;              strb r0, [r6, #2]
    strb    r12, [r6, #3]
    strb    r0, [r6, #4]
    add     r1, sp, #32; movs r3, #0
1:  ldrb    r0, [r1, r3]; adds r12, r3, #5; strb r0, [r6, r12]; adds r3, r3, #1; cmp r3, #6; blo 1b
    movs    r3, #0
2:  cmp     r3, r2; bhs 3f
    adds    r0, r3, #4; ldrb r0, [r7, r0]
    adds    r12, r3, #11; strb r0, [r6, r12]
    adds    r3, r3, #1; b 2b
3:  adds    r0, r2, #11
    b       .Lrx_ret

.Lrx_rsp_chk_req:
    ldr     r1, =g_comp_pending_req
    ldr     r0, [r1]
    cmp     r0, r9
    it      eq
    moveq   r0, #0
    it      eq
    streq   r0, [r1]

.Lrx_rsp_bin_raw:
    /* [PUSH_CODE_BINARY_RESPONSE (0x8C), 0, data[0..r8]] */
    cmp     r8, #174; it hi; movhi r8, #174
    adds    r1, r8, #2
    movs    r0, #COMP_FRAME_OUT;            strb r0, [r6, #0]
    strb    r1, [r6, #1]
    movs    r0, #0;                         strb r0, [r6, #2]
    movs    r0, #PUSH_CODE_BINARY_RESPONSE; strb r0, [r6, #3]
    movs    r0, #0;                         strb r0, [r6, #4]
    movs    r3, #0
1:  cmp     r3, r8; bhs 2f
    ldrb    r0, [r7, r3]; adds r12, r3, #5; strb r0, [r6, r12]
    adds    r3, r3, #1; b 1b
2:  adds    r0, r8, #5
    b       .Lrx_ret
    .ltorg

/* --- 7. Return Path + Embedded ACK / Response / Discovery (MC_PT_PATH = 0x08) --- */
.Lrx_path:
    mov     r0, sp
    movs    r1, #2
    bl      _rx_decrypt_peer_dg
    cmp     r0, #2
    blt     .Lrx_none
    mov     r8, r0                  /* dec_len */
    add     r7, sp, #64
    ldrb    r1, [r7, #0]            /* out_path_len */
    mov     r0, r1
    push    {r1}
    bl      _cmp_path_bytes
    pop     {r1}
    cmp     r1, #0xFF
    beq     .Lrx_none
    /* Note: _cmp_path_bytes returned r0=out_bytes, r1_clobbered -> recheck valid */
    ldrb    r1, [r7, #0]
    lsrs    r2, r1, #6
    cmp     r2, #3
    beq     .Lrx_none
    mov     r2, r0                  /* out_bytes */
    adds    r3, r2, #1              /* k = 1 + out_bytes */
    cmp     r3, r8
    bhs     .Lrx_none

    ldrb    r12, [r7, r3]           /* extra_type */
    and     r12, r12, #0x0F

    /* Check pending path discovery FIRST (companion.rs:1918): does NOT overwrite contact out_path! */
    cmp     r12, #MC_PT_RESPONSE
    bne     .Lrx_path_store
    adds    r0, r3, #5
    cmp     r0, r8
    bhi     .Lrx_path_store
    ldr     r0, =g_comp_pending_disc
    ldr     r0, [r0]
    cmp     r0, #0
    beq     .Lrx_path_store
    push    {r1, r2, r3}
    adds    r0, r7, r3
    adds    r0, r0, #1
    bl      _cmp_get_u32
    mov     r9, r0
    pop     {r1, r2, r3}
    ldr     r0, =g_comp_pending_disc
    ldr     r10, [r0]
    cmp     r9, r10
    bne     .Lrx_path_store
    movs    r9, #0
    str     r9, [r0]
    /* Emit [0x8D, 0, pfx6, out_path_len, out_path..., in_path_len, in_path...] */
    ldr     r6, [sp, #432]
    cmp     r6, #0
    beq     .Lrx_none
    ldrb    r0, [r5, #PKT_OFF_PATH_LEN]
    push    {r1, r2}
    bl      _cmp_path_bytes
    mov     r9, r0                  /* in_bytes */
    mov     r10, r1                 /* valid */
    pop     {r1, r2}
    cmp     r10, #0
    beq     .Lrx_none
    movs    r0, #COMP_FRAME_OUT;                strb r0, [r6, #0]
    adds    r0, r2, r9
    adds    r0, r0, #10
    strb    r0, [r6, #1]
    movs    r0, #0;                             strb r0, [r6, #2]
    movs    r0, #PUSH_CODE_PATH_DISCOVERY_RESP; strb r0, [r6, #3]
    movs    r0, #0;                             strb r0, [r6, #4]
    add     r10, sp, #32; movs r3, #0
1:  ldrb    r0, [r10, r3]; adds r11, r3, #5; strb r0, [r6, r11]; adds r3, r3, #1; cmp r3, #6; blo 1b
    strb    r1, [r6, #11]
    movs    r3, #0
2:  cmp     r3, r2; bhs 3f
    adds    r0, r3, #1; ldrb r0, [r7, r0]
    adds    r11, r3, #12; strb r0, [r6, r11]
    adds    r3, r3, #1; b 2b
3:  adds    r11, r2, #12
    ldrb    r0, [r5, #PKT_OFF_PATH_LEN]
    strb    r0, [r6, r11]; adds r11, r11, #1
    movs    r3, #0
4:  cmp     r3, r9; bhs 5f
    add     r0, r5, #PKT_OFF_PATH; ldrb r0, [r0, r3]
    strb    r0, [r6, r11]; adds r11, r11, #1
    adds    r3, r3, #1; b 4b
5:  mov     r0, r11
    b       .Lrx_ret

.Lrx_path_store:
    ldr     r6, [sp, #472]          /* contact slot */
    cmp     r6, #0
    beq     .Lrx_path_chk_extra
    strb    r1, [r6, #66]
    ldr     r0, [r4, #NODE_OFF_RTC_SEC]
    str     r0, [r6, #136]
    movs    r0, #0
1:  cmp     r0, r2; bhs .Lrx_path_chk_extra
    adds    r10, r0, #1; ldrb r10, [r7, r10]
    adds    r11, r6, #68; strb r10, [r11, r0]
    adds    r0, r0, #1; b 1b

.Lrx_path_chk_extra:
    ldrb    r0, [r7, r3]
    and     r0, r0, #0x0F
    cmp     r0, #MC_PT_ACK
    beq     .Lrx_path_emb_ack
    cmp     r0, #MC_PT_RESPONSE
    beq     .Lrx_path_emb_resp
    b       .Lrx_path_upd_only

.Lrx_path_emb_ack:
    adds    r3, r3, #1
    adds    r0, r3, #4
    cmp     r0, r8
    bhi     .Lrx_path_upd_only
    add     r0, r7, r3
    bl      _cmp_get_u32
    mov     r6, r0
    b       .Lrx_ack_match

.Lrx_path_emb_resp:
    adds    r3, r3, #1
    cmp     r3, r8
    bhs     .Lrx_path_upd_only
    add     r1, r7, r3
    subs    r2, r8, r3
    b       .Lrx_handle_resp_data

.Lrx_path_upd_only:
    ldr     r6, [sp, #472]
    cmp     r6, #0
    beq     .Lrx_none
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
    .ltorg

/* --- 8. Trace Completed Locally (MC_PT_TRACE = 0x09) -> PUSH_CODE_TRACE_DATA (0x89) --- */
.Lrx_trace:
    ldrh    r7, [r5, #PKT_OFF_PAYLOAD_LEN]
    cmp     r7, #9
    blo     .Lrx_none
    ldr     r6, [sp, #432]
    cmp     r6, #0
    beq     .Lrx_none
    subs    r8, r7, #9              /* hash_bytes */
    add     r9, r5, #PKT_OFF_PAYLOAD
    ldrb    r10, [r9, #8]           /* flags */
    and     r0, r10, #3
    lsrs    r11, r8, r0             /* n_hops = hash_bytes >> path_sz */
    ldrb    r0, [r5, #PKT_OFF_PATH_LEN]
    cmp     r11, r0
    it      hi
    movhi   r11, r0                 /* n_snrs */
    adds    r0, r8, r11
    adds    r0, r0, #13             /* body_len = 12 + hash_bytes + n_snrs + 1 */
    cmp     r0, #COMP_MAX_FRAME_SIZE
    bhi     .Lrx_none

    movs    r1, #COMP_FRAME_OUT;       strb r1, [r6, #0]
    strb    r0, [r6, #1]
    movs    r1, #0;                    strb r1, [r6, #2]
    movs    r1, #PUSH_CODE_TRACE_DATA; strb r1, [r6, #3]
    movs    r1, #0;                    strb r1, [r6, #4]
    strb    r8, [r6, #5]
    strb    r10, [r6, #6]
    movs    r1, #0
1:  ldrb    r2, [r9, r1]; adds r3, r1, #7; strb r2, [r6, r3]; adds r1, r1, #1; cmp r1, #8; blo 1b
    movs    r1, #0
2:  cmp     r1, r8; bhs 3f
    adds    r2, r1, #9; ldrb r2, [r9, r2]
    adds    r3, r1, #15; strb r2, [r6, r3]
    adds    r1, r1, #1; b 2b
3:  adds    r3, r8, #15
    movs    r1, #0
4:  cmp     r1, r11; bhs 5f
    add     r2, r5, #PKT_OFF_PATH; ldrb r2, [r2, r1]
    strb    r2, [r6, r3]; adds r3, r3, #1
    adds    r1, r1, #1; b 4b
5:  ldrb    r2, [r5, #PKT_OFF_SNR]
    strb    r2, [r6, r3]
    adds    r0, r3, #1
    b       .Lrx_ret

/* --- 9. Control Data (MC_PT_CONTROL = 0x0B) & Raw Custom (MC_PT_RAW_CUSTOM = 0x0F) --- */
.Lrx_control:
    movs    r8, #PUSH_CODE_CONTROL_DATA
    ldrb    r9, [r5, #PKT_OFF_PATH_LEN]
    b       .Lrx_ctl_raw_common

.Lrx_raw_custom:
    movs    r8, #PUSH_CODE_RAW_DATA
    movs    r9, #0xFF

.Lrx_ctl_raw_common:
    ldr     r6, [sp, #432]
    cmp     r6, #0
    beq     .Lrx_none
    ldrh    r7, [r5, #PKT_OFF_PAYLOAD_LEN]
    adds    r0, r7, #4
    cmp     r0, #COMP_MAX_FRAME_SIZE
    bhi     .Lrx_none
    movs    r1, #COMP_FRAME_OUT; strb r1, [r6, #0]
    strb    r0, [r6, #1]
    movs    r1, #0;              strb r1, [r6, #2]
    strb    r8, [r6, #3]
    ldrb    r1, [r5, #PKT_OFF_SNR];  strb r1, [r6, #4]
    ldrb    r1, [r5, #PKT_OFF_RSSI]; rsbs r1, r1, #0; strb r1, [r6, #5]
    strb    r9, [r6, #6]
    movs    r1, #0
1:  cmp     r1, r7; bhs 2f
    add     r2, r5, #PKT_OFF_PAYLOAD; ldrb r2, [r2, r1]
    adds    r3, r1, #7; strb r2, [r6, r3]
    adds    r1, r1, #1; b 1b
2:  adds    r0, r7, #7
    b       .Lrx_ret

.Lrx_emit_msg_waiting:
    ldr     r0, [sp, #432]
    cmp     r0, #0
    beq     .Lrx_none
    movs    r1, #COMP_FRAME_OUT;        strb r1, [r0, #0]
    movs    r1, #1;                     strb r1, [r0, #1]
    movs    r1, #0;                     strb r1, [r0, #2]
    movs    r1, #PUSH_CODE_MSG_WAITING; strb r1, [r0, #3]
    movs    r0, #4
    b       .Lrx_ret

.Lrx_none:
    movs    r0, #0
.Lrx_ret:
    add     sp, sp, #500
    pop     {r4-r11, pc}
    .size mc_companion_rx_packet, . - mc_companion_rx_packet
    .ltorg

/* ---- Internal RX Helper: Decrypt peer datagram (r4=node, r5=pkt, r0=frame_sp, r1=min_dec_len)
 * Populates secret32@+0, peer_pub32@+32, plain_buf@+64, peer_name32@+440, slot_ptr@+472.
 * Returns dec_len (>= min_dec_len) or 0 on no match. ---- */
    .type _rx_decrypt_peer_dg, %function
    .thumb_func
_rx_decrypt_peer_dg:
    push    {r6-r11, lr}
    mov     r6, r0                  /* frame_sp */
    mov     r11, r1                 /* min_dec_len */
    ldrh    r7, [r5, #PKT_OFF_PAYLOAD_LEN]
    cmp     r7, #20
    blo     .Lrdpd_miss
    ldrb    r0, [r5, #(PKT_OFF_PAYLOAD + 0)]
    ldrb    r1, [r4, #NODE_OFF_PUB_KEY]
    cmp     r0, r1
    bne     .Lrdpd_miss

    ldrb    r8, [r5, #(PKT_OFF_PAYLOAD + 1)] /* src_hash */
    ldr     r9, =g_comp_contact_cnt
    ldr     r9, [r9]
    ldr     r0, [r4, #NODE_OFF_NEIGHBOR_COUNT]
    cmp     r0, #NEIGHBOR_MAX; it hi; movhi r0, #NEIGHBOR_MAX
    add     r12, r9, r0
    movs    r10, #0

.Lrdpd_loop:
    cmp     r10, r12
    bhs     .Lrdpd_miss
    push    {r12}
    cmp     r10, r9
    bhs     .Lrdpd_nbr
    ldr     r0, =g_comp_contacts
    movs    r1, #COMP_CONT_STRIDE
    mla     r3, r10, r1, r0
    ldrb    r0, [r3, #0]
    cmp     r0, r8
    bne     .Lrdpd_next
    str     r3, [r6, #472]          /* contact slot ptr */
    mov     r1, r3
    b       .Lrdpd_try
.Lrdpd_nbr:
    movs    r0, #0
    str     r0, [r6, #472]
    sub     r0, r10, r9
    movs    r1, #NEIGHBOR_STRIDE
    add     r3, r4, #NODE_OFF_NEIGHBORS
    mla     r3, r0, r1, r3
    ldrb    r0, [r3, #0]
    cmp     r0, r8
    bne     .Lrdpd_next
    mov     r1, r3
.Lrdpd_try:
    movs    r2, #0
1:  ldrb    r0, [r1, r2]; add r3, r6, #32; strb r0, [r3, r2]; adds r2, r2, #1; cmp r2, #32; blo 1b
    add     r0, r4, #NODE_OFF_PRV_KEY
    add     r1, r6, #32
    mov     r2, r6
    bl      mc_ed25519_key_exchange
    cmp     r0, #0
    beq     .Lrdpd_next
    mov     r0, r6
    add     r1, r6, #64
    add     r2, r5, #(PKT_OFF_PAYLOAD + 2)
    subs    r3, r7, #2
    bl      mc_mac_then_decrypt
    cmp     r0, r11
    blt     .Lrdpd_next

    pop     {r12}
    mov     r7, r0                  /* save dec_len */
    ldr     r3, [r6, #472]
    cmp     r3, #0
    beq     .Lrdpd_hex_name
    ldrb    r0, [r3, #32]
    cmp     r0, #0
    beq     .Lrdpd_hex_name
    movs    r2, #0
2:  adds    r0, r3, #32; ldrb r0, [r0, r2]; add r1, r6, #440; strb r0, [r1, r2]
    adds    r2, r2, #1; cmp r2, #32; blo 2b
    mov     r0, r7
    pop     {r6-r11, pc}
.Lrdpd_hex_name:
    add     r0, r6, #32
    add     r1, r6, #440
    bl      _cmp_fmt_short_hex
    mov     r0, r7
    pop     {r6-r11, pc}

.Lrdpd_next:
    pop     {r12}
    adds    r10, r10, #1
    b       .Lrdpd_loop
.Lrdpd_miss:
    movs    r0, #0
    pop     {r6-r11, pc}

/* ---- Internal RX Helper: Record server connection in g_comp_conns (r0=frame_sp) ---- */
    .type _rx_record_conn, %function
    .thumb_func
_rx_record_conn:
    push    {r4-r7, lr}
    add     r4, r0, #32             /* peer_pub32 */
    ldr     r5, =g_comp_conn_cnt
    ldr     r6, [r5]
    ldr     r7, =g_comp_conns
    movs    r1, #0
1:  cmp     r1, r6; bhs 3f
    movs    r2, #0
2:  ldrb    r3, [r4, r2]; ldrb r12, [r7, r2]; cmp r3, r12; bne 22f
    adds    r2, r2, #1; cmp r2, #32; blo 2b
    b       5f
22: add     r7, r7, #COMP_CONN_STRIDE
    adds    r1, r1, #1; b 1b
3:  cmp     r6, #COMP_MAX_CONNS; bhs 4f
    adds    r0, r6, #1; str r0, [r5]; b 5f
4:  ldr     r7, =g_comp_conns
5:  movs    r2, #0
6:  ldrb    r3, [r4, r2]; strb r3, [r7, r2]; adds r2, r2, #1; cmp r2, #32; blo 6b
    movs    r0, #1; str r0, [r7, #32]
    pop     {r4-r7, pc}

/* ---- Internal RX Helper: Build auto-return Packet (ACK / RESPONSE / PATH+extra)
 * r0=frame_sp, r1=extra_type (MC_PT_ACK or MC_PT_RESPONSE), r2=extra_ptr, r3=extra_len
 * Uses r4=node, r5=rx_pkt. ---- */
    .type _rx_build_return_pkt, %function
    .thumb_func
_rx_build_return_pkt:
    push    {r6-r11, lr}
    sub     sp, sp, #196
    mov     r6, r0                  /* frame_sp */
    mov     r7, r1                  /* extra_type */
    mov     r8, r2                  /* extra_ptr */
    mov     r9, r3                  /* extra_len */
    ldr     r10, [r6, #436]         /* out_ack_pkt */
    cmp     r10, #0
    beq     .Lrbr_done

    movs    r0, #0
    str     r0, [r10, #0]; str r0, [r10, #4]; str r0, [r10, #8]

    /* Check if rx_pkt was flood AND sender is in g_comp_contacts */
    ldrb    r0, [r5, #PKT_OFF_HEADER]
    and     r0, r0, #MC_PH_ROUTE_MASK
    cmp     r0, #1
    bhi     .Lrbr_non_path
    ldr     r0, [r6, #472]          /* contact slot */
    cmp     r0, #0
    beq     .Lrbr_non_path
    /* For MC_PT_ACK, require hops > 0 (Guard 2: 0-hop flood ACK uses 4B MC_PT_ACK) */
    cmp     r7, #MC_PT_ACK
    bne     1f
    ldrb    r0, [r5, #PKT_OFF_PATH_LEN]
    ands    r0, r0, #MC_PATH_HASH_COUNT_MASK
    beq     .Lrbr_non_path
1:  ldrb    r0, [r5, #PKT_OFF_PATH_LEN]
    bl      _cmp_path_bytes
    cmp     r1, #0
    beq     .Lrbr_non_path
    mov     r11, r0                 /* path_bytes */
    adds    r0, r11, r9
    adds    r0, r0, #2
    cmp     r0, #160
    bhi     .Lrbr_non_path

    /* Build MC_PT_PATH return packet: [dest_hash, self_hash, EtM(secret32, [plen, path..., extra_type, extra...])] */
    ldrb    r0, [r5, #PKT_OFF_PATH_LEN]
    strb    r0, [sp, #0]
    movs    r1, #0
2:  cmp     r1, r11; bhs 3f
    add     r2, r5, #PKT_OFF_PATH; ldrb r0, [r2, r1]
    adds    r2, sp, #1; strb r0, [r2, r1]
    adds    r1, r1, #1; b 2b
3:  adds    r2, r11, #1
    strb    r7, [sp, r2]
    adds    r2, r2, #1
    movs    r1, #0
4:  cmp     r1, r9; bhs 5f
    ldrb    r0, [r8, r1]
    adds    r3, r2, r1; strb r0, [sp, r3]
    adds    r1, r1, #1; b 4b
5:  adds    r3, r2, r9
    movs    r0, #((MC_PT_PATH << 2) | MC_ROUTE_FLOOD)
    strb    r0, [r10, #PKT_OFF_HEADER]
    ldrb    r0, [r6, #32];             strb r0, [r10, #(PKT_OFF_PAYLOAD + 0)]
    ldrb    r0, [r4, #NODE_OFF_PUB_KEY]; strb r0, [r10, #(PKT_OFF_PAYLOAD + 1)]
    mov     r0, r6                  /* secret32 */
    add     r1, r10, #(PKT_OFF_PAYLOAD + 2)
    mov     r2, sp
    bl      mc_encrypt_then_mac
    adds    r0, r0, #2
    strh    r0, [r10, #PKT_OFF_PAYLOAD_LEN]
    mov     r0, r10
    bl      _cmp_apply_flood_scope
    b       .Lrbr_mark

.Lrbr_non_path:
    cmp     r7, #MC_PT_ACK
    bne     .Lrbr_resp_dg
    movs    r0, #(MC_PT_ACK << 2)
    strb    r0, [r10, #PKT_OFF_HEADER]
    movs    r0, #4
    strh    r0, [r10, #PKT_OFF_PAYLOAD_LEN]
    mov     r0, r8; bl _cmp_get_u32
    str     r0, [r10, #PKT_OFF_PAYLOAD]
    b       .Lrbr_route_slot

.Lrbr_resp_dg:
    movs    r0, #(MC_PT_RESPONSE << 2)
    strb    r0, [r10, #PKT_OFF_HEADER]
    ldrb    r0, [r6, #32];               strb r0, [r10, #(PKT_OFF_PAYLOAD + 0)]
    ldrb    r0, [r4, #NODE_OFF_PUB_KEY]; strb r0, [r10, #(PKT_OFF_PAYLOAD + 1)]
    mov     r0, r6
    add     r1, r10, #(PKT_OFF_PAYLOAD + 2)
    mov     r2, r8
    mov     r3, r9
    bl      mc_encrypt_then_mac
    adds    r0, r0, #2
    strh    r0, [r10, #PKT_OFF_PAYLOAD_LEN]

.Lrbr_route_slot:
    ldr     r11, [r6, #472]         /* contact slot */
    cmp     r11, #0
    beq     .Lrbr_flood
    ldrb    r0, [r11, #66]
    cmp     r0, #OUT_PATH_UNKNOWN
    beq     .Lrbr_flood
    bl      _cmp_path_bytes
    cmp     r1, #0
    beq     .Lrbr_flood
    ldrb    r1, [r10, #PKT_OFF_HEADER]
    orr     r1, r1, #MC_ROUTE_DIRECT
    strb    r1, [r10, #PKT_OFF_HEADER]
    ldrb    r1, [r11, #66]
    strb    r1, [r10, #PKT_OFF_PATH_LEN]
    movs    r1, #0
1:  cmp     r1, r0; bhs .Lrbr_mark
    adds    r2, r11, #68; ldrb r2, [r2, r1]
    add     r3, r10, #PKT_OFF_PATH; strb r2, [r3, r1]
    adds    r1, r1, #1; b 1b

.Lrbr_flood:
    ldrb    r1, [r10, #PKT_OFF_HEADER]
    orr     r1, r1, #MC_ROUTE_FLOOD
    strb    r1, [r10, #PKT_OFF_HEADER]
    movs    r0, #0
    strb    r0, [r10, #PKT_OFF_PATH_LEN]
    mov     r0, r10
    bl      _cmp_apply_flood_scope

.Lrbr_mark:
    mov     r0, r4
    mov     r1, r10
    bl      _cmp_mark_own_pkt

.Lrbr_done:
    add     sp, sp, #196
    pop     {r6-r11, pc}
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
    .global g_comp_ota_roots
    .global g_comp_ota_owners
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
    ldr     r1, =.Lk_screen;    bl _mfl_match_pfx; cmp r0, #0; bne .Lmfl_k_screen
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

.Lmfl_k_screen:
    movs    r1, #1
    bl      _mfl_parse_scaled
    cmp     r0, #2
    it      hi
    movhi   r0, #0
    ldr     r1, =g_comp_screen_mode
    strb    r0, [r1]
    ldr     r1, =g_comp_screen_dirty
    movs    r0, #1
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

    .weak mc_mcrs_push_peer_data
    .type mc_mcrs_push_peer_data, %function
    .thumb_func
mc_mcrs_push_peer_data:
    movs    r0, #0
    bx      lr

    .weak mc_flood_guard_peer_data
    .type mc_flood_guard_peer_data, %function
    .thumb_func
mc_flood_guard_peer_data:
    movs    r0, #0
    bx      lr

    .weak g_ui_ota_src
    .weak g_ui_ota_ver
    .weak mc_ota_handle_req

/* ============================================================================
 * Companion On-Device OTA Check Engine & Advert Feedback Timer
 *   void mc_companion_note_advert(const NodeState *node)
 *   u32  mc_companion_ota_check_trigger(NodeState *node, void *ota_sess, Packet *out_pkt)
 *   u32  mc_companion_ota_check_poll(NodeState *node)
 *   u32  mc_companion_ota_check_rx(NodeState *node, const Packet *pkt)
 * ============================================================================ */
    .section .text.mc_companion_ota_check, "ax", %progbits
    .global mc_companion_note_advert
    .type mc_companion_note_advert, %function
    .thumb_func
mc_companion_note_advert:
    ldr     r1, =g_ui_adv_feedback
    movs    r2, #1
    strb    r2, [r1]
    ldr     r1, =g_ota_chk_ctx
    strb    r2, [r1, #23]
    movs    r2, #0
    cmp     r0, #0
    it      ne
    ldrne   r2, [r0, #NODE_OFF_UPTIME_MS]
    str     r2, [r1, #16]
    ldr     r1, =g_comp_screen_dirty
    movs    r2, #1
    strb    r2, [r1]
    bx      lr
    .size mc_companion_note_advert, . - mc_companion_note_advert

    .global mc_companion_ota_check_poll
    .type mc_companion_ota_check_poll, %function
    .thumb_func
mc_companion_ota_check_poll:
    cmp     r0, #0
    beq     .Locp_ret0
    ldr     r1, [r0, #NODE_OFF_UPTIME_MS]
    ldr     r2, =g_ota_chk_ctx
    movs    r0, #0                  /* changed = 0 */

    /* 1. Auto-clear g_ui_adv_feedback after 2500 ms */
    ldr     r3, =g_ui_adv_feedback
    ldrb    r12, [r3]
    cmp     r12, #0
    bne     .Locp_adv_on
    movs    r12, #0
    strb    r12, [r2, #23]
    b       .Locp_chk
.Locp_adv_on:
    ldrb    r12, [r2, #23]
    cmp     r12, #0
    bne     1f
    movs    r12, #1
    strb    r12, [r2, #23]
    str     r1, [r2, #16]
    b       .Locp_chk
1:  ldr     r12, [r2, #16]
    subs    r12, r1, r12
    movw    r3, #2500
    cmp     r12, r3
    blo     .Locp_chk
    ldr     r3, =g_ui_adv_feedback
    movs    r12, #0
    strb    r12, [r3]
    strb    r12, [r2, #23]
    movs    r0, #1

.Locp_chk:
    /* 2. Check pending OTA check timer */
    ldrb    r3, [r2, #20]           /* active */
    cmp     r3, #0
    beq     .Locp_done
    ldr     r3, [r2, #0]            /* start_ms */
    subs    r3, r1, r3
    ldr     r12, [r2, #4]           /* wait_ms */
    cmp     r3, r12
    blo     .Locp_done
    ldrb    r3, [r2, #21]           /* pending_res */
    movs    r12, #0
    strb    r12, [r2, #20]          /* active = 0 */
    ldr     r1, =g_ui_ota_chk
    strb    r3, [r1]
    movs    r0, #1

.Locp_done:
    cmp     r0, #0
    beq     2f
    ldr     r1, =g_comp_screen_dirty
    movs    r2, #1
    strb    r2, [r1]
2:  bx      lr
.Locp_ret0:
    movs    r0, #0
    bx      lr
    .size mc_companion_ota_check_poll, . - mc_companion_ota_check_poll

    .global mc_companion_ota_check_trigger
    .type mc_companion_ota_check_trigger, %function
    .thumb_func
mc_companion_ota_check_trigger:
    push    {r4-r11, lr}            /* 36B */
    sub     sp, sp, #148            /* 36+148 = 184B (8B aligned) */
    cmp     r0, #0
    beq     .Loct_ret0
    mov     r4, r0                  /* node */
    str     r1, [sp, #112]          /* ota_sess */
    str     r2, [sp, #116]          /* out_pkt */

    /* Immediately switch UI to OTA_CHK_CHECKING (1) so hold press responds at once */
    ldr     r0, =g_ui_ota_chk
    movs    r1, #OTA_CHK_CHECKING
    strb    r1, [r0]
    ldr     r0, =g_comp_screen_dirty
    movs    r1, #1
    strb    r1, [r0]

    ldr     r5, =g_ota_chk_ctx

    /* Require at least 1 pinned OTA root key */
    ldr     r0, =g_comp_ota_policy
    ldr     r0, [r0, #4]            /* roots_count */
    cmp     r0, #0
    bne     .Loct_scan_nb
    movs    r6, #OTA_CHK_NO_ROOT
    b       .Loct_arm_local

.Loct_scan_nb:
    /* Find highest-SNR direct (0-hop) Repeater neighbor */
    ldr     r6, [r4, #NODE_OFF_NEIGHBOR_COUNT]
    cmp     r6, #NEIGHBOR_MAX
    it      hi
    movhi   r6, #NEIGHBOR_MAX
    movs    r0, #0
    str     r0, [sp, #120]          /* best_nb = NULL */
    str     r0, [sp, #124]          /* best_ct = NULL */
    mvn     r7, #0x7F               /* best_snr = -128 */
    add     r8, r4, #NODE_OFF_NEIGHBORS
    movs    r9, #0                  /* nb_idx */

.Loct_nb_lp:
    cmp     r9, r6
    bhs     .Loct_nb_done
    ldrb    r0, [r8, #38]           /* hops */
    cmp     r0, #0
    bne     .Loct_nb_nxt

    /* Match against g_comp_contacts for saved name / adv_type */
    ldr     r10, =g_comp_contact_cnt
    ldr     r10, [r10]
    ldr     r11, =g_comp_contacts
    movs    r1, #0                  /* matched_ct = NULL */
    movs    r2, #0
.Loct_ct_lp:
    cmp     r2, r10
    bhs     .Loct_ct_done
    movs    r3, #0
1:  ldrb    r0, [r8, r3]
    ldrb    r12, [r11, r3]
    cmp     r0, r12
    bne     2f
    adds    r3, r3, #1
    cmp     r3, #32
    blo     1b
    mov     r1, r11
    b       .Loct_ct_done
2:  add     r11, r11, #COMP_CONT_STRIDE
    adds    r2, r2, #1
    b       .Loct_ct_lp

.Loct_ct_done:
    ldrb    r0, [r8, #39]           /* advert flags */
    and     r0, r0, #0x0F
    cmp     r0, #MC_ADV_TYPE_REPEATER
    beq     .Loct_is_rptr
    cmp     r1, #0
    beq     .Loct_nb_nxt
    ldrb    r0, [r1, #64]           /* ct->adv_type */
    cmp     r0, #MC_ADV_TYPE_REPEATER
    bne     .Loct_nb_nxt

.Loct_is_rptr:
    ldrsb   r0, [r8, #36]           /* signed snr */
    ldr     r2, [sp, #120]
    cmp     r2, #0
    beq     .Loct_nb_win
    cmp     r0, r7
    ble     .Loct_nb_nxt
.Loct_nb_win:
    mov     r7, r0
    str     r8, [sp, #120]
    str     r1, [sp, #124]

.Loct_nb_nxt:
    add     r8, r8, #NEIGHBOR_STRIDE
    adds    r9, r9, #1
    b       .Loct_nb_lp

.Loct_nb_done:
    ldr     r8, [sp, #120]          /* best_nb */
    cmp     r8, #0
    beq     .Loct_no_rptr
    ldr     r9, [sp, #116]          /* out_pkt */
    cmp     r9, #0
    beq     .Loct_no_rptr

    /* Derive X25519 shared secret into g_ota_chk_ctx.secret32 (r5 + 24) */
    add     r0, r4, #NODE_OFF_PRV_KEY
    mov     r1, r8
    adds    r2, r5, #24
    bl      mc_ed25519_key_exchange
    cmp     r0, #0
    beq     .Loct_no_rptr

    /* Populate g_ui_ota_src with repeater contact name or #XXXX pubkey prefix */
    ldr     r0, =g_ui_ota_src
    cmp     r0, #0
    beq     .Loct_src_done
    ldr     r1, [sp, #124]          /* best_ct */
    cmp     r1, #0
    beq     .Loct_src_hex
    ldrb    r2, [r1, #32]
    cmp     r2, #0
    beq     .Loct_src_hex
    adds    r1, r1, #32
    movs    r2, #0
3:  cmp     r2, #23
    bhs     4f
    ldrb    r3, [r1, r2]
    cmp     r3, #0
    beq     4f
    strb    r3, [r0, r2]
    adds    r2, r2, #1
    b       3b
4:  movs    r3, #0
    strb    r3, [r0, r2]
    b       .Loct_src_done

.Loct_src_hex:
    ldr     r2, =.Ls_hex_upper
    movs    r3, #'#'
    strb    r3, [r0, #0]
    ldrb    r1, [r8, #0]
    lsrs    r3, r1, #4
    ldrb    r3, [r2, r3]
    strb    r3, [r0, #1]
    and     r3, r1, #0x0F
    ldrb    r3, [r2, r3]
    strb    r3, [r0, #2]
    ldrb    r1, [r8, #1]
    lsrs    r3, r1, #4
    ldrb    r3, [r2, r3]
    strb    r3, [r0, #3]
    and     r3, r1, #0x0F
    ldrb    r3, [r2, r3]
    strb    r3, [r0, #4]
    movs    r3, #0
    strb    r3, [r0, #5]

.Loct_src_done:
    /* Zero plain_buf (sp + 72 .. sp + 111) */
    add     r6, sp, #72
    movs    r0, #0
    movs    r1, #0
5:  str     r0, [r6, r1]
    adds    r1, r1, #4
    cmp     r1, #40
    blo     5b

    /* Deterministic 4B tag = SHA256(nonce_ctr || uptime_ms || self_pub32)[0..3] */
    ldr     r0, [r5, #12]
    adds    r0, r0, #1
    str     r0, [r5, #12]
    add     r1, sp, #8
    str     r0, [r1, #0]
    ldr     r0, [r4, #NODE_OFF_UPTIME_MS]
    str     r0, [r1, #4]
    add     r2, r4, #NODE_OFF_PUB_KEY
    movs    r3, #0
6:  ldrb    r0, [r2, r3]
    adds    r12, r1, #8
    strb    r0, [r12, r3]
    adds    r3, r3, #1
    cmp     r3, #32
    blo     6b
    mov     r0, r1
    movs    r1, #40
    add     r2, sp, #8
    bl      mc_sha256

    add     r0, sp, #8
    bl      _cmp_get_u32
    cmp     r0, #0
    it      eq
    moveq   r0, #1
    str     r0, [r5, #8]            /* ctx.tag */
    strb    r0, [r6, #0]
    lsrs    r1, r0, #8;  strb r1, [r6, #1]
    lsrs    r1, r0, #16; strb r1, [r6, #2]
    lsrs    r1, r0, #24; strb r1, [r6, #3]
    movs    r0, #ANON_REQ_TYPE_FW_QUERY
    strb    r0, [r6, #4]
    movs    r0, #0
    strb    r0, [r6, #5]            /* reply_path_len = 0 (direct 0-hop) */

    mov     r7, #163840             /* default max_file = 160 KB */
    ldr     r0, [sp, #112]          /* ota_sess */
    cmp     r0, #0
    beq     .Loct_meta_fb
    ldr     r12, =mc_ota_handle_req
    cmp     r12, #0
    beq     .Loct_meta_fb
    add     r2, sp, #8
    str     r2, [sp, #0]            /* out = info_buf */
    movs    r2, #64
    str     r2, [sp, #4]            /* out_cap = 64 */
    movs    r1, #REQ_TYPE_OTA_INFO
    movs    r2, #0
    movs    r3, #0
    blx     r12
    cmp     r0, #26
    blo     .Loct_meta_fb
    /* tail = info_buf + ret_len - 20 */
    add     r1, sp, #8
    add     r1, r1, r0
    subs    r1, r1, #20
    ldrb    r2, [r1, #12]; strb r2, [r6, #6]    /* board */
    ldrb    r2, [r1, #13]; strb r2, [r6, #7]    /* role */
    movs    r2, #0
7:  adds    r3, r1, #14; ldrb r3, [r3, r2]; adds r12, r6, #8; strb r3, [r12, r2]
    adds    r2, r2, #1; cmp r2, #4; blo 7b      /* counter[4] */
    movs    r2, #0
8:  ldrb    r3, [r1, r2]; adds r12, r6, #12; strb r3, [r12, r2]
    adds    r2, r2, #1; cmp r2, #12; blo 8b     /* base_len[4] + base_sha8[8] */
    add     r0, sp, #9              /* info_buf + 1 = cap u32 LE */
    bl      _cmp_get_u32
    cmp     r0, #0
    beq     .Loct_meta_done
    cmp     r0, r7
    it      lo
    movlo   r7, r0
    b       .Loct_meta_done

.Loct_meta_fb:
    ldrb    r0, [r4, #NODE_OFF_BOARD_ID]
    cmp     r0, #10
    it      hi
    movhi   r0, #0
    ldr     r1, =.Lb_mcrs_board_map
    ldrb    r0, [r1, r0]
    strb    r0, [r6, #6]
    movs    r0, #MCRS_ROLE_COMPANION
    strb    r0, [r6, #7]

.Loct_meta_done:
    ldr     r0, =g_comp_fw_chan
    ldrb    r0, [r0]
    and     r0, r0, #1
    orr     r0, r0, #0x80           /* FRESH (bit 7) | channel */
    strb    r0, [r6, #24]

    /* Copy first 8 bytes of pinned owner fingerprint if owners_count > 0 */
    ldr     r0, =g_comp_ota_policy
    ldr     r1, [r0, #12]           /* owners_count */
    cmp     r1, #0
    beq     .Loct_no_owner
    ldr     r1, [r0, #8]            /* owners_ptr */
    cmp     r1, #0
    beq     .Loct_no_owner
    movs    r2, #0
9:  ldrb    r3, [r1, r2]
    adds    r12, r6, #25
    strb    r3, [r12, r2]
    adds    r2, r2, #1
    cmp     r2, #8
    blo     9b
.Loct_no_owner:
    strb    r7, [r6, #33]
    lsrs    r0, r7, #8;  strb r0, [r6, #34]
    lsrs    r0, r7, #16; strb r0, [r6, #35]
    lsrs    r0, r7, #24; strb r0, [r6, #36]

    /* Encrypt 37B FW_QUERY into out_pkt (r9) */
    movs    r0, #0
    str     r0, [r9, #0]
    str     r0, [r9, #4]
    str     r0, [r9, #8]
    adds    r0, r5, #24             /* secret32 */
    add     r1, r9, #(PKT_OFF_PAYLOAD + 33)
    mov     r2, r6
    movs    r3, #37
    bl      mc_encrypt_then_mac
    cmp     r0, #0
    beq     .Loct_no_rptr

    adds    r0, r0, #33
    strh    r0, [r9, #PKT_OFF_PAYLOAD_LEN]
    movs    r0, #((MC_PT_ANON_REQ << 2) | MC_ROUTE_DIRECT)
    strb    r0, [r9, #PKT_OFF_HEADER]
    movs    r0, #0
    strb    r0, [r9, #PKT_OFF_PATH_LEN]

    ldrb    r0, [r8, #0]            /* rptr_pub[0] */
    strb    r0, [r9, #PKT_OFF_PAYLOAD]
    strb    r0, [r5, #22]           /* ctx.rptr_pub0 */
    add     r1, r4, #NODE_OFF_PUB_KEY
    add     r2, r9, #(PKT_OFF_PAYLOAD + 1)
    movs    r3, #0
10: ldrb    r0, [r1, r3]
    strb    r0, [r2, r3]
    adds    r3, r3, #1
    cmp     r3, #32
    blo     10b

    mov     r0, r4
    mov     r1, r9
    bl      _cmp_mark_own_pkt
    ldrh    r0, [r4, #NODE_OFF_FLAGS]
    orr     r0, r0, #NODE_FLAG_TX_PENDING
    strh    r0, [r4, #NODE_OFF_FLAGS]

    ldr     r0, [r4, #NODE_OFF_UPTIME_MS]
    str     r0, [r5, #0]            /* start_ms */
    movw    r0, #8000
    str     r0, [r5, #4]            /* wait_ms = 8000 */
    movs    r0, #OTA_CHK_NO_REPLY
    strb    r0, [r5, #21]           /* pending_res */
    movs    r0, #2
    strb    r0, [r5, #20]           /* active = 2 (awaiting LoRa reply) */
    movs    r0, #1
    add     sp, sp, #148
    pop     {r4-r11, pc}

.Loct_no_rptr:
    movs    r6, #OTA_CHK_NO_RPTR
.Loct_arm_local:
    ldr     r0, =g_ui_ota_src
    cmp     r0, #0
    beq     11f
    movs    r1, #0
    strb    r1, [r0]
11: ldr     r0, [r4, #NODE_OFF_UPTIME_MS]
    str     r0, [r5, #0]
    movw    r0, #600
    str     r0, [r5, #4]            /* 600 ms visual "Проверка..." feedback */
    strb    r6, [r5, #21]
    movs    r0, #1
    strb    r0, [r5, #20]           /* active = 1 (local transition) */
.Loct_ret0:
    movs    r0, #0
    add     sp, sp, #148
    pop     {r4-r11, pc}
    .ltorg
    .size mc_companion_ota_check_trigger, . - mc_companion_ota_check_trigger

    .global mc_companion_ota_check_rx
    .type mc_companion_ota_check_rx, %function
    .thumb_func
mc_companion_ota_check_rx:
    push    {r4-r8, lr}             /* 24B */
    sub     sp, sp, #192            /* 24+192 = 216B (8B aligned): plain_buf[184] */
    cmp     r0, #0
    beq     .Locr_ret0
    cmp     r1, #0
    beq     .Locr_ret0
    ldr     r6, =g_ota_chk_ctx
    ldrb    r2, [r6, #20]
    cmp     r2, #2
    bne     .Locr_ret0

    mov     r4, r0                  /* node */
    mov     r5, r1                  /* pkt */
    ldrb    r0, [r5, #PKT_OFF_HEADER]
    lsrs    r0, r0, #MC_PH_TYPE_SHIFT
    ands    r0, r0, #MC_PH_TYPE_MASK
    cmp     r0, #MC_PT_RESPONSE
    bne     .Locr_ret0

    ldrh    r7, [r5, #PKT_OFF_PAYLOAD_LEN]
    cmp     r7, #20
    blo     .Locr_ret0
    cmp     r7, #MC_MAX_PACKET_PAYLOAD
    bhi     .Locr_ret0

    ldrb    r0, [r5, #(PKT_OFF_PAYLOAD + 0)]
    ldrb    r1, [r4, #NODE_OFF_PUB_KEY]
    cmp     r0, r1
    bne     .Locr_ret0
    ldrb    r0, [r5, #(PKT_OFF_PAYLOAD + 1)]
    ldrb    r1, [r6, #22]           /* ctx.rptr_pub0 */
    cmp     r0, r1
    bne     .Locr_ret0

    adds    r0, r6, #24             /* secret32 */
    mov     r1, sp
    add     r2, r5, #(PKT_OFF_PAYLOAD + 2)
    subs    r3, r7, #2
    bl      mc_mac_then_decrypt
    cmp     r0, #5
    blt     .Locr_ret0
    mov     r8, r0                  /* dec_len */

    mov     r0, sp
    bl      _cmp_get_u32
    ldr     r1, [r6, #8]            /* ctx.tag */
    cmp     r0, r1
    bne     .Locr_ret0

    /* Matched our FW_QUERY! Disarm pending check */
    movs    r0, #0
    strb    r0, [r6, #20]

    ldrb    r0, [sp, #4]            /* status */
    cmp     r0, #0                  /* READY */
    beq     .Locr_ready
    cmp     r0, #1                  /* FETCHING */
    beq     .Locr_fetching
    cmp     r0, #2                  /* NONE */
    beq     .Locr_uptodate
    cmp     r0, #6                  /* TOO_LARGE */
    beq     .Locr_toolarge
    movs    r2, #OTA_CHK_UNAVAIL
    b       .Locr_commit

.Locr_fetching:
    movs    r2, #OTA_CHK_FETCHING
    b       .Locr_commit
.Locr_uptodate:
    movs    r2, #OTA_CHK_UP_TO_DATE
    b       .Locr_commit
.Locr_toolarge:
    movs    r2, #OTA_CHK_TOO_LARGE
    b       .Locr_commit

.Locr_ready:
    cmp     r8, #18
    blt     .Locr_unavail
    add     r0, sp, #5
    bl      _cmp_get_u32            /* file len */
    mov     r1, #163840
    cmp     r0, r1
    bhi     .Locr_toolarge

    ldr     r0, =g_ui_ota_ver
    cmp     r0, #0
    beq     .Locr_ready_ok
    ldrb    r1, [sp, #17]           /* ver_len */
    subs    r2, r8, #18
    cmp     r1, r2
    it      hi
    movhi   r1, r2
    cmp     r1, #31
    it      hi
    movhi   r1, #31
    add     r2, sp, #18
    movs    r3, #0
1:  cmp     r3, r1
    bhs     2f
    ldrb    r12, [r2, r3]
    strb    r12, [r0, r3]
    adds    r3, r3, #1
    b       1b
2:  movs    r12, #0
    strb    r12, [r0, r3]
.Locr_ready_ok:
    movs    r2, #OTA_CHK_AVAILABLE
    b       .Locr_commit
.Locr_unavail:
    movs    r2, #OTA_CHK_UNAVAIL

.Locr_commit:
    ldr     r0, =g_ui_ota_chk
    strb    r2, [r0]
    ldr     r0, =g_comp_screen_dirty
    movs    r1, #1
    strb    r1, [r0]
    movs    r0, #1
    add     sp, sp, #192
    pop     {r4-r8, pc}
.Locr_ret0:
    movs    r0, #0
    add     sp, sp, #192
    pop     {r4-r8, pc}
    .ltorg
    .size mc_companion_ota_check_rx, . - mc_companion_ota_check_rx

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
.Lb_mcrs_board_map:
                .byte 5, 5, 4, 7, 9, 10, 3, 1, 2, 6, 8
    .align 2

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
.Lk_screen:     .asciz "screen="
.Lk_time_sync:  .asciz "time_sync="
.Lk_time_key:   .asciz "time_key="
.Ls_custom_vars:.asciz "gps:0,screen:auto,led:1,time_sync:"
.Ls_cv_ts_pfx:  .asciz "time_sync:"
.Ls_cv_gps:     .ascii "gps:"
.Ls_cv_scr:     .ascii ",screen:"
.Ls_cv_manual:  .ascii "manual"
.Ls_cv_led:     .ascii ",led:"
.Ls_cv_fg:      .ascii ",flood_guard:"
.Ls_cv_ts:      .ascii ",time_sync:"
.Ls_hex_upper:  .ascii "0123456789ABCDEF"
.Ls_tsm_off:    .asciz "off"
.Ls_tsm_listen: .asciz "listen"
.Ls_tsm_auto:   .asciz "auto"
.Ls_ccli_on:    .asciz "on"
.Ls_ccli_ver:   .asciz "ver"
.Ls_ccli_board: .asciz "board"
.Ls_ccli_gfg:   .asciz "get flood.guard"
.Ls_ccli_sfg:   .asciz "set flood.guard "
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
.Ls_ccli_gscr:  .asciz "get screen"
.Ls_ccli_sscr:  .asciz "set screen "
.Ls_ccli_stz:   .asciz "set tz.offset "
