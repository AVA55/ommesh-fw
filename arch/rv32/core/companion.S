/* ============================================================================
 * MeshCore Pure Assembly (RV32IMAC) — Companion Binary Protocol v14 + RX/TX & MCRS Loader
 * Implements:
 *   mc_companion_handle_frame(NodeState *node, const u8 *in_frame, u32 in_len,
 *                             u8 *out_frame, u32 out_cap) -> u32 out_len
 *   mc_companion_poll_iter_frame(u8 *out_frame) -> u32 out_len
 *   mc_companion_rx_packet(NodeState *node, const Packet *pkt,
 *                          u8 *out_push_frame, Packet *out_ack_pkt) -> u32 push_len
 *   mc_companion_upsert_advert(NodeState *node, const Packet *pkt)
 *   mc_companion_record_ui_msg(u32 ts_sec, const u8 *from, const u8 *text, u32 text_len)
 *   mc_companion_load_mcrs_flash(NodeState *node, const FlashOps *fl,
 *                                u32 comp_base, u32 comp_size, u8 *scratch_4k) -> got_id
 * ============================================================================ */

.include "meshcore_consts.inc"

.equ COMP_FW_VER_CODE,          14
.equ COMP_ERR_UNSUPPORTED,      1
.equ COMP_ERR_NOT_FOUND,        2
.equ COMP_ERR_TABLE_FULL,       3
.equ COMP_ERR_BAD_STATE,        4
.equ COMP_ERR_ILLEGAL_ARG,      6

#include "proto_consts.inc"
#include "ui_consts.inc"
.equ COMP_MAX_CONTACTS,         128

.equ COMP_MSGQ_SLOTS,           32
.equ COMP_CONN_STRIDE,          36      /* +0 pub32, +32 last_act(4) */

.equ NODE_FLAG_ADVERT_PENDING,  0x0100
.equ NODE_FLAG_REBOOT_PENDING,  0x0200

.weak mc_mcrs_handle_cmd
.weak mc_mcrs_push_peer_data
.weak mc_flood_guard_peer_dup
.weak mc_ack_table_add
.weak mc_ack_table_match
.weak mc_storage_load_pair_safe
.weak mc_timesync_rx_packet
.weak mc_timesync_build_req
.weak mc_timesync_note_set
.weak mc_timesync_get_mode
.weak mc_timesync_set_mode
.weak mc_timesync_get_clock_state
.weak mc_timesync_set_key
.weak mc_timesync_learn_pub
.weak g_ui_ota_src
.weak g_ui_ota_ver
.weak mc_ota_handle_req

.section .bss.companion_v14, "aw", @nobits
.balign 4
.Lcomp_scope_name:      .space 32
.Lcomp_scope_key:       .space 16
g_comp_send_scope:      .space 16
g_comp_send_unscoped:   .byte 0
g_comp_hash_mode:       .byte 0
.balign 4

.globl g_comp_app_ver
g_comp_app_ver:         .word 0
g_comp_chan_inited:     .word 0

.globl g_comp_channels
g_comp_channels:        .space (COMP_MAX_CHANNELS * COMP_CHAN_STRIDE)

.globl g_comp_contact_cnt
g_comp_contact_cnt:     .word 0
.globl g_comp_contact_iter
g_comp_contact_iter:    .word 0
g_comp_contact_since:   .word 0
g_comp_contact_max_ts:  .word 0
.globl g_comp_contacts
g_comp_contacts:        .space (COMP_MAX_CONTACTS * COMP_CONT_STRIDE)

g_msgq_head:            .word 0
.globl g_msgq_count
g_msgq_count:           .word 0
g_msgq_slots:           .space (COMP_MSGQ_SLOTS * COMP_MSGQ_STRIDE)

.globl g_comp_tx_pkt
g_comp_tx_pkt:          .space PKT_STRUCT_SIZE

.balign 4
.globl g_ui_msg_count
g_ui_msg_count:         .word 0
.globl g_ui_msg_ring
g_ui_msg_ring:          .space (UI_MSG_RING_SLOTS * UI_MSG_SLOT_STRIDE)
.globl g_last_msg_from
g_last_msg_from:        .space 32
.globl g_last_msg_text
g_last_msg_text:        .space 64
.globl g_last_msg_ts
g_last_msg_ts:          .word 0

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
g_comp_telem_modes:     .byte 0x02
g_comp_loc_policy:      .byte 0
g_comp_multi_acks:      .byte 0
g_comp_fg_en:           .byte 0
.globl g_comp_gps_en
g_comp_gps_en:          .byte 0
g_comp_fw_chan:         .byte 0
.globl g_ui_ota_chk
g_ui_ota_chk:           .byte 0
.globl g_ui_adv_feedback
g_ui_adv_feedback:      .byte 0
g_comp_led_en:          .byte 1
.globl g_comp_screen_mode
g_comp_screen_mode:     .byte 0
.globl g_comp_screen_dirty
g_comp_screen_dirty:    .byte 0
g_comp_autoadd_cfg:     .byte 0
g_comp_autoadd_hops:    .byte 64

.balign 4
.globl g_comp_ble_pin
g_comp_ble_pin:         .word 0
.globl g_comp_pin_dirty
g_comp_pin_dirty:       .word 0
.globl g_comp_name_dirty
g_comp_name_dirty:      .word 0
.globl g_comp_ota_policy
g_comp_ota_policy:      .space 24
.globl g_comp_ota_roots
g_comp_ota_roots:       .space 128
.globl g_comp_ota_owners
g_comp_ota_owners:      .space 128
.globl g_comp_tz_sec
g_comp_tz_sec:          .word 0
.globl g_comp_ui_show_clock
g_comp_ui_show_clock:   .byte 0
.globl g_comp_ts_dirty
g_comp_ts_dirty:        .byte 0
.balign 4
g_ota_chk_ctx:          .space 64

.section .rodata.companion_v14, "a", @progbits
.Lcomp_build_date:  .asciz "2026-12-04"
#if defined(TARGET_BOARD_XIAO_C6)
.Lcomp_mfr:         .asciz "Xiao ESP32-C6 LR2021"
#else
.Lcomp_mfr:         .asciz "XIAO ESP32-C6 LR2021"
#endif
.Lcomp_fw_ver:      .asciz "v1.18.0-asm"
.Lcomp_reboot_kw:   .ascii "reboot"
.Lcomp_pub_name:    .asciz "Public"
.Lcomp_pub_psk:     .byte 0x8b, 0x33, 0x87, 0xe9, 0xc5, 0xcd, 0xea, 0x6a
                    .byte 0xc9, 0xe5, 0xed, 0xba, 0xa1, 0x15, 0xcd, 0x72
.Lb_mcrs_board_map: .byte 5, 5, 4, 7, 9, 10, 3, 1, 2, 6, 8
.balign 4
.Lw_comp_ota_src:   .word g_ui_ota_src
.Lw_comp_ota_ver:   .word g_ui_ota_ver
.Lw_comp_ota_hreq:  .word mc_ota_handle_req
.Lcpk_name:         .asciz "name="
.Lcpk_freq:         .asciz "freq="
.Lcpk_bw:           .asciz "bw="
.Lcpk_sf:           .asciz "sf="
.Lcpk_cr:           .asciz "cr="
.Lcpk_tx:           .asciz "tx="
.Lcpk_rxgain:       .asciz "rxgain="
.Lcpk_ota_root:     .asciz "ota_root="
.Lcpk_ota_owner:    .asciz "ota_owner="
.Lcpk_tz_off:       .asciz "tz_offset="
.Lcpk_show_clk:     .asciz "ui_show_clock="
.Lcpk_time_sync:    .asciz "time_sync="
.Lcpk_time_key:     .asciz "time_key="

.Ls_cv_gps:         .ascii "gps:"
.Ls_cv_scr:         .ascii ",screen:"
.Ls_cv_manual:      .ascii "manual"
.Ls_cv_led:         .ascii ",led:"
.Ls_cv_fg:          .ascii ",flood_guard:"
.Ls_cv_ts:          .ascii ",time_sync:"
.Ls_hex_upper:      .ascii "0123456789ABCDEF"
.Ls_tsm_off:        .asciz "off"
.Ls_tsm_listen:     .asciz "listen"
.Ls_tsm_auto:       .asciz "auto"
.Ls_ccli_on:        .asciz "on"
.Ls_ccli_ver:       .asciz "ver"
.Ls_ccli_board:     .asciz "board"
.Ls_ccli_gfg:       .asciz "get flood.guard"
.Ls_ccli_sfg:       .asciz "set flood.guard "
.Ls_ccli_tsync:     .asciz "time sync"
.Ls_ccli_asking:    .asciz "OK - asking gateway"
.Ls_ccli_nogw:      .asciz "Error: no gateway heard yet"
.Ls_ccli_gts:       .asciz "get time.sync"
.Ls_ccli_sts:       .asciz "set time.sync "
.Ls_ccli_gtst:      .asciz "get time.status"
.Ls_ccli_unk:       .asciz "unknown "
.Ls_ccli_trst:      .asciz "trusted "
.Ls_ccli_appx:      .asciz "approximate "
.Ls_ccli_gsclk:     .asciz "get ui.show_clock"
.Ls_ccli_ssclk:     .asciz "set ui.show_clock "
.Ls_ccli_now:       .asciz "> now "
.Ls_ccli_stz:       .asciz "set tz.offset "

/* ============================================================================
 * Shared Helpers
 * ============================================================================ */
.section .text.comp_helpers, "ax", @progbits
.balign 4

/* Writer helpers on (s3 = out_frame, s4 = total_pos, s5 = out_cap) */
.Lcomp_put8:
    bgeu    s4, s5, 1f
    add     t0, s3, s4
    sb      a0, 0(t0)
    addi    s4, s4, 1
1:  ret

.Lcomp_put16_le:
    addi    sp, sp, -16
    sw      ra, 12(sp)
    sw      s6, 8(sp)
    mv      s6, a0
    call    .Lcomp_put8
    srli    a0, s6, 8
    call    .Lcomp_put8
    lw      ra, 12(sp)
    lw      s6, 8(sp)
    addi    sp, sp, 16
    ret

.Lcomp_put32_le:
    addi    sp, sp, -16
    sw      ra, 12(sp)
    sw      s6, 8(sp)
    mv      s6, a0
    call    .Lcomp_put8
    srli    a0, s6, 8
    call    .Lcomp_put8
    srli    a0, s6, 16
    call    .Lcomp_put8
    srli    a0, s6, 24
    call    .Lcomp_put8
    lw      ra, 12(sp)
    lw      s6, 8(sp)
    addi    sp, sp, 16
    ret

.Lcomp_put_bytes:
    mv      t0, a0
    mv      t1, a1
1:  beqz    t1, 2f
    bgeu    s4, s5, 2f
    lbu     t2, 0(t0)
    add     t3, s3, s4
    sb      t2, 0(t3)
    addi    s4, s4, 1
    addi    t0, t0, 1
    addi    t1, t1, -1
    j       1b
2:  ret

.Lcomp_put_padded:
    mv      t0, a0
    mv      t1, a1
    li      t2, 0
1:  beqz    t1, 5f
    bgeu    s4, s5, 5f
    bnez    t2, 2f
    lbu     t3, 0(t0)
    bnez    t3, 3f
    li      t2, 1
2:  li      t3, 0
    j       4f
3:  addi    t0, t0, 1
4:  add     t4, s3, s4
    sb      t3, 0(t4)
    addi    s4, s4, 1
    addi    t1, t1, -1
    j       1b
5:  ret

.Lcomp_put_dec_u32:
    addi    sp, sp, -32
    sw      ra, 28(sp)
    sw      s6, 24(sp)
    sw      s7, 20(sp)
    bnez    a0, 1f
    li      a0, '0'
    call    .Lcomp_put8
    j       3f
1:  li      s6, 0
    li      t1, 10
11: remu    t2, a0, t1
    divu    a0, a0, t1
    addi    t2, t2, '0'
    add     t3, sp, s6
    sb      t2, 0(t3)
    addi    s6, s6, 1
    bnez    a0, 11b
2:  addi    s6, s6, -1
    add     t3, sp, s6
    lbu     a0, 0(t3)
    call    .Lcomp_put8
    bnez    s6, 2b
3:  lw      s7, 20(sp)
    lw      s6, 24(sp)
    lw      ra, 28(sp)
    addi    sp, sp, 32
    ret

.Lcomp_get32_le:
    lbu     t0, 0(a0)
    lbu     t1, 1(a0)
    lbu     t2, 2(a0)
    lbu     t3, 3(a0)
    slli    t1, t1, 8
    slli    t2, t2, 16
    slli    t3, t3, 24
    or      t0, t0, t1
    or      t2, t2, t3
    or      a0, t0, t2
    ret

_cmp_unique_ts:
    lw      a0, NODE_OFF_RTC_SEC(a0)
    la      t0, g_comp_last_unique_ts
    lw      t1, 0(t0)
    bgtu    a0, t1, 1f
    addi    a0, t1, 1
1:  sw      a0, 0(t0)
    ret

/* Validate encoded path_len (a0) -> a0 = path_bytes (0..64), a1 = valid (1/0) */
_cmp_path_bytes:
    srli    t0, a0, 6
    li      t1, 3
    beq     t0, t1, 1f
    addi    t0, t0, 1
    andi    t1, a0, MC_PATH_HASH_COUNT_MASK
    mul     a0, t0, t1
    li      t1, MC_MAX_PATH_SIZE
    bgtu    a0, t1, 1f
    li      a1, 1
    ret
1:  li      a0, 0
    li      a1, 0
    ret

_cmp_clear_pending_reqs:
    la      t0, g_comp_pending_login;  sw zero, 0(t0)
    la      t0, g_comp_pending_status; sw zero, 0(t0)
    la      t0, g_comp_pending_telem;  sw zero, 0(t0)
    la      t0, g_comp_pending_disc;   sw zero, 0(t0)
    la      t0, g_comp_pending_req;    sw zero, 0(t0)
    ret

_cmp_fmt_short_hex:
    la      t0, .Ls_hex_upper
    li      t1, '#'; sb t1, 0(a1)
    lbu     t1, 0(a0)
    srli    t2, t1, 4; add t2, t0, t2; lbu t2, 0(t2); sb t2, 1(a1)
    andi    t2, t1, 15; add t2, t0, t2; lbu t2, 0(t2); sb t2, 2(a1)
    lbu     t1, 1(a0)
    srli    t2, t1, 4; add t2, t0, t2; lbu t2, 0(t2); sb t2, 3(a1)
    andi    t2, t1, 15; add t2, t0, t2; lbu t2, 0(t2); sb t2, 4(a1)
    sb      zero, 5(a1)
    ret

/* void mc_companion_record_ui_msg(u32 ts_sec, const u8 *from, const u8 *text, u32 text_len) */
.globl mc_companion_record_ui_msg
.type mc_companion_record_ui_msg, @function
mc_companion_record_ui_msg:
    la      t0, g_last_msg_ts
    sw      a0, 0(t0)
    la      t0, g_ui_msg_count
    lw      t1, 0(t0)
    andi    t2, t1, (UI_MSG_RING_SLOTS - 1)
    li      t3, UI_MSG_SLOT_STRIDE
    mul     t2, t2, t3
    la      t4, g_ui_msg_ring
    add     t4, t4, t2                  /* slot */

    li      t2, 0
1:  add     t5, t4, t2; sw zero, 0(t5); addi t2, t2, 4; bltu t2, t3, 1b
    sw      a0, 0(t4)

    la      t5, g_last_msg_from
    li      t2, 0
    li      t3, 31
2:  bgeu    t2, t3, 3f
    beqz    a1, 3f
    add     t6, a1, t2; lbu t6, 0(t6); beqz t6, 3f
    add     a4, t5, t2; sb  t6, 0(a4)
    addi    a4, t4, 4;  add a4, a4, t2; sb t6, 0(a4)
    addi    t2, t2, 1; j 2b
3:  add     a4, t5, t2; sb zero, 0(a4)
    addi    a4, t4, 4;  add a4, a4, t2; sb zero, 0(a4)

    la      t5, g_last_msg_text
    li      t2, 0
    li      t3, 67
4:  bgeu    t2, a3, 5f
    bgeu    t2, t3, 5f
    add     t6, a2, t2; lbu t6, 0(t6); beqz t6, 5f
    addi    a4, t4, 36; add a4, a4, t2; sb t6, 0(a4)
    li      a5, 63; bgeu t2, a5, 44f
    add     a4, t5, t2; sb t6, 0(a4)
44: addi    t2, t2, 1; j 4b
5:  addi    a4, t4, 36; add a4, a4, t2; sb zero, 0(a4)
    li      a5, 63; bgeu t2, a5, 55f
    add     a4, t5, t2; sb zero, 0(a4); j 6f
55: sb      zero, 63(t5)
6:  addi    t1, t1, 1
    sw      t1, 0(t0)
    ret
.size mc_companion_record_ui_msg, .-mc_companion_record_ui_msg

/* Mark own outgoing packet in node->seen (a0=node, a1=pkt) */
_cmp_mark_own_pkt:
    addi    sp, sp, -32
    sw      ra, 28(sp)
    sw      s0, 24(sp)
    mv      s0, a0
    mv      a0, a1
    mv      a1, sp
    call    mc_packet_hash
    addi    a0, s0, NODE_OFF_SEEN
    mv      a1, sp
    call    mc_seen_check_add
    lw      s0, 24(sp)
    lw      ra, 28(sp)
    addi    sp, sp, 32
    ret

/* Apply path_hash_mode & regional TransportKey scope to Packet a0 */
    .globl mc_companion_apply_flood_scope
mc_companion_apply_flood_scope:
_cmp_apply_flood_scope:
    addi    sp, sp, -224
    sw      ra, 220(sp)
    sw      s0, 216(sp)
    sw      s1, 212(sp)
    sw      s2, 208(sp)
    mv      s0, a0

    la      t0, g_comp_hash_mode
    lbu     t0, 0(t0)
    slli    t0, t0, 6
    sb      t0, PKT_OFF_PATH_LEN(s0)

    la      t0, g_comp_send_unscoped
    lbu     t0, 0(t0)
    bnez    t0, .Lcafs_done

    la      s1, g_comp_send_scope
    lw      t0, 0(s1); lw t1, 4(s1); or t0, t0, t1
    lw      t1, 8(s1); or t0, t0, t1; lw t1, 12(s1); or t0, t0, t1
    bnez    t0, .Lcafs_have_key

    la      s1, .Lcomp_scope_key
    lw      t0, 0(s1); lw t1, 4(s1); or t0, t0, t1
    lw      t1, 8(s1); or t0, t0, t1; lw t1, 12(s1); or t0, t0, t1
    beqz    t0, .Lcafs_done

.Lcafs_have_key:
    lbu     t0, PKT_OFF_HEADER(s0)
    srli    t0, t0, MC_PH_TYPE_SHIFT
    andi    t0, t0, MC_PH_TYPE_MASK
    sb      t0, 8(sp)
    lhu     s2, PKT_OFF_PAYLOAD_LEN(s0)
    li      t0, MC_MAX_PACKET_PAYLOAD
    bleu    s2, t0, 1f
    mv      s2, t0
1:  li      t0, 0
2:  bgeu    t0, s2, 3f
    addi    t1, s0, PKT_OFF_PAYLOAD; add t1, t1, t0; lbu t1, 0(t1)
    addi    t2, sp, 9; add t2, t2, t0; sb t1, 0(t2)
    addi    t0, t0, 1; j 2b
3:  mv      a0, s1
    li      a1, 16
    addi    a2, sp, 8
    addi    a3, s2, 1
    mv      a4, sp
    li      a5, 2
    call    mc_hmac_sha256
    lhu     t0, 0(sp)
    bnez    t0, 4f; li t0, 1
4:  li      t1, 0xFFFF
    bne     t0, t1, 5f; addi t0, t0, -1
5:  sh      t0, PKT_OFF_TC0(s0)
    sh      zero, PKT_OFF_TC1(s0)
    lbu     t0, PKT_OFF_HEADER(s0)
    andi    t0, t0, ~MC_PH_ROUTE_MASK
    sb      t0, PKT_OFF_HEADER(s0)

.Lcafs_done:
    lw      s2, 208(sp)
    lw      s1, 212(sp)
    lw      s0, 216(sp)
    lw      ra, 220(sp)
    addi    sp, sp, 224
    ret

/* Channel table helpers */
.globl mc_companion_init_channels
.type mc_companion_init_channels, @function
mc_companion_init_channels:
    la      t0, g_comp_chan_inited
    lw      t1, 0(t0)
    bnez    t1, 1f
    li      t1, 1
    sw      t1, 0(t0)
    addi    sp, sp, -16
    sw      ra, 12(sp)
    li      a0, 0
    la      a1, .Lcomp_pub_name
    la      a2, .Lcomp_pub_psk
    li      a3, 16
    call    mc_companion_set_channel
    lw      ra, 12(sp)
    addi    sp, sp, 16
1:  ret
.size mc_companion_init_channels, .-mc_companion_init_channels

.globl mc_companion_set_channel
.type mc_companion_set_channel, @function
mc_companion_set_channel:
    /* a0=idx, a1=name, a2=key, a3=key_len */
    li      t0, COMP_MAX_CHANNELS
    bgeu    a0, t0, .Lcsc_ret
    addi    sp, sp, -48
    sw      ra, 44(sp)
    sw      s0, 40(sp)
    li      t0, COMP_CHAN_STRIDE
    mul     t0, a0, t0
    la      s0, g_comp_channels
    add     s0, s0, t0

    li      t0, 0
1:  add     t1, s0, t0; sw zero, 0(t1); addi t0, t0, 4; li t2, COMP_CHAN_STRIDE; bltu t0, t2, 1b

    beqz    a1, .Lcsc_out
    li      t0, 0
    li      t1, 31
2:  bgeu    t0, t1, 3f
    add     t2, a1, t0; lbu t2, 0(t2); beqz t2, 3f
    addi    t3, s0, 4; add t3, t3, t0; sb t2, 0(t3)
    addi    t0, t0, 1; j 2b
3:  beqz    t0, .Lcsc_out

    li      t1, 32
    bleu    a3, t1, 4f; mv a3, t1
4:  li      t0, 0
5:  bgeu    t0, a3, 6f
    add     t2, a2, t0; lbu t2, 0(t2)
    addi    t3, s0, 36; add t3, t3, t0; sb t2, 0(t3)
    addi    t0, t0, 1; j 5b
6:
    /* key_len for hash: 16 if secret[16..31] == 0, else 32 */
    lw      t0, 52(s0); lw t1, 56(s0); or t0, t0, t1
    lw      t1, 60(s0); or t0, t0, t1; lw t1, 64(s0); or t0, t0, t1
    li      a1, 16
    beqz    t0, 7f
    li      a1, 32
7:  addi    a0, s0, 36
    mv      a2, sp
    call    mc_sha256
    lbu     t0, 0(sp)
    sb      t0, 1(s0)                   /* slot->hash */
    li      t0, 1
    sb      t0, 0(s0)                   /* slot->used = 1 */
.Lcsc_out:
    lw      s0, 40(sp)
    lw      ra, 44(sp)
    addi    sp, sp, 48
.Lcsc_ret:
    ret
.size mc_companion_set_channel, .-mc_companion_set_channel

/* Offline message queue: push_msg(body_ptr, body_len) & pop_msg(out_body) -> len */
.globl mc_companion_push_msg
.type mc_companion_push_msg, @function
mc_companion_push_msg:
    beqz    a1, .Lmpsh_ret
    li      t0, COMP_MAX_FRAME_SIZE
    bleu    a1, t0, 1f; mv a1, t0
1:  la      t0, g_msgq_head;  lw t2, 0(t0)
    la      t1, g_msgq_count; lw t3, 0(t1)
    li      t4, COMP_MSGQ_SLOTS
    bltu    t3, t4, 2f
    addi    t2, t2, 1; andi t2, t2, (COMP_MSGQ_SLOTS - 1); sw t2, 0(t0)
    addi    t3, t3, -1
2:  add     t4, t2, t3; andi t4, t4, (COMP_MSGQ_SLOTS - 1)
    addi    t3, t3, 1; sw t3, 0(t1)
    li      t5, COMP_MSGQ_STRIDE
    mul     t4, t4, t5
    la      t5, g_msgq_slots
    add     t5, t5, t4
    sh      a1, 0(t5)
    addi    t5, t5, 2
    li      t2, 0
3:  add     t3, a0, t2; lbu t3, 0(t3)
    add     t4, t5, t2; sb  t3, 0(t4)
    addi    t2, t2, 1; bltu t2, a1, 3b
.Lmpsh_ret:
    ret
.size mc_companion_push_msg, .-mc_companion_push_msg

.globl mc_companion_pop_msg
.type mc_companion_pop_msg, @function
mc_companion_pop_msg:
    la      t0, g_msgq_count; lw t1, 0(t0)
    beqz    t1, .Lmpop_empty
    la      t2, g_msgq_head; lw t3, 0(t2)
    li      t4, COMP_MSGQ_STRIDE
    mul     t4, t3, t4
    la      t5, g_msgq_slots
    add     t5, t5, t4
    addi    t3, t3, 1; andi t3, t3, (COMP_MSGQ_SLOTS - 1); sw t3, 0(t2)
    addi    t1, t1, -1; sw t1, 0(t0)
    lhu     a1, 0(t5)
    addi    t5, t5, 2
    li      t2, 0
1:  bgeu    t2, a1, 2f
    add     t3, t5, t2; lbu t3, 0(t3)
    add     t4, a0, t2; sb  t3, 0(t4)
    addi    t2, t2, 1; j 1b
2:  mv      a0, a1
    ret
.Lmpop_empty:
    li      a0, 0
    ret
.size mc_companion_pop_msg, .-mc_companion_pop_msg

/* i32 _comp_lookup_peer_slot(node=a0, pfx=a1, pfx_len=a2, out_pub32=a3, out_name32=a4, out_slot_ptr=a5)
 * Returns 1=contact, 2=neighbor, 0=miss */
_comp_lookup_peer_slot:
    addi    sp, sp, -16
    sw      ra, 12(sp)
    beqz    a5, 1f; sw zero, 0(a5)
1:  la      t0, g_comp_contact_cnt; lw t0, 0(t0)
    la      t1, g_comp_contacts
    li      t2, 0
.Lclps_c:
    bgeu    t2, t0, .Lclps_nbr
    li      t3, 0
11: bgeu    t3, a2, .Lclps_c_hit
    add     t4, t1, t3; lbu t4, 0(t4)
    add     t5, a1, t3; lbu t5, 0(t5)
    bne     t4, t5, .Lclps_c_nx
    addi    t3, t3, 1; j 11b
.Lclps_c_hit:
    beqz    a5, 12f; sw t1, 0(a5)
12: li      t3, 0; li t4, 32
13: add     t5, t1, t3; lbu t5, 0(t5); add t6, a3, t3; sb t5, 0(t6); addi t3, t3, 1; bltu t3, t4, 13b
    beqz    a4, .Lclps_ret1
    lbu     t5, 32(t1)
    beqz    t5, .Lclps_fmt1
    li      t3, 0
14: addi    t5, t1, 32; add t5, t5, t3; lbu t5, 0(t5); add t6, a4, t3; sb t5, 0(t6); addi t3, t3, 1; bltu t3, t4, 14b
    j       .Lclps_ret1
.Lclps_fmt1:
    mv      a0, a3; mv a1, a4; call _cmp_fmt_short_hex
.Lclps_ret1:
    li      a0, 1; lw ra, 12(sp); addi sp, sp, 16; ret
.Lclps_c_nx:
    addi    t1, t1, COMP_CONT_STRIDE; addi t2, t2, 1; j .Lclps_c

.Lclps_nbr:
    lw      t0, NODE_OFF_NEIGHBOR_COUNT(a0)
    li      t1, NEIGHBOR_MAX; bleu t0, t1, 20f; mv t0, t1
20: addi    t1, a0, NODE_OFF_NEIGHBORS
    li      t2, 0
.Lclps_n:
    bgeu    t2, t0, .Lclps_miss
    li      t3, 0
21: bgeu    t3, a2, .Lclps_n_hit
    add     t4, t1, t3; lbu t4, 0(t4)
    add     t5, a1, t3; lbu t5, 0(t5)
    bne     t4, t5, .Lclps_n_nx
    addi    t3, t3, 1; j 21b
