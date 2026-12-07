/* ============================================================================
 * MeshCore Pure Xtensa LX7 Assembly — Full Companion v14 Protocol & RX Engine
 * Windowed ABI (entry/call8/retw.n), dc232b + ESP32-S3 compatible.
 * ZERO muluh / mulsh / quou / remu instructions!
 *
 * Implements full parity with meshcore-rs (companion.rs, companion/cmd.rs,
 * mcrs.rs) and meshnet (session.ts):
 *   - All v14 commands (1..25, 26..36, 37..43, 50..52, 54..66, 0x70 MCRS)
 *   - Channel & Direct Chat Reactions (CMD_SEND_CHANNEL_DATA=62 flood/direct,
 *     GRP_DATA=0x06 RX -> RESP_CODE_CHANNEL_DATA_RECV=27, TXT_TYPE_CLI_DATA=1)
 *   - Offline message queue (16 x 180B) + CMD_SYNC_NEXT_MESSAGE (10)
 *   - Full RX processor mc_companion_rx_packet (GRP_DATA, GRP_TXT, TXT_MSG
 *     PLAIN/CLI_DATA/SIGNED/CLI_CMD/PEER_DATA 0x38, ADVERT 0x80/0x8A/0x90,
 *     ACK 0x82, REQ, RESPONSE 0x85/0x86/0x87/0x8B/0x8C, PATH 0x81/0x82/0x8D,
 *     TRACE 0x89, CONTROL 0x8E, RAW_CUSTOM 0x84)
 *   - Shared OLED/E-Ink UI message ring (g_ui_msg_count, g_ui_msg_ring,
 *     g_last_msg_from, g_last_msg_text, g_last_msg_ts) for human chat only
 * ============================================================================ */

#undef BOARD_HELTEC_V4
#undef BOARD_HELTEC_V3
#undef BOARD_HELTEC_PAPER
#undef BOARD_T3S3
#include "meshcore_consts.inc"

#include "proto_consts.inc"
#include "ui_consts.inc"
.equ COMP_MAX_CONTACTS,             350
.equ COMP_MSGQ_SLOTS,               16
.equ COMP_SIGN_MAX,                 8192
.equ COMP_ADV_PATH_SLOTS,           16
.equ COMP_ADV_BLOB_SLOTS,           8
.equ COMP_ADV_BLOB_STRIDE,          184
.equ COMP_CONN_SLOTS,               4
.equ COMP_CONN_STRIDE,              16

    .weak mc_mcrs_handle_cmd
    .weak mc_mcrs_push_peer_data
    .weak mc_mcrs_queue_peer_data
    .weak mc_flood_guard_check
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

.macro XLEA reg, base, off
    .if (\off) == 0
        mov     \reg, \base
    .elseif (\off) >= -128 && (\off) <= 127
        addi    \reg, \base, (\off)
    .elseif (\off) >= 128 && (\off) <= 254
        addi    \reg, \base, 127
        addi    \reg, \reg, ((\off) - 127)
    .else
        movi    \reg, (\off)
        add     \reg, \base, \reg
    .endif
.endm

    .section .bss.comp_core, "aw", @nobits
    .align 4
g_comp_scope_name:      .space 32
g_comp_scope_key:       .space 16
g_comp_send_scope:      .space 16
g_comp_send_unscoped:   .byte 0
g_comp_hash_mode:       .byte 0
    .align 4

    .global g_comp_app_ver
g_comp_app_ver:         .word 0
g_comp_chan_inited:     .word 0

    .global g_comp_channels
g_comp_channels:        .space (COMP_MAX_CHANNELS * COMP_CHAN_STRIDE)

    .section .bss.comp_contacts, "aw", @nobits
    .align 4
    .global g_comp_contacts
g_comp_contacts:        .space (COMP_MAX_CONTACTS * COMP_CONT_STRIDE)
    .global g_comp_contact_cnt
g_comp_contact_cnt:     .word 0
    .global g_comp_contact_iter
g_comp_contact_iter:    .word 0
g_comp_contact_since:   .word 0
g_comp_contact_max_ts:  .word 0

    .section .bss.comp_msgq, "aw", @nobits
    .align 4
g_msgq_head:            .word 0
    .global g_msgq_count
g_msgq_count:           .word 0
g_msgq_slots:           .space (COMP_MSGQ_SLOTS * COMP_MSGQ_STRIDE)

    .global g_comp_tx_pkt
g_comp_tx_pkt:          .space PKT_STRUCT_SIZE

    /* Shared OLED/E-Ink UI human chat message history ring */
    .section .bss.comp_ui, "aw", @nobits
    .align 4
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

    .section .bss.comp_state, "aw", @nobits
    .align 4

