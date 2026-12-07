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
.weak g_ui_gps_valid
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
g_comp_loc_policy:      .byte 0
g_comp_multi_acks:      .byte 0
g_comp_fg_en:           .byte 0
g_comp_fw_chan:         .byte 0
.globl g_ui_ota_chk
g_ui_ota_chk:           .byte 0
.globl g_ui_adv_feedback
g_ui_adv_feedback:      .byte 0
.globl g_comp_screen_mode
g_comp_screen_mode:     .byte 0
.globl g_comp_screen_dirty
g_comp_screen_dirty:    .byte 0
g_comp_autoadd_cfg:     .byte 0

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
.globl g_comp_gps_dirty
g_comp_gps_dirty:       .byte 0
.balign 4
g_ota_chk_ctx:          .space 64

.section .data.comp_defaults, "aw", @progbits
.globl g_comp_gps_en
g_comp_gps_en:          .byte 1
g_comp_telem_modes:     .byte 0x02
.globl g_comp_led_en
g_comp_led_en:          .byte 1
g_comp_autoadd_hops:    .byte 64

.section .rodata.companion_v14, "a", @progbits
.Lcomp_build_date:  .asciz "2026-12-04"
#if defined(TARGET_BOARD_XIAO_C6)
.Lcomp_mfr:         .asciz "Xiao ESP32-C6 LR2021"
#else
.Lcomp_mfr:         .asciz "XIAO ESP32-C6 LR2021"
#endif
.Lcomp_fw_ver:      .asciz "ommesh-fw 1-rs"
.Lcomp_reboot_kw:   .ascii "reboot"
.Lcomp_pub_name:    .asciz "Public"
.Lcomp_pub_psk:     .byte 0x8b, 0x33, 0x87, 0xe9, 0xc5, 0xcd, 0xea, 0x6a
                    .byte 0xc9, 0xe5, 0xed, 0xba, 0xa1, 0x15, 0xcd, 0x72
.Lb_mcrs_board_map: .byte 5, 5, 4, 7, 9, 10, 3, 1, 2, 6, 8
.balign 4
.Lw_comp_ota_src:   .word g_ui_ota_src
.Lw_comp_ota_ver:   .word g_ui_ota_ver
.Lw_comp_gps_valid: .word g_ui_gps_valid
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
.Ls_ccli_gscr:      .asciz "get screen"
.Ls_ccli_sscr:      .asciz "set screen "
.Ls_ccli_gphm:      .asciz "get path.hash.mode"
.Ls_ccli_sphm:      .asciz "set path.hash.mode "
.Ls_ccli_ephm:      .asciz "Error, must be 0,1, or 2"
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
    li      t3, 0
    li      t4, 32
    li      a6, 0
13: add     t5, t1, t3
    lbu     t5, 0(t5)
    or      a6, a6, t5
    add     t6, a3, t3
    sb      t5, 0(t6)
    addi    t3, t3, 1
    bltu    t3, t4, 13b
    /* v1.19 (#3639): skip empty/all-zero pub_key slot */
    beqz    a6, .Lclps_c_nx
    beqz    a5, 12f
    sw      t1, 0(a5)
12:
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
    li      t3, 0
    li      t4, 32
    li      a6, 0
22: add     t5, t1, t3
    lbu     t5, 0(t5)
    or      a6, a6, t5
    add     t6, a3, t3
    sb      t5, 0(t6)
    addi    t3, t3, 1
    bltu    t3, t4, 22b
    /* v1.19 (#3639): skip empty/all-zero pub_key slot */
    beqz    a6, .Lclps_n_nx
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