.Lclps_n_hit:
    li      t3, 0; li t4, 32
22: add     t5, t1, t3; lbu t5, 0(t5); add t6, a3, t3; sb t5, 0(t6); addi t3, t3, 1; bltu t3, t4, 22b
    beqz    a4, .Lclps_ret2
    mv      a0, a3; mv a1, a4; call _cmp_fmt_short_hex
.Lclps_ret2:
    li      a0, 2; lw ra, 12(sp); addi sp, sp, 16; ret
.Lclps_n_nx:
    addi    t1, t1, NEIGHBOR_STRIDE; addi t2, t2, 1; j .Lclps_n
.Lclps_miss:
    li      a0, 0; lw ra, 12(sp); addi sp, sp, 16; ret

/* u32 _cmp_route_to_contact(node=a0, pkt=a1, slot_or_null=a2) -> sent_flag (0=direct, 1=flood) */
_cmp_route_to_contact:
    addi    sp, sp, -32
    sw      ra, 28(sp)
    sw      s0, 24(sp)
    sw      s1, 20(sp)
    sw      s2, 16(sp)
    sw      s3, 12(sp)
    mv      s0, a0
    mv      s1, a1
    mv      s2, a2
    beqz    s2, .Lcrtc_flood
    lbu     s3, 66(s2)
    li      t0, OUT_PATH_UNKNOWN
    beq     s3, t0, .Lcrtc_flood
    mv      a0, s3
    call    _cmp_path_bytes
    beqz    a1, .Lcrtc_flood
    lbu     t0, PKT_OFF_HEADER(s1)
    andi    t0, t0, ~MC_PH_ROUTE_MASK
    ori     t0, t0, MC_ROUTE_DIRECT
    sb      t0, PKT_OFF_HEADER(s1)
    sb      s3, PKT_OFF_PATH_LEN(s1)
    li      t0, 0
1:  bgeu    t0, a0, 2f
    addi    t1, s2, 68; add t1, t1, t0; lbu t1, 0(t1)
    addi    t2, s1, PKT_OFF_PATH; add t2, t2, t0; sb t1, 0(t2)
    addi    t0, t0, 1; j 1b
2:  li      s3, 0
    j       .Lcrtc_mark
.Lcrtc_flood:
    lbu     t0, PKT_OFF_HEADER(s1)
    andi    t0, t0, ~MC_PH_ROUTE_MASK
    ori     t0, t0, MC_ROUTE_FLOOD
    sb      t0, PKT_OFF_HEADER(s1)
    sb      zero, PKT_OFF_PATH_LEN(s1)
    mv      a0, s1
    call    _cmp_apply_flood_scope
    li      s3, 1
.Lcrtc_mark:
    mv      a0, s0
    mv      a1, s1
    call    _cmp_mark_own_pkt
    lhu     t0, NODE_OFF_FLAGS(s0)
    li      t1, NODE_FLAG_TX_PENDING
    or      t0, t0, t1
    sh      t0, NODE_OFF_FLAGS(s0)
    mv      a0, s3
    lw      s3, 12(sp); lw s2, 16(sp); lw s1, 20(sp); lw s0, 24(sp); lw ra, 28(sp)
    addi    sp, sp, 32
    ret

/* Raw advert blob store/load: _cmp_blob_put(pub32, raw, len), _cmp_blob_get(pub32, &ptr) -> len */
_cmp_blob_put:
    beqz    a2, .Lcbp_ret
    li      t0, 226; bleu a2, t0, 1f; mv a2, t0
1:  la      t0, g_comp_blob_cnt; lw t1, 0(t0)
    la      t2, g_comp_blobs
    li      t3, 0
.Lcbp_sc:
    bgeu    t3, t1, .Lcbp_add
    li      t4, 0; li t5, 32
2:  add     t6, t2, t4; lbu t6, 0(t6); add a4, a0, t4; lbu a4, 0(a4)
    bne     t6, a4, .Lcbp_nx
    addi    t4, t4, 1; bltu t4, t5, 2b
    j       .Lcbp_wr
.Lcbp_nx:
    addi    t2, t2, COMP_BLOB_STRIDE; addi t3, t3, 1; j .Lcbp_sc
.Lcbp_add:
    li      t4, COMP_MAX_BLOBS
    bgeu    t1, t4, .Lcbp_ovw
    addi    t3, t1, 1; sw t3, 0(t0); j .Lcbp_k
.Lcbp_ovw:
    la      t2, g_comp_blobs
.Lcbp_k:
    li      t4, 0; li t5, 32
3:  add     a4, a0, t4; lbu a4, 0(a4); add t6, t2, t4; sb a4, 0(t6); addi t4, t4, 1; bltu t4, t5, 3b
.Lcbp_wr:
    sh      a2, 32(t2)
    addi    t2, t2, 34
    li      t4, 0
4:  bgeu    t4, a2, .Lcbp_ret
    add     a4, a1, t4; lbu a4, 0(a4); add t6, t2, t4; sb a4, 0(t6); addi t4, t4, 1; j 4b
.Lcbp_ret:
    ret

_cmp_blob_get:
    la      t0, g_comp_blob_cnt; lw t0, 0(t0)
    la      t1, g_comp_blobs
    li      t2, 0
.Lcbg_sc:
    bgeu    t2, t0, .Lcbg_miss
    li      t3, 0; li t4, 32
1:  add     t5, t1, t3; lbu t5, 0(t5); add t6, a0, t3; lbu t6, 0(t6)
    bne     t5, t6, .Lcbg_nx
    addi    t3, t3, 1; bltu t3, t4, 1b
    lhu     a0, 32(t1)
    addi    t1, t1, 34
    sw      t1, 0(a1)
    ret
.Lcbg_nx:
    addi    t1, t1, COMP_BLOB_STRIDE; addi t2, t2, 1; j .Lcbg_sc
.Lcbg_miss:
    li      a0, 0
    ret

/* CLI string helpers: s1=cmd, s2=len, a1=lit -> a0 */
_ccli_eq:
    li      t0, 0
1:  add     t1, a1, t0; lbu t1, 0(t1); beqz t1, 2f
    bgeu    t0, s2, 3f
    add     t2, s1, t0; lbu t2, 0(t2); bne t2, t1, 3f
    addi    t0, t0, 1; j 1b
2:  bne     t0, s2, 3f
    li      a0, 1; ret
3:  li      a0, 0; ret

_ccli_pfx:
    li      t0, 0
1:  add     t1, a1, t0; lbu t1, 0(t1); beqz t1, 2f
    bgeu    t0, s2, 3f
    add     t2, s1, t0; lbu t2, 0(t2); bne t2, t1, 3f
    addi    t0, t0, 1; j 1b
2:  add     a0, s1, t0; ret
3:  li      a0, 0; ret


/* ============================================================================
 * u32 mc_companion_handle_frame(NodeState *node, const u8 *in_frame, u32 in_len,
 *                               u8 *out_frame, u32 out_cap)
 * ============================================================================ */
.section .text.mc_companion_handle_frame, "ax", @progbits
.balign 4
.globl mc_companion_handle_frame
.type mc_companion_handle_frame, @function
mc_companion_handle_frame:
    beqz    a0, .Lcomp_zero_ret
    beqz    a1, .Lcomp_zero_ret
    beqz    a3, .Lcomp_zero_ret
    li      t0, 4
    bltu    a2, t0, .Lcomp_zero_ret
    bltu    a4, t0, .Lcomp_zero_ret

    lbu     t0, 0(a1)
    li      t1, COMP_FRAME_IN
    bne     t0, t1, .Lcomp_zero_ret

    lbu     t0, 1(a1)
    lbu     t1, 2(a1)
    slli    t1, t1, 8
    or      t0, t0, t1
    beqz    t0, .Lcomp_zero_ret
    li      t1, COMP_MAX_FRAME_SIZE
    bgtu    t0, t1, .Lcomp_zero_ret
    addi    t1, t0, 3
    bgtu    t1, a2, .Lcomp_zero_ret

    addi    sp, sp, -48
    sw      ra, 44(sp)
    sw      s0, 40(sp)
    sw      s1, 36(sp)
    sw      s2, 32(sp)
    sw      s3, 28(sp)
    sw      s4, 24(sp)
    sw      s5, 20(sp)
    sw      s6, 16(sp)
    sw      s7, 12(sp)

    mv      s0, a0                      /* node */
    addi    s1, a1, 3                   /* payload ptr */
    mv      s2, t0                      /* plen */
    mv      s3, a3                      /* out_frame */
    li      s4, 3                       /* write cursor */
    mv      s5, a4                      /* out_cap */

    call    mc_companion_init_channels

    lbu     t0, 0(s1)
    li      t1, CMD_APP_START;              beq t0, t1, .Lcmd_app_start
    li      t1, CMD_SEND_TXT_MSG;           beq t0, t1, .Lcmd_send_txt
    li      t1, CMD_SEND_CHANNEL_TXT_MSG;   beq t0, t1, .Lcmd_send_chan_txt
    li      t1, CMD_SEND_CHANNEL_DATA;      beq t0, t1, .Lcmd_send_chan_data
    li      t1, CMD_GET_CONTACTS;           beq t0, t1, .Lcmd_get_contacts
    li      t1, CMD_GET_DEVICE_TIME;        beq t0, t1, .Lcmd_get_time
    li      t1, CMD_SET_DEVICE_TIME;        beq t0, t1, .Lcmd_set_time
    li      t1, CMD_SEND_SELF_ADVERT;       beq t0, t1, .Lcmd_send_advert
    li      t1, CMD_SET_ADVERT_NAME;        beq t0, t1, .Lcmd_set_name
    li      t1, CMD_ADD_UPDATE_CONTACT;     beq t0, t1, .Lcmd_add_contact
    li      t1, CMD_SYNC_NEXT_MESSAGE;      beq t0, t1, .Lcmd_sync_msg
    li      t1, CMD_SET_RADIO_PARAMS;       beq t0, t1, .Lcmd_set_radio
    li      t1, CMD_SET_RADIO_TX_POWER;     beq t0, t1, .Lcmd_set_tx_power
    li      t1, CMD_RESET_PATH;             beq t0, t1, .Lcmd_reset_path
    li      t1, CMD_SET_ADVERT_LATLON;      beq t0, t1, .Lcmd_set_latlon
    li      t1, CMD_REMOVE_CONTACT;         beq t0, t1, .Lcmd_rem_contact
    li      t1, CMD_SHARE_CONTACT;          beq t0, t1, .Lcmd_share_contact
    li      t1, CMD_EXPORT_CONTACT;         beq t0, t1, .Lcmd_export_contact
    li      t1, CMD_IMPORT_CONTACT;         beq t0, t1, .Lcmd_import_contact
    li      t1, CMD_REBOOT;                 beq t0, t1, .Lcmd_do_reboot
    li      t1, CMD_GET_BATT_AND_STORAGE;   beq t0, t1, .Lcmd_get_batt
    li      t1, CMD_SET_TUNING_PARAMS;      beq t0, t1, .Lcmd_set_tuning
    li      t1, CMD_DEVICE_QUERY;           beq t0, t1, .Lcmd_device_query
    li      t1, CMD_EXPORT_PRIVATE_KEY;     beq t0, t1, .Lcmd_export_prv
    li      t1, CMD_IMPORT_PRIVATE_KEY;     beq t0, t1, .Lcmd_import_prv
    li      t1, CMD_SEND_RAW_DATA;          beq t0, t1, .Lcmd_send_raw_data
    li      t1, CMD_SEND_LOGIN;             beq t0, t1, .Lcmd_send_login
    li      t1, CMD_SEND_STATUS_REQ;        beq t0, t1, .Lcmd_send_status_req
    li      t1, CMD_HAS_CONNECTION;         beq t0, t1, .Lcmd_has_conn
    li      t1, CMD_LOGOUT;                 beq t0, t1, .Lcmd_logout
    li      t1, CMD_GET_CONTACT_BY_KEY;     beq t0, t1, .Lcmd_get_contact_key
    li      t1, CMD_GET_CHANNEL;            beq t0, t1, .Lcmd_get_channel
    li      t1, CMD_SET_CHANNEL;            beq t0, t1, .Lcmd_set_channel
    li      t1, CMD_SIGN_START;             beq t0, t1, .Lcmd_sign_start
    li      t1, CMD_SIGN_DATA;              beq t0, t1, .Lcmd_sign_data
    li      t1, CMD_SIGN_FINISH;            beq t0, t1, .Lcmd_sign_finish
    li      t1, CMD_SEND_TRACE_PATH;        beq t0, t1, .Lcmd_send_trace
    li      t1, CMD_SET_DEVICE_PIN;         beq t0, t1, .Lcmd_set_pin
    li      t1, CMD_SET_OTHER_PARAMS;       beq t0, t1, .Lcmd_set_other_params
    li      t1, CMD_SEND_TELEMETRY_REQ;     beq t0, t1, .Lcmd_send_telem
    li      t1, CMD_GET_CUSTOM_VARS;        beq t0, t1, .Lcmd_get_custom_vars
    li      t1, CMD_SET_CUSTOM_VAR;         beq t0, t1, .Lcmd_set_custom_var
    li      t1, CMD_GET_ADVERT_PATH;        beq t0, t1, .Lcmd_get_adv_path
    li      t1, CMD_GET_TUNING_PARAMS;      beq t0, t1, .Lcmd_get_tuning
    li      t1, CMD_SEND_BINARY_REQ;        beq t0, t1, .Lcmd_send_bin_req
    li      t1, CMD_FACTORY_RESET;          beq t0, t1, .Lcmd_factory_reset
    li      t1, CMD_SEND_PATH_DISCOVERY_REQ; beq t0, t1, .Lcmd_send_path_disc
    li      t1, CMD_SET_FLOOD_SCOPE_KEY;    beq t0, t1, .Lcmd_set_scope_key
    li      t1, CMD_SEND_CONTROL_DATA;      beq t0, t1, .Lcmd_send_ctrl_data
    li      t1, CMD_GET_STATS;              beq t0, t1, .Lcmd_get_stats
    li      t1, CMD_SEND_ANON_REQ;          beq t0, t1, .Lcmd_send_anon_req
    li      t1, CMD_SET_AUTOADD_CONFIG;     beq t0, t1, .Lcmd_set_autoadd
    li      t1, CMD_GET_AUTOADD_CONFIG;     beq t0, t1, .Lcmd_get_autoadd
    li      t1, CMD_GET_ALLOWED_REPEAT_FREQ; beq t0, t1, .Lcmd_get_repeat_freq
    li      t1, CMD_SET_PATH_HASH_MODE;     beq t0, t1, .Lcmd_set_hash_mode
    li      t1, CMD_SET_DEFAULT_FLOOD_SCOPE; beq t0, t1, .Lcmd_set_flood_scope
    li      t1, CMD_GET_DEFAULT_FLOOD_SCOPE; beq t0, t1, .Lcmd_get_flood_scope
    li      t1, CMD_SEND_RAW_PACKET;        beq t0, t1, .Lcmd_send_raw_pkt
    li      t1, CMD_RUN_CLI_COMMAND;        beq t0, t1, .Lcmd_cli_cmd
    li      t1, MCRS_OPCODE;                beq t0, t1, .Lcmd_mcrs

.Lcomp_err_unsup:
    li      a0, RESP_CODE_ERR; call .Lcomp_put8
    li      a0, COMP_ERR_UNSUPPORTED; call .Lcomp_put8
    j       .Lcomp_finalize

/* --- CMD_APP_START (1) -> RESP_CODE_SELF_INFO (5) --- */
.Lcmd_app_start:
    la      t0, g_comp_contact_iter; sw zero, 0(t0)
    li      a0, RESP_CODE_SELF_INFO; call .Lcomp_put8
    lbu     a0, NODE_OFF_ROLE(s0)
    bnez    a0, 1f; li a0, MC_ADV_TYPE_CHAT
1:  call    .Lcomp_put8
    lbu     a0, (NODE_OFF_RADIO + RCFG_OFF_TX_POWER)(s0); call .Lcomp_put8
    li      a0, 22; call .Lcomp_put8
    addi    a0, s0, NODE_OFF_PUB_KEY; li a1, MC_PUB_KEY_SIZE; call .Lcomp_put_bytes
    lw      a0, NODE_OFF_LAT(s0); call .Lcomp_put32_le
    lw      a0, NODE_OFF_LON(s0); call .Lcomp_put32_le
    la      t0, g_comp_multi_acks;  lbu a0, 0(t0); call .Lcomp_put8
    la      t0, g_comp_loc_policy;  lbu a0, 0(t0); call .Lcomp_put8
    la      t0, g_comp_telem_modes; lbu a0, 0(t0); call .Lcomp_put8
    la      t0, g_comp_manual_add;  lbu a0, 0(t0); call .Lcomp_put8
    lw      a0, (NODE_OFF_RADIO + RCFG_OFF_FREQ_HZ)(s0)
    li      t0, 1000; divu a0, a0, t0; call .Lcomp_put32_le
    lw      a0, (NODE_OFF_RADIO + RCFG_OFF_BW_HZ)(s0); call .Lcomp_put32_le
    lbu     a0, (NODE_OFF_RADIO + RCFG_OFF_SF)(s0); call .Lcomp_put8
    lbu     a0, (NODE_OFF_RADIO + RCFG_OFF_CR)(s0); call .Lcomp_put8
    addi    t0, s0, NODE_OFF_NAME
    li      t1, 0; li t2, 31
2:  bgeu    t1, t2, 3f
    add     t3, t0, t1; lbu t4, 0(t3); beqz t4, 3f
    addi    t1, t1, 1; j 2b
3:  mv      a0, t0; mv a1, t1; call .Lcomp_put_bytes
    j       .Lcomp_finalize

/* --- CMD_DEVICE_QUERY (22) -> RESP_CODE_DEVICE_INFO (13) --- */
.Lcmd_device_query:
    li      t0, 2; bltu s2, t0, 1f
    lbu     t0, 1(s1); la t1, g_comp_app_ver; sw t0, 0(t1)
1:  li      a0, RESP_CODE_DEVICE_INFO; call .Lcomp_put8
    li      a0, COMP_FW_VER_CODE;      call .Lcomp_put8
    li      a0, (COMP_MAX_CONTACTS / 2); call .Lcomp_put8
    li      a0, COMP_MAX_CHANNELS;     call .Lcomp_put8
    la      t0, g_comp_ble_pin; lw a0, 0(t0); call .Lcomp_put32_le
    la      a0, .Lcomp_build_date; li a1, 12; call .Lcomp_put_padded
    la      a0, .Lcomp_mfr;        li a1, 40; call .Lcomp_put_padded
    la      a0, .Lcomp_fw_ver;     li a1, 20; call .Lcomp_put_padded
    lhu     a0, NODE_OFF_FLAGS(s0); andi a0, a0, 1; call .Lcomp_put8
    la      t0, g_comp_hash_mode; lbu a0, 0(t0); call .Lcomp_put8
    j       .Lcomp_finalize

/* --- CMD_SEND_CHANNEL_TXT_MSG (3): [3, txt_type(0), chan_idx, ts4, text...] --- */
.Lcmd_send_chan_txt:
    li      t0, 7; bltu s2, t0, .Lcomp_err_arg
    lbu     t0, 1(s1); bnez t0, .Lcomp_err_unsup
    lbu     t1, 2(s1); li t0, COMP_MAX_CHANNELS; bgeu t1, t0, .Lcomp_err_notfound
    li      t0, COMP_CHAN_STRIDE; mul t1, t1, t0; la s6, g_comp_channels; add s6, s6, t1
    lbu     t0, 0(s6); beqz t0, .Lcomp_err_notfound

    addi    sp, sp, -192
    addi    a0, s1, 3; call .Lcomp_get32_le
    bnez    a0, 1f; lw a0, NODE_OFF_RTC_SEC(s0)
1:  sb      a0, 0(sp); srli t0, a0, 8; sb t0, 1(sp)
    srli    t0, a0, 16; sb t0, 2(sp); srli t0, a0, 24; sb t0, 3(sp)
    sb      zero, 4(sp)

    li      t2, 5
    addi    t0, s0, NODE_OFF_NAME
2:  li      t3, 36; bgeu t2, t3, 3f
    lbu     t1, 0(t0); beqz t1, 3f
    add     t3, sp, t2; sb t1, 0(t3); addi t2, t2, 1; addi t0, t0, 1; j 2b
3:  add     t3, sp, t2; li t1, ':'; sb t1, 0(t3); li t1, ' '; sb t1, 1(t3); addi t2, t2, 2
    li      t0, 7
4:  bgeu    t0, s2, 5f
    li      t3, 165; bgeu t2, t3, 5f
    add     t1, s1, t0; lbu t1, 0(t1); beqz t1, 5f
    add     t3, sp, t2; sb t1, 0(t3); addi t2, t2, 1; addi t0, t0, 1; j 4b
5:  la      s7, g_comp_tx_pkt
    sw      zero, 0(s7); sw zero, 4(s7); sw zero, 8(s7)
    li      t0, ((MC_PT_GRP_TXT << 2) | MC_ROUTE_FLOOD); sb t0, PKT_OFF_HEADER(s7)
    sb      zero, PKT_OFF_PATH_LEN(s7)
    lbu     t0, 1(s6); sb t0, PKT_OFF_PAYLOAD(s7)
    addi    a0, s6, 36
    addi    a1, s7, (PKT_OFF_PAYLOAD + 1)
    mv      a2, sp
    mv      a3, t2
    call    mc_encrypt_then_mac
    addi    a0, a0, 1
    sh      a0, PKT_OFF_PAYLOAD_LEN(s7)
    addi    sp, sp, 192

    mv      a0, s7; call _cmp_apply_flood_scope
    mv      a0, s0; mv a1, s7; call _cmp_mark_own_pkt
    lhu     t0, NODE_OFF_FLAGS(s0); li t1, NODE_FLAG_TX_PENDING; or t0, t0, t1; sh t0, NODE_OFF_FLAGS(s0)
    j       .Lcomp_ok

/* --- CMD_SEND_CHANNEL_DATA (62): [62, idx, path_len, opt path..., dt_le16, payload...] --- */
.Lcmd_send_chan_data:
    li      t0, 5; bltu s2, t0, .Lcomp_err_arg
    lbu     s6, 1(s1)                   /* idx */
    lbu     s7, 2(s1)                   /* path_len */
    li      t2, 0                       /* path_bytes */
    li      t0, OUT_PATH_UNKNOWN
    beq     s7, t0, .Lscd_plen_ok
    mv      a0, s7; call _cmp_path_bytes
    beqz    a1, .Lcomp_err_arg
    mv      t2, a0
.Lscd_plen_ok:
    addi    t0, t2, 5
    bltu    s2, t0, .Lcomp_err_arg
    addi    t1, s1, 3; add t1, t1, t2   /* &dt_le16 */
    lbu     t3, 0(t1); lbu t4, 1(t1); slli t4, t4, 8; or t3, t3, t4
    beqz    t3, .Lcomp_err_arg
    sub     t4, s2, t0                  /* payload_len */
    li      t0, MAX_GROUP_DATA_LENGTH
    bgtu    t4, t0, .Lcomp_err_arg
    li      t0, COMP_MAX_CHANNELS
    bgeu    s6, t0, .Lcomp_err_notfound
    li      t0, COMP_CHAN_STRIDE; mul t0, s6, t0; la t5, g_comp_channels; add t5, t5, t0
    lbu     t0, 0(t5); beqz t0, .Lcomp_err_notfound

    /* Build [dt_lo, dt_hi, pay_len, payload...] on stack (192B) */
    addi    sp, sp, -192
    sw      t2, 176(sp)                 /* path_bytes */
    sw      t5, 180(sp)                 /* chan_slot */
    lbu     t0, 0(t1); sb t0, 0(sp)
    lbu     t0, 1(t1); sb t0, 1(sp)
    sb      t4, 2(sp)
    addi    t1, t1, 2                   /* payload src */
    li      t0, 0
1:  bgeu    t0, t4, 2f
    add     t6, t1, t0; lbu t6, 0(t6)
    addi    a4, sp, 3; add a4, a4, t0; sb t6, 0(a4)
    addi    t0, t0, 1; j 1b
2:  la      s6, g_comp_tx_pkt
    sw      zero, 0(s6); sw zero, 4(s6); sw zero, 8(s6)
    lw      t5, 180(sp)
    lbu     t0, 1(t5); sb t0, PKT_OFF_PAYLOAD(s6)
    addi    a0, t5, 36
    addi    a1, s6, (PKT_OFF_PAYLOAD + 1)
    mv      a2, sp
    addi    a3, t4, 3
    call    mc_encrypt_then_mac
    addi    a0, a0, 1
    sh      a0, PKT_OFF_PAYLOAD_LEN(s6)

    lw      t2, 176(sp)
    addi    sp, sp, 192

    li      t0, OUT_PATH_UNKNOWN
    beq     s7, t0, .Lscd_flood
    li      t0, ((MC_PT_GRP_DATA << 2) | MC_ROUTE_DIRECT)
    sb      t0, PKT_OFF_HEADER(s6)
    sb      s7, PKT_OFF_PATH_LEN(s6)
    li      t0, 0
3:  bgeu    t0, t2, .Lscd_mark
    addi    t1, s1, 3; add t1, t1, t0; lbu t1, 0(t1)
    addi    t3, s6, PKT_OFF_PATH; add t3, t3, t0; sb t1, 0(t3)
    addi    t0, t0, 1; j 3b
.Lscd_flood:
    li      t0, ((MC_PT_GRP_DATA << 2) | MC_ROUTE_FLOOD)
    sb      t0, PKT_OFF_HEADER(s6)
    sb      zero, PKT_OFF_PATH_LEN(s6)
    mv      a0, s6; call _cmp_apply_flood_scope
.Lscd_mark:
    mv      a0, s0; mv a1, s6; call _cmp_mark_own_pkt
    lhu     t0, NODE_OFF_FLAGS(s0); li t1, NODE_FLAG_TX_PENDING; or t0, t0, t1; sh t0, NODE_OFF_FLAGS(s0)
    j       .Lcomp_ok

/* --- CMD_SEND_TXT_MSG (2): [2, txt_type(0/1/3), attempt, ts4, pfx6, text...] --- */
.Lcmd_send_txt:
    li      t0, 14; bltu s2, t0, .Lcomp_err_arg
    lbu     t0, 1(s1)
    beqz    t0, 1f
    li      t1, MC_TXT_TYPE_CLI_DATA;    beq t0, t1, 1f
    li      t1, MC_TXT_TYPE_CLI_COMMAND; beq t0, t1, 1f
    j       .Lcomp_err_unsup
1:
    /* Stack 416B: 0..31 peer_pub, 32..63 secret32, 64..95 sha_out, 96..263 temp[168],
     * 264..371 sha_ctx[108], 376 slot_ptr, 380 text_len, 384 temp_len, 388 exp_ack */
    addi    sp, sp, -416
    mv      a0, s0
    addi    a1, s1, 7
    li      a2, 6
    mv      a3, sp
    li      a4, 0
    addi    a5, sp, 376
    call    _comp_lookup_peer_slot
    beqz    a0, .Lsnd_txt_nf

    li      t0, 13; li t1, 0
2:  bgeu    t0, s2, 3f
    add     t2, s1, t0; lbu t2, 0(t2); beqz t2, 3f
    addi    t1, t1, 1; addi t0, t0, 1; j 2b
3:  li      t0, 160; bgtu t1, t0, .Lsnd_txt_full
    lbu     t0, 1(s1); bnez t0, 4f
    lbu     t2, 2(s1); li t3, 3; bleu t2, t3, 4f
    li      t0, 158; bgtu t1, t0, .Lsnd_txt_full
4:  sw      t1, 380(sp)

    addi    a0, s0, NODE_OFF_PRV_KEY
    mv      a1, sp
    addi    a2, sp, 32
    call    mc_ed25519_key_exchange
    beqz    a0, .Lsnd_txt_full

    lbu     t0, 1(s1)
    bnez    t0, .Lstx_uniq
    addi    a0, s1, 3; call .Lcomp_get32_le
    bnez    a0, .Lstx_ts
    lw      a0, NODE_OFF_RTC_SEC(s0); j .Lstx_ts