g_sign_active:          .word 0
g_sign_total:           .word 0
g_sign_len:             .word 0
g_sign_buf:             .space COMP_SIGN_MAX

    .global g_comp_pin
g_comp_pin:             .word 0
g_comp_manual_add:      .byte 0
g_comp_telem_mode:      .byte 0
g_comp_loc_policy:      .byte 0
g_comp_multi_acks:      .byte 0
g_comp_autoadd_cfg:     .byte 0
g_comp_autoadd_hops:    .byte 0
g_comp_fg_en:           .byte 0
    .align 4
g_comp_rx_delay:        .word 0
g_comp_af_x1000:        .word 0
g_comp_custom_vars:     .space 128

g_comp_adv_paths:       .space (COMP_ADV_PATH_SLOTS * COMP_ADV_PATH_STRIDE)
g_comp_adv_path_next:   .word 0
g_comp_adv_blobs:       .space (COMP_ADV_BLOB_SLOTS * COMP_ADV_BLOB_STRIDE)
g_comp_adv_blob_next:   .word 0

g_comp_conns:           .space (COMP_CONN_SLOTS * COMP_CONN_STRIDE)
g_comp_pending_login:   .space 6
    .align 4
g_comp_pending_login_ok:.word 0
g_comp_pending_status:  .word 0
g_comp_pending_telem:   .word 0
g_comp_pending_disc:    .word 0
g_comp_pending_req:     .word 0
g_comp_tag_ctr:         .word 0
g_comp_last_unique_ts:  .word 0
g_comp_fg_state:        .space 784

    .global g_comp_ota_policy
    .global g_comp_ota_roots
    .global g_comp_ota_owners
g_comp_ota_policy:      .space 24
g_comp_ota_roots:       .space 128
g_comp_ota_owners:      .space 128
    .global g_comp_tz_sec
    .global g_comp_ui_show_clock
    .global g_comp_ts_dirty
    .global g_comp_gps_dirty
    .global g_comp_screen_mode
    .global g_comp_screen_dirty
    .global g_comp_gps_en
    .global g_ui_ota_chk
    .global g_ui_adv_feedback
g_comp_tz_sec:          .word 0
g_comp_ui_show_clock:   .byte 0
g_comp_screen_mode:     .byte 0
g_comp_screen_dirty:    .byte 0
g_comp_ts_dirty:        .byte 0
g_comp_gps_dirty:       .byte 0
g_comp_fw_chan:         .byte 0
g_ui_ota_chk:           .byte 0
g_ui_adv_feedback:      .byte 0
    .align 4
g_ota_chk_ctx:          .space 64

    .section .data.comp_defaults, "aw", @progbits
g_comp_gps_en:          .byte 1

    .section .rodata
    .align 4
.Lcomp_build_date:      .asciz "2026-12-03"
.Lcomp_mfr:             .asciz "ommesh-fw ESP32-S3"
.Lcomp_fw_ver:          .asciz "ommesh-fw 1-rs"
.Lcomp_pub_name:        .asciz "Public"
.Lcomp_pub_psk:         .byte 0x8b, 0x33, 0x87, 0xe9, 0xc5, 0xcd, 0xea, 0x6a
                        .byte 0xc9, 0xe5, 0xed, 0xba, 0xa1, 0x15, 0xcd, 0x72
.Lcomp_anon_name:       .asciz "Anon"

.Lcli_ver:              .asciz "ver"
.Lcli_get_fg:           .asciz "get flood.guard"
.Lcli_set_fg:           .asciz "set flood.guard "
.Lcli_tsync:            .asciz "time sync"
.Lcli_get_ts:           .asciz "get time.sync"
.Lcli_set_ts:           .asciz "set time.sync "
.Lcli_get_tstat:        .asciz "get time.status"
.Lcli_get_sclk:         .asciz "get ui.show_clock"
.Lcli_set_sclk:         .asciz "set ui.show_clock "
.Lcli_get_scr:          .asciz "get screen"
.Lcli_set_scr:          .asciz "set screen "
.Lcli_get_phm:          .asciz "get path.hash.mode"
.Lcli_set_phm:          .asciz "set path.hash.mode "
.Lcli_gt_2:             .asciz "> 2"
.Lcli_err_phm:          .asciz "Error, must be 0,1, or 2"
.Lcli_ble_diag:         .asciz "ble diag"
.Lcli_ble_log:          .asciz "ble log"
.Lcli_ts_asking:        .asciz "OK - asking gateway"
.Lcli_ts_nogw:          .asciz "Error: no gateway heard yet"
.Lcli_gt_off:           .asciz "> off"
.Lcli_gt_listen:        .asciz "> listen"
.Lcli_gt_auto:          .asciz "> auto"
.Lcli_gt_manual:        .asciz "> manual"
.Lcli_gt_unk:           .asciz "> unknown "
.Lcli_gt_appx:          .asciz "> approximate "
.Lcli_gt_trst:          .asciz "> trusted "
.Lcli_gt_0:             .asciz "> 0"
.Lcli_gt_1:             .asciz "> 1"
.Lcli_now_0:            .asciz "> now 0"
.Lcli_now_1:            .asciz "> now 1"
.Lcli_on:               .asciz "on"
.Lcli_off:              .asciz "off"
.Lcli_ok:               .asciz "OK"
.Lcli_unknown:          .asciz "Unknown command"
.Lcv_def_auto:          .asciz "screen:auto,gps:0,tz:0"
.Lcv_def_manual:        .asciz "screen:manual,gps:0,tz:0"
.Lcv_def_off:           .asciz "screen:off,gps:0,tz:0"

