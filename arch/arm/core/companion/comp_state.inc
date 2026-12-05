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
    .global g_comp_led_en
g_comp_led_en:          .byte 1
g_comp_buzzer_en:       .byte 1
    .global g_comp_gps_en
g_comp_gps_en:          .byte 1
    .global g_comp_screen_mode
g_comp_screen_mode:     .byte 0
g_comp_autoadd_hops:    .byte 64
    .section .bss.comp_state, "aw", %nobits
    .global g_comp_screen_dirty
g_comp_screen_dirty:    .byte 0
g_comp_loc_policy:      .byte 0
g_comp_multi_acks:      .byte 0
g_comp_fg_en:           .byte 0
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
    .global g_comp_gps_dirty
g_comp_gps_dirty:       .byte 0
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
    movs    r2, #0
    movs    r12, #0
2:  ldrb    r0, [r10, r2]
    orr     r12, r12, r0
    strb    r0, [r7, r2]
    adds    r2, r2, #1
    cmp     r2, #32
    blo     2b
    /* v1.19 (#3639): skip empty/all-zero pub_key slot */
    cmp     r12, #0
    beq     .Lclps_c_next
    cmp     r11, #0
    it      ne
    strne   r10, [r11]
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
    movs    r12, #0
2:  ldrb    r0, [r10, r2]
    orr     r12, r12, r0
    strb    r0, [r7, r2]
    adds    r2, r2, #1
    cmp     r2, #32
    blo     2b
    /* v1.19 (#3639): skip empty/all-zero pub_key slot */
    cmp     r12, #0
    beq     .Lclps_n_next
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