.Lstx_uniq:
    mv      a0, s0; call _cmp_unique_ts
.Lstx_ts:
    addi    t2, sp, 96
    sb      a0, 0(t2); srli t0, a0, 8; sb t0, 1(t2)
    srli    t0, a0, 16; sb t0, 2(t2); srli t0, a0, 24; sb t0, 3(t2)
    lbu     t0, 1(s1); slli t0, t0, 2
    lbu     t1, 2(s1); andi t1, t1, 3; or t0, t0, t1
    sb      t0, 4(t2)

    lw      t3, 380(sp)
    li      t0, 0
5:  bgeu    t0, t3, 6f
    addi    t1, s1, 13; add t1, t1, t0; lbu t1, 0(t1)
    addi    t4, t2, 5;  add t4, t4, t0; sb  t1, 0(t4)
    addi    t0, t0, 1; j 5b
6:  addi    t3, t3, 5
    sw      t3, 384(sp)

    lbu     t0, 1(s1)
    bnez    t0, .Lstx_noack
    addi    a0, sp, 264; call mc_sha256_init
    addi    a0, sp, 264; addi a1, sp, 96; lw a2, 384(sp); call mc_sha256_update
    addi    a0, sp, 264; addi a1, s0, NODE_OFF_PUB_KEY; li a2, 32; call mc_sha256_update
    addi    a0, sp, 264; addi a1, sp, 64; call mc_sha256_final

    lbu     t1, 2(s1); li t2, 3; bleu t1, t2, 7f
    lw      t3, 384(sp); addi t2, sp, 96; add t4, t2, t3
    sb      zero, 0(t4); sb t1, 1(t4); addi t3, t3, 2; sw t3, 384(sp)
7:  addi    a0, sp, 64; call .Lcomp_get32_le
    sw      a0, 388(sp)
    la      t0, mc_ack_table_add; beqz t0, .Lstx_enc
    mv      a1, a0; li a0, 0; lw a2, NODE_OFF_UPTIME_MS(s0); mv a3, sp; jalr ra, t0, 0
    j       .Lstx_enc
.Lstx_noack:
    sw      zero, 388(sp)
.Lstx_enc:
    la      s6, g_comp_tx_pkt
    sw      zero, 0(s6); sw zero, 4(s6); sw zero, 8(s6)
    li      t0, (MC_PT_TXT_MSG << 2); sb t0, PKT_OFF_HEADER(s6)
    lbu     t0, 0(sp); sb t0, (PKT_OFF_PAYLOAD + 0)(s6)
    lbu     t0, NODE_OFF_PUB_KEY(s0); sb t0, (PKT_OFF_PAYLOAD + 1)(s6)
    addi    a0, sp, 32
    addi    a1, s6, (PKT_OFF_PAYLOAD + 2)
    addi    a2, sp, 96
    lw      a3, 384(sp)
    call    mc_encrypt_then_mac
    addi    a0, a0, 2; sh a0, PKT_OFF_PAYLOAD_LEN(s6)

    mv      a0, s0; mv a1, s6; lw a2, 376(sp); call _cmp_route_to_contact
    mv      s6, a0
    lw      s7, 388(sp)
    addi    sp, sp, 416
    li      a0, RESP_CODE_SENT; call .Lcomp_put8
    mv      a0, s6;             call .Lcomp_put8
    mv      a0, s7;             call .Lcomp_put32_le
    li      a0, 5000;           call .Lcomp_put32_le
    j       .Lcomp_finalize
.Lsnd_txt_nf:
    addi    sp, sp, 416; j .Lcomp_err_notfound
.Lsnd_txt_full:
    addi    sp, sp, 416; j .Lcomp_err_full

/* --- CMD_GET_DEVICE_TIME (5) & CMD_SET_DEVICE_TIME (6) --- */
.Lcmd_get_time:
    li      a0, RESP_CODE_CURR_TIME; call .Lcomp_put8
    lw      a0, NODE_OFF_RTC_SEC(s0); call .Lcomp_put32_le
    j       .Lcomp_finalize

.Lcmd_set_time:
    li      t0, 5; bltu s2, t0, .Lcomp_err_arg
    addi    a0, s1, 1; call .Lcomp_get32_le
    lw      t0, NODE_OFF_RTC_SEC(s0)
    bltu    a0, t0, .Lcomp_err_arg
    sw      a0, NODE_OFF_RTC_SEC(s0)
    la      t0, mc_timesync_note_set; beqz t0, 1f
    mv      a0, s0; li a1, TIME_CLOCK_APPROX; jalr ra, t0, 0
1:  la      t0, g_comp_ts_dirty; li t1, 1; sb t1, 0(t0)
    j       .Lcomp_ok

/* --- CMD_SET_ADVERT_LATLON (14) & CMD_SET_ADVERT_NAME (8) --- */
.Lcmd_set_latlon:
    li      t0, 9; bltu s2, t0, .Lcomp_err_arg
    addi    a0, s1, 1; call .Lcomp_get32_le; sw a0, NODE_OFF_LAT(s0)
    addi    a0, s1, 5; call .Lcomp_get32_le; sw a0, NODE_OFF_LON(s0)
    j       .Lcomp_ok

.Lcmd_set_name:
    li      t0, 2; bltu s2, t0, .Lcomp_err_arg
    addi    t0, s2, -1; li t1, 31; bleu t0, t1, 1f; mv t0, t1
1:  addi    t2, s1, 1; addi t3, s0, NODE_OFF_NAME
2:  beqz    t0, 3f
    lbu     t4, 0(t2); beqz t4, 3f
    sb      t4, 0(t3); addi t2, t2, 1; addi t3, t3, 1; addi t0, t0, -1; j 2b
3:  sb      zero, 0(t3)
    la      t0, g_comp_name_dirty; li t1, 1; sw t1, 0(t0)
    j       .Lcomp_ok

/* --- CMD_SET_RADIO_PARAMS (11) & CMD_SET_RADIO_TX_POWER (12) --- */
.Lcmd_set_radio:
    li      t0, 11; bltu s2, t0, .Lcomp_err_arg
    addi    a0, s1, 1; call .Lcomp_get32_le; mv s6, a0
    addi    a0, s1, 5; call .Lcomp_get32_le
    lbu     t2, 9(s1); lbu t3, 10(s1)
    li      t0, 150000;  bltu s6, t0, .Lcomp_err_arg
    li      t0, 2500000; bgtu s6, t0, .Lcomp_err_arg
    li      t0, 7000;    bltu a0, t0, .Lcomp_err_arg
    li      t0, 500000;  bgtu a0, t0, .Lcomp_err_arg
    li      t0, 5;       bltu t2, t0, .Lcomp_err_arg
    li      t0, 12;      bgtu t2, t0, .Lcomp_err_arg
    li      t0, 5;       bltu t3, t0, .Lcomp_err_arg
    li      t0, 8;       bgtu t3, t0, .Lcomp_err_arg
    li      t0, 1000; mul t1, s6, t0
    sw      t1, (NODE_OFF_RADIO + RCFG_OFF_FREQ_HZ)(s0)
    sw      a0, (NODE_OFF_RADIO + RCFG_OFF_BW_HZ)(s0)
    sb      t2, (NODE_OFF_RADIO + RCFG_OFF_SF)(s0)
    sb      t3, (NODE_OFF_RADIO + RCFG_OFF_CR)(s0)
    li      t0, 8; li t1, 32; bleu t2, t0, 1f; li t1, 16
1:  sh      t1, (NODE_OFF_RADIO + RCFG_OFF_PREAMBLE)(s0)
    lhu     t0, NODE_OFF_FLAGS(s0); ori t0, t0, NODE_FLAG_RADIO_DIRTY; sh t0, NODE_OFF_FLAGS(s0)
    j       .Lcomp_ok

.Lcmd_set_tx_power:
    li      t0, 2; bltu s2, t0, .Lcomp_err_arg
    lb      t0, 1(s1)
    li      t1, -9; blt t0, t1, .Lcomp_err_arg
    li      t1, 22; bgt t0, t1, .Lcomp_err_arg
    sb      t0, (NODE_OFF_RADIO + RCFG_OFF_TX_POWER)(s0)
    lhu     t1, NODE_OFF_FLAGS(s0); ori t1, t1, NODE_FLAG_RADIO_DIRTY; sh t1, NODE_OFF_FLAGS(s0)
    j       .Lcomp_ok

/* --- CMD_SEND_SELF_ADVERT (7): build into g_comp_tx_pkt + set flags --- */
.Lcmd_send_advert:
    li      s6, 0
    li      t0, 2; bltu s2, t0, 1f
    lbu     t0, 1(s1); li t1, 1; bne t0, t1, 1f; li s6, 1
1:  mv      a0, s0; la a1, g_comp_tx_pkt; call mc_advert_build_packet
    la      s7, g_comp_tx_pkt
    beqz    s6, .Lsadv_0hop
    li      t0, ((MC_PT_ADVERT << 2) | MC_ROUTE_FLOOD); sb t0, PKT_OFF_HEADER(s7)
    sb      zero, PKT_OFF_PATH_LEN(s7)
    mv      a0, s7; call _cmp_apply_flood_scope
    lhu     t0, NODE_OFF_FLAGS(s0)
    li      t1, (NODE_FLAG_TX_PENDING | NODE_FLAG_ADVERT_PENDING | NODE_FLAG_ADVERT_FLOOD)
    or      t0, t0, t1; sh t0, NODE_OFF_FLAGS(s0)
    j       .Lsadv_done
.Lsadv_0hop:
    li      t0, ((MC_PT_ADVERT << 2) | MC_ROUTE_DIRECT); sb t0, PKT_OFF_HEADER(s7)
    sb      zero, PKT_OFF_PATH_LEN(s7)
    sh      zero, PKT_OFF_TC0(s7); sh zero, PKT_OFF_TC1(s7)
    lhu     t0, NODE_OFF_FLAGS(s0)
    li      t1, ~NODE_FLAG_ADVERT_FLOOD; and t0, t0, t1
    li      t1, (NODE_FLAG_TX_PENDING | NODE_FLAG_ADVERT_PENDING)
    or      t0, t0, t1; sh t0, NODE_OFF_FLAGS(s0)
.Lsadv_done:
    mv      a0, s0; mv a1, s7; call _cmp_mark_own_pkt
    j       .Lcomp_ok

/* --- Contacts: GET (4), ADD/UPDATE (9), REMOVE (15), GET_BY_KEY (30), RESET_PATH (13) --- */
.Lcmd_get_contacts:
    li      a0, 0
    li      t0, 5; bltu s2, t0, 1f
    addi    a0, s1, 1; call .Lcomp_get32_le
1:  la      t0, g_comp_contact_since;  sw a0, 0(t0)
    la      t0, g_comp_contact_max_ts; sw zero, 0(t0)
    la      t0, g_comp_contact_iter;   li t1, 1; sw t1, 0(t0)
    li      a0, RESP_CODE_CONTACTS_START; call .Lcomp_put8
    la      t0, g_comp_contact_cnt; lw a0, 0(t0); call .Lcomp_put32_le
    j       .Lcomp_finalize

.Lcmd_add_contact:
    li      t0, 36; bltu s2, t0, .Lcomp_err_arg
    la      t0, g_comp_contact_cnt; lw t1, 0(t0)
    la      t2, g_comp_contacts; li t3, 0
.Lac_sc:
    bgeu    t3, t1, .Lac_new
    li      t4, 0; li t5, 32
1:  addi    t6, s1, 1; add t6, t6, t4; lbu t6, 0(t6)
    add     a4, t2, t4; lbu a4, 0(a4); bne t6, a4, .Lac_nx
    addi    t4, t4, 1; bltu t4, t5, 1b
    j       .Lac_fill
.Lac_nx:
    addi    t2, t2, COMP_CONT_STRIDE; addi t3, t3, 1; j .Lac_sc
.Lac_new:
    li      t4, COMP_MAX_CONTACTS; bltu t1, t4, 2f
    la      t2, (g_comp_contacts + (COMP_MAX_CONTACTS - 1) * COMP_CONT_STRIDE); j .Lac_z
2:  addi    t1, t1, 1; sw t1, 0(t0)
.Lac_z:
    li      t4, 0; li t5, COMP_CONT_STRIDE
3:  add     a4, t2, t4; sw zero, 0(a4); addi t4, t4, 4; bltu t4, t5, 3b
.Lac_fill:
    li      t4, 0; li t5, 32
4:  addi    t6, s1, 1; add t6, t6, t4; lbu t6, 0(t6); add a4, t2, t4; sb t6, 0(a4); addi t4, t4, 1; bltu t4, t5, 4b
    lbu     t4, 33(s1); sb t4, 64(t2)
    lbu     t4, 34(s1); sb t4, 65(t2)
    lbu     t4, 35(s1); sb t4, 66(t2)
    li      t0, 100; bltu s2, t0, 6f
    li      t4, 0; li t5, 64
5:  addi    t6, s1, 36; add t6, t6, t4; lbu t6, 0(t6); addi a4, t2, 68; add a4, a4, t4; sb t6, 0(a4); addi t4, t4, 1; bltu t4, t5, 5b
6:  li      t0, 132; bltu s2, t0, 8f
    li      t4, 0; li t5, 31
7:  addi    t6, s1, 100; add t6, t6, t4; lbu t6, 0(t6); addi a4, t2, 32; add a4, a4, t4; sb t6, 0(a4); addi t4, t4, 1; bltu t4, t5, 7b
    sb      zero, 63(t2)
8:  lw      t0, NODE_OFF_RTC_SEC(s0); sw t0, 136(t2)
    j       .Lcomp_ok

.Lcmd_rem_contact:
    li      t0, 33; bltu s2, t0, .Lcomp_err_arg
    la      t0, g_comp_contact_cnt; lw t1, 0(t0)
    la      t2, g_comp_contacts; li t3, 0
.Lrc_sc:
    bgeu    t3, t1, .Lcomp_err_notfound
    li      t4, 0; li t5, 32
1:  addi    t6, s1, 1; add t6, t6, t4; lbu t6, 0(t6)
    add     a4, t2, t4; lbu a4, 0(a4); bne t6, a4, .Lrc_nx
    addi    t4, t4, 1; bltu t4, t5, 1b
    addi    t1, t1, -1; sw t1, 0(t0)
.Lrc_sh:
    bgeu    t3, t1, .Lcomp_ok
    addi    a4, t2, COMP_CONT_STRIDE
    li      t4, 0; li t5, COMP_CONT_STRIDE
2:  add     t6, a4, t4; lw t6, 0(t6); add a5, t2, t4; sw t6, 0(a5); addi t4, t4, 4; bltu t4, t5, 2b
    mv      t2, a4; addi t3, t3, 1; j .Lrc_sh
.Lrc_nx:
    addi    t2, t2, COMP_CONT_STRIDE; addi t3, t3, 1; j .Lrc_sc

.Lcmd_get_contact_key:
    li      t0, 33; bltu s2, t0, .Lcomp_err_arg
    la      t0, g_comp_contact_cnt; lw t1, 0(t0)
    la      s7, g_comp_contacts; li t3, 0
.Lgck_sc:
    bgeu    t3, t1, .Lcomp_err_notfound
    li      t4, 0; li t5, 32
1:  addi    t6, s1, 1; add t6, t6, t4; lbu t6, 0(t6)
    add     a4, s7, t4; lbu a4, 0(a4); bne t6, a4, .Lgck_nx
    addi    t4, t4, 1; bltu t4, t5, 1b
    li      a0, RESP_CODE_CONTACT; call .Lcomp_put8
    mv      a0, s7; li a1, 32; call .Lcomp_put_bytes
    lbu     a0, 64(s7); call .Lcomp_put8
    lbu     a0, 65(s7); call .Lcomp_put8
    lbu     a0, 66(s7); call .Lcomp_put8
    addi    a0, s7, 68; li a1, 64; call .Lcomp_put_bytes
    addi    a0, s7, 32; li a1, 32; call .Lcomp_put_bytes
    lw      a0, 132(s7); call .Lcomp_put32_le
    lw      a0, 140(s7); call .Lcomp_put32_le
    lw      a0, 144(s7); call .Lcomp_put32_le
    lw      a0, 136(s7); call .Lcomp_put32_le
    j       .Lcomp_finalize
.Lgck_nx:
    addi    s7, s7, COMP_CONT_STRIDE; addi t3, t3, 1; j .Lgck_sc

.Lcmd_reset_path:
    li      t0, 33; bltu s2, t0, .Lcomp_err_arg
    la      t0, g_comp_contact_cnt; lw t1, 0(t0)
    la      t2, g_comp_contacts; li t3, 0
1:  bgeu    t3, t1, .Lcomp_ok
    li      t4, 0; li t5, 32
2:  addi    t6, s1, 1; add t6, t6, t4; lbu t6, 0(t6)
    add     a4, t2, t4; lbu a4, 0(a4); bne t6, a4, 3f
    addi    t4, t4, 1; bltu t4, t5, 2b
    li      t4, 0xFF; sb t4, 66(t2); j .Lcomp_ok
3:  addi    t2, t2, COMP_CONT_STRIDE; addi t3, t3, 1; j 1b

/* --- CMD_GET_CHANNEL (31) & CMD_SET_CHANNEL (32) --- */
.Lcmd_get_channel:
    li      t0, 2; bltu s2, t0, .Lcomp_err_arg
    lbu     t1, 1(s1); li t0, COMP_MAX_CHANNELS; bgeu t1, t0, .Lcomp_err_notfound
    li      a0, RESP_CODE_CHANNEL_INFO; call .Lcomp_put8
    lbu     a0, 1(s1); call .Lcomp_put8
    lbu     t1, 1(s1); li t2, COMP_CHAN_STRIDE; mul t1, t1, t2; la t0, g_comp_channels; add s6, t0, t1
    addi    a0, s6, 4;  li a1, 32; call .Lcomp_put_padded
    addi    a0, s6, 36; li a1, 16; call .Lcomp_put_bytes
    j       .Lcomp_finalize

.Lcmd_set_channel:
    li      t0, 66; bgeu s2, t0, .Lcomp_err_unsup
    li      t0, 50; bltu s2, t0, .Lcomp_err_arg
    lbu     a0, 1(s1); li t0, COMP_MAX_CHANNELS; bgeu a0, t0, .Lcomp_err_notfound
    addi    a1, s1, 2; addi a2, s1, 34; li a3, 16; call mc_companion_set_channel
    j       .Lcomp_ok

/* --- CMD_SYNC_NEXT_MESSAGE (10) --- */
.Lcmd_sync_msg:
    addi    a0, s3, 3
    call    mc_companion_pop_msg
    beqz    a0, 1f
    addi    s4, a0, 3
    j       .Lcomp_finalize
1:  li      a0, RESP_CODE_NO_MORE_MSGS; call .Lcomp_put8
    j       .Lcomp_finalize

/* --- CMD_GET_BATT_AND_STORAGE (20), PRIVATE_KEY (23/24), REBOOT (19) --- */
.Lcmd_get_batt:
    li      a0, RESP_CODE_BATT_STORAGE; call .Lcomp_put8
    lhu     a0, NODE_OFF_BATT_MV(s0); call .Lcomp_put16_le
    li      a0, 0;  call .Lcomp_put32_le
    li      a0, 64; call .Lcomp_put32_le
    j       .Lcomp_finalize

.Lcmd_export_prv:
    li      a0, RESP_CODE_PRIVATE_KEY; call .Lcomp_put8
    addi    a0, s0, NODE_OFF_PRV_KEY; li a1, MC_PRV_KEY_SIZE; call .Lcomp_put_bytes
    j       .Lcomp_finalize

.Lcmd_import_prv:
    li      t0, 65; bltu s2, t0, .Lcomp_err_arg
    lbu     t0, 1(s1); andi t0, t0, 7; bnez t0, .Lcomp_err_arg
    lbu     t0, 32(s1); andi t0, t0, 0xC0; li t1, 0x40; bne t0, t1, .Lcomp_err_arg
    li      t0, 0; li t1, 64
1:  addi    t2, s1, 1; add t2, t2, t0; lbu t2, 0(t2); add t3, s0, t0; sb t2, 0(t3); addi t0, t0, 1; bltu t0, t1, 1b
    addi    a0, s0, NODE_OFF_PRV_KEY; addi a1, s0, NODE_OFF_PUB_KEY; call mc_ed25519_derive_pub
    j       .Lcomp_ok

.Lcmd_do_reboot:
    li      t0, 1; beq s2, t0, .Lcrb_accept
    li      t0, 7; bltu s2, t0, .Lcomp_err_arg
    addi    t0, s1, 1; la t1, .Lcomp_reboot_kw; li t2, 6
1:  lbu     t3, 0(t0); lbu t4, 0(t1); bne t3, t4, .Lcomp_err_arg
    addi    t0, t0, 1; addi t1, t1, 1; addi t2, t2, -1; bnez t2, 1b
.Lcrb_accept:
    lhu     t0, NODE_OFF_FLAGS(s0); ori t0, t0, NODE_FLAG_REBOOT_PENDING; sh t0, NODE_OFF_FLAGS(s0)
    j       .Lcomp_ok

/* --- SHARE (16), EXPORT (17), IMPORT (18) CONTACT --- */
.Lcmd_share_contact:
    li      t0, 33; bltu s2, t0, .Lcomp_err_arg
    addi    sp, sp, -16
    addi    a0, s1, 1; mv a1, sp; call _cmp_blob_get
    beqz    a0, .Lshc_nf
    mv      a1, a0; lw a0, 0(sp); la a2, g_comp_tx_pkt; call mc_packet_parse
    beqz    a0, .Lshc_nf
    addi    sp, sp, 16
    la      s6, g_comp_tx_pkt
    li      t0, ((MC_PT_ADVERT << 2) | MC_ROUTE_FLOOD); sb t0, PKT_OFF_HEADER(s6)
    sb      zero, PKT_OFF_PATH_LEN(s6); sh zero, PKT_OFF_TC0(s6); sh zero, PKT_OFF_TC1(s6)
    mv      a0, s6; call _cmp_apply_flood_scope
    mv      a0, s0; mv a1, s6; call _cmp_mark_own_pkt
    lhu     t0, NODE_OFF_FLAGS(s0); li t1, NODE_FLAG_TX_PENDING; or t0, t0, t1; sh t0, NODE_OFF_FLAGS(s0)
    j       .Lcomp_ok
.Lshc_nf:
    addi    sp, sp, 16; j .Lcomp_err_notfound

.Lcmd_export_contact:
    li      t0, 33; bltu s2, t0, .Lexp_self
    addi    sp, sp, -16
    addi    a0, s1, 1; mv a1, sp; call _cmp_blob_get
    beqz    a0, .Lexp_nf
    mv      s7, a0
    li      a0, RESP_CODE_EXPORT_CONTACT; call .Lcomp_put8
    lw      a0, 0(sp); mv a1, s7; call .Lcomp_put_bytes
    addi    sp, sp, 16
    j       .Lcomp_finalize
.Lexp_nf:
    addi    sp, sp, 16; j .Lcomp_err_notfound
.Lexp_self:
    addi    sp, sp, -528
    mv      a0, s0; mv a1, sp; call mc_advert_build_packet
    mv      a0, sp; addi a1, sp, 264; call mc_packet_encode
    blez    a0, 1f
    mv      s7, a0
    li      a0, RESP_CODE_EXPORT_CONTACT; call .Lcomp_put8
    addi    a0, sp, 264; mv a1, s7; call .Lcomp_put_bytes
    addi    sp, sp, 528; j .Lcomp_finalize
1:  addi    sp, sp, 528; j .Lcomp_err_notfound

.Lcmd_import_contact:
    li      t0, 2; bltu s2, t0, .Lcomp_err_arg
    addi    sp, sp, -528
    addi    a0, s1, 1; addi a1, s2, -1; mv a2, sp; call mc_packet_parse
    beqz    a0, .Limc_bad
    lbu     t0, PKT_OFF_HEADER(sp); srli t0, t0, MC_PH_TYPE_SHIFT; andi t0, t0, MC_PH_TYPE_MASK
    li      t1, MC_PT_ADVERT; bne t0, t1, .Limc_bad
    mv      a0, sp; call mc_advert_verify_packet
    li      t0, 1; bne a0, t0, .Limc_bad
    li      t0, ((MC_PT_ADVERT << 2) | MC_ROUTE_FLOOD); sb t0, PKT_OFF_HEADER(sp)
    sb      zero, PKT_OFF_PATH_LEN(sp); sh zero, PKT_OFF_TC0(sp); sh zero, PKT_OFF_TC1(sp)
    mv      a0, sp; addi a1, sp, 264; call mc_packet_encode
    blez    a0, 1f
    mv      a2, a0; addi a0, sp, PKT_OFF_PAYLOAD; addi a1, sp, 264; call _cmp_blob_put
1:  mv      a0, s0; mv a1, sp; call mc_companion_upsert_advert
    addi    sp, sp, 528; j .Lcomp_ok
.Limc_bad:
    addi    sp, sp, 528; j .Lcomp_err_arg

/* --- CMD_SEND_RAW_DATA (25), CMD_SEND_CONTROL_DATA (55), CMD_SEND_RAW_PACKET (65) --- */
.Lcmd_send_raw_data:
    li      t0, 6; bltu s2, t0, .Lcomp_err_arg
    lbu     s6, 1(s1); mv a0, s6; call _cmp_path_bytes
    beqz    a1, .Lcomp_err_unsup
    addi    t2, a0, 2                   /* payload start */
    addi    t3, t2, 4; bltu s2, t3, .Lcomp_err_arg
    sub     t3, s2, t2; li t4, MC_MAX_PACKET_PAYLOAD; bgtu t3, t4, .Lcomp_err_full
    la      s7, g_comp_tx_pkt
    sw      zero, 0(s7); sw zero, 4(s7); sw zero, 8(s7)
    li      t4, ((MC_PT_RAW_CUSTOM << 2) | MC_ROUTE_DIRECT); sb t4, PKT_OFF_HEADER(s7)
    sb      s6, PKT_OFF_PATH_LEN(s7); sh t3, PKT_OFF_PAYLOAD_LEN(s7)
    li      t4, 0
1:  bgeu    t4, a0, 2f
    addi    t5, s1, 2; add t5, t5, t4; lbu t5, 0(t5)
    addi    t6, s7, PKT_OFF_PATH; add t6, t6, t4; sb t5, 0(t6); addi t4, t4, 1; j 1b
2:  li      t4, 0
3:  bgeu    t4, t3, 4f
    add     t5, s1, t2; add t5, t5, t4; lbu t5, 0(t5)
    addi    t6, s7, PKT_OFF_PAYLOAD; add t6, t6, t4; sb t5, 0(t6); addi t4, t4, 1; j 3b
4:  mv      a0, s0; mv a1, s7; call _cmp_mark_own_pkt
    lhu     t0, NODE_OFF_FLAGS(s0); li t1, NODE_FLAG_TX_PENDING; or t0, t0, t1; sh t0, NODE_OFF_FLAGS(s0)
    j       .Lcomp_ok

.Lcmd_send_ctrl_data:
    li      t0, 2; bltu s2, t0, .Lcomp_err_arg
    lbu     t0, 1(s1); andi t0, t0, 0x80; beqz t0, .Lcomp_err_unsup
    addi    t2, s2, -1; li t3, MC_MAX_PACKET_PAYLOAD; bgtu t2, t3, .Lcomp_err_full
    la      s7, g_comp_tx_pkt
    sw      zero, 0(s7); sw zero, 4(s7); sw zero, 8(s7)
    li      t0, ((MC_PT_CONTROL << 2) | MC_ROUTE_DIRECT); sb t0, PKT_OFF_HEADER(s7)
    sb      zero, PKT_OFF_PATH_LEN(s7); sh t2, PKT_OFF_PAYLOAD_LEN(s7)
    li      t3, 0
1:  bgeu    t3, t2, 2f
    addi    t4, s1, 1; add t4, t4, t3; lbu t4, 0(t4)
    addi    t5, s7, PKT_OFF_PAYLOAD; add t5, t5, t3; sb t4, 0(t5); addi t3, t3, 1; j 1b
2:  mv      a0, s0; mv a1, s7; call _cmp_mark_own_pkt
    lhu     t0, NODE_OFF_FLAGS(s0); li t1, NODE_FLAG_TX_PENDING; or t0, t0, t1; sh t0, NODE_OFF_FLAGS(s0)
    j       .Lcomp_ok