.Lcpk_name:             .asciz "name="
.Lcpk_freq:             .asciz "freq="
.Lcpk_bw:               .asciz "bw="
.Lcpk_sf:               .asciz "sf="
.Lcpk_cr:               .asciz "cr="
.Lcpk_tx:               .asciz "tx="
.Lcpk_rxgain:           .asciz "rxgain="
.Lcpk_ota_root:         .asciz "ota_root="
.Lcpk_ota_owner:        .asciz "ota_owner="
.Lcpk_tz_off:           .asciz "tz_offset="
.Lcpk_show_clk:         .asciz "ui_show_clock="
.Lcpk_time_sync:        .asciz "time_sync="
.Lcpk_time_key:         .asciz "time_key="
.Ls_hex_upper:          .ascii "0123456789ABCDEF"
.Lb_mcrs_board_map:     .byte 5, 5, 4, 7, 9, 10, 3, 1, 2, 6, 8
    .align 4

    .text

/* ============================================================================
 * Small Internal Helpers
 * ============================================================================ */
    .align 4
    .type comp_read_u32_le, @function
comp_read_u32_le:
    entry   sp, 16
    l8ui    a8, a2, 0
    l8ui    a9, a2, 1; slli a9, a9, 8;  or a8, a8, a9
    l8ui    a9, a2, 2; slli a9, a9, 16; or a8, a8, a9
    l8ui    a9, a2, 3; slli a9, a9, 24; or a2, a8, a9
    retw.n
    .size comp_read_u32_le, .-comp_read_u32_le

    .align 4
    .type comp_write_u32_le, @function
comp_write_u32_le:
    entry   sp, 16
    s8i     a3, a2, 0
    extui   a8, a3, 8, 8;  s8i a8, a2, 1
    extui   a8, a3, 16, 8; s8i a8, a2, 2
    extui   a8, a3, 24, 8; s8i a8, a2, 3
    retw.n
    .size comp_write_u32_le, .-comp_write_u32_le

    .align 4
    .type comp_write_padded, @function
comp_write_padded:
    /* a2=dst, a3=cstr, a4=width */
    entry   sp, 16
    movi    a8, 0
    movi    a9, 0
.Lcwp_loop:
    bgeu    a8, a4, .Lcwp_done
    movi    a10, 0
    bnez    a9, .Lcwp_store
    add     a11, a3, a8
    l8ui    a10, a11, 0
    bnez    a10, .Lcwp_store
    movi    a9, 1
.Lcwp_store:
    add     a11, a2, a8
    s8i     a10, a11, 0
    addi    a8, a8, 1
    j       .Lcwp_loop
.Lcwp_done:
    retw.n
    .size comp_write_padded, .-comp_write_padded

    .align 4
    .type comp_memcpy, @function
comp_memcpy:
    /* a2=dst, a3=src, a4=len */
    entry   sp, 16
    movi    a8, 0
1:  bgeu    a8, a4, 2f
    add     a9, a3, a8;  l8ui a9, a9, 0
    add     a10, a2, a8; s8i  a9, a10, 0
    addi    a8, a8, 1
    j       1b
2:  retw.n
    .size comp_memcpy, .-comp_memcpy

    .align 4
    .type comp_memzero, @function
comp_memzero:
    /* a2=dst, a3=len */
    entry   sp, 16
    movi    a8, 0
    movi    a9, 0
1:  bgeu    a8, a3, 2f
    add     a10, a2, a8; s8i a9, a10, 0
    addi    a8, a8, 1
    j       1b
2:  retw.n
    .size comp_memzero, .-comp_memzero

    .align 4
    .type comp_memeq, @function
comp_memeq:
    /* a2=p1, a3=p2, a4=len -> a2=1/0 */
    entry   sp, 16
    movi    a8, 0
1:  bgeu    a8, a4, 2f
    add     a9, a2, a8;  l8ui a9, a9, 0
    add     a10, a3, a8; l8ui a10, a10, 0
    bne     a9, a10, 3f
    addi    a8, a8, 1
    j       1b
2:  movi    a2, 1; retw.n
3:  movi    a2, 0; retw.n
    .size comp_memeq, .-comp_memeq

    .align 4
    .type comp_append_u32, @function
comp_append_u32:
    /* a2=dst_base, a3=cap_body, a4=pos, a5=val -> a2=new_pos (uses xt_udiv32) */
    entry   sp, 48
    movi    a6, 0
    bnez    a5, 1f
    movi    a8, '0'
    s8i     a8, sp, 0
    movi    a6, 1
    j       2f
1:  beqz    a5, 2f
    mov     a10, a5
    movi    a11, 10
    call8   xt_udiv32
    addi    a11, a11, '0'
    add     a8, sp, a6
    s8i     a11, a8, 0
    addi    a6, a6, 1
    mov     a5, a10
    j       1b
2:  beqz    a6, 3f
    addi    a6, a6, -1
    bgeu    a4, a3, 3f
    add     a8, sp, a6
    l8ui    a9, a8, 0
    add     a8, a2, a4
    s8i     a9, a8, 0
    addi    a4, a4, 1
    j       2b
3:  mov     a2, a4
    retw.n
    .size comp_append_u32, .-comp_append_u32

/* Mark g_comp_tx_pkt as seen in node->seen_table and set NODE_FLAG_TX_PENDING (a2=node) */
    .align 4
    .type comp_queue_tx, @function
comp_queue_tx:
    entry   sp, 48
    movi    a10, g_comp_tx_pkt
    mov     a11, sp
    call8   mc_packet_hash
    movi    a10, NODE_OFF_SEEN
    add     a10, a2, a10
    mov     a11, sp
    call8   mc_seen_check_add
1:  l16ui   a8, a2, NODE_OFF_FLAGS
    movi    a9, NODE_FLAG_TX_PENDING
    or      a8, a8, a9
    s16i    a8, a2, NODE_OFF_FLAGS
    retw.n
    .size comp_queue_tx, .-comp_queue_tx

/* Find contact slot by 32B pubkey (a2=pub32) -> slot ptr or 0 */
    .align 4
    .type comp_find_contact32, @function
comp_find_contact32:
    entry   sp, 32
    movi    a4, g_comp_contact_cnt; l32i a4, a4, 0
    movi    a5, g_comp_contacts
    movi    a6, 0
1:  bgeu    a6, a4, 2f
    /* v1.19 (#3639): skip empty/all-zero pub_key slot */
    movi    a8, 0
    movi    a9, 0
    movi    a10, 32
11: add     a11, a5, a9
    l8ui    a11, a11, 0
    or      a8, a8, a11
    addi    a9, a9, 1
    bltu    a9, a10, 11b
    beqz    a8, 12f
    mov     a10, a5
    mov     a11, a2
    movi    a12, 32
    call8   comp_memeq
    bnez    a10, 3f
12: addi    a5, a5, COMP_CONT_STRIDE
    addi    a6, a6, 1
    j       1b
2:  movi    a2, 0; retw.n
3:  mov     a2, a5; retw.n
    .size comp_find_contact32, .-comp_find_contact32

/* Find contact slot by 6B prefix (a2=prefix6) -> slot ptr or 0 */
    .align 4
    .type comp_find_contact6, @function
comp_find_contact6:
    entry   sp, 32
    movi    a4, g_comp_contact_cnt; l32i a4, a4, 0
    movi    a5, g_comp_contacts
    movi    a6, 0
1:  bgeu    a6, a4, 2f
    /* v1.19 (#3639): skip empty/all-zero pub_key slot */
    movi    a8, 0
    movi    a9, 0
    movi    a10, 32
11: add     a11, a5, a9
    l8ui    a11, a11, 0
    or      a8, a8, a11
    addi    a9, a9, 1
    bltu    a9, a10, 11b
    beqz    a8, 12f
    mov     a10, a5
    mov     a11, a2
    movi    a12, 6
    call8   comp_memeq
    bnez    a10, 3f
12: addi    a5, a5, COMP_CONT_STRIDE
    addi    a6, a6, 1
    j       1b
2:  movi    a2, 0; retw.n
3:  mov     a2, a5; retw.n
    .size comp_find_contact6, .-comp_find_contact6

/* Lookup 32B contact pub_key by 6B prefix (a2=prefix6, a3=out_pub32) -> 1/0 */
    .align 4
    .global mc_companion_find_pub_by_prefix6
    .type mc_companion_find_pub_by_prefix6, @function