.Lcmd_send_raw_pkt:
    li      t0, 4; bltu s2, t0, .Lcomp_err_arg
    addi    a0, s1, 2; addi a1, s2, -2; la a2, g_comp_tx_pkt; call mc_packet_parse
    beqz    a0, .Lcomp_err_arg
    mv      a0, s0; la a1, g_comp_tx_pkt; call _cmp_mark_own_pkt
    lhu     t0, NODE_OFF_FLAGS(s0); li t1, NODE_FLAG_TX_PENDING; or t0, t0, t1; sh t0, NODE_OFF_FLAGS(s0)
    j       .Lcomp_ok

/* --- HAS_CONNECTION (28) & LOGOUT (29) --- */
.Lcmd_has_conn:
    li      t0, 33; bltu s2, t0, .Lcomp_err_arg
    la      t0, g_comp_conn_cnt; lw t1, 0(t0); la t2, g_comp_conns; li t3, 0
1:  bgeu    t3, t1, .Lcomp_err_notfound
    li      t4, 0; li t5, 32
2:  addi    t6, s1, 1; add t6, t6, t4; lbu t6, 0(t6)
    add     a4, t2, t4; lbu a4, 0(a4); bne t6, a4, 3f
    addi    t4, t4, 1; bltu t4, t5, 2b
    j       .Lcomp_ok
3:  addi    t2, t2, COMP_CONN_STRIDE; addi t3, t3, 1; j 1b

.Lcmd_logout:
    li      t0, 33; bltu s2, t0, .Lcomp_err_arg
    la      t0, g_comp_conn_cnt; lw t1, 0(t0); la t2, g_comp_conns; li t3, 0
1:  bgeu    t3, t1, .Lcomp_ok
    li      t4, 0; li t5, 32
2:  addi    t6, s1, 1; add t6, t6, t4; lbu t6, 0(t6)
    add     a4, t2, t4; lbu a4, 0(a4); bne t6, a4, 4f
    addi    t4, t4, 1; bltu t4, t5, 2b
    addi    t1, t1, -1; sw t1, 0(t0)
3:  bgeu    t3, t1, .Lcomp_ok
    addi    a4, t2, COMP_CONN_STRIDE; li t4, 0; li t5, COMP_CONN_STRIDE
33: add     t6, a4, t4; lw t6, 0(t6); add a5, t2, t4; sw t6, 0(a5); addi t4, t4, 4; bltu t4, t5, 33b
    mv      t2, a4; addi t3, t3, 1; j 3b
4:  addi    t2, t2, COMP_CONN_STRIDE; addi t3, t3, 1; j 1b

/* --- CMD_SEND_LOGIN (26) & CMD_SEND_ANON_REQ (57) --- */
.Lcmd_send_login:
    li      t0, 33; bltu s2, t0, .Lcomp_err_arg
    addi    t0, s2, -33; li t1, 15; bgtu t0, t1, .Lcomp_err_arg
    li      s6, 1; j .Lanon_common
.Lcmd_send_anon_req:
    li      t0, 34; bltu s2, t0, .Lcomp_err_arg
    addi    t0, s2, -33; li t1, 130; bgtu t0, t1, .Lcomp_err_full
    li      s6, 0
.Lanon_common:
    addi    sp, sp, -272
    mv      a0, s0; addi a1, s1, 1; li a2, 32; mv a3, sp; li a4, 0; addi a5, sp, 240
    call    _comp_lookup_peer_slot
    bnez    a0, .Lanon_peer
    bnez    s6, .Lanon_nf
    sw      zero, 240(sp)
    li      t0, 0; li t1, 32
1:  addi    t2, s1, 1; add t2, t2, t0; lbu t2, 0(t2); add t3, sp, t0; sb t2, 0(t3); addi t0, t0, 1; bltu t0, t1, 1b
.Lanon_peer:
    addi    a0, s0, NODE_OFF_PRV_KEY; mv a1, sp; addi a2, sp, 32; call mc_ed25519_key_exchange
    beqz    a0, .Lanon_full
    mv      a0, s0; call _cmp_unique_ts; sw a0, 244(sp)
    addi    t2, sp, 64
    sb      a0, 0(t2); srli t0, a0, 8; sb t0, 1(t2); srli t0, a0, 16; sb t0, 2(t2); srli t0, a0, 24; sb t0, 3(t2)
    addi    t3, s2, -33; li t0, 0
2:  bgeu    t0, t3, 3f
    addi    t4, s1, 33; add t4, t4, t0; lbu t4, 0(t4)
    beqz    s6, 22f; beqz t4, 3f
22: addi    t5, sp, 68; add t5, t5, t0; sb t4, 0(t5); addi t0, t0, 1; j 2b
3:  addi    t0, t0, 4; sw t0, 248(sp)
    la      s7, g_comp_tx_pkt
    sw      zero, 0(s7); sw zero, 4(s7); sw zero, 8(s7)
    li      t0, (MC_PT_ANON_REQ << 2); sb t0, PKT_OFF_HEADER(s7)
    lbu     t0, 0(sp); sb t0, (PKT_OFF_PAYLOAD + 0)(s7)
    li      t0, 0; li t1, 32
4:  addi    t2, s0, NODE_OFF_PUB_KEY; add t2, t2, t0; lbu t2, 0(t2)
    addi    t3, s7, (PKT_OFF_PAYLOAD + 1); add t3, t3, t0; sb t2, 0(t3); addi t0, t0, 1; bltu t0, t1, 4b
    addi    a0, sp, 32; addi a1, s7, (PKT_OFF_PAYLOAD + 33); addi a2, sp, 64; lw a3, 248(sp)
    call    mc_encrypt_then_mac
    addi    a0, a0, 33; sh a0, PKT_OFF_PAYLOAD_LEN(s7)

    lw      a2, 240(sp)
    bnez    a2, 5f; bnez s6, 5f
    li      t0, ((MC_PT_ANON_REQ << 2) | MC_ROUTE_DIRECT); sb t0, PKT_OFF_HEADER(s7)
    sb      zero, PKT_OFF_PATH_LEN(s7)
    mv      a0, s0; mv a1, s7; call _cmp_mark_own_pkt
    lhu     t0, NODE_OFF_FLAGS(s0); li t1, NODE_FLAG_TX_PENDING; or t0, t0, t1; sh t0, NODE_OFF_FLAGS(s0)
    li      a2, 0; j 6f
5:  mv      a0, s0; mv a1, s7; call _cmp_route_to_contact; mv a2, a0
6:  sw      a2, 252(sp)
    call    _cmp_clear_pending_reqs
    beqz    s6, 7f
    mv      a0, sp; call .Lcomp_get32_le
    la      t0, g_comp_pending_login; sw a0, 0(t0); mv s7, a0; j 8f
7:  lw      s7, 244(sp); la t0, g_comp_pending_req; sw s7, 0(t0)
8:  lw      s6, 252(sp); addi sp, sp, 272
    li      a0, RESP_CODE_SENT; call .Lcomp_put8
    mv      a0, s6; call .Lcomp_put8
    mv      a0, s7; call .Lcomp_put32_le
    li      a0, 5000; call .Lcomp_put32_le
    j       .Lcomp_finalize
.Lanon_nf:   addi sp, sp, 272; j .Lcomp_err_notfound
.Lanon_full: addi sp, sp, 272; j .Lcomp_err_full

/* --- Encrypted MC_PT_REQ Senders: STATUS (27), TELEM (39), BIN (50), PATH_DISC (52) --- */
.Lcmd_send_status_req:
    li      t0, 33; bltu s2, t0, .Lcomp_err_arg
    addi    a1, s1, 1; li s6, 1; j .Lsreq_common
.Lcmd_send_telem:
    li      t0, 4; beq s2, t0, .Lstelem_self
    li      t0, 36; bltu s2, t0, .Lcomp_err_arg
    addi    a1, s1, 4; li s6, 2; j .Lsreq_common
.Lstelem_self:
    li      a0, PUSH_CODE_TELEMETRY_RESPONSE; call .Lcomp_put8
    li      a0, 0; call .Lcomp_put8
    addi    a0, s0, NODE_OFF_PUB_KEY; li a1, 6; call .Lcomp_put_bytes
    li      a0, 1; call .Lcomp_put8
    li      a0, 116; call .Lcomp_put8
    lhu     a0, NODE_OFF_BATT_MV(s0); addi a0, a0, 5; li t0, 10; divu s6, a0, t0
    srli    a0, s6, 8; call .Lcomp_put8
    mv      a0, s6;    call .Lcomp_put8
    j       .Lcomp_finalize
.Lcmd_send_bin_req:
    li      t0, 34; bltu s2, t0, .Lcomp_err_arg
    addi    t0, s2, -33; li t1, 160; bgtu t0, t1, .Lcomp_err_full
    addi    a1, s1, 1; li s6, 3; j .Lsreq_common
.Lcmd_send_path_disc:
    li      t0, 34; bltu s2, t0, .Lcomp_err_arg
    lbu     t0, 1(s1); bnez t0, .Lcomp_err_arg
    addi    a1, s1, 2; li s6, 4
.Lsreq_common:
    addi    sp, sp, -272
    mv      a0, s0; li a2, 32; mv a3, sp; li a4, 0; addi a5, sp, 240
    call    _comp_lookup_peer_slot
    beqz    a0, .Lsreq_nf
    addi    a0, s0, NODE_OFF_PRV_KEY; mv a1, sp; addi a2, sp, 32; call mc_ed25519_key_exchange
    beqz    a0, .Lsreq_full
    mv      a0, s0; call _cmp_unique_ts; sw a0, 244(sp)
    addi    t2, sp, 64
    sb      a0, 0(t2); srli t0, a0, 8; sb t0, 1(t2); srli t0, a0, 16; sb t0, 2(t2); srli t0, a0, 24; sb t0, 3(t2)
    li      t0, 1; beq s6, t0, .Lsrq_st
    li      t0, 2; beq s6, t0, .Lsrq_tl
    li      t0, 3; beq s6, t0, .Lsrq_bn
    li      t0, REQ_TYPE_GET_TELEMETRY; sb t0, 4(t2)
    li      t0, 0xFE; sb t0, 5(t2)
    sb      zero, 6(t2); sb zero, 7(t2); sb zero, 8(t2)
    xori    t0, a0, 0x5A; sb t0, 9(t2); sb zero, 10(t2); sb zero, 11(t2); sb zero, 12(t2)
    li      a3, 13; j .Lsrq_enc
.Lsrq_st:
    li      t0, REQ_TYPE_GET_STATUS; sb t0, 4(t2)
    xori    t0, a0, 0x33; sb t0, 5(t2); sb zero, 6(t2); sb zero, 7(t2); sb zero, 8(t2)
    li      a3, 9; j .Lsrq_enc
.Lsrq_tl:
    li      t0, REQ_TYPE_GET_TELEMETRY; sb t0, 4(t2)
    sb      zero, 5(t2); sb zero, 6(t2); sb zero, 7(t2); sb zero, 8(t2)
    xori    t0, a0, 0x3C; sb t0, 9(t2); sb zero, 10(t2); sb zero, 11(t2); sb zero, 12(t2)
    li      a3, 13; j .Lsrq_enc
.Lsrq_bn:
    addi    t3, s2, -33; li t0, 0
1:  bgeu    t0, t3, 2f
    addi    t4, s1, 33; add t4, t4, t0; lbu t4, 0(t4)
    addi    t5, sp, 68; add t5, t5, t0; sb t4, 0(t5); addi t0, t0, 1; j 1b
2:  addi    a3, t3, 4
.Lsrq_enc:
    la      s7, g_comp_tx_pkt
    sw      zero, 0(s7); sw zero, 4(s7); sw zero, 8(s7)
    li      t0, (MC_PT_REQ << 2); sb t0, PKT_OFF_HEADER(s7)
    lbu     t0, 0(sp); sb t0, (PKT_OFF_PAYLOAD + 0)(s7)
    lbu     t0, NODE_OFF_PUB_KEY(s0); sb t0, (PKT_OFF_PAYLOAD + 1)(s7)
    addi    a0, sp, 32; addi a1, s7, (PKT_OFF_PAYLOAD + 2); addi a2, sp, 64
    call    mc_encrypt_then_mac
    addi    a0, a0, 2; sh a0, PKT_OFF_PAYLOAD_LEN(s7)

    lw      a2, 240(sp); li t0, 4; bne s6, t0, 1f; li a2, 0
1:  mv      a0, s0; mv a1, s7; call _cmp_route_to_contact
    sw      a0, 248(sp)
    call    _cmp_clear_pending_reqs
    lw      s7, 244(sp)
    li      t0, 1; beq s6, t0, .Lsrq_pst
    li      t0, 2; beq s6, t0, .Lsrq_ptl
    li      t0, 3; beq s6, t0, .Lsrq_pbn
    la      t0, g_comp_pending_disc; sw s7, 0(t0); j .Lsrq_fin
.Lsrq_pst: mv a0, sp; call .Lcomp_get32_le; la t0, g_comp_pending_status; sw a0, 0(t0); j .Lsrq_fin
.Lsrq_ptl: la t0, g_comp_pending_telem; sw s7, 0(t0); j .Lsrq_fin
.Lsrq_pbn: la t0, g_comp_pending_req;   sw s7, 0(t0)
.Lsrq_fin:
    lw      s6, 248(sp); addi sp, sp, 272
    li      a0, RESP_CODE_SENT; call .Lcomp_put8
    mv      a0, s6; call .Lcomp_put8
    mv      a0, s7; call .Lcomp_put32_le
    li      a0, 5000; call .Lcomp_put32_le
    j       .Lcomp_finalize
.Lsreq_nf:   addi sp, sp, 272; j .Lcomp_err_notfound
.Lsreq_full: addi sp, sp, 272; j .Lcomp_err_full

/* --- SIGN_START (33), SIGN_DATA (34), SIGN_FINISH (35) --- */
.Lcmd_sign_start:
    la      t0, g_comp_sign_len; sw zero, 0(t0)
    la      t0, g_comp_sign_active; li t1, 1; sb t1, 0(t0)
    li      a0, RESP_CODE_SIGN_START; call .Lcomp_put8
    li      a0, 0; call .Lcomp_put8
    li      a0, COMP_MAX_SIGN_LEN; call .Lcomp_put32_le
    j       .Lcomp_finalize
.Lcmd_sign_data:
    li      t0, 2; bltu s2, t0, .Lcomp_err_arg
    la      t0, g_comp_sign_active; lbu t0, 0(t0); beqz t0, .Lcomp_err_badstate
    la      t0, g_comp_sign_len; lw t1, 0(t0)
    addi    t2, s2, -1; add t3, t1, t2
    li      t4, COMP_MAX_SIGN_LEN; bgtu t3, t4, .Lcomp_err_full
    sw      t3, 0(t0)
    la      t4, g_comp_sign_buf; add t4, t4, t1; addi t5, s1, 1; li t0, 0
1:  bgeu    t0, t2, .Lcomp_ok
    add     t6, t5, t0; lbu t6, 0(t6); add a4, t4, t0; sb t6, 0(a4); addi t0, t0, 1; j 1b
.Lcmd_sign_finish:
    la      t0, g_comp_sign_active; lbu t1, 0(t0); beqz t1, .Lcomp_err_badstate
    sb      zero, 0(t0)
    addi    sp, sp, -64
    addi    a0, s0, NODE_OFF_PRV_KEY; addi a1, s0, NODE_OFF_PUB_KEY
    la      a2, g_comp_sign_buf; la t0, g_comp_sign_len; lw a3, 0(t0); mv a4, sp
    call    mc_ed25519_sign
    li      a0, RESP_CODE_SIGNATURE; call .Lcomp_put8
    mv      a0, sp; li a1, 64; call .Lcomp_put_bytes
    addi    sp, sp, 64
    j       .Lcomp_finalize

/* --- CMD_SEND_TRACE_PATH (36), CMD_GET_ADVERT_PATH (42), CMD_FACTORY_RESET (51) --- */
.Lcmd_send_trace:
    li      t0, 11; bltu s2, t0, .Lcomp_err_arg
    addi    t2, s2, -10; li t0, (MC_MAX_PACKET_PAYLOAD - 9); bgtu t2, t0, .Lcomp_err_arg
    lbu     t3, 9(s1); andi t0, t3, 3; li t1, 1; sll t1, t1, t0; addi t4, t1, -1
    and     t4, t2, t4; bnez t4, .Lcomp_err_arg
    srl     t1, t2, t0; li t4, 63; bgtu t1, t4, .Lcomp_err_arg
    addi    a0, s1, 1; call .Lcomp_get32_le; mv s7, a0
    la      s6, g_comp_tx_pkt
    sw      zero, 0(s6); sw zero, 4(s6); sw zero, 8(s6)
    li      t0, ((MC_PT_TRACE << 2) | MC_ROUTE_DIRECT); sb t0, PKT_OFF_HEADER(s6)
    sb      zero, PKT_OFF_PATH_LEN(s6)
    addi    t2, s2, -1; sh t2, PKT_OFF_PAYLOAD_LEN(s6); li t0, 0
1:  bgeu    t0, t2, 2f
    addi    t3, s1, 1; add t3, t3, t0; lbu t3, 0(t3)
    addi    t4, s6, PKT_OFF_PAYLOAD; add t4, t4, t0; sb t3, 0(t4); addi t0, t0, 1; j 1b
2:  mv      a0, s0; mv a1, s6; call _cmp_mark_own_pkt
    lhu     t0, NODE_OFF_FLAGS(s0); li t1, NODE_FLAG_TX_PENDING; or t0, t0, t1; sh t0, NODE_OFF_FLAGS(s0)
    li      a0, RESP_CODE_SENT; call .Lcomp_put8
    li      a0, 0; call .Lcomp_put8
    mv      a0, s7; call .Lcomp_put32_le
    li      a0, 5000; call .Lcomp_put32_le
    j       .Lcomp_finalize

.Lcmd_get_adv_path:
    li      t0, 34; bltu s2, t0, .Lcomp_err_arg
    la      t0, g_comp_adv_path_cnt; lw t1, 0(t0); la s7, g_comp_adv_paths; li t2, 0
1:  bgeu    t2, t1, .Lcomp_err_notfound
    li      t3, 0; li t4, 7
2:  addi    t5, s1, 2; add t5, t5, t3; lbu t5, 0(t5)
    add     t6, s7, t3; lbu t6, 0(t6); bne t5, t6, 3f
    addi    t3, t3, 1; bltu t3, t4, 2b
    li      a0, RESP_CODE_ADVERT_PATH; call .Lcomp_put8
    lw      a0, 8(s7); call .Lcomp_put32_le
    lbu     a0, 7(s7); call .Lcomp_put8
    lbu     a0, 7(s7); call _cmp_path_bytes
    mv      a1, a0; addi a0, s7, 12; call .Lcomp_put_bytes
    j       .Lcomp_finalize
3:  addi    s7, s7, COMP_ADV_PATH_STRIDE; addi t2, t2, 1; j 1b

.Lcmd_factory_reset:
    li      t0, 6; bltu s2, t0, .Lcomp_err_arg
    lbu     t0, 1(s1); li t1, 'r'; bne t0, t1, .Lcomp_err_arg
    lbu     t0, 2(s1); li t1, 'e'; bne t0, t1, .Lcomp_err_arg
    lbu     t0, 3(s1); li t1, 's'; bne t0, t1, .Lcomp_err_arg
    lbu     t0, 4(s1); li t1, 'e'; bne t0, t1, .Lcomp_err_arg
    lbu     t0, 5(s1); li t1, 't'; bne t0, t1, .Lcomp_err_arg
    la      t0, g_comp_contact_cnt; sw zero, 0(t0)
    la      t0, g_msgq_count;       sw zero, 0(t0)
    la      t0, g_msgq_head;        sw zero, 0(t0)
    la      t0, g_comp_conn_cnt;    sw zero, 0(t0)
    la      t0, g_comp_chan_inited; sw zero, 0(t0)
    call    mc_companion_init_channels
    lhu     t0, NODE_OFF_FLAGS(s0); ori t0, t0, NODE_FLAG_REBOOT_PENDING; sh t0, NODE_OFF_FLAGS(s0)
    j       .Lcomp_ok

/* --- PIN (37), OTHER_PARAMS (38), TUNING (21/43), STATS (56), AUTOADD (58/59), FREQ (60), SCOPE/HASH (54/61/63/64) --- */
.Lcmd_set_pin:
    li      t0, 5; bltu s2, t0, .Lcomp_err_arg
    addi    a0, s1, 1; call .Lcomp_get32_le
    beqz    a0, 1f
    li      t0, 100000; bltu a0, t0, .Lcomp_err_arg
    li      t0, 999999; bgtu a0, t0, .Lcomp_err_arg
1:  la      t0, g_comp_ble_pin;   sw a0, 0(t0)
    la      t0, g_comp_pin_dirty; li t1, 1; sw t1, 0(t0)
    j       .Lcomp_ok

.Lcmd_set_other_params:
    li      t0, 2; bltu s2, t0, .Lcomp_err_arg
    lbu     t0, 1(s1); andi t0, t0, 1; la t1, g_comp_manual_add; sb t0, 0(t1)
    li      t0, 3; bltu s2, t0, .Lcomp_ok
    lbu     t0, 2(s1); la t1, g_comp_telem_modes; sb t0, 0(t1)
    li      t0, 4; bltu s2, t0, .Lcomp_ok
    lbu     t0, 3(s1); la t1, g_comp_loc_policy; sb t0, 0(t1)
    li      t0, 5; bltu s2, t0, .Lcomp_ok
    lbu     t0, 4(s1); andi t0, t0, 1; la t1, g_comp_multi_acks; sb t0, 0(t1)
    j       .Lcomp_ok

.Lcmd_set_tuning:
    li      t0, 9; bltu s2, t0, .Lcomp_err_arg
    addi    a0, s1, 1; call .Lcomp_get32_le; la t0, g_comp_rx_delay_ms; sw a0, 0(t0)
    addi    a0, s1, 5; call .Lcomp_get32_le; la t0, g_comp_airtime_milli; sw a0, 0(t0)
    j       .Lcomp_ok

.Lcmd_get_tuning:
    li      a0, RESP_CODE_TUNING_PARAMS; call .Lcomp_put8
    la      t0, g_comp_rx_delay_ms;   lw a0, 0(t0); call .Lcomp_put32_le
    la      t0, g_comp_airtime_milli; lw a0, 0(t0); call .Lcomp_put32_le
    j       .Lcomp_finalize

.Lcmd_get_stats:
    li      t0, 2; bltu s2, t0, .Lcomp_err_arg
    lbu     s6, 1(s1); li t0, 2; bgtu s6, t0, .Lcomp_err_arg
    li      a0, RESP_CODE_STATS; call .Lcomp_put8
    mv      a0, s6; call .Lcomp_put8
    beqz    s6, .Lst_core
    li      t0, 1; beq s6, t0, .Lst_radio
    lw      a0, NODE_OFF_RX_COUNT(s0); call .Lcomp_put32_le
    lw      a0, NODE_OFF_TX_COUNT(s0); call .Lcomp_put32_le
    lw      a0, NODE_OFF_TX_COUNT(s0); call .Lcomp_put32_le
    li      a0, 0;                     call .Lcomp_put32_le
    lw      a0, NODE_OFF_RX_COUNT(s0); call .Lcomp_put32_le
    li      a0, 0;                     call .Lcomp_put32_le
    lw      a0, NODE_OFF_ERR_COUNT(s0); call .Lcomp_put32_le
    j       .Lcomp_finalize
.Lst_core:
    lhu     a0, NODE_OFF_BATT_MV(s0); call .Lcomp_put16_le
    lw      a0, NODE_OFF_UPTIME_MS(s0); li t0, 1000; divu a0, a0, t0; call .Lcomp_put32_le
    li      a0, 0; call .Lcomp_put16_le
    li      a0, 0; call .Lcomp_put8
    j       .Lcomp_finalize
.Lst_radio:
    li      a0, 0xFF90; call .Lcomp_put16_le
    li      a0, 0xAA;   call .Lcomp_put8
    lbu     a0, (NODE_OFF_NEIGHBORS + 36)(s0); call .Lcomp_put8
    li      a0, 0; call .Lcomp_put32_le
    li      a0, 0; call .Lcomp_put32_le
    j       .Lcomp_finalize

.Lcmd_set_autoadd:
    li      t0, 2; bltu s2, t0, .Lcomp_err_arg
    lbu     t0, 1(s1); la t1, g_comp_autoadd_cfg; sb t0, 0(t1)
    li      t0, 3; bltu s2, t0, .Lcomp_ok
    lbu     t0, 2(s1); li t1, 64; bleu t0, t1, 1f; mv t0, t1
1:  la      t1, g_comp_autoadd_hops; sb t0, 0(t1)
    j       .Lcomp_ok

.Lcmd_get_autoadd:
    li      a0, RESP_CODE_AUTOADD_CONFIG; call .Lcomp_put8
    la      t0, g_comp_autoadd_cfg;  lbu a0, 0(t0); call .Lcomp_put8
    la      t0, g_comp_autoadd_hops; lbu a0, 0(t0); call .Lcomp_put8
    j       .Lcomp_finalize

.Lcmd_get_repeat_freq:
    li      a0, RESP_CODE_ALLOWED_REPEAT_FREQ; call .Lcomp_put8
    li      a0, 433000; call .Lcomp_put32_le
    li      a0, 435000; call .Lcomp_put32_le
    li      a0, 868000; call .Lcomp_put32_le
    li      a0, 870000; call .Lcomp_put32_le
    li      a0, 902000; call .Lcomp_put32_le
    li      a0, 928000; call .Lcomp_put32_le
    j       .Lcomp_finalize

.Lcmd_set_scope_key:
    li      t0, 2; bltu s2, t0, .Lcomp_err_arg
    lbu     t0, 1(s1); li t1, 1; beq t0, t1, 2f
    bnez    t0, .Lcomp_err_arg
    la      t1, g_comp_send_unscoped; sb zero, 0(t1)
    la      t1, g_comp_send_scope
    li      t0, 18; bltu s2, t0, 1f
    li      t2, 0; li t3, 16
0:  addi    t4, s1, 2; add t4, t4, t2; lbu t4, 0(t4); add t5, t1, t2; sb t4, 0(t5); addi t2, t2, 1; bltu t2, t3, 0b
    j       .Lcomp_ok
1:  sw      zero, 0(t1); sw zero, 4(t1); sw zero, 8(t1); sw zero, 12(t1); j .Lcomp_ok
2:  la      t1, g_comp_send_unscoped; li t0, 1; sb t0, 0(t1); j .Lcomp_ok

.Lcmd_set_hash_mode:
    li      t0, 3; bltu s2, t0, .Lcomp_err_arg
    lbu     t0, 1(s1); bnez t0, .Lcomp_err_arg
    lbu     t0, 2(s1); li t1, 3; bgeu t0, t1, .Lcomp_err_arg
    la      t1, g_comp_hash_mode; sb t0, 0(t1)
    j       .Lcomp_ok

.Lcmd_set_flood_scope:
    li      t0, 1; beq s2, t0, .Lsfs_clear
    li      t0, 48; bltu s2, t0, .Lcomp_err_arg
    lbu     t0, 1(s1); beqz t0, .Lcomp_err_arg
    li      t1, 0; li t2, 31
1:  bgeu    t1, t2, .Lcomp_err_arg
    addi    t3, s1, 1; add t3, t3, t1; lbu t4, 0(t3); beqz t4, 2f
    addi    t1, t1, 1; j 1b
2:  la      t2, .Lcomp_scope_name; addi t3, s1, 1; li t4, 0; li t5, 31
3:  lbu     t6, 0(t3); sb t6, 0(t2); addi t2, t2, 1; addi t3, t3, 1; addi t4, t4, 1; bltu t4, t5, 3b
    sb      zero, 0(t2)
    la      t2, .Lcomp_scope_key; addi t3, s1, 32; li t4, 16
4:  lbu     t6, 0(t3); sb t6, 0(t2); addi t2, t2, 1; addi t3, t3, 1; addi t4, t4, -1; bnez t4, 4b
    j       .Lcomp_ok