mc_companion_find_pub_by_prefix6:
    entry   sp, 32
    mov     a10, a2
    call8   comp_find_contact6
    beqz    a10, 1f
    mov     a4, a10
    mov     a10, a3; mov a11, a4; movi a12, 32
    call8   comp_memcpy
    movi    a2, 1
    retw.n
1:  movi    a2, 0
    retw.n
    .size mc_companion_find_pub_by_prefix6, .-mc_companion_find_pub_by_prefix6

/* Pack 152B internal contact slot (a2=slot) -> 147B wire record (a3=dst) */
    .align 4
    .type comp_pack_contact147, @function
comp_pack_contact147:
    entry   sp, 32
    mov     a10, a3; mov a11, a2; movi a12, 32
    call8   comp_memcpy
    l8ui    a8, a2, 64; s8i a8, a3, 32
    l8ui    a8, a2, 65; s8i a8, a3, 33
    l8ui    a8, a2, 66; s8i a8, a3, 34
    addi    a10, a3, 35; addi a11, a2, 67; movi a12, 64
    call8   comp_memcpy
    addi    a10, a3, 99; addi a11, a2, 32; movi a12, 32
    call8   comp_memcpy
    XLEA    a10, a3, 131; XLEA a11, a2, 131; movi a12, 4; call8 comp_memcpy
    XLEA    a10, a3, 135; XLEA a11, a2, 139; movi a12, 4; call8 comp_memcpy
    XLEA    a10, a3, 139; XLEA a11, a2, 143; movi a12, 4; call8 comp_memcpy
    XLEA    a10, a3, 143; XLEA a11, a2, 135; movi a12, 4; call8 comp_memcpy
    retw.n
    .size comp_pack_contact147, .-comp_pack_contact147

/* Unpack 147B wire contact (a2=wire147, a3=slot152, a4=now_sec) */
    .align 4
    .type comp_unpack_contact147, @function
comp_unpack_contact147:
    entry   sp, 32
    mov     a10, a3; mov a11, a2; movi a12, 32; call8 comp_memcpy
    addi    a10, a3, 32; addi a11, a2, 99; movi a12, 32; call8 comp_memcpy
    movi    a8, 0; s8i a8, a3, 63
    l8ui    a8, a2, 32; s8i a8, a3, 64
    l8ui    a8, a2, 33; s8i a8, a3, 65
    l8ui    a8, a2, 34; s8i a8, a3, 66
    addi    a10, a3, 67; addi a11, a2, 35; movi a12, 64; call8 comp_memcpy
    XLEA    a10, a3, 131; XLEA a11, a2, 131; movi a12, 4; call8 comp_memcpy
    XLEA    a10, a3, 139; XLEA a11, a2, 135; movi a12, 4; call8 comp_memcpy
    XLEA    a10, a3, 143; XLEA a11, a2, 139; movi a12, 4; call8 comp_memcpy
    XLEA    a10, a2, 143; call8 comp_read_u32_le
    bnez    a10, 1f
    mov     a10, a4
1:  mov     a11, a10
    XLEA    a10, a3, 135; call8 comp_write_u32_le
    movi    a11, 0
    XLEA    a10, a3, 147; call8 comp_write_u32_le
    retw.n
    .size comp_unpack_contact147, .-comp_unpack_contact147

/* Route TX packet in g_comp_tx_pkt to contact (a2=slot_or_0, a3=pub32, a4=pkt_type)
 * Returns a2 = sent_flag (0 = direct, 1 = flood) */
    .align 4
    .type comp_prep_peer_route, @function
comp_prep_peer_route:
    entry   sp, 32
    movi    a10, g_comp_tx_pkt; movi a11, 16; call8 comp_memzero
    movi    a5, g_comp_tx_pkt
    beqz    a2, .Lppr_flood
    l8ui    a6, a2, 66              /* out_path_len */
    movi    a8, OUT_PATH_UNKNOWN
    beq     a6, a8, .Lppr_flood
    extui   a7, a6, 6, 2
    movi    a8, 3
    beq     a7, a8, .Lppr_flood
    addi    a7, a7, 1
    extui   a8, a6, 0, 6
    mull    a7, a7, a8              /* path_bytes */
    movi    a8, 65
    bgeu    a7, a8, .Lppr_flood

    slli    a8, a4, 2
    movi    a9, MC_ROUTE_DIRECT; or a8, a8, a9
    s8i     a8, a5, PKT_OFF_HEADER
    s8i     a6, a5, PKT_OFF_PATH_LEN
    addi    a10, a5, PKT_OFF_PATH; addi a11, a2, 67; mov a12, a7
    call8   comp_memcpy
    movi    a2, 0                   /* sent_flag = 0 (direct) */
    retw.n

.Lppr_flood:
    movi    a6, g_comp_hash_mode; l8ui a6, a6, 0; extui a6, a6, 0, 2; slli a6, a6, 6
    s8i     a6, a5, PKT_OFF_PATH_LEN
    slli    a8, a4, 2
    movi    a6, g_comp_send_unscoped; l8ui a6, a6, 0
    bnez    a6, .Lppr_unsc
    movi    a6, g_comp_send_scope
    movi    a7, 0; movi a9, 0
1:  add     a10, a6, a7; l8ui a10, a10, 0; or a9, a9, a10
    addi    a7, a7, 1; movi a11, 16; bltu a7, a11, 1b
    bnez    a9, .Lppr_scoped
    movi    a6, g_comp_scope_name; l8ui a7, a6, 0; beqz a7, .Lppr_unsc
    movi    a6, g_comp_scope_key
.Lppr_scoped:
    movi    a9, MC_ROUTE_TRANSPORT_FLOOD; or a8, a8, a9
    s8i     a8, a5, PKT_OFF_HEADER
    s32i    a6, sp, 0
    j       .Lppr_ret1
.Lppr_unsc:
    movi    a9, MC_ROUTE_FLOOD; or a8, a8, a9
    s8i     a8, a5, PKT_OFF_HEADER
.Lppr_ret1:
    movi    a2, 1                   /* sent_flag = 1 (flood) */
    retw.n
    .size comp_prep_peer_route, .-comp_prep_peer_route

/* Monotonic unique timestamp for non-plain TX packets (a2=node -> a2=ts) */
    .align 4
    .type comp_unique_ts, @function
comp_unique_ts:
    entry   sp, 16
    l32i    a3, a2, NODE_OFF_RTC_SEC
    movi    a4, g_comp_last_unique_ts
    l32i    a5, a4, 0
    addi    a5, a5, 1
    bgeu    a5, a3, 1f
    mov     a5, a3
1:  s32i    a5, a4, 0
    mov     a2, a5
    retw.n
    .size comp_unique_ts, .-comp_unique_ts

/* Apply path_hash_mode & regional TransportKey scope (send_flood_scoped) to Packet *a2 */
    .align 4
    .global mc_companion_apply_flood_scope
    .type mc_companion_apply_flood_scope, @function
mc_companion_apply_flood_scope:
    entry   sp, 240
    beqz    a2, .Lmcafs_done
    movi    a3, g_comp_hash_mode
    l8ui    a3, a3, 0
    extui   a3, a3, 0, 2
    slli    a3, a3, 6
    s8i     a3, a2, PKT_OFF_PATH_LEN
    movi    a3, 0
    s16i    a3, a2, PKT_OFF_TC0
    s16i    a3, a2, PKT_OFF_TC1
    l8ui    a3, a2, PKT_OFF_HEADER
    movi    a4, ~MC_PH_ROUTE_MASK
    and     a3, a3, a4
    movi    a4, MC_ROUTE_FLOOD
    or      a3, a3, a4
    s8i     a3, a2, PKT_OFF_HEADER

    movi    a3, g_comp_send_unscoped
    l8ui    a3, a3, 0
    bnez    a3, .Lmcafs_done

    movi    a4, g_comp_send_scope
    movi    a5, 0; movi a6, 0
1:  add     a7, a4, a5; l8ui a7, a7, 0; or a6, a6, a7
    addi    a5, a5, 1; movi a8, 16; bltu a5, a8, 1b
    bnez    a6, .Lmcafs_have_key

    movi    a4, g_comp_scope_key
    movi    a5, 0; movi a6, 0
2:  add     a7, a4, a5; l8ui a7, a7, 0; or a6, a6, a7
    addi    a5, a5, 1; movi a8, 16; bltu a5, a8, 2b
    beqz    a6, .Lmcafs_done

.Lmcafs_have_key:
    /* Build [payload_type | payload[0..plen)] at sp+8..192 and compute single HMAC-SHA256 */
    l8ui    a5, a2, PKT_OFF_HEADER
    extui   a5, a5, MC_PH_TYPE_SHIFT, 4
    s8i     a5, sp, 8
    l16ui   a6, a2, PKT_OFF_PAYLOAD_LEN
    movi    a7, MC_MAX_PACKET_PAYLOAD
    bgeu    a7, a6, 3f
    mov     a6, a7
3:  beqz    a6, 4f
    addi    a10, sp, 9
    addi    a11, a2, PKT_OFF_PAYLOAD
    mov     a12, a6
    call8   comp_memcpy