.Lsfs_clear:
    la      t0, .Lcomp_scope_name; sb zero, 0(t0)
    la      t0, .Lcomp_scope_key; sw zero, 0(t0); sw zero, 4(t0); sw zero, 8(t0); sw zero, 12(t0)
    j       .Lcomp_ok

.Lcmd_get_flood_scope:
    li      a0, RESP_CODE_DEFAULT_FLOOD_SCOPE; call .Lcomp_put8
    la      t0, .Lcomp_scope_name; lbu t1, 0(t0); beqz t1, .Lcomp_finalize
    mv      a0, t0; li a1, 31; call .Lcomp_put_padded
    la      a0, .Lcomp_scope_key; li a1, 16; call .Lcomp_put_bytes
    j       .Lcomp_finalize

/* --- CUSTOM_VARS (40 / 41) --- */
.Lcmd_get_custom_vars:
    li      a0, RESP_CODE_CUSTOM_VARS; call .Lcomp_put8
    la      a0, .Ls_cv_gps; li a1, 4; call .Lcomp_put_bytes
    la      t0, g_comp_gps_en; lbu a0, 0(t0); addi a0, a0, '0'; call .Lcomp_put8
    la      a0, .Ls_cv_scr; li a1, 8; call .Lcomp_put_bytes
    la      t0, g_comp_screen_mode; lbu t0, 0(t0)
    beqz    t0, 1f; li t1, 2; beq t0, t1, 2f
    la      a0, .Ls_cv_manual; li a1, 6; call .Lcomp_put_bytes; j 3f
1:  la      a0, .Ls_tsm_auto;  li a1, 4; call .Lcomp_put_bytes; j 3f
2:  la      a0, .Ls_tsm_off;   li a1, 3; call .Lcomp_put_bytes
3:  la      a0, .Ls_cv_led; li a1, 5; call .Lcomp_put_bytes
    la      t0, g_comp_led_en; lbu a0, 0(t0); addi a0, a0, '0'; call .Lcomp_put8
    la      a0, .Ls_cv_fg; li a1, 13; call .Lcomp_put_bytes
    la      t0, g_comp_fg_en; lbu a0, 0(t0); addi a0, a0, '0'; call .Lcomp_put8
    la      a0, .Ls_cv_ts; li a1, 11; call .Lcomp_put_bytes
    la      t0, mc_timesync_get_mode; li a0, TIME_MODE_LISTEN; beqz t0, 4f; jalr ra, t0, 0
4:  li      t0, TIME_MODE_OFF;  beq a0, t0, 5f
    li      t0, TIME_MODE_AUTO; beq a0, t0, 6f
    la      a0, .Ls_tsm_listen; li a1, 6; call .Lcomp_put_bytes; j .Lcomp_finalize
5:  la      a0, .Ls_tsm_off;    li a1, 3; call .Lcomp_put_bytes; j .Lcomp_finalize
6:  la      a0, .Ls_tsm_auto;   li a1, 4; call .Lcomp_put_bytes; j .Lcomp_finalize

.Lcmd_set_custom_var:
    li      t0, 4; bltu s2, t0, .Lcomp_err_arg
    addi    t1, s1, 1; addi t2, s2, -1; li t3, 0
1:  bgeu    t3, t2, .Lcomp_ok
    add     t4, t1, t3; lbu t4, 0(t4); li t5, ':'; beq t4, t5, 2f; addi t3, t3, 1; j 1b
2:  addi    t4, t3, 1; add a0, t1, t4; sub t2, t2, t4
    li      t4, 3; bne t3, t4, .Lscv_fg
    lbu     t4, 0(t1); li t5, 'g'; beq t4, t5, .Lscv_gps
    li      t5, 'l'; bne t4, t5, .Lcomp_ok
    beqz    t2, .Lcomp_err_arg
    lbu     t4, 0(a0); li t5, 0; li t6, '1'; bne t4, t6, 21f; li t5, 1
21: la      t0, g_comp_led_en; sb t5, 0(t0); j .Lcomp_ok
.Lscv_gps:
    li      t5, 0; beqz t2, 22f; lbu t4, 0(a0); li t6, '1'; bne t4, t6, 22f; li t5, 1
22: la      t0, g_comp_gps_en; sb t5, 0(t0); j .Lcomp_ok
.Lscv_fg:
    li      t4, 6; bne t3, t4, .Lscv_fg_real
    lbu     t4, 0(t1); li t5, 's'; bne t4, t5, .Lscv_fg_real
    beqz    t2, .Lcomp_err_arg
    lbu     t4, 0(a0)
    li      t5, 0
    li      t6, 'a'; beq t4, t6, 25f
    li      t6, '1'; beq t4, t6, 25f
    li      t6, 'm'; bne t4, t6, 23f; li t5, 1; j 25f
23: li      t6, '0'; bne t4, t6, 24f; li t5, 2; j 25f
24: li      t6, 'o'; bne t4, t6, .Lcomp_err_arg
    li      t6, 2; bltu t2, t6, .Lcomp_err_arg
    lbu     t4, 1(a0)
    li      t6, 'n'; beq t4, t6, 25f
    li      t6, 'f'; bne t4, t6, .Lcomp_err_arg
    li      t5, 2
25: la      t0, g_comp_screen_mode; sb t5, 0(t0)
    la      t0, g_comp_screen_dirty; li t5, 1; sb t5, 0(t0)
    j       .Lcomp_ok
.Lscv_fg_real:
    li      t4, 11; bne t3, t4, .Lscv_ts
    beqz    t2, .Lcomp_err_arg
    lbu     t4, 0(a0); li t5, 0; li t6, '1'; beq t4, t6, 31f
    li      t6, 'o'; bne t4, t6, 32f; li t6, 2; bltu t2, t6, 32f; lbu t4, 1(a0); li t6, 'n'; bne t4, t6, 32f
31: li      t5, 1
32: la      t0, g_comp_fg_en; sb t5, 0(t0); j .Lcomp_ok
.Lscv_ts:
    li      t4, 9; bne t3, t4, .Lcomp_ok
    beqz    t2, .Lcomp_err_arg
    la      t0, mc_timesync_set_mode; beqz t0, .Lcomp_ok
    lbu     t4, 0(a0); li a0, TIME_MODE_LISTEN
    li      t5, '0'; beq t4, t5, 41f
    li      t5, '2'; beq t4, t5, 42f
    li      t5, 'a'; beq t4, t5, 42f
    j       43f
41: li      a0, TIME_MODE_OFF; j 43f
42: li      a0, TIME_MODE_AUTO
43: jalr    ra, t0, 0
    j       .Lcomp_ok

/* --- CMD_RUN_CLI_COMMAND (66) -> [29, opt "xx|", reply] --- */
.Lcmd_cli_cmd:
    li      a0, RESP_CODE_CLI_REPLY; call .Lcomp_put8
    li      t0, 2; bltu s2, t0, .Lccli_ok
    addi    s1, s1, 1; addi s2, s2, -1
1:  beqz    s2, .Lccli_ok
    lbu     t0, 0(s1); li t1, ' '; bne t0, t1, 2f; addi s1, s1, 1; addi s2, s2, -1; j 1b
2:  beqz    s2, .Lccli_ok
    addi    t0, s2, -1; add t0, s1, t0; lbu t0, 0(t0)
    beqz    t0, 3f; li t1, '\r'; beq t0, t1, 3f; li t1, '\n'; beq t0, t1, 3f; li t1, ' '; beq t0, t1, 3f; j 4f
3:  addi    s2, s2, -1; j 2b
4:  li      t0, 4; bleu s2, t0, .Lccli_disp
    lbu     t0, 2(s1); li t1, '|'; bne t0, t1, .Lccli_disp
    lbu     a0, 0(s1); call .Lcomp_put8
    lbu     a0, 1(s1); call .Lcomp_put8
    li      a0, '|';   call .Lcomp_put8
    addi    s1, s1, 3; addi s2, s2, -3
5:  beqz    s2, .Lccli_ok
    lbu     t0, 0(s1); li t1, ' '; bne t0, t1, .Lccli_disp; addi s1, s1, 1; addi s2, s2, -1; j 5b
.Lccli_disp:
    la      a1, .Ls_ccli_ver; call _ccli_eq; beqz a0, 1f
    la      a0, .Lcomp_fw_ver; li a1, 11; call .Lcomp_put_bytes; j .Lcomp_finalize
1:  la      a1, .Ls_ccli_board; call _ccli_eq; beqz a0, 2f
    la      a0, .Lcomp_mfr; li a1, 20; call .Lcomp_put_bytes; j .Lcomp_finalize
2:  la      a1, .Ls_ccli_gfg; call _ccli_eq; beqz a0, 3f
    li      a0, '>'; call .Lcomp_put8; li a0, ' '; call .Lcomp_put8
    la      t0, g_comp_fg_en; lbu t0, 0(t0); beqz t0, 21f
    la      a0, .Ls_ccli_on; li a1, 2; call .Lcomp_put_bytes; j .Lcomp_finalize
21: la      a0, .Ls_tsm_off; li a1, 3; call .Lcomp_put_bytes; j .Lcomp_finalize
3:  la      a1, .Ls_ccli_sfg; call _ccli_pfx; beqz a0, 4f
    lbu     t0, 0(a0); li t1, 0; li t2, '1'; bne t0, t2, 31f; li t1, 1
31: li      t2, 'o'; bne t0, t2, 32f; lbu t0, 1(a0); li t2, 'n'; bne t0, t2, 32f; li t1, 1
32: la      t0, g_comp_fg_en; sb t1, 0(t0); j .Lccli_ok
4:  la      a1, .Ls_ccli_gsclk; call _ccli_eq; beqz a0, 5f
    li      a0, '>'; call .Lcomp_put8; li a0, ' '; call .Lcomp_put8
    la      t0, g_comp_ui_show_clock; lbu a0, 0(t0); addi a0, a0, '0'; call .Lcomp_put8; j .Lcomp_finalize
5:  la      a1, .Ls_ccli_ssclk; call _ccli_pfx; beqz a0, .Lccli_ok
    lbu     t0, 0(a0); addi t0, t0, -'0'; snez s6, t0
    la      t0, g_comp_ui_show_clock; sb s6, 0(t0)
    la      t0, g_comp_ts_dirty; li t1, 1; sb t1, 0(t0)
    la      a0, .Ls_ccli_now; li a1, 6; call .Lcomp_put_bytes
    addi    a0, s6, '0'; call .Lcomp_put8; j .Lcomp_finalize
.Lccli_ok:
    li      a0, 'O'; call .Lcomp_put8
    li      a0, 'K'; call .Lcomp_put8
    j       .Lcomp_finalize

/* --- MCRS_OPCODE (0x70) --- */
.Lcmd_mcrs:
    la      t0, mc_mcrs_handle_cmd
    beqz    t0, .Lcomp_err_unsup
    mv      a0, s0; mv a1, s1; mv a2, s2; addi a3, s3, 3; addi a4, s5, -3
    jalr    ra, t0, 0
    beqz    a0, .Lcomp_err_unsup
    add     s4, s4, a0
    j       .Lcomp_finalize

.Lcomp_ok:
    li      a0, RESP_CODE_OK; call .Lcomp_put8
    j       .Lcomp_finalize
.Lcomp_err_notfound:
    li      a0, RESP_CODE_ERR; call .Lcomp_put8
    li      a0, COMP_ERR_NOT_FOUND; call .Lcomp_put8
    j       .Lcomp_finalize
.Lcomp_err_full:
    li      a0, RESP_CODE_ERR; call .Lcomp_put8
    li      a0, COMP_ERR_TABLE_FULL; call .Lcomp_put8
    j       .Lcomp_finalize
.Lcomp_err_badstate:
    li      a0, RESP_CODE_ERR; call .Lcomp_put8
    li      a0, COMP_ERR_BAD_STATE; call .Lcomp_put8
    j       .Lcomp_finalize
.Lcomp_err_arg:
    li      a0, RESP_CODE_ERR; call .Lcomp_put8
    li      a0, COMP_ERR_ILLEGAL_ARG; call .Lcomp_put8

.Lcomp_finalize:
    li      t0, COMP_FRAME_OUT; sb t0, 0(s3)
    addi    t1, s4, -3
    sb      t1, 1(s3); srli t1, t1, 8; sb t1, 2(s3)
    mv      a0, s4
    lw      s7, 12(sp); lw s6, 16(sp); lw s5, 20(sp); lw s4, 24(sp)
    lw      s3, 28(sp); lw s2, 32(sp); lw s1, 36(sp); lw s0, 40(sp); lw ra, 44(sp)
    addi    sp, sp, 48
    ret

.Lcomp_zero_ret:
    li      a0, 0
    ret
.size mc_companion_handle_frame, .-mc_companion_handle_frame


/* ============================================================================
 * u32 mc_companion_poll_iter_frame(u8 *out_frame) -> total_len (0 if idle)
 * ============================================================================ */
.section .text.mc_companion_poll_iter_frame, "ax", @progbits
.balign 4
.globl mc_companion_poll_iter_frame
.type mc_companion_poll_iter_frame, @function
mc_companion_poll_iter_frame:
    la      t0, g_comp_contact_iter
    lw      t1, 0(t0)
    beqz    t1, .Lcpi_idle
    la      t2, g_comp_contact_cnt; lw t2, 0(t2)
    la      a2, g_comp_contact_since; lw a2, 0(a2)
    addi    t3, t1, -1
.Lcpi_lp:
    bgeu    t3, t2, .Lcpi_end
    li      t4, COMP_CONT_STRIDE; mul t4, t3, t4; la t5, g_comp_contacts; add t5, t5, t4
    lw      a3, 136(t5)                 /* lastmod */
    bgtu    a3, a2, .Lcpi_emit
    or      a4, a3, a2; beqz a4, .Lcpi_emit
    addi    t3, t3, 1; j .Lcpi_lp
.Lcpi_emit:
    addi    t3, t3, 2; sw t3, 0(t0)
    la      a4, g_comp_contact_max_ts; lw a5, 0(a4); bleu a3, a5, 1f; sw a3, 0(a4)
1:  li      t4, COMP_FRAME_OUT; sb t4, 0(a0)
    li      t4, 148;            sb t4, 1(a0)
    sb      zero, 2(a0)
    li      t4, RESP_CODE_CONTACT; sb t4, 3(a0)
    li      t6, 0; li a4, 32
2:  add     a5, t5, t6; lbu a5, 0(a5); addi a6, a0, 4; add a6, a6, t6; sb a5, 0(a6); addi t6, t6, 1; bltu t6, a4, 2b
    lbu     a5, 64(t5); sb a5, 36(a0)
    lbu     a5, 65(t5); sb a5, 37(a0)
    lbu     a5, 66(t5); sb a5, 38(a0)
    li      t6, 0; li a4, 64
3:  addi    a5, t5, 68; add a5, a5, t6; lbu a5, 0(a5); addi a6, a0, 39; add a6, a6, t6; sb a5, 0(a6); addi t6, t6, 1; bltu t6, a4, 3b
    li      t6, 0; li a4, 32
4:  addi    a5, t5, 32; add a5, a5, t6; lbu a5, 0(a5); addi a6, a0, 103; add a6, a6, t6; sb a5, 0(a6); addi t6, t6, 1; bltu t6, a4, 4b
    li      t6, 0; li a4, 4
5:  addi    a5, t5, 132; add a5, a5, t6; lbu a5, 0(a5); addi a6, a0, 135; add a6, a6, t6; sb a5, 0(a6)
    addi    a5, t5, 140; add a5, a5, t6; lbu a5, 0(a5); addi a6, a0, 139; add a6, a6, t6; sb a5, 0(a6)
    addi    a5, t5, 144; add a5, a5, t6; lbu a5, 0(a5); addi a6, a0, 143; add a6, a6, t6; sb a5, 0(a6)
    addi    a5, t5, 136; add a5, a5, t6; lbu a5, 0(a5); addi a6, a0, 147; add a6, a6, t6; sb a5, 0(a6)
    addi    t6, t6, 1; bltu t6, a4, 5b
    li      a0, 151
    ret
.Lcpi_end:
    sw      zero, 0(t0)
    li      t4, COMP_FRAME_OUT;            sb t4, 0(a0)
    li      t4, 5;                         sb t4, 1(a0)
    sb      zero, 2(a0)
    li      t4, RESP_CODE_END_OF_CONTACTS; sb t4, 3(a0)
    la      t4, g_comp_contact_max_ts; lw t4, 0(t4)
    sb      t4, 4(a0); srli t5, t4, 8; sb t5, 5(a0); srli t5, t4, 16; sb t5, 6(a0); srli t5, t4, 24; sb t5, 7(a0)
    li      a0, 8
    ret
.Lcpi_idle:
    li      a0, 0
    ret
.size mc_companion_poll_iter_frame, .-mc_companion_poll_iter_frame


/* ============================================================================
 * u32 mc_companion_rx_packet(NodeState *node, const Packet *pkt,
 *                            u8 *out_push_frame, Packet *out_ack_pkt)
 * ============================================================================ */
.section .text.mc_companion_rx_packet, "ax", @progbits
.balign 4
.globl mc_companion_rx_packet
.type mc_companion_rx_packet, @function
mc_companion_rx_packet:
    /* Stack 688B (16B aligned):
     *   0..31     secret32 / sha_out
     *   32..63    peer_pub32
     *   64..247   plain_buf[184]
     *   248..431  msg_body[184]
     *   432       out_push_frame
     *   436       out_ack_pkt
     *   440..471  peer_name32[32]
     *   472       peer_contact_slot
     *   476       sender_ts
     *   480       txt_type
     *   484       ext_attempt
     *   488..595  sha256_ctx[108]
     *   636..687  saved ra, s0..s11
     */
    addi    sp, sp, -688
    sw      ra,  684(sp)
    sw      s0,  680(sp)
    sw      s1,  676(sp)
    sw      s2,  672(sp)
    sw      s3,  668(sp)
    sw      s4,  664(sp)
    sw      s5,  660(sp)
    sw      s6,  656(sp)
    sw      s7,  652(sp)
    sw      s8,  648(sp)
    sw      s9,  644(sp)
    sw      s10, 640(sp)
    sw      s11, 636(sp)

    mv      s0, a0                      /* node */
    mv      s1, a1                      /* pkt */
    sw      a2, 432(sp)
    sw      a3, 436(sp)
    beqz    a3, 1f; sh zero, PKT_OFF_PAYLOAD_LEN(a3)
1:  call    mc_companion_init_channels

    lbu     s2, PKT_OFF_HEADER(s1)
    srli    s2, s2, MC_PH_TYPE_SHIFT
    andi    s2, s2, MC_PH_TYPE_MASK

    la      t0, mc_timesync_rx_packet
    beqz    t0, .Lrx_disp
    mv      a0, s0; mv a1, s1; jalr ra, t0, 0
    beqz    a0, .Lrx_disp
    li      t0, 2; bne a0, t0, 2f
    la      t0, g_comp_ts_dirty; li t1, 1; sb t1, 0(t0)
2:  li      t0, MC_PT_RESPONSE; beq s2, t0, .Lrx_none
    li      t0, MC_PT_PATH;     beq s2, t0, .Lrx_none

.Lrx_disp:
    li      t0, MC_PT_GRP_TXT;    beq s2, t0, .Lrx_grp_txt
    li      t0, MC_PT_GRP_DATA;   beq s2, t0, .Lrx_grp_data
    li      t0, MC_PT_TXT_MSG;    beq s2, t0, .Lrx_txt_msg
    li      t0, MC_PT_ADVERT;     beq s2, t0, .Lrx_advert
    li      t0, MC_PT_ACK;        beq s2, t0, .Lrx_ack
    li      t0, MC_PT_PATH;       beq s2, t0, .Lrx_path
    li      t0, MC_PT_REQ;        beq s2, t0, .Lrx_req
    li      t0, MC_PT_RESPONSE;   beq s2, t0, .Lrx_response
    li      t0, MC_PT_TRACE;      beq s2, t0, .Lrx_trace
    li      t0, MC_PT_CONTROL;    beq s2, t0, .Lrx_control
    li      t0, MC_PT_RAW_CUSTOM; beq s2, t0, .Lrx_raw_custom
    j       .Lrx_none

/* --- GRP_DATA (0x06) -> RESP_CODE_CHANNEL_DATA_RECV (27) --- */
.Lrx_grp_data:
    lhu     s3, PKT_OFF_PAYLOAD_LEN(s1); li t0, 19; bltu s3, t0, .Lrx_none
    lbu     s4, PKT_OFF_PAYLOAD(s1)
    la      s5, g_comp_channels; li s6, 0
.Lrx_gd_lp:
    li      t0, COMP_MAX_CHANNELS; bgeu s6, t0, .Lrx_none
    lbu     t0, 0(s5); beqz t0, .Lrx_gd_nx
    lbu     t0, 1(s5); bne t0, s4, .Lrx_gd_nx
    addi    a0, s5, 36; addi a1, sp, 64; addi a2, s1, (PKT_OFF_PAYLOAD + 1); addi a3, s3, -1
    call    mc_mac_then_decrypt
    li      t0, 3; blt a0, t0, .Lrx_gd_nx
    addi    t1, sp, 64; lbu t2, 2(t1); addi a0, a0, -3
    bgtu    t2, a0, .Lrx_gd_nx
    li      t0, MAX_CHANNEL_DATA_LENGTH; bgtu t2, t0, .Lrx_gd_nx
    addi    s7, sp, 248
    li      t0, RESP_CODE_CHANNEL_DATA_RECV; sb t0, 0(s7)
    lbu     t0, PKT_OFF_SNR(s1);             sb t0, 1(s7)
    sb      zero, 2(s7); sb zero, 3(s7)
    sb      s6, 4(s7)
    lbu     t0, PKT_OFF_HEADER(s1); andi t0, t0, MC_PH_ROUTE_MASK
    li      t3, 1; li t4, 0xFF; bgtu t0, t3, 1f; lbu t4, PKT_OFF_PATH_LEN(s1)
1:  sb      t4, 5(s7)
    addi    t3, t2, 3; li t0, 0
2:  bgeu    t0, t3, 3f
    add     t4, t1, t0; lbu t4, 0(t4); addi t5, s7, 6; add t5, t5, t0; sb t4, 0(t5); addi t0, t0, 1; j 2b
3:  mv      a0, s7; addi a1, t3, 6; call mc_companion_push_msg
    j       .Lrx_emit_msg_waiting
.Lrx_gd_nx:
    addi    s5, s5, COMP_CHAN_STRIDE; addi s6, s6, 1; j .Lrx_gd_lp

/* --- GRP_TXT (0x05) --- */
.Lrx_grp_txt:
    lhu     s3, PKT_OFF_PAYLOAD_LEN(s1); li t0, 19; bltu s3, t0, .Lrx_none
    lbu     s4, PKT_OFF_PAYLOAD(s1)
    la      s5, g_comp_channels; li s6, 0
.Lrx_gt_lp:
    li      t0, COMP_MAX_CHANNELS; bgeu s6, t0, .Lrx_none
    lbu     t0, 0(s5); beqz t0, .Lrx_gt_nx
    lbu     t0, 1(s5); bne t0, s4, .Lrx_gt_nx
    addi    a0, s5, 36; addi a1, sp, 64; addi a2, s1, (PKT_OFF_PAYLOAD + 1); addi a3, s3, -1
    call    mc_mac_then_decrypt
    li      t0, 5; blt a0, t0, .Lrx_gt_nx
    addi    t1, sp, 64; lbu t2, 4(t1); srli t2, t2, 2; bnez t2, .Lrx_gt_nx
    mv      s8, a0
    addi    s7, sp, 248
    la      t0, g_comp_app_ver; lw t0, 0(t0); li t2, 3; bltu t0, t2, 1f
    li      t0, RESP_CODE_CHANNEL_MSG_V3; sb t0, 0(s7)
    lbu     t0, PKT_OFF_SNR(s1);          sb t0, 1(s7)
    sb      zero, 2(s7); sb zero, 3(s7); li s9, 4; j 2f
1:  li      t0, RESP_CODE_CHANNEL_MSG_RX; sb t0, 0(s7); li s9, 1
2:  add     t0, s7, s9; sb s6, 0(t0); addi s9, s9, 1
    lbu     t0, PKT_OFF_HEADER(s1); andi t0, t0, MC_PH_ROUTE_MASK
    li      t2, 1; li t3, 0xFF; bgtu t0, t2, 3f; lbu t3, PKT_OFF_PATH_LEN(s1)
3:  add     t0, s7, s9; sb t3, 0(t0); sb zero, 1(t0); addi s9, s9, 2
    li      t2, 0
4:  add     t3, t1, t2; lbu t3, 0(t3); add t0, s7, s9; sb t3, 0(t0); addi s9, s9, 1; addi t2, t2, 1; li t4, 4; bltu t2, t4, 4b
    li      t2, 5
5:  bgeu    t2, s8, 6f; li t4, COMP_MAX_FRAME_SIZE; bgeu s9, t4, 6f
    add     t3, t1, t2; lbu t3, 0(t3); beqz t3, 6f
    add     t0, s7, s9; sb t3, 0(t0); addi s9, s9, 1; addi t2, t2, 1; j 5b
6:  addi    a3, t2, -5
    lw      a0, NODE_OFF_RTC_SEC(s0); bnez a0, 7f
    addi    a0, sp, 64; call .Lcomp_get32_le
7:  addi    a1, s5, 4; addi a2, sp, (64 + 5); call mc_companion_record_ui_msg
    mv      a0, s7; mv a1, s9; call mc_companion_push_msg
    j       .Lrx_emit_msg_waiting
.Lrx_gt_nx:
    addi    s5, s5, COMP_CHAN_STRIDE; addi s6, s6, 1; j .Lrx_gt_lp

/* --- TXT_MSG (0x02) --- */
.Lrx_txt_msg:
    mv      a0, sp; li a1, 5; call _rx_decrypt_peer_dg
    li      t0, 5; blt a0, t0, .Lrx_none
    mv      s8, a0
    addi    a0, sp, 64; call .Lcomp_get32_le; sw a0, 476(sp)
    lbu     t0, (64 + 4)(sp); srli t0, t0, 2; sw t0, 480(sp)
    li      t1, MC_TXT_TYPE_PEER_DATA;    beq t0, t1, .Lrx_dm_pd
    li      t1, MC_TXT_TYPE_SIGNED_PLAIN; beq t0, t1, .Lrx_dm_sig
    li      t1, MC_TXT_TYPE_PLAIN;        beq t0, t1, .Lrx_dm_txt
    li      t1, MC_TXT_TYPE_CLI_DATA;     beq t0, t1, .Lrx_dm_txt
    li      t1, MC_TXT_TYPE_CLI_COMMAND;  beq t0, t1, .Lrx_dm_txt
    j       .Lrx_none

.Lrx_dm_pd:
    li      t0, 8; blt s8, t0, .Lrx_none
    lbu     t0, (64 + 5)(sp); lbu t1, (64 + 6)(sp); slli t1, t1, 8; or s9, t0, t1
    beqz    s9, .Lrx_none
    lbu     s10, (64 + 7)(sp); li t0, MCRS_MAX_PEER_DATA_LEN; bgtu s10, t0, .Lrx_none
    addi    t0, s10, 8; bgtu t0, s8, .Lrx_none
    li      t1, 0; bgeu t0, s8, 1f; addi t2, sp, 64; add t2, t2, t0; lbu t1, 0(t2)
1:  sw      t1, 484(sp)
    lw      t2, 472(sp); beqz t2, 2f; lw t3, NODE_OFF_RTC_SEC(s0); sw t3, 136(t2)
2:  la      t0, g_comp_fg_en; lbu t0, 0(t0); beqz t0, .Lrx_pd_q
    la      t0, mc_flood_guard_peer_dup; beqz t0, .Lrx_pd_q
    la      a0, g_comp_fg_state; addi a1, sp, 32; lw a2, 476(sp); mv a3, s9; addi a4, sp, (64 + 8); mv a5, s10
    jalr    ra, t0, 0
    bnez    a0, .Lrx_pd_ack
.Lrx_pd_q:
    addi    s7, sp, 248
    li      t0, MCRS_OPCODE;             sb t0, 0(s7)
    li      t0, MCRS_SUB_SYNC_PEER_DATA; sb t0, 1(s7)
    lbu     t0, PKT_OFF_SNR(s1);         sb t0, 2(s7)
    li      t0, 0; li t1, 6