4:  mov     a10, a4
    movi    a11, 16
    addi    a12, sp, 8
    addi    a13, a6, 1
    mov     a14, sp
    movi    a15, 2
    call8   mc_hmac_sha256

    l8ui    a5, sp, 0
    l8ui    a6, sp, 1
    slli    a6, a6, 8
    or      a5, a5, a6
    bnez    a5, 5f
    movi    a5, 1
5:  movi    a6, 0xFFFF
    bne     a5, a6, 6f
    movi    a5, 0xFFFE
6:  s16i    a5, a2, PKT_OFF_TC0
    movi    a5, 0
    s16i    a5, a2, PKT_OFF_TC1
    l8ui    a5, a2, PKT_OFF_HEADER
    movi    a6, ~MC_PH_ROUTE_MASK
    and     a5, a5, a6
    s8i     a5, a2, PKT_OFF_HEADER

.Lmcafs_done:
    retw.n
    .size mc_companion_apply_flood_scope, .-mc_companion_apply_flood_scope

/* Finalize transport codes & path_hash_mode on g_comp_tx_pkt if flood routed */
    .align 4
    .type comp_finalize_tc, @function
comp_finalize_tc:
    entry   sp, 32
    movi    a3, g_comp_tx_pkt
    l8ui    a4, a3, PKT_OFF_HEADER
    extui   a4, a4, 0, 2
    movi    a5, 1
    bltu    a5, a4, .Lftc_done
    mov     a10, a3
    call8   mc_companion_apply_flood_scope
.Lftc_done:
    retw.n
    .size comp_finalize_tc, .-comp_finalize_tc

/* ============================================================================
 * Public Queue, Channel & UI Message Ring API
 * ============================================================================ */

/* u32 mc_companion_push_msg(const u8 *body, u32 body_len) -> 1/0 */
    .align 4
    .global mc_companion_push_msg
    .type mc_companion_push_msg, @function
mc_companion_push_msg:
    entry   sp, 32
    beqz    a2, .Lqpush_fail
    beqz    a3, .Lqpush_fail
    movi    a8, COMP_MAX_FRAME_SIZE
    bltu    a8, a3, .Lqpush_fail
    movi    a4, g_msgq_count; l32i a5, a4, 0
    movi    a8, COMP_MSGQ_SLOTS
    bltu    a5, a8, 1f
    movi    a6, g_msgq_head; l32i a7, a6, 0
    addi    a7, a7, 1; extui a7, a7, 0, 4; s32i a7, a6, 0
    addi    a5, a5, -1
1:  movi    a6, g_msgq_head; l32i a7, a6, 0
    add     a7, a7, a5; extui a7, a7, 0, 4
    addi    a5, a5, 1; s32i a5, a4, 0
    movi    a8, COMP_MSGQ_STRIDE
    mull    a7, a7, a8
    movi    a8, g_msgq_slots
    add     a7, a8, a7
    s32i    a3, a7, 0
    addi    a10, a7, 4; mov a11, a2; mov a12, a3
    call8   comp_memcpy
    movi    a2, 1
    retw.n
.Lqpush_fail:
    movi    a2, 0
    retw.n
    .size mc_companion_push_msg, .-mc_companion_push_msg

/* u32 mc_companion_pop_msg(u8 *out_body, u32 out_cap) -> body_len (0 if empty) */
    .align 4
    .global mc_companion_pop_msg
    .type mc_companion_pop_msg, @function
mc_companion_pop_msg:
    entry   sp, 32
    movi    a4, g_msgq_count; l32i a5, a4, 0
    beqz    a5, .Lqpop_empty
    movi    a6, g_msgq_head; l32i a7, a6, 0
    movi    a8, COMP_MSGQ_STRIDE
    mull    a8, a7, a8
    movi    a9, g_msgq_slots
    add     a8, a9, a8
    l32i    a9, a8, 0
    bltu    a3, a9, .Lqpop_empty
    addi    a7, a7, 1; extui a7, a7, 0, 4; s32i a7, a6, 0
    addi    a5, a5, -1; s32i a5, a4, 0
    mov     a4, a9
    mov     a10, a2; addi a11, a8, 4; mov a12, a4
    call8   comp_memcpy
    mov     a2, a4
    retw.n
.Lqpop_empty:
    movi    a2, 0
    retw.n
    .size mc_companion_pop_msg, .-mc_companion_pop_msg

/* void mc_companion_record_ui_msg(u32 ts_sec, const u8 *from, const u8 *text, u32 text_len) */
    .align 4
    .global mc_companion_record_ui_msg
    .type mc_companion_record_ui_msg, @function
mc_companion_record_ui_msg:
    entry   sp, 32
    movi    a6, g_ui_msg_count; l32i a7, a6, 0
    extui   a8, a7, 0, 2
    addi    a7, a7, 1; s32i a7, a6, 0
    movi    a9, UI_MSG_SLOT_STRIDE
    mull    a8, a8, a9
    movi    a9, g_ui_msg_ring
    add     a6, a9, a8              /* slot ptr */

    s32i    a2, a6, 0
    movi    a8, g_last_msg_ts; s32i a2, a8, 0

    movi    a7, g_last_msg_from
    movi    a8, 0
1:  movi    a9, 31; bgeu a8, a9, 2f
    beqz    a3, 2f
    add     a9, a3, a8; l8ui a9, a9, 0; beqz a9, 2f
    addi    a10, a6, 4; add a10, a10, a8; s8i a9, a10, 0
    add     a10, a7, a8; s8i a9, a10, 0
    addi    a8, a8, 1; j 1b
2:  movi    a9, 0
    addi    a10, a6, 4; add a10, a10, a8; s8i a9, a10, 0
    add     a10, a7, a8; s8i a9, a10, 0

    movi    a7, g_last_msg_text
    movi    a9, 67
    bgeu    a9, a5, 3f; mov a5, a9
3:  movi    a8, 0
4:  bgeu    a8, a5, 5f
    beqz    a4, 5f
    add     a9, a4, a8; l8ui a9, a9, 0; beqz a9, 5f
    addi    a10, a6, 36; add a10, a10, a8; s8i a9, a10, 0
    add     a10, a7, a8; s8i a9, a10, 0
    addi    a8, a8, 1; j 4b
5:  movi    a9, 0
    addi    a10, a6, 36; add a10, a10, a8; s8i a9, a10, 0
    add     a10, a7, a8; s8i a9, a10, 0
    retw.n
    .size mc_companion_record_ui_msg, .-mc_companion_record_ui_msg

    .align 4
    .global mc_companion_init_channels
    .type mc_companion_init_channels, @function
mc_companion_init_channels:
    entry   sp, 32
    movi    a8, g_comp_chan_inited
    l32i    a9, a8, 0
    bnez    a9, .Lxcic_ret
    movi    a9, 1
    s32i    a9, a8, 0
    movi    a8, g_comp_fg_en; s8i a9, a8, 0
    movi    a8, g_comp_tag_ctr; s32i a9, a8, 0
    movi    a9, 64; movi a8, g_comp_autoadd_hops; s8i a9, a8, 0
    movi    a10, 0
    movi    a11, .Lcomp_pub_name
    movi    a12, .Lcomp_pub_psk
    movi    a13, 16
    call8   mc_companion_set_channel
.Lxcic_ret:
    retw.n
    .size mc_companion_init_channels, .-mc_companion_init_channels

    .align 4
    .global mc_companion_set_channel
    .type mc_companion_set_channel, @function
mc_companion_set_channel:
    /* a2=idx, a3=name32, a4=secret, a5=secret_len */
    entry   sp, 64
    movi    a8, COMP_MAX_CHANNELS
    bgeu    a2, a8, .Lxcsc_out
    movi    a8, COMP_CHAN_STRIDE
    mull    a8, a2, a8
    movi    a9, g_comp_channels
    add     a6, a9, a8              /* slot ptr */
    mov     a10, a6; movi a11, COMP_CHAN_STRIDE; call8 comp_memzero

    /* Check if name & secret are all zero -> empty slot */
    movi    a7, 0
    beqz    a3, 1f
    l8ui    a8, a3, 0; or a7, a7, a8
1:  movi    a8, 0
2:  bgeu    a8, a5, 3f
    add     a9, a4, a8; l8ui a9, a9, 0; or a7, a7, a9
    addi    a8, a8, 1; j 2b
3:  beqz    a7, .Lxcsc_out

    movi    a8, 1; s8i a8, a6, 0
    movi    a8, 16; bne a5, a8, 4f; movi a8, 16; j 5f
4:  movi    a8, 32
5:  s8i     a8, a6, 2
    beqz    a3, 6f
    addi    a10, a6, 4; mov a11, a3; movi a12, 31; call8 comp_write_padded
6:  movi    a8, 32; bgeu a8, a5, 7f; mov a5, a8
7:  addi    a10, a6, 36; mov a11, a4; mov a12, a5; call8 comp_memcpy
    addi    a10, a6, 36; l8ui a11, a6, 2; mov a12, sp
    call8   mc_sha256
    l8ui    a8, sp, 0
    s8i     a8, a6, 1               /* chan_hash = SHA256(secret)[0] */
.Lxcsc_out:
    retw.n
    .size mc_companion_set_channel, .-mc_companion_set_channel

    .align 4