3:  addi    t2, sp, 32; add t2, t2, t0; lbu t2, 0(t2); addi t3, s7, 3; add t3, t3, t0; sb t2, 0(t3); addi t0, t0, 1; bltu t0, t1, 3b
    lbu     t0, PKT_OFF_HEADER(s1); andi t0, t0, MC_PH_ROUTE_MASK
    li      t1, 1; li t2, 0xFF; bgtu t0, t1, 4f; lbu t2, PKT_OFF_PATH_LEN(s1)
4:  sb      t2, 9(s7)
    li      t0, 0; li t1, 4
5:  addi    t2, sp, 64; add t2, t2, t0; lbu t2, 0(t2); addi t3, s7, 10; add t3, t3, t0; sb t2, 0(t3); addi t0, t0, 1; bltu t0, t1, 5b
    addi    t1, s10, 3; li t0, 0
6:  bgeu    t0, t1, 7f
    addi    t2, sp, (64 + 5); add t2, t2, t0; lbu t2, 0(t2); addi t3, s7, 14; add t3, t3, t0; sb t2, 0(t3); addi t0, t0, 1; j 6b
7:  la      t0, mc_mcrs_push_peer_data; beqz t0, .Lrx_pd_ack
    mv      a0, s7; addi a1, s10, 17; jalr ra, t0, 0
.Lrx_pd_ack:
    addi    a0, sp, 488; call mc_sha256_init
    addi    a0, sp, 488; addi a1, sp, 64; addi a2, s10, 8; call mc_sha256_update
    addi    a0, sp, 488; addi a1, sp, 484; li a2, 1; call mc_sha256_update
    addi    a0, sp, 488; addi a1, sp, 32; li a2, 32; call mc_sha256_update
    addi    a0, sp, 488; addi a1, sp, 248; call mc_sha256_final
    mv      a0, sp; li a1, MC_PT_ACK; addi a2, sp, 248; li a3, 4; call _rx_build_return_pkt
    lw      t0, 432(sp); beqz t0, .Lrx_none
    li      t1, COMP_FRAME_OUT;            sb t1, 0(t0)
    li      t1, 2;                         sb t1, 1(t0)
    sb      zero, 2(t0)
    li      t1, MCRS_PUSH_OPCODE;          sb t1, 3(t0)
    li      t1, MCRS_SUB_PEER_DATA_WAITING; sb t1, 4(t0)
    li      a0, 5; j .Lrx_ret

.Lrx_dm_sig:
    li      t0, 9; blt s8, t0, .Lrx_none; li s10, 9; j .Lrx_dm_fmt
.Lrx_dm_txt:
    li      s10, 5
.Lrx_dm_fmt:
    addi    s7, sp, 248
    la      t0, g_comp_app_ver; lw t0, 0(t0); li t1, 3; bltu t0, t1, 1f
    li      t0, RESP_CODE_CONTACT_MSG_V3; sb t0, 0(s7)
    lbu     t0, PKT_OFF_SNR(s1);          sb t0, 1(s7)
    sb      zero, 2(s7); sb zero, 3(s7); li s9, 4; j 2f
1:  li      t0, RESP_CODE_CONTACT_MSG_RX; sb t0, 0(s7); li s9, 1
2:  li      t0, 0; li t1, 6
3:  addi    t2, sp, 32; add t2, t2, t0; lbu t2, 0(t2); add t3, s7, s9; sb t2, 0(t3); addi s9, s9, 1; addi t0, t0, 1; bltu t0, t1, 3b
    lbu     t0, PKT_OFF_HEADER(s1); andi t0, t0, MC_PH_ROUTE_MASK
    li      t1, 1; li t2, 0xFF; bgtu t0, t1, 4f; lbu t2, PKT_OFF_PATH_LEN(s1)
4:  add     t3, s7, s9; sb t2, 0(t3); lw t2, 480(sp); sb t2, 1(t3); addi s9, s9, 2
    li      t0, 0; li t1, 4
5:  addi    t2, sp, 64; add t2, t2, t0; lbu t2, 0(t2); add t3, s7, s9; sb t2, 0(t3); addi s9, s9, 1; addi t0, t0, 1; bltu t0, t1, 5b
    li      t0, 9; bne s10, t0, 6f
    li      t0, 5
55: addi    t2, sp, 64; add t2, t2, t0; lbu t2, 0(t2); add t3, s7, s9; sb t2, 0(t3); addi s9, s9, 1; addi t0, t0, 1; li t1, 9; bltu t0, t1, 55b
6:  mv      s11, s10
7:  bgeu    s11, s8, 8f; li t0, COMP_MAX_FRAME_SIZE; bgeu s9, t0, 8f
    addi    t2, sp, 64; add t2, t2, s11; lbu t2, 0(t2); beqz t2, 8f
    add     t3, s7, s9; sb t2, 0(t3); addi s9, s9, 1; addi s11, s11, 1; j 7b
8:  mv      a0, s7; mv a1, s9; call mc_companion_push_msg

    lw      t0, 480(sp)
    beqz    t0, .Lrx_dm_ui
    li      t1, MC_TXT_TYPE_SIGNED_PLAIN; beq t0, t1, .Lrx_dm_ui
    j       .Lrx_emit_msg_waiting
.Lrx_dm_ui:
    lw      t0, 472(sp); beqz t0, 1f; lw t1, NODE_OFF_RTC_SEC(s0); sw t1, 136(t0)
1:  lw      a0, NODE_OFF_RTC_SEC(s0); bnez a0, 2f; lw a0, 476(sp)
2:  addi    a1, sp, 440; addi a2, sp, 64; add a2, a2, s10; sub a3, s11, s10
    call    mc_companion_record_ui_msg

    addi    a0, sp, 488; call mc_sha256_init
    addi    a0, sp, 488; addi a1, sp, 64; mv a2, s11; call mc_sha256_update
    lw      t0, 480(sp); li t1, MC_TXT_TYPE_SIGNED_PLAIN
    addi    a1, sp, 32; bne t0, t1, 3f; addi a1, s0, NODE_OFF_PUB_KEY
3:  addi    a0, sp, 488; li a2, 32; call mc_sha256_update
    addi    a0, sp, 488; addi a1, sp, 248; call mc_sha256_final
    mv      a0, sp; li a1, MC_PT_ACK; addi a2, sp, 248; li a3, 4; call _rx_build_return_pkt
    j       .Lrx_emit_msg_waiting

/* --- ADVERT (0x04) --- */
.Lrx_advert:
    lhu     t0, PKT_OFF_PAYLOAD_LEN(s1); li t1, 101; bltu t0, t1, .Lrx_none
    lbu     a0, PKT_OFF_PATH_LEN(s1); call _cmp_path_bytes
    beqz    a1, .Lrx_adv_blob
    mv      s8, a0
    addi    s7, s1, PKT_OFF_PAYLOAD
    la      t0, g_comp_adv_path_cnt; lw t1, 0(t0); la t2, g_comp_adv_paths; li t3, 0
1:  bgeu    t3, t1, 3f
    li      t4, 0; li t5, 7
2:  add     t6, s7, t4; lbu t6, 0(t6); add a4, t2, t4; lbu a4, 0(a4); bne t6, a4, 22f
    addi    t4, t4, 1; bltu t4, t5, 2b; j 4f
22: addi    t2, t2, COMP_ADV_PATH_STRIDE; addi t3, t3, 1; j 1b
3:  li      t4, COMP_MAX_ADV_PATHS; bgeu t1, t4, 33f; addi t3, t1, 1; sw t3, 0(t0); j 4f
33: la      t2, g_comp_adv_paths
4:  li      t4, 0; li t5, 7
41: add     t6, s7, t4; lbu t6, 0(t6); add a4, t2, t4; sb t6, 0(a4); addi t4, t4, 1; bltu t4, t5, 41b
    lbu     t4, PKT_OFF_PATH_LEN(s1); sb t4, 7(t2)
    lw      t4, NODE_OFF_RTC_SEC(s0); sw t4, 8(t2)
    li      t4, 0
42: bgeu    t4, s8, .Lrx_adv_blob
    addi    t5, s1, PKT_OFF_PATH; add t5, t5, t4; lbu t5, 0(t5)
    addi    t6, t2, 12; add t6, t6, t4; sb t5, 0(t6); addi t4, t4, 1; j 42b

.Lrx_adv_blob:
    addi    sp, sp, -272
    li      t0, 0; li t1, PKT_STRUCT_SIZE
1:  add     t2, s1, t0; lw t2, 0(t2); add t3, sp, t0; sw t2, 0(t3); addi t0, t0, 4; bltu t0, t1, 1b
    li      t0, ((MC_PT_ADVERT << 2) | MC_ROUTE_FLOOD); sb t0, PKT_OFF_HEADER(sp)
    sh      zero, PKT_OFF_TC0(sp); sh zero, PKT_OFF_TC1(sp)
    mv      a0, sp; addi a1, sp, (272 + 248); call mc_packet_encode
    addi    sp, sp, 272
    blez    a0, 2f
    mv      a2, a0; addi a0, s1, PKT_OFF_PAYLOAD; addi a1, sp, 248; call _cmp_blob_put
2:
    la      t0, g_comp_manual_add; lbu t0, 0(t0); andi t0, t0, 1; beqz t0, .Lrx_adv_auto
    mv      a0, s0; addi a1, s1, PKT_OFF_PAYLOAD; li a2, 32; addi a3, sp, 32; li a4, 0; addi a5, sp, 472
    call    _comp_lookup_peer_slot
    li      t0, 1; beq a0, t0, .Lrx_adv_auto
    lbu     t0, (PKT_OFF_PAYLOAD + 100)(s1); andi t0, t0, 15
    la      t1, g_comp_autoadd_cfg; lbu t1, 0(t1)
    li      t2, 1; sll t2, t2, t0; and t1, t1, t2; bnez t1, .Lrx_adv_auto
    lw      s7, 432(sp); beqz s7, .Lrx_none
    li      t0, 0; li t1, 156
3:  add     t2, s7, t0; sw zero, 0(t2); addi t0, t0, 4; bltu t0, t1, 3b
    li      t0, COMP_FRAME_OUT;       sb t0, 0(s7)
    li      t0, 148;                  sb t0, 1(s7)
    sb      zero, 2(s7)
    li      t0, PUSH_CODE_NEW_ADVERT; sb t0, 3(s7)
    addi    t2, s1, PKT_OFF_PAYLOAD; li t0, 0; li t1, 32
4:  add     t3, t2, t0; lbu t3, 0(t3); addi t4, s7, 4; add t4, t4, t0; sb t3, 0(t4); addi t0, t0, 1; bltu t0, t1, 4b
    lbu     s8, 100(t2); andi t0, s8, 15; sb t0, 36(s7); li t0, 0xFF; sb t0, 38(s7)
    li      a0, 151; j .Lrx_ret

.Lrx_adv_auto:
    mv      a0, s0; mv a1, s1; call mc_companion_upsert_advert
    lw      t0, 432(sp); beqz t0, .Lrx_none
    li      t1, COMP_FRAME_OUT;   sb t1, 0(t0)
    li      t1, 33;               sb t1, 1(t0)
    sb      zero, 2(t0)
    li      t1, PUSH_CODE_ADVERT; sb t1, 3(t0)
    addi    t2, s1, PKT_OFF_PAYLOAD; li t3, 0; li t4, 32
1:  add     t5, t2, t3; lbu t5, 0(t5); addi t6, t0, 4; add t6, t6, t3; sb t5, 0(t6); addi t3, t3, 1; bltu t3, t4, 1b
    li      a0, 36; j .Lrx_ret

/* --- ACK (0x03) --- */
.Lrx_ack:
    lhu     t0, PKT_OFF_PAYLOAD_LEN(s1); li t1, 4; bltu t0, t1, .Lrx_none
    addi    a0, s1, PKT_OFF_PAYLOAD; call .Lcomp_get32_le; mv s6, a0
.Lrx_ack_match:
    la      t0, mc_ack_table_match; beqz t0, .Lrx_none
    li      a0, 0; mv a1, s6; mv a2, sp; li a3, 0; jalr ra, t0, 0
    li      t0, 1; bne a0, t0, .Lrx_none
    lw      t0, 432(sp); beqz t0, .Lrx_none
    lw      t1, NODE_OFF_UPTIME_MS(s0); lw t2, 0(sp); sub t1, t1, t2
    li      t2, COMP_FRAME_OUT;           sb t2, 0(t0)
    li      t2, 9;                        sb t2, 1(t0)
    sb      zero, 2(t0)
    li      t2, PUSH_CODE_SEND_CONFIRMED; sb t2, 3(t0)
    sb      s6, 4(t0); srli t2, s6, 8; sb t2, 5(t0); srli t2, s6, 16; sb t2, 6(t0); srli t2, s6, 24; sb t2, 7(t0)
    sb      t1, 8(t0); srli t2, t1, 8; sb t2, 9(t0); srli t2, t1, 16; sb t2, 10(t0); srli t2, t1, 24; sb t2, 11(t0)
    li      a0, 12; j .Lrx_ret

/* --- REQ (0x00) --- */
.Lrx_req:
    mv      a0, sp; li a1, 5; call _rx_decrypt_peer_dg
    li      t0, 5; blt a0, t0, .Lrx_none
    mv      s8, a0; addi s7, sp, 64
    lbu     t0, 4(s7)
    li      t1, REQ_TYPE_GET_TELEMETRY; beq t0, t1, .Lrx_rq_tl
    li      t1, MCRS_OPCODE;            beq t0, t1, .Lrx_rq_mcrs
    j       .Lrx_none
.Lrx_rq_tl:
    la      t0, g_comp_telem_modes; lbu t0, 0(t0); andi t0, t0, 3; beqz t0, .Lrx_none
    li      t1, 6; bltu s8, t1, 1f; lbu t0, 5(s7); andi t0, t0, 1; bnez t0, .Lrx_none
1:  addi    s6, sp, 248
    lw      t0, 0(s7); sw t0, 0(s6)
    li      t0, 1; sb t0, 4(s6); li t0, 116; sb t0, 5(s6)
    lhu     t0, NODE_OFF_BATT_MV(s0); addi t0, t0, 5; li t1, 10; divu t0, t0, t1
    srli    t1, t0, 8; sb t1, 6(s6); sb t0, 7(s6)
    mv      a0, sp; li a1, MC_PT_RESPONSE; mv a2, s6; li a3, 8; call _rx_build_return_pkt
    j       .Lrx_none
.Lrx_rq_mcrs:
    li      t0, 6; bltu s8, t0, .Lrx_none
    lbu     t0, 5(s7); li t1, MCRS_SUB_INFO; bne t0, t1, .Lrx_none
    la      t0, mc_mcrs_handle_cmd; beqz t0, .Lrx_none
    addi    s6, sp, 248; lw t1, 0(s7); sw t1, 0(s6)
    mv      a0, s0; addi a1, s7, 4; li a2, 2; addi a3, s6, 4; li a4, 64; jalr ra, t0, 0
    beqz    a0, .Lrx_none
    addi    a3, a0, 4; mv a0, sp; li a1, MC_PT_RESPONSE; mv a2, s6; call _rx_build_return_pkt
    j       .Lrx_none

/* --- RESPONSE (0x01) --- */
.Lrx_response:
    mv      a0, s0; mv a1, s1; call mc_companion_ota_check_rx
    bnez    a0, .Lrx_none
    mv      a0, sp; li a1, 4; call _rx_decrypt_peer_dg
    li      t0, 4; blt a0, t0, .Lrx_none
    addi    a1, sp, 64; mv a2, a0
.Lrx_handle_resp:
    mv      s7, a1; mv s8, a2
    mv      a0, s7; call .Lcomp_get32_le; mv s9, a0
    addi    a0, sp, 32; call .Lcomp_get32_le; mv s10, a0
    lw      s6, 432(sp); beqz s6, .Lrx_none

    la      t0, g_comp_pending_login; lw t1, 0(t0)
    beqz    t1, .Lrx_rsp_st; bne t1, s10, .Lrx_rsp_st
    sw      zero, 0(t0)
    li      t0, 6; bltu s8, t0, 1f
    lbu     t0, 4(s7); li t1, 'O'; bne t0, t1, 1f
    lbu     t0, 5(s7); li t1, 'K'; bne t0, t1, 1f
    mv      a0, sp; call _rx_record_conn
    li      t0, COMP_FRAME_OUT;          sb t0, 0(s6)
    li      t0, 8;                       sb t0, 1(s6)
    sb      zero, 2(s6)
    li      t0, PUSH_CODE_LOGIN_SUCCESS; sb t0, 3(s6)
    sb      zero, 4(s6)
    li      t0, 0; li t1, 6
0:  addi    t2, sp, 32; add t2, t2, t0; lbu t2, 0(t2); addi t3, s6, 5; add t3, t3, t0; sb t2, 0(t3); addi t0, t0, 1; bltu t0, t1, 0b
    li      a0, 11; j .Lrx_ret
1:  li      t0, 5; bltu s8, t0, .Lrx_rsp_lfail
    lbu     t0, 4(s7); bnez t0, .Lrx_rsp_lfail
    mv      a0, sp; call _rx_record_conn
    li      t0, COMP_FRAME_OUT;          sb t0, 0(s6)
    li      t0, 14;                      sb t0, 1(s6)
    sb      zero, 2(s6)
    li      t0, PUSH_CODE_LOGIN_SUCCESS; sb t0, 3(s6)
    li      t0, 0; li t1, 7; bltu s8, t1, 11f; lbu t0, 6(s7)
11: sb      t0, 4(s6)
    li      t0, 0; li t1, 6
12: addi    t2, sp, 32; add t2, t2, t0; lbu t2, 0(t2); addi t3, s6, 5; add t3, t3, t0; sb t2, 0(t3); addi t0, t0, 1; bltu t0, t1, 12b
    sb      s9, 11(s6); srli t0, s9, 8; sb t0, 12(s6); srli t0, s9, 16; sb t0, 13(s6); srli t0, s9, 24; sb t0, 14(s6)
    li      t0, 0; li t1, 8;  bltu s8, t1, 13f; lbu t0, 7(s7)
13: sb      t0, 15(s6)
    li      t0, 0; li t1, 13; bltu s8, t1, 14f; lbu t0, 12(s7)
14: sb      t0, 16(s6)
    li      a0, 17; j .Lrx_ret
.Lrx_rsp_lfail:
    li      t0, COMP_FRAME_OUT;       sb t0, 0(s6)
    li      t0, 8;                    sb t0, 1(s6)
    sb      zero, 2(s6)
    li      t0, PUSH_CODE_LOGIN_FAIL; sb t0, 3(s6)
    sb      zero, 4(s6)
    li      t0, 0; li t1, 6
15: addi    t2, sp, 32; add t2, t2, t0; lbu t2, 0(t2); addi t3, s6, 5; add t3, t3, t0; sb t2, 0(t3); addi t0, t0, 1; bltu t0, t1, 15b
    li      a0, 11; j .Lrx_ret

.Lrx_rsp_st:
    li      t0, 5; bltu s8, t0, .Lrx_rsp_bin
    la      t0, g_comp_pending_status; lw t1, 0(t0)
    beqz    t1, .Lrx_rsp_tl; bne t1, s10, .Lrx_rsp_tl
    sw      zero, 0(t0); li t4, PUSH_CODE_STATUS_RESPONSE; j .Lrx_rsp_pfx6
.Lrx_rsp_tl:
    la      t0, g_comp_pending_telem; lw t1, 0(t0)
    beqz    t1, .Lrx_rsp_rq; bne t1, s9, .Lrx_rsp_rq
    sw      zero, 0(t0); li t4, PUSH_CODE_TELEMETRY_RESPONSE
.Lrx_rsp_pfx6:
    addi    t2, s8, -4; li t0, 168; bleu t2, t0, 1f; mv t2, t0
1:  addi    t0, t2, 8
    li      t1, COMP_FRAME_OUT; sb t1, 0(s6)
    sb      t0, 1(s6); sb zero, 2(s6); sb t4, 3(s6); sb zero, 4(s6)
    li      t0, 0; li t1, 6
2:  addi    t3, sp, 32; add t3, t3, t0; lbu t3, 0(t3); addi t5, s6, 5; add t5, t5, t0; sb t3, 0(t5); addi t0, t0, 1; bltu t0, t1, 2b
    li      t0, 0
3:  bgeu    t0, t2, 4f
    addi    t3, s7, 4; add t3, t3, t0; lbu t3, 0(t3); addi t5, s6, 11; add t5, t5, t0; sb t3, 0(t5); addi t0, t0, 1; j 3b
4:  addi    a0, t2, 11; j .Lrx_ret
.Lrx_rsp_rq:
    la      t0, g_comp_pending_req; lw t1, 0(t0); bne t1, s9, .Lrx_rsp_bin; sw zero, 0(t0)
.Lrx_rsp_bin:
    li      t0, 174; bleu s8, t0, 1f; mv s8, t0
1:  addi    t0, s8, 2
    li      t1, COMP_FRAME_OUT;            sb t1, 0(s6)
    sb      t0, 1(s6); sb zero, 2(s6)
    li      t1, PUSH_CODE_BINARY_RESPONSE; sb t1, 3(s6)
    sb      zero, 4(s6)
    li      t0, 0
2:  bgeu    t0, s8, 3f
    add     t3, s7, t0; lbu t3, 0(t3); addi t5, s6, 5; add t5, t5, t0; sb t3, 0(t5); addi t0, t0, 1; j 2b
3:  addi    a0, s8, 5; j .Lrx_ret

/* --- PATH (0x08) --- */
.Lrx_path:
    mv      a0, sp; li a1, 2; call _rx_decrypt_peer_dg
    li      t0, 2; blt a0, t0, .Lrx_none
    mv      s8, a0; addi s7, sp, 64
    lbu     s9, 0(s7); mv a0, s9; call _cmp_path_bytes
    beqz    a1, .Lrx_none
    mv      s10, a0                     /* out_bytes */
    addi    s11, s10, 1                 /* k */
    bgeu    s11, s8, .Lrx_none

    add     t0, s7, s11; lbu t0, 0(t0); andi t0, t0, 15
    li      t1, MC_PT_RESPONSE; bne t0, t1, .Lrx_path_store
    addi    t0, s11, 5; bgtu t0, s8, .Lrx_path_store
    la      t0, g_comp_pending_disc; lw t1, 0(t0); beqz t1, .Lrx_path_store
    add     a0, s7, s11; addi a0, a0, 1; call .Lcomp_get32_le
    la      t0, g_comp_pending_disc; lw t1, 0(t0); bne a0, t1, .Lrx_path_store
    sw      zero, 0(t0)
    lw      s6, 432(sp); beqz s6, .Lrx_none
    lbu     a0, PKT_OFF_PATH_LEN(s1); call _cmp_path_bytes
    beqz    a1, .Lrx_none
    mv      t2, a0                      /* in_bytes */
    li      t0, COMP_FRAME_OUT;             sb t0, 0(s6)
    add     t0, s10, t2; addi t0, t0, 10;   sb t0, 1(s6)
    sb      zero, 2(s6)
    li      t0, PUSH_CODE_PATH_DISCOVERY_RESP; sb t0, 3(s6)
    sb      zero, 4(s6)
    li      t0, 0; li t1, 6
1:  addi    t3, sp, 32; add t3, t3, t0; lbu t3, 0(t3); addi t4, s6, 5; add t4, t4, t0; sb t3, 0(t4); addi t0, t0, 1; bltu t0, t1, 1b
    sb      s9, 11(s6)
    li      t0, 0
2:  bgeu    t0, s10, 3f
    addi    t3, s7, 1; add t3, t3, t0; lbu t3, 0(t3); addi t4, s6, 12; add t4, t4, t0; sb t3, 0(t4); addi t0, t0, 1; j 2b
3:  addi    t4, s6, 12; add t4, t4, s10
    lbu     t0, PKT_OFF_PATH_LEN(s1); sb t0, 0(t4); addi t4, t4, 1
    li      t0, 0
4:  bgeu    t0, t2, 5f
    addi    t3, s1, PKT_OFF_PATH; add t3, t3, t0; lbu t3, 0(t3); sb t3, 0(t4); addi t4, t4, 1; addi t0, t0, 1; j 4b
5:  sub     a0, t4, s6; j .Lrx_ret

.Lrx_path_store:
    lw      t0, 472(sp); beqz t0, .Lrx_path_extra
    sb      s9, 66(t0)
    lw      t1, NODE_OFF_RTC_SEC(s0); sw t1, 136(t0)
    li      t1, 0
1:  bgeu    t1, s10, .Lrx_path_extra
    addi    t2, s7, 1; add t2, t2, t1; lbu t2, 0(t2); addi t3, t0, 68; add t3, t3, t1; sb t2, 0(t3); addi t1, t1, 1; j 1b
.Lrx_path_extra:
    add     t0, s7, s11; lbu t0, 0(t0); andi t0, t0, 15
    li      t1, MC_PT_ACK;      beq t0, t1, .Lrx_path_ack
    li      t1, MC_PT_RESPONSE; beq t0, t1, .Lrx_path_rsp
    j       .Lrx_path_upd
.Lrx_path_ack:
    addi    s11, s11, 1; addi t0, s11, 4; bgtu t0, s8, .Lrx_path_upd
    add     a0, s7, s11; call .Lcomp_get32_le; mv s6, a0; j .Lrx_ack_match
.Lrx_path_rsp:
    addi    s11, s11, 1; bgeu s11, s8, .Lrx_path_upd
    add     a1, s7, s11; sub a2, s8, s11; j .Lrx_handle_resp
.Lrx_path_upd:
    lw      t2, 472(sp); beqz t2, .Lrx_none
    lw      t0, 432(sp); beqz t0, .Lrx_none
    li      t1, COMP_FRAME_OUT;         sb t1, 0(t0)
    li      t1, 33;                     sb t1, 1(t0)
    sb      zero, 2(t0)
    li      t1, PUSH_CODE_PATH_UPDATED; sb t1, 3(t0)
    li      t3, 0; li t4, 32
1:  add     t5, t2, t3; lbu t5, 0(t5); addi t6, t0, 4; add t6, t6, t3; sb t5, 0(t6); addi t3, t3, 1; bltu t3, t4, 1b
    li      a0, 36; j .Lrx_ret

/* --- TRACE (0x09), CONTROL (0x0B), RAW_CUSTOM (0x0F) --- */
.Lrx_trace:
    lhu     t0, PKT_OFF_PAYLOAD_LEN(s1); li t1, 9; bltu t0, t1, .Lrx_none
    lw      s6, 432(sp); beqz s6, .Lrx_none
    addi    t2, t0, -9                  /* hash_bytes */
    addi    t3, s1, PKT_OFF_PAYLOAD
    lbu     t4, 8(t3); andi t5, t4, 3; srl t5, t2, t5
    lbu     t6, PKT_OFF_PATH_LEN(s1); bleu t5, t6, 1f; mv t5, t6
1:  add     t0, t2, t5; addi t0, t0, 13
    li      t1, COMP_MAX_FRAME_SIZE; bgtu t0, t1, .Lrx_none
    li      t1, COMP_FRAME_OUT;       sb t1, 0(s6)
    sb      t0, 1(s6); sb zero, 2(s6)
    li      t1, PUSH_CODE_TRACE_DATA; sb t1, 3(s6)
    sb      zero, 4(s6); sb t2, 5(s6); sb t4, 6(s6)
    li      t1, 0; li a4, 8
2:  add     a5, t3, t1; lbu a5, 0(a5); addi a6, s6, 7; add a6, a6, t1; sb a5, 0(a6); addi t1, t1, 1; bltu t1, a4, 2b
    li      t1, 0
3:  bgeu    t1, t2, 4f
    addi    a5, t3, 9; add a5, a5, t1; lbu a5, 0(a5); addi a6, s6, 15; add a6, a6, t1; sb a5, 0(a6); addi t1, t1, 1; j 3b
4:  addi    a6, s6, 15; add a6, a6, t2; li t1, 0
5:  bgeu    t1, t5, 6f
    addi    a5, s1, PKT_OFF_PATH; add a5, a5, t1; lbu a5, 0(a5); sb a5, 0(a6); addi a6, a6, 1; addi t1, t1, 1; j 5b
6:  lbu     a5, PKT_OFF_SNR(s1); sb a5, 0(a6); addi a6, a6, 1
    sub     a0, a6, s6; j .Lrx_ret

.Lrx_control:
    li      t4, PUSH_CODE_CONTROL_DATA; lbu t5, PKT_OFF_PATH_LEN(s1); j .Lrx_cr_com
.Lrx_raw_custom:
    li      t4, PUSH_CODE_RAW_DATA; li t5, 0xFF
.Lrx_cr_com:
    lw      s6, 432(sp); beqz s6, .Lrx_none
    lhu     t2, PKT_OFF_PAYLOAD_LEN(s1); addi t0, t2, 4
    li      t1, COMP_MAX_FRAME_SIZE; bgtu t0, t1, .Lrx_none
    li      t1, COMP_FRAME_OUT; sb t1, 0(s6)
    sb      t0, 1(s6); sb zero, 2(s6); sb t4, 3(s6)
    lbu     t1, PKT_OFF_SNR(s1);  sb t1, 4(s6)
    lbu     t1, PKT_OFF_RSSI(s1); neg t1, t1; sb t1, 5(s6)
    sb      t5, 6(s6)
    li      t0, 0
1:  bgeu    t0, t2, 2f
    addi    t3, s1, PKT_OFF_PAYLOAD; add t3, t3, t0; lbu t3, 0(t3); addi t6, s6, 7; add t6, t6, t0; sb t3, 0(t6); addi t0, t0, 1; j 1b
2:  addi    a0, t2, 7; j .Lrx_ret

.Lrx_emit_msg_waiting:
    lw      t0, 432(sp); beqz t0, .Lrx_none
    li      t1, COMP_FRAME_OUT;        sb t1, 0(t0)
    li      t1, 1;                     sb t1, 1(t0)
    sb      zero, 2(t0)
    li      t1, PUSH_CODE_MSG_WAITING; sb t1, 3(t0)
    li      a0, 4; j .Lrx_ret

.Lrx_none:
    li      a0, 0
.Lrx_ret:
    lw      s11, 636(sp); lw s10, 640(sp); lw s9, 644(sp); lw s8, 648(sp)
    lw      s7,  652(sp); lw s6,  656(sp); lw s5, 660(sp); lw s4, 664(sp)
    lw      s3,  668(sp); lw s2,  672(sp); lw s1, 676(sp); lw s0, 680(sp); lw ra, 684(sp)
    addi    sp, sp, 688
    ret
.size mc_companion_rx_packet, .-mc_companion_rx_packet

/* Internal RX helper: _rx_decrypt_peer_dg(frame_sp=a0, min_dec_len=a1) -> dec_len */
_rx_decrypt_peer_dg:
    addi    sp, sp, -48
    sw      ra, 44(sp); sw s2, 40(sp); sw s3, 36(sp); sw s4, 32(sp); sw s5, 28(sp); sw s6, 24(sp); sw s7, 20(sp)
    mv      s2, a0; mv s3, a1
    lhu     s4, PKT_OFF_PAYLOAD_LEN(s1); li t0, 20; bltu s4, t0, .Lrdpd_miss
    lbu     t0, (PKT_OFF_PAYLOAD + 0)(s1); lbu t1, NODE_OFF_PUB_KEY(s0); bne t0, t1, .Lrdpd_miss
    lbu     s5, (PKT_OFF_PAYLOAD + 1)(s1)
    la      t0, g_comp_contact_cnt; lw s6, 0(t0)
    lw      t1, NODE_OFF_NEIGHBOR_COUNT(s0); li t2, NEIGHBOR_MAX; bleu t1, t2, 1f; mv t1, t2
1:  add     s7, s6, t1; li t0, 0
.Lrdpd_lp:
    bgeu    t0, s7, .Lrdpd_miss
    sw      t0, 12(sp)
    bgeu    t0, s6, .Lrdpd_nbr
    li      t1, COMP_CONT_STRIDE; mul t1, t0, t1; la t2, g_comp_contacts; add t2, t2, t1
    lbu     t3, 0(t2); bne t3, s5, .Lrdpd_nx
    sw      t2, 472(s2); j .Lrdpd_try
.Lrdpd_nbr:
    sw      zero, 472(s2)
    sub     t1, t0, s6; li t2, NEIGHBOR_STRIDE; mul t1, t1, t2; addi t2, s0, NODE_OFF_NEIGHBORS; add t2, t2, t1
    lbu     t3, 0(t2); bne t3, s5, .Lrdpd_nx
.Lrdpd_try:
    li      t1, 0; li t3, 32
2:  add     t4, t2, t1; lbu t4, 0(t4); addi t5, s2, 32; add t5, t5, t1; sb t4, 0(t5); addi t1, t1, 1; bltu t1, t3, 2b
    addi    a0, s0, NODE_OFF_PRV_KEY; addi a1, s2, 32; mv a2, s2; call mc_ed25519_key_exchange
    beqz    a0, .Lrdpd_nx
    mv      a0, s2; addi a1, s2, 64; addi a2, s1, (PKT_OFF_PAYLOAD + 2); addi a3, s4, -2; call mc_mac_then_decrypt
    blt     a0, s3, .Lrdpd_nx
    mv      s4, a0
    lw      t2, 472(s2); beqz t2, .Lrdpd_hex
    lbu     t0, 32(t2); beqz t0, .Lrdpd_hex
    li      t0, 0; li t1, 32
3:  addi    t3, t2, 32; add t3, t3, t0; lbu t3, 0(t3); addi t4, s2, 440; add t4, t4, t0; sb t3, 0(t4); addi t0, t0, 1; bltu t0, t1, 3b
    mv      a0, s4; j .Lrdpd_out
.Lrdpd_hex:
    addi    a0, s2, 32; addi a1, s2, 440; call _cmp_fmt_short_hex; mv a0, s4; j .Lrdpd_out
.Lrdpd_nx:
    lw      t0, 12(sp); addi t0, t0, 1; j .Lrdpd_lp
.Lrdpd_miss:
    li      a0, 0
.Lrdpd_out:
    lw      s7, 20(sp); lw s6, 24(sp); lw s5, 28(sp); lw s4, 32(sp); lw s3, 36(sp); lw s2, 40(sp); lw ra, 44(sp)
    addi    sp, sp, 48
    ret

_rx_record_conn:
    addi    a4, a0, 32
    la      t0, g_comp_conn_cnt; lw t1, 0(t0); la t2, g_comp_conns; li t3, 0
1:  bgeu    t3, t1, 3f
    li      t4, 0; li t5, 32
2:  add     t6, a4, t4; lbu t6, 0(t6); add a5, t2, t4; lbu a5, 0(a5); bne t6, a5, 22f
    addi    t4, t4, 1; bltu t4, t5, 2b; j 5f
22: addi    t2, t2, COMP_CONN_STRIDE; addi t3, t3, 1; j 1b
3:  li      t4, COMP_MAX_CONNS; bgeu t1, t4, 4f; addi t3, t1, 1; sw t3, 0(t0); j 5f
4:  la      t2, g_comp_conns
5:  li      t4, 0; li t5, 32
6:  add     t6, a4, t4; lbu t6, 0(t6); add a5, t2, t4; sb t6, 0(a5); addi t4, t4, 1; bltu t4, t5, 6b
    li      t4, 1; sw t4, 32(t2)
    ret

/* _rx_build_return_pkt(frame_sp=a0, extra_type=a1, extra_ptr=a2, extra_len=a3) */
_rx_build_return_pkt:
    addi    sp, sp, -224
    sw      ra, 220(sp); sw s2, 216(sp); sw s3, 212(sp); sw s4, 208(sp); sw s5, 204(sp); sw s6, 200(sp)
    mv      s2, a0; mv s3, a1; mv s4, a2; mv s5, a3
    lw      s6, 436(s2); beqz s6, .Lrbr_out
    sw      zero, 0(s6); sw zero, 4(s6); sw zero, 8(s6)

    lbu     t0, PKT_OFF_HEADER(s1); andi t0, t0, MC_PH_ROUTE_MASK; li t1, 1; bgtu t0, t1, .Lrbr_non_path
    lw      t0, 472(s2); beqz t0, .Lrbr_non_path
    li      t0, MC_PT_ACK; bne s3, t0, 1f
    lbu     t0, PKT_OFF_PATH_LEN(s1); andi t0, t0, MC_PATH_HASH_COUNT_MASK; beqz t0, .Lrbr_non_path
1:  lbu     a0, PKT_OFF_PATH_LEN(s1); call _cmp_path_bytes
    beqz    a1, .Lrbr_non_path
    add     t0, a0, s5; addi t0, t0, 2; li t1, 160; bgtu t0, t1, .Lrbr_non_path
    lbu     t0, PKT_OFF_PATH_LEN(s1); sb t0, 0(sp)
    li      t0, 0
2:  bgeu    t0, a0, 3f
    addi    t1, s1, PKT_OFF_PATH; add t1, t1, t0; lbu t1, 0(t1); addi t2, sp, 1; add t2, t2, t0; sb t1, 0(t2); addi t0, t0, 1; j 2b
3:  addi    t2, sp, 1; add t2, t2, a0; sb s3, 0(t2); addi t2, t2, 1; li t0, 0
4:  bgeu    t0, s5, 5f
    add     t1, s4, t0; lbu t1, 0(t1); add t3, t2, t0; sb t1, 0(t3); addi t0, t0, 1; j 4b
5:  add     a3, a0, s5; addi a3, a3, 2
    li      t0, ((MC_PT_PATH << 2) | MC_ROUTE_FLOOD); sb t0, PKT_OFF_HEADER(s6)
    lbu     t0, 32(s2); sb t0, (PKT_OFF_PAYLOAD + 0)(s6)
    lbu     t0, NODE_OFF_PUB_KEY(s0); sb t0, (PKT_OFF_PAYLOAD + 1)(s6)
    mv      a0, s2; addi a1, s6, (PKT_OFF_PAYLOAD + 2); mv a2, sp; call mc_encrypt_then_mac
    addi    a0, a0, 2; sh a0, PKT_OFF_PAYLOAD_LEN(s6)
    mv      a0, s6; call _cmp_apply_flood_scope; j .Lrbr_mark

.Lrbr_non_path:
    li      t0, MC_PT_ACK; bne s3, t0, .Lrbr_rsp
    li      t0, (MC_PT_ACK << 2); sb t0, PKT_OFF_HEADER(s6)
    li      t0, 4; sh t0, PKT_OFF_PAYLOAD_LEN(s6)
    mv      a0, s4; call .Lcomp_get32_le; sw a0, PKT_OFF_PAYLOAD(s6); j .Lrbr_route
.Lrbr_rsp:
    li      t0, (MC_PT_RESPONSE << 2); sb t0, PKT_OFF_HEADER(s6)
    lbu     t0, 32(s2); sb t0, (PKT_OFF_PAYLOAD + 0)(s6)
    lbu     t0, NODE_OFF_PUB_KEY(s0); sb t0, (PKT_OFF_PAYLOAD + 1)(s6)
    mv      a0, s2; addi a1, s6, (PKT_OFF_PAYLOAD + 2); mv a2, s4; mv a3, s5; call mc_encrypt_then_mac
    addi    a0, a0, 2; sh a0, PKT_OFF_PAYLOAD_LEN(s6)
.Lrbr_route:
    lw      t2, 472(s2); beqz t2, .Lrbr_flood
    lbu     a0, 66(t2); li t0, OUT_PATH_UNKNOWN; beq a0, t0, .Lrbr_flood
    call    _cmp_path_bytes; beqz a1, .Lrbr_flood
    lw      t2, 472(s2)
    lbu     t0, PKT_OFF_HEADER(s6); ori t0, t0, MC_ROUTE_DIRECT; sb t0, PKT_OFF_HEADER(s6)
    lbu     t0, 66(t2); sb t0, PKT_OFF_PATH_LEN(s6)
    li      t0, 0
1:  bgeu    t0, a0, .Lrbr_mark
    addi    t1, t2, 68; add t1, t1, t0; lbu t1, 0(t1)
    addi    t3, s6, PKT_OFF_PATH; add t3, t3, t0; sb t1, 0(t3); addi t0, t0, 1; j 1b
.Lrbr_flood:
    lbu     t0, PKT_OFF_HEADER(s6); ori t0, t0, MC_ROUTE_FLOOD; sb t0, PKT_OFF_HEADER(s6)
    sb      zero, PKT_OFF_PATH_LEN(s6)
    mv      a0, s6; call _cmp_apply_flood_scope
.Lrbr_mark:
    mv      a0, s0; mv a1, s6; call _cmp_mark_own_pkt
.Lrbr_out:
    lw      s6, 200(sp); lw s5, 204(sp); lw s4, 208(sp); lw s3, 212(sp); lw s2, 216(sp); lw ra, 220(sp)
    addi    sp, sp, 224
    ret

/* Upsert contact from verified MC_PT_ADVERT packet (a0=node, a1=pkt) */
.section .text.mc_companion_upsert_advert, "ax", @progbits
.balign 4
.globl mc_companion_upsert_advert
.type mc_companion_upsert_advert, @function
mc_companion_upsert_advert:
    addi    sp, sp, -32
    sw      ra, 28(sp); sw s0, 24(sp); sw s1, 20(sp); sw s2, 16(sp); sw s3, 12(sp)
    mv      s0, a0; mv s1, a1
    lhu     s2, PKT_OFF_PAYLOAD_LEN(s1); li t0, 101; bltu s2, t0, .Luadv_out
    addi    t5, s1, PKT_OFF_PAYLOAD
    la      t0, g_comp_contact_cnt; lw t1, 0(t0); la s3, g_comp_contacts; li t2, 0
1:  bgeu    t2, t1, .Luadv_new
    li      t3, 0; li t4, 32
2:  add     t6, t5, t3; lbu t6, 0(t6); add a4, s3, t3; lbu a4, 0(a4); bne t6, a4, 3f
    addi    t3, t3, 1; bltu t3, t4, 2b; j .Luadv_fill
3:  addi    s3, s3, COMP_CONT_STRIDE; addi t2, t2, 1; j 1b
.Luadv_new:
    li      t3, COMP_MAX_CONTACTS; bgeu t1, t3, .Luadv_out
    addi    t1, t1, 1; sw t1, 0(t0)
    li      t3, 0; li t4, COMP_CONT_STRIDE
4:  add     a4, s3, t3; sw zero, 0(a4); addi t3, t3, 4; bltu t3, t4, 4b
    li      t3, 0xFF; sb t3, 66(s3)
    li      t3, 0; li t4, 32
5:  add     t6, t5, t3; lbu t6, 0(t6); add a4, s3, t3; sb t6, 0(a4); addi t3, t3, 1; bltu t3, t4, 5b
.Luadv_fill:
    la      t0, mc_timesync_learn_pub; beqz t0, 6f; addi a0, s1, PKT_OFF_PAYLOAD; jalr ra, t0, 0
6:  addi    a0, s1, (PKT_OFF_PAYLOAD + 32); call .Lcomp_get32_le; sw a0, 132(s3)
    lw      t0, NODE_OFF_RTC_SEC(s0); sw t0, 136(s3)
    addi    t5, s1, PKT_OFF_PAYLOAD
    lbu     t6, 100(t5); andi t0, t6, 15; sb t0, 64(s3)
    li      t3, 101
    andi    t0, t6, MC_ADV_LATLON_MASK; beqz t0, 7f
    addi    t0, t3, 8; bgtu t0, s2, .Luadv_out
    add     a0, t5, t3; call .Lcomp_get32_le; sw a0, 140(s3)
    addi    t5, s1, PKT_OFF_PAYLOAD; add a0, t5, t3; addi a0, a0, 4; call .Lcomp_get32_le; sw a0, 144(s3)
    addi    t5, s1, PKT_OFF_PAYLOAD; lbu t6, 100(t5); li t3, 109
7:  andi    t0, t6, MC_ADV_FEAT1_MASK; beqz t0, 8f; addi t3, t3, 2
8:  andi    t0, t6, MC_ADV_FEAT2_MASK; beqz t0, 9f; addi t3, t3, 2
9:  andi    t0, t6, MC_ADV_NAME_MASK; beqz t0, .Luadv_out
    bgeu    t3, s2, .Luadv_out
    li      t0, 0; li t1, 31
10: bgeu    t3, s2, 11f; bgeu t0, t1, 11f
    add     t2, t5, t3; lbu t2, 0(t2); beqz t2, 11f
    addi    t4, s3, 32; add t4, t4, t0; sb t2, 0(t4); addi t0, t0, 1; addi t3, t3, 1; j 10b
11: addi    t4, s3, 32; add t4, t4, t0; sb zero, 0(t4)
.Luadv_out:
    lw      s3, 12(sp); lw s2, 16(sp); lw s1, 20(sp); lw s0, 24(sp); lw ra, 28(sp)
    addi    sp, sp, 32
    ret
.size mc_companion_upsert_advert, .-mc_companion_upsert_advert


/* ============================================================================
 * u32 mc_companion_load_mcrs_flash(NodeState *node, const FlashOps *fl,
 *                                  u32 comp_base, u32 comp_size, u8 *scratch_4k) -> got_id
 * ============================================================================ */
.section .text.mc_companion_load_mcrs_flash, "ax", @progbits
.balign 4
.globl mc_companion_load_mcrs_flash
.type mc_companion_load_mcrs_flash, @function
mc_companion_load_mcrs_flash:
    addi    sp, sp, -64
    sw      ra, 60(sp)
    sw      s0, 56(sp)
    sw      s1, 52(sp)
    sw      s2, 48(sp)
    sw      s3, 44(sp)
    sw      s4, 40(sp)
    sw      s5, 36(sp)
    sw      s6, 32(sp)
    sw      s7, 28(sp)

    mv      s0, a0
    mv      s1, a1
    mv      s2, a2
    mv      s3, a3
    mv      s4, a4
    li      s5, 0

    la      t0, g_comp_ota_policy
    la      t1, g_comp_ota_roots;   sw t1, 0(t0)
    sw      zero, 4(t0)
    la      t1, g_comp_ota_owners;  sw t1, 8(t0)
    sw      zero, 12(t0)
    li      t1, MCRS_BOARD_XIAO_C6; sb t1, 16(t0)
    li      t1, MCRS_ROLE_COMPANION;sb t1, 17(t0)
    sh      zero, 18(t0)
    sw      zero, 20(t0)

    call    mc_companion_init_channels

    la      t0, mc_storage_load_pair_safe
    beqz    t0, .Lrvc_done

    mv      a0, s1; mv a1, s2; li t0, 0x1000; add a2, s2, t0; mv a3, s4; li a4, 128
    call    mc_storage_load_pair_safe
    li      t0, 96
    bne     a0, t0, .Lrvc_done
    li      t0, 0
1:  add     t1, s4, t0; lbu t2, 0(t1); add t3, s0, t0; sb t2, 0(t3)
    addi    t0, t0, 1; li t4, 64; bltu t0, t4, 1b
    li      t0, 0
2:  addi    t1, t0, 64; add t1, s4, t1; lbu t2, 0(t1)
    addi    t3, s0, NODE_OFF_PUB_KEY; add t3, t3, t0; sb t2, 0(t3)
    addi    t0, t0, 1; li t4, 32; bltu t0, t4, 2b
    li      s5, 1

    mv      a0, s1; li t0, 0x6000; add a1, s2, t0; li t0, 0x7000; add a2, s2, t0; mv a3, s4; li a4, 32
    call    mc_storage_load_pair_safe
    li      t0, 4
    blt     a0, t0, .Lrvc_prefs
    mv      s6, a0
    lbu     t0, 0(s4); lbu t1, 1(s4); slli t1, t1, 8; or t0, t0, t1
    lbu     t1, 2(s4); slli t1, t1, 16; or t0, t0, t1
    lbu     t1, 3(s4); slli t1, t1, 24; or s7, t0, t1

    li      t0, 8
    bne     s6, t0, .Lrvc_clk_set
    li      t0, 0x6000; add s6, s2, t0
    lw      a0, 12(s1); mv a1, s6; mv a2, s4; li a3, 24; lw t2, 0(s1); jalr ra, t2, 0
    lw      t0, 0(s4); li t1, 0x5352434D; li t6, 0
    bne     t0, t1, 1f; lw t6, 4(s4)
1:  sw      t6, 8(sp)
    lw      a0, 12(s1); li t0, 0x7000; add a1, s2, t0; mv a2, s4; li a3, 24; lw t2, 0(s1); jalr ra, t2, 0
    lw      t0, 0(s4); li t1, 0x5352434D; bne t0, t1, .Lrvc_clk_rd
    lw      t3, 4(s4); lw t6, 8(sp); beqz t6, 2f
    sub     t4, t3, t6; blez t4, .Lrvc_clk_rd
2:  li      t0, 0x7000; add s6, s2, t0

.Lrvc_clk_rd:
    lw      a0, 12(s1); mv a1, s6; mv a2, s4; li a3, 4096; lw t2, 0(s1); jalr ra, t2, 0
    bnez    a0, .Lrvc_clk_set
    li      t0, 24; li t5, 4096
.Lrvc_cj:
    bgeu    t0, t5, .Lrvc_clk_set
    add     t1, s4, t0; lw t2, 0(t1); lw t3, 4(t1)
    li      t4, -1; bne t2, t4, 1f; beq t3, t4, .Lrvc_clk_set
1:  not     t4, t2; bne t3, t4, 2f; mv s7, t2
2:  addi    t0, t0, 8; j .Lrvc_cj

.Lrvc_clk_set:
    addi    s7, s7, 1
    lw      t0, NODE_OFF_RTC_SEC(s0)
    bleu    s7, t0, .Lrvc_prefs
    sw      s7, NODE_OFF_RTC_SEC(s0)

.Lrvc_prefs:
    mv      a0, s1; li t0, 0x2000; add a1, s2, t0; li t0, 0x3000; add a2, s2, t0; mv a3, s4; li a4, 3072
    call    mc_storage_load_pair_safe
    blez    a0, .Lrvc_ch
    add     t0, s4, a0; sb zero, 0(t0)
    mv      s6, s4

.Lrvc_line:
    lbu     t0, 0(s6); beqz t0, .Lrvc_ch
    li      t1, '\r'; beq t0, t1, .Lrvc_sk1
    li      t1, '\n'; beq t0, t1, .Lrvc_sk1
    mv      t2, s6
1:  lbu     t0, 0(t2); beqz t0, 2f
    li      t1, '\r'; beq t0, t1, 2f
    li      t1, '\n'; beq t0, t1, 2f
    addi    t2, t2, 1; j 1b
2:  mv      s7, t2; beqz t0, 3f; sb zero, 0(t2); addi s7, t2, 1
3:
    la      a1, .Lcpk_name;      call .Lrvc_pfx; bnez a0, .Lrvc_k_name
    la      a1, .Lcpk_freq;      call .Lrvc_pfx; bnez a0, .Lrvc_k_freq
    la      a1, .Lcpk_bw;        call .Lrvc_pfx; bnez a0, .Lrvc_k_bw
    la      a1, .Lcpk_sf;        call .Lrvc_pfx; bnez a0, .Lrvc_k_sf
    la      a1, .Lcpk_cr;        call .Lrvc_pfx; bnez a0, .Lrvc_k_cr
    la      a1, .Lcpk_tx;        call .Lrvc_pfx; bnez a0, .Lrvc_k_tx
    la      a1, .Lcpk_rxgain;    call .Lrvc_pfx; bnez a0, .Lrvc_k_rxgain
    la      a1, .Lcpk_ota_root;  call .Lrvc_pfx; bnez a0, .Lrvc_k_root
    la      a1, .Lcpk_ota_owner; call .Lrvc_pfx; bnez a0, .Lrvc_k_owner
    la      a1, .Lcpk_tz_off;    call .Lrvc_pfx; bnez a0, .Lrvc_k_tz
    la      a1, .Lcpk_show_clk;  call .Lrvc_pfx; bnez a0, .Lrvc_k_sclk
    la      a1, .Lcpk_time_sync; call .Lrvc_pfx; bnez a0, .Lrvc_k_tsync
    la      a1, .Lcpk_time_key;  call .Lrvc_pfx; bnez a0, .Lrvc_k_tkey
    j       .Lrvc_next

.Lrvc_k_name:
    lbu     t0, 0(a0); beqz t0, .Lrvc_next
    addi    a1, s0, NODE_OFF_NAME; li a2, 31; li t0, 0
1:  bgeu    t0, a2, 2f; add t1, a0, t0; lbu t1, 0(t1); beqz t1, 2f
    add     t2, a1, t0; sb t1, 0(t2); addi t0, t0, 1; j 1b
2:  add     t2, a1, t0; sb zero, 0(t2); j .Lrvc_next
.Lrvc_k_freq:
    li      a1, 1000000; call .Lrvc_scaled
    li      t0, 150000000; bltu a0, t0, .Lrvc_next
    li      t0, 0x9502F900; bgtu a0, t0, .Lrvc_next
    sw      a0, (NODE_OFF_RADIO + RCFG_OFF_FREQ_HZ)(s0); j .Lrvc_next
.Lrvc_k_bw:
    li      a1, 1000; call .Lrvc_scaled
    li      t0, 7000; bltu a0, t0, .Lrvc_next
    li      t0, 500000; bgtu a0, t0, .Lrvc_next
    sw      a0, (NODE_OFF_RADIO + RCFG_OFF_BW_HZ)(s0); j .Lrvc_next
.Lrvc_k_sf:
    li      a1, 1; call .Lrvc_scaled
    li      t0, 5; bltu a0, t0, .Lrvc_next
    li      t0, 12; bgtu a0, t0, .Lrvc_next
    sb      a0, (NODE_OFF_RADIO + RCFG_OFF_SF)(s0)
    li      t0, 8; li t1, 32; bleu a0, t0, 1f; li t1, 16
1:  sh      t1, (NODE_OFF_RADIO + RCFG_OFF_PREAMBLE)(s0); j .Lrvc_next
.Lrvc_k_cr:
    li      a1, 1; call .Lrvc_scaled
    li      t0, 5; bltu a0, t0, .Lrvc_next
    li      t0, 8; bgtu a0, t0, .Lrvc_next
    sb      a0, (NODE_OFF_RADIO + RCFG_OFF_CR)(s0); j .Lrvc_next
.Lrvc_k_tx:
    call    .Lrvc_i32
    li      t0, -9; blt a0, t0, .Lrvc_next
    li      t0, 22; bgt a0, t0, .Lrvc_next
    sb      a0, (NODE_OFF_RADIO + RCFG_OFF_TX_POWER)(s0); j .Lrvc_next
.Lrvc_k_rxgain:
    li      a1, 1; call .Lrvc_scaled
    lbu     t0, (NODE_OFF_RADIO + RCFG_OFF_FLAGS)(s0); andi t0, t0, ~1
    beqz    a0, 1f; ori t0, t0, 1
1:  sb      t0, (NODE_OFF_RADIO + RCFG_OFF_FLAGS)(s0); j .Lrvc_next
.Lrvc_k_root:
    la      a1, g_comp_ota_roots; call .Lrvc_fps
    la      t0, g_comp_ota_policy; sw a0, 4(t0); j .Lrvc_next
.Lrvc_k_owner:
    la      a1, g_comp_ota_owners; call .Lrvc_fps
    la      t0, g_comp_ota_policy; sw a0, 12(t0); j .Lrvc_next
.Lrvc_k_tz:
    li      t6, 0
    lbu     t0, 0(a0)
    li      t1, '-'; bne t0, t1, 1f; li t6, 1; addi a0, a0, 1; j 2f
1:  li      t1, '+'; bne t0, t1, 2f; addi a0, a0, 1
2:  sw      t6, 8(sp)
    li      a1, 3600; call .Lrvc_scaled
    li      t0, 50400; bleu a0, t0, 3f; mv a0, t0
3:  lw      t6, 8(sp); beqz t6, 4f; neg a0, a0
4:  la      t0, g_comp_tz_sec; sw a0, 0(t0); j .Lrvc_next
.Lrvc_k_sclk:
    li      a1, 1; call .Lrvc_scaled
    snez    a0, a0
    la      t0, g_comp_ui_show_clock; sb a0, 0(t0); j .Lrvc_next
.Lrvc_k_tsync:
    li      a1, 1; call .Lrvc_scaled
    la      t0, mc_timesync_set_mode; beqz t0, .Lrvc_next
    jalr    ra, t0, 0; j .Lrvc_next
.Lrvc_k_tkey:
    addi    sp, sp, -32
    mv      a1, sp; call .Lrvc_fps
    beqz    a0, 1f
    la      t0, mc_timesync_set_key; beqz t0, 1f
    mv      a0, sp; jalr ra, t0, 0
1:  addi    sp, sp, 32

.Lrvc_next:
    mv      s6, s7; j .Lrvc_line
.Lrvc_sk1:
    addi    s6, s6, 1; j .Lrvc_line

.Lrvc_ch:
    mv      a0, s1; li t0, 0x4000; add a1, s2, t0; li t0, 0x5000; add a2, s2, t0; mv a3, s4; li a4, 3072
    call    mc_storage_load_pair_safe
    li      t0, 65
    blt     a0, t0, .Lrvc_layout
    mv      s6, a0
    li      s7, 0
1:  addi    t0, s7, 65
    bgtu    t0, s6, .Lrvc_layout
    add     t1, s4, s7
    lbu     a0, 0(t1); addi a1, t1, 1; addi a2, t1, 33; li a3, 32
    call    mc_companion_set_channel
    addi    s7, s7, 65
    j       1b

.Lrvc_layout:
    mv      a0, s1; li t0, 0xA000; add a1, s2, t0; li t0, 0xB000; add a2, s2, t0; mv a3, s4; li a4, 32
    call    mc_storage_load_pair_safe
    li      t0, 0x28000
    li      t1, 4
    bne     a0, t1, .Lrvc_mclg
    lw      t2, 0(s4)
    li      t3, 0x676E6972
    bne     t2, t3, .Lrvc_mclg
    li      t0, 0x14000

.Lrvc_mclg:
    bgeu    t0, s3, .Lrvc_done
    add     s6, s2, t0
    add     s7, s2, s3
    sw      zero, 0(sp)
    sw      zero, 4(sp)
    sw      zero, 8(sp)

.Lrvc_scan:
    addi    t0, s6, 16
    bgtu    t0, s7, .Lrvc_load_recs
    lw      a0, 12(s1); mv a1, s6; mv a2, s4; li a3, 16; lw t2, 0(s1); jalr ra, t2, 0
    bnez    a0, .Lrvc_load_recs
    lw      t0, 0(s4)
    li      t1, 0x474C434D
    beq     t0, t1, .Lrvc_hdr_ok
    srli    s6, s6, 12; addi s6, s6, 1; slli s6, s6, 12
    j       .Lrvc_scan

.Lrvc_hdr_ok:
    lw      t1, 4(s4); lw t2, 8(s4)
    addi    t3, s6, 16; add t4, t3, t2
    bgtu    t4, s7, .Lrvc_load_recs
    lw      t5, 0(sp); beqz t5, 1f
    sub     t6, t1, t5; blez t6, 2f
1:  sw      t1, 0(sp); sw t3, 4(sp); sw t2, 8(sp)
2:  addi    t2, t2, 19; andi t2, t2, -4; add s6, s6, t2
    j       .Lrvc_scan

.Lrvc_load_recs:
    lw      s6, 4(sp); lw s7, 8(sp)
    li      t0, COMP_CONT_DISK_LEN
    bltu    s7, t0, .Lrvc_done
    li      t5, 0
.Lrvc_cloop:
    li      t0, COMP_CONT_DISK_LEN; bltu s7, t0, .Lrvc_cset
    li      t0, COMP_MAX_CONTACTS;  bgeu t5, t0, .Lrvc_cset
    sw      t5, 12(sp)
    lw      a0, 12(s1); mv a1, s6; mv a2, s4; li a3, COMP_CONT_DISK_LEN; lw t2, 0(s1); jalr ra, t2, 0
    lw      t5, 12(sp)
    bnez    a0, .Lrvc_cset
    /* Unpack 151B disk record at s4 into 152B aligned slot */
    li      t0, COMP_CONT_STRIDE; mul t1, t5, t0; la t2, g_comp_contacts; add t2, t2, t1
    li      t0, 0; li t3, 67
1:  add     t4, s4, t0; lbu t4, 0(t4); add t6, t2, t0; sb t4, 0(t6); addi t0, t0, 1; bltu t0, t3, 1b
    sb      zero, 63(t2); sb zero, 67(t2)
    li      t0, 0; li t3, 84
2:  addi    t4, s4, 67; add t4, t4, t0; lbu t4, 0(t4)
    addi    t6, t2, 68; add t6, t6, t0; sb  t4, 0(t6); addi t0, t0, 1; bltu t0, t3, 2b
    addi    s6, s6, COMP_CONT_DISK_LEN
    addi    s7, s7, -COMP_CONT_DISK_LEN
    addi    t5, t5, 1
    j       .Lrvc_cloop
.Lrvc_cset:
    la      t0, g_comp_contact_cnt; sw t5, 0(t0)

.Lrvc_done:
    mv      a0, s5
    lw      s7, 28(sp); lw s6, 32(sp); lw s5, 36(sp); lw s4, 40(sp)
    lw      s3, 44(sp); lw s2, 48(sp); lw s1, 52(sp); lw s0, 56(sp); lw ra, 60(sp)
    addi    sp, sp, 64
    ret

.Lrvc_pfx:
    mv      a0, s6
1:  lbu     t0, 0(a1); beqz t0, 2f
    lbu     t1, 0(a0); bne t0, t1, 3f
    addi    a1, a1, 1; addi a0, a0, 1; j 1b
2:  ret
3:  li      a0, 0; ret

.Lrvc_scaled:
    mv      t0, a0; mv t1, a1; li a0, 0; li t2, 10
1:  lbu     t3, 0(t0); addi t4, t3, -'0'; bgeu t4, t2, 2f
    mul     a0, a0, t2; add a0, a0, t4; addi t0, t0, 1; j 1b
2:  mul     a0, a0, t1; li t4, '.'; bne t3, t4, 4f; addi t0, t0, 1
3:  divu    t1, t1, t2; beqz t1, 4f
    lbu     t3, 0(t0); addi t0, t0, 1; addi t4, t3, -'0'; bgeu t4, t2, 4f
    mul     t4, t4, t1; add a0, a0, t4; j 3b
4:  ret

.Lrvc_i32:
    mv      t0, a0; li a0, 0; li t1, 0; li t2, 10
    lbu     t3, 0(t0); li t4, '-'; bne t3, t4, 1f; li t1, 1; addi t0, t0, 1
1:  lbu     t3, 0(t0); addi t0, t0, 1; addi t4, t3, -'0'; bgeu t4, t2, 2f
    mul     a0, a0, t2; add a0, a0, t4; j 1b
2:  beqz    t1, 3f; neg a0, a0
3:  ret

.Lrvc_fps:
    addi    sp, sp, -16; sw ra, 12(sp)
    mv      t0, a0; mv t1, a1; li t2, 0
1:  li      t3, 4; bgeu t2, t3, 5f; li t3, 0
2:  li      t4, 32; bgeu t3, t4, 4f
    lbu     a0, 0(t0); call .Lrvc_nib; bltz a0, 5f; slli t5, a0, 4
    lbu     a0, 1(t0); call .Lrvc_nib; bltz a0, 5f; or t5, t5, a0
    add     t4, t1, t3; sb t5, 0(t4); addi t0, t0, 2; addi t3, t3, 1; j 2b
4:  addi    t1, t1, 32; addi t2, t2, 1
    lbu     t4, 0(t0); li t5, ','; bne t4, t5, 5f; addi t0, t0, 1; j 1b
5:  mv      a0, t2; lw ra, 12(sp); addi sp, sp, 16; ret

.Lrvc_nib:
    addi    t4, a0, -'0'; li t6, 10; bltu t4, t6, 1f
    ori     a0, a0, 0x20; addi t4, a0, -'a'; li t6, 6; bgeu t4, t6, 2f; addi t4, t4, 10
1:  mv      a0, t4; ret
2:  li      a0, -1; ret
.size mc_companion_load_mcrs_flash, .-mc_companion_load_mcrs_flash

/* Lookup 32B contact pub_key by 6B prefix (a0=prefix6, a1=out_pub32) -> 1/0 */
.section .text.mc_companion_find_pub_by_prefix6, "ax", @progbits
.balign 4
.globl mc_companion_find_pub_by_prefix6
.type mc_companion_find_pub_by_prefix6, @function
mc_companion_find_pub_by_prefix6:
    la      t0, g_comp_contact_cnt; lw t0, 0(t0)
    la      t1, g_comp_contacts
    li      t2, 0
1:  bgeu    t2, t0, 4f
    li      t3, 0; li t4, 6
2:  add     t5, t1, t3; lbu t5, 0(t5)
    add     t6, a0, t3; lbu t6, 0(t6)
    bne     t5, t6, 3f
    addi    t3, t3, 1; bltu t3, t4, 2b
    li      t3, 0; li t4, 32
5:  add     t5, t1, t3; lbu t5, 0(t5)
    add     t6, a1, t3; sb  t5, 0(t6)
    addi    t3, t3, 1; bltu t3, t4, 5b
    li      a0, 1; ret
3:  addi    t1, t1, COMP_CONT_STRIDE; addi t2, t2, 1; j 1b
4:  li      a0, 0; ret
.size mc_companion_find_pub_by_prefix6, .-mc_companion_find_pub_by_prefix6

/* ============================================================================
 * Companion On-Device OTA Check Engine & Advert Feedback Timer (RV32IMAC)
 * ============================================================================ */
.section .text.mc_companion_ota_check, "ax", @progbits
.balign 4
.globl mc_companion_note_advert
.type mc_companion_note_advert, @function
mc_companion_note_advert:
    la      t0, g_ui_adv_feedback
    li      t1, 1
    sb      t1, 0(t0)
    la      t0, g_ota_chk_ctx
    sb      t1, 23(t0)
    li      t2, 0
    beqz    a0, 1f
    lw      t2, NODE_OFF_UPTIME_MS(a0)
1:  sw      t2, 16(t0)
    la      t0, g_comp_screen_dirty
    sb      t1, 0(t0)
    ret
.size mc_companion_note_advert, .-mc_companion_note_advert

.globl mc_companion_ota_check_poll
.type mc_companion_ota_check_poll, @function
mc_companion_ota_check_poll:
    beqz    a0, .Locp_ret0
    lw      t1, NODE_OFF_UPTIME_MS(a0)
    la      t2, g_ota_chk_ctx
    li      a0, 0

    la      t3, g_ui_adv_feedback
    lbu     t4, 0(t3)
    bnez    t4, .Locp_adv_on
    sb      zero, 23(t2)
    j       .Locp_chk
.Locp_adv_on:
    lbu     t4, 23(t2)
    bnez    t4, 1f
    li      t4, 1
    sb      t4, 23(t2)
    sw      t1, 16(t2)
    j       .Locp_chk
1:  lw      t4, 16(t2)
    sub     t4, t1, t4
    li      t5, 2500
    bltu    t4, t5, .Locp_chk
    sb      zero, 0(t3)
    sb      zero, 23(t2)
    li      a0, 1

.Locp_chk:
    lbu     t3, 20(t2)
    beqz    t3, .Locp_done
    lw      t3, 0(t2)
    sub     t3, t1, t3
    lw      t4, 4(t2)
    bltu    t3, t4, .Locp_done
    lbu     t3, 21(t2)
    sb      zero, 20(t2)
    la      t4, g_ui_ota_chk
    sb      t3, 0(t4)
    li      a0, 1

.Locp_done:
    beqz    a0, 2f
    la      t0, g_comp_screen_dirty
    li      t1, 1
    sb      t1, 0(t0)
2:  ret
.Locp_ret0:
    li      a0, 0
    ret
.size mc_companion_ota_check_poll, .-mc_companion_ota_check_poll

.globl mc_companion_ota_check_trigger
.type mc_companion_ota_check_trigger, @function
mc_companion_ota_check_trigger:
    /* Stack 176B (16B aligned):
     *   0..63    info_buf / sha_buf
     *   64..103  plain_buf[40]
     *   104      ota_sess
     *   108      out_pkt
     *   112      best_nb
     *   116      best_ct
     *   136..175 ra, s0..s8
     */
    addi    sp, sp, -176
    sw      ra, 172(sp)
    sw      s0, 168(sp)
    sw      s1, 164(sp)
    sw      s2, 160(sp)
    sw      s3, 156(sp)
    sw      s4, 152(sp)
    sw      s5, 148(sp)
    sw      s6, 144(sp)
    sw      s7, 140(sp)
    sw      s8, 136(sp)

    beqz    a0, .Loct_ret0
    mv      s0, a0                  /* node */
    sw      a1, 104(sp)             /* ota_sess */
    sw      a2, 108(sp)             /* out_pkt */

    la      t0, g_ui_ota_chk
    li      t1, OTA_CHK_CHECKING
    sb      t1, 0(t0)
    la      t0, g_comp_screen_dirty
    li      t1, 1
    sb      t1, 0(t0)

    la      s1, g_ota_chk_ctx
    la      t0, g_comp_ota_policy
    lw      t0, 4(t0)
    bnez    t0, .Loct_scan_nb
    li      s2, OTA_CHK_NO_ROOT
    j       .Loct_arm_local

.Loct_scan_nb:
    lw      s2, NODE_OFF_NEIGHBOR_COUNT(s0)
    li      t0, NEIGHBOR_MAX
    bleu    s2, t0, 1f
    mv      s2, t0
1:  sw      zero, 112(sp)           /* best_nb */
    sw      zero, 116(sp)           /* best_ct */
    li      s3, -128                /* best_snr */
    addi    s4, s0, NODE_OFF_NEIGHBORS
    li      s5, 0                   /* nb_idx */

.Loct_nb_lp:
    bgeu    s5, s2, .Loct_nb_done
    lbu     t0, 38(s4)              /* hops */
    bnez    t0, .Loct_nb_nxt

    la      t0, g_comp_contact_cnt; lw s6, 0(t0)
    la      s7, g_comp_contacts
    li      t1, 0                   /* matched_ct */
    li      t2, 0
.Loct_ct_lp:
    bgeu    t2, s6, .Loct_ct_done
    li      t3, 0; li t4, 32
2:  add     t5, s4, t3; lbu t5, 0(t5)
    add     t6, s7, t3; lbu t6, 0(t6)
    bne     t5, t6, 3f
    addi    t3, t3, 1; bltu t3, t4, 2b
    mv      t1, s7
    j       .Loct_ct_done
3:  addi    s7, s7, COMP_CONT_STRIDE
    addi    t2, t2, 1
    j       .Loct_ct_lp

.Loct_ct_done:
    lbu     t0, 39(s4)
    andi    t0, t0, 0x0F
    li      t2, MC_ADV_TYPE_REPEATER
    beq     t0, t2, .Loct_is_rptr
    beqz    t1, .Loct_nb_nxt
    lbu     t0, 64(t1)
    bne     t0, t2, .Loct_nb_nxt

.Loct_is_rptr:
    lb      t0, 36(s4)              /* signed snr */
    lw      t2, 112(sp)
    beqz    t2, .Loct_nb_win
    ble     t0, s3, .Loct_nb_nxt
.Loct_nb_win:
    mv      s3, t0
    sw      s4, 112(sp)
    sw      t1, 116(sp)

.Loct_nb_nxt:
    addi    s4, s4, NEIGHBOR_STRIDE
    addi    s5, s5, 1
    j       .Loct_nb_lp

.Loct_nb_done:
    lw      s4, 112(sp)             /* best_nb */
    beqz    s4, .Loct_no_rptr
    lw      s5, 108(sp)             /* out_pkt */
    beqz    s5, .Loct_no_rptr

    addi    a0, s0, NODE_OFF_PRV_KEY
    mv      a1, s4
    addi    a2, s1, 24
    call    mc_ed25519_key_exchange
    beqz    a0, .Loct_no_rptr

    la      t0, .Lw_comp_ota_src; lw t0, 0(t0)
    beqz    t0, .Loct_src_done
    lw      t1, 116(sp)
    beqz    t1, .Loct_src_hex
    lbu     t2, 32(t1)
    beqz    t2, .Loct_src_hex
    addi    t1, t1, 32
    li      t2, 0; li t4, 23
4:  bgeu    t2, t4, 5f
    add     t3, t1, t2; lbu t3, 0(t3)
    beqz    t3, 5f
    add     t5, t0, t2; sb t3, 0(t5)
    addi    t2, t2, 1; j 4b
5:  add     t5, t0, t2; sb zero, 0(t5)
    j       .Loct_src_done

.Loct_src_hex:
    la      t2, .Ls_hex_upper
    li      t3, '#'; sb t3, 0(t0)
    lbu     t1, 0(s4)
    srli    t3, t1, 4; add t3, t2, t3; lbu t3, 0(t3); sb t3, 1(t0)
    andi    t3, t1, 15; add t3, t2, t3; lbu t3, 0(t3); sb t3, 2(t0)
    lbu     t1, 1(s4)
    srli    t3, t1, 4; add t3, t2, t3; lbu t3, 0(t3); sb t3, 3(t0)
    andi    t3, t1, 15; add t3, t2, t3; lbu t3, 0(t3); sb t3, 4(t0)
    sb      zero, 5(t0)

.Loct_src_done:
    addi    s6, sp, 64              /* plain_buf */
    li      t0, 0; li t1, 40
6:  add     t2, s6, t0; sw zero, 0(t2); addi t0, t0, 4; bltu t0, t1, 6b

    lw      t0, 12(s1); addi t0, t0, 1; sw t0, 12(s1)
    sw      t0, 0(sp)
    lw      t0, NODE_OFF_UPTIME_MS(s0); sw t0, 4(sp)
    addi    t1, s0, NODE_OFF_PUB_KEY
    li      t2, 0; li t3, 32
7:  add     t4, t1, t2; lbu t4, 0(t4); addi t5, sp, 8; add t5, t5, t2; sb t4, 0(t5); addi t2, t2, 1; bltu t2, t3, 7b
    mv      a0, sp; li a1, 40; mv a2, sp
    call    mc_sha256

    mv      a0, sp; call .Lcomp_get32_le
    bnez    a0, 8f; li a0, 1
8:  sw      a0, 8(s1)               /* ctx.tag */
    sb      a0, 0(s6); srli t0, a0, 8; sb t0, 1(s6); srli t0, a0, 16; sb t0, 2(s6); srli t0, a0, 24; sb t0, 3(s6)
    li      t0, ANON_REQ_TYPE_FW_QUERY; sb t0, 4(s6)
    sb      zero, 5(s6)

    li      s7, 163840              /* max_file = 160 KB */
    lw      a0, 104(sp)             /* ota_sess */
    beqz    a0, .Loct_meta_fb
    la      t0, .Lw_comp_ota_hreq; lw t0, 0(t0)
    beqz    t0, .Loct_meta_fb
    li      a1, REQ_TYPE_OTA_INFO
    li      a2, 0; li a3, 0; mv a4, sp; li a5, 64
    jalr    ra, t0, 0
    li      t0, 26; bltu a0, t0, .Loct_meta_fb
    add     t1, sp, a0; addi t1, t1, -20
    lbu     t2, 12(t1); sb t2, 6(s6)
    lbu     t2, 13(t1); sb t2, 7(s6)
    li      t2, 0; li t3, 4
9:  addi    t4, t1, 14; add t4, t4, t2; lbu t4, 0(t4); addi t5, s6, 8; add t5, t5, t2; sb t4, 0(t5); addi t2, t2, 1; bltu t2, t3, 9b
    li      t2, 0; li t3, 12
10: add     t4, t1, t2; lbu t4, 0(t4); addi t5, s6, 12; add t5, t5, t2; sb t4, 0(t5); addi t2, t2, 1; bltu t2, t3, 10b
    addi    a0, sp, 1; call .Lcomp_get32_le
    beqz    a0, .Loct_meta_done
    bgeu    a0, s7, .Loct_meta_done
    mv      s7, a0
    j       .Loct_meta_done

.Loct_meta_fb:
    lbu     t0, NODE_OFF_BOARD_ID(s0)
    li      t1, 10; bleu t0, t1, 11f; li t0, 0
11: la      t1, .Lb_mcrs_board_map; add t1, t1, t0; lbu t0, 0(t1)
    sb      t0, 6(s6)
    li      t0, MCRS_ROLE_COMPANION; sb t0, 7(s6)

.Loct_meta_done:
    la      t0, g_comp_fw_chan; lbu t0, 0(t0); andi t0, t0, 1; ori t0, t0, 0x80
    sb      t0, 24(s6)

    la      t0, g_comp_ota_policy
    lw      t1, 12(t0); beqz t1, .Loct_no_owner
    lw      t1, 8(t0);  beqz t1, .Loct_no_owner
    li      t2, 0; li t3, 8
12: add     t4, t1, t2; lbu t4, 0(t4); addi t5, s6, 25; add t5, t5, t2; sb t4, 0(t5); addi t2, t2, 1; bltu t2, t3, 12b
.Loct_no_owner:
    sb      s7, 33(s6); srli t0, s7, 8; sb t0, 34(s6); srli t0, s7, 16; sb t0, 35(s6); srli t0, s7, 24; sb t0, 36(s6)

    sw      zero, 0(s5); sw zero, 4(s5); sw zero, 8(s5)
    addi    a0, s1, 24
    addi    a1, s5, (PKT_OFF_PAYLOAD + 33)
    mv      a2, s6
    li      a3, 37
    call    mc_encrypt_then_mac
    beqz    a0, .Loct_no_rptr

    addi    a0, a0, 33
    sh      a0, PKT_OFF_PAYLOAD_LEN(s5)
    li      t0, ((MC_PT_ANON_REQ << 2) | MC_ROUTE_DIRECT)
    sb      t0, PKT_OFF_HEADER(s5)
    sb      zero, PKT_OFF_PATH_LEN(s5)

    lbu     t0, 0(s4)
    sb      t0, PKT_OFF_PAYLOAD(s5)
    sb      t0, 22(s1)              /* ctx.rptr_pub0 */
    addi    t1, s0, NODE_OFF_PUB_KEY
    addi    t2, s5, (PKT_OFF_PAYLOAD + 1)
    li      t3, 0; li t4, 32
13: add     t5, t1, t3; lbu t5, 0(t5); add t6, t2, t3; sb t5, 0(t6); addi t3, t3, 1; bltu t3, t4, 13b

    mv      a0, s0; mv a1, s5; call _cmp_mark_own_pkt
    lhu     t0, NODE_OFF_FLAGS(s0)
    li      t1, NODE_FLAG_TX_PENDING
    or      t0, t0, t1
    sh      t0, NODE_OFF_FLAGS(s0)

    lw      t0, NODE_OFF_UPTIME_MS(s0); sw t0, 0(s1)
    li      t0, 8000; sw t0, 4(s1)
    li      t0, OTA_CHK_NO_REPLY; sb t0, 21(s1)
    li      t0, 2; sb t0, 20(s1)
    li      a0, 1
    j       .Loct_epilog

.Loct_no_rptr:
    li      s2, OTA_CHK_NO_RPTR
.Loct_arm_local:
    la      t0, .Lw_comp_ota_src; lw t0, 0(t0)
    beqz    t0, 14f; sb zero, 0(t0)
14: lw      t0, NODE_OFF_UPTIME_MS(s0); sw t0, 0(s1)
    li      t0, 600; sw t0, 4(s1)
    sb      s2, 21(s1)
    li      t0, 1; sb t0, 20(s1)
.Loct_ret0:
    li      a0, 0
.Loct_epilog:
    lw      s8, 136(sp); lw s7, 140(sp); lw s6, 144(sp); lw s5, 148(sp); lw s4, 152(sp)
    lw      s3, 156(sp); lw s2, 160(sp); lw s1, 164(sp); lw s0, 168(sp); lw ra, 172(sp)
    addi    sp, sp, 176
    ret
.size mc_companion_ota_check_trigger, .-mc_companion_ota_check_trigger

.globl mc_companion_ota_check_rx
.type mc_companion_ota_check_rx, @function
mc_companion_ota_check_rx:
    addi    sp, sp, -224
    sw      ra, 220(sp)
    sw      s0, 216(sp)
    sw      s1, 212(sp)
    sw      s2, 208(sp)
    sw      s3, 204(sp)

    beqz    a0, .Locr_ret0
    beqz    a1, .Locr_ret0
    la      s2, g_ota_chk_ctx
    lbu     t0, 20(s2)
    li      t1, 2
    bne     t0, t1, .Locr_ret0

    mv      s0, a0
    mv      s1, a1
    lbu     t0, PKT_OFF_HEADER(s1)
    srli    t0, t0, MC_PH_TYPE_SHIFT
    andi    t0, t0, MC_PH_TYPE_MASK
    li      t1, MC_PT_RESPONSE
    bne     t0, t1, .Locr_ret0

    lhu     t2, PKT_OFF_PAYLOAD_LEN(s1)
    li      t0, 20; bltu t2, t0, .Locr_ret0
    li      t0, MC_MAX_PACKET_PAYLOAD; bgtu t2, t0, .Locr_ret0

    lbu     t0, PKT_OFF_PAYLOAD(s1)
    lbu     t1, NODE_OFF_PUB_KEY(s0)
    bne     t0, t1, .Locr_ret0
    lbu     t0, (PKT_OFF_PAYLOAD + 1)(s1)
    lbu     t1, 22(s2)
    bne     t0, t1, .Locr_ret0

    addi    a0, s2, 24
    mv      a1, sp
    addi    a2, s1, (PKT_OFF_PAYLOAD + 2)
    addi    a3, t2, -2
    call    mc_mac_then_decrypt
    li      t0, 5; blt a0, t0, .Locr_ret0
    mv      s3, a0                  /* dec_len */

    mv      a0, sp; call .Lcomp_get32_le
    lw      t0, 8(s2)
    bne     a0, t0, .Locr_ret0

    sb      zero, 20(s2)

    lbu     t0, 4(sp)
    beqz    t0, .Locr_ready
    li      t1, 1; beq t0, t1, .Locr_fetching
    li      t1, 2; beq t0, t1, .Locr_uptodate
    li      t1, 6; beq t0, t1, .Locr_toolarge
    li      t2, OTA_CHK_UNAVAIL
    j       .Locr_commit

.Locr_fetching:
    li      t2, OTA_CHK_FETCHING; j .Locr_commit
.Locr_uptodate:
    li      t2, OTA_CHK_UP_TO_DATE; j .Locr_commit
.Locr_toolarge:
    li      t2, OTA_CHK_TOO_LARGE; j .Locr_commit

.Locr_ready:
    li      t0, 18; blt s3, t0, .Locr_unavail
    addi    a0, sp, 5; call .Lcomp_get32_le
    li      t0, 163840; bgtu a0, t0, .Locr_toolarge

    la      t0, .Lw_comp_ota_ver; lw t0, 0(t0)
    beqz    t0, .Locr_ready_ok
    lbu     t1, 17(sp)
    addi    t2, s3, -18
    bleu    t1, t2, 1f; mv t1, t2
1:  li      t2, 31; bleu t1, t2, 2f; mv t1, t2
2:  addi    t3, sp, 18; li t4, 0
3:  bgeu    t4, t1, 4f
    add     t5, t3, t4; lbu t5, 0(t5); add t6, t0, t4; sb t5, 0(t6)
    addi    t4, t4, 1; j 3b
4:  add     t6, t0, t4; sb zero, 0(t6)
.Locr_ready_ok:
    li      t2, OTA_CHK_AVAILABLE; j .Locr_commit
.Locr_unavail:
    li      t2, OTA_CHK_UNAVAIL

.Locr_commit:
    la      t0, g_ui_ota_chk; sb t2, 0(t0)
    la      t0, g_comp_screen_dirty; li t1, 1; sb t1, 0(t0)
    li      a0, 1
    j       .Locr_epilog
.Locr_ret0:
    li      a0, 0
.Locr_epilog:
    lw      s3, 204(sp); lw s2, 208(sp); lw s1, 212(sp); lw s0, 216(sp); lw ra, 220(sp)
    addi    sp, sp, 224
    ret
.size mc_companion_ota_check_rx, .-mc_companion_ota_check_rx
