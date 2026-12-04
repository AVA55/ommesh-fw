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
.equ COMP_MAX_CONTACTS,             64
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
g_comp_gps_en:          .byte 0
g_comp_fw_chan:         .byte 0
g_ui_ota_chk:           .byte 0
g_ui_adv_feedback:      .byte 0
    .align 4
g_ota_chk_ctx:          .space 64

    .section .rodata
    .align 4
.Lcomp_build_date:      .asciz "2026-12-03"
.Lcomp_mfr:             .asciz "MeshCore-ASM Xtensa ESP32-S3"
.Lcomp_fw_ver:          .asciz "v1.18.0-asm"
.Lcomp_pub_name:        .asciz "Public"
.Lcomp_pub_psk:         .byte 0x8b, 0x33, 0x87, 0xe9, 0xc5, 0xcd, 0xea, 0x6a
                        .byte 0xc9, 0xe5, 0xed, 0xba, 0xa1, 0x15, 0xcd, 0x72
.Lcomp_anon_name:       .asciz "Anon"

.Lcli_ver:              .asciz "ver"
.Lcli_board:            .asciz "board"
.Lcli_board_ans:        .asciz "esp32s3"
.Lcli_get_fg:           .asciz "get flood.guard"
.Lcli_set_fg:           .asciz "set flood.guard "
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
    mov     a10, a5; mov a11, a2; movi a12, 32
    call8   comp_memeq
    bnez    a10, 3f
    addi    a5, a5, COMP_CONT_STRIDE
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
    mov     a10, a5; mov a11, a2; movi a12, 6
    call8   comp_memeq
    bnez    a10, 3f
    addi    a5, a5, COMP_CONT_STRIDE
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
    .global mc_companion_poll_iter_frame
    .type mc_companion_poll_iter_frame, @function
mc_companion_poll_iter_frame:
    /* a2 = out_frame -> a2 = total_len (0 if idle) */
    entry   sp, 32
    movi    a4, g_comp_contact_iter
    l32i    a5, a4, 0
    beqz    a5, .Lxcpi_idle
    movi    a6, g_comp_contact_cnt; l32i a6, a6, 0
    movi    a7, g_comp_contact_since; l32i a7, a7, 0

.Lxcpi_scan:
    addi    a8, a5, -1
    bgeu    a8, a6, .Lxcpi_end
    addi    a5, a5, 1
    s32i    a5, a4, 0
    movi    a9, COMP_CONT_STRIDE
    mull    a3, a8, a9
    movi    a9, g_comp_contacts
    add     a3, a9, a3              /* keep slot ptr in callee-preserved a3! */
    XLEA    a10, a3, 135; call8 comp_read_u32_le
    bltu    a10, a7, .Lxcpi_scan
    movi    a9, g_comp_contact_max_ts; l32i a11, a9, 0
    bgeu    a11, a10, 1f; s32i a10, a9, 0
1:  movi    a9, COMP_FRAME_OUT;    s8i a9, a2, 0
    movi    a9, 148;               s8i a9, a2, 1
    movi    a9, 0;                 s8i a9, a2, 2
    movi    a9, RESP_CODE_CONTACT; s8i a9, a2, 3
    mov     a10, a3; addi a11, a2, 4; call8 comp_pack_contact147
    movi    a2, 151
    retw.n

.Lxcpi_end:
    movi    a8, 0; s32i a8, a4, 0
    movi    a9, COMP_FRAME_OUT;            s8i a9, a2, 0
    movi    a9, 5;                         s8i a9, a2, 1
    s8i     a8, a2, 2
    movi    a9, RESP_CODE_END_OF_CONTACTS; s8i a9, a2, 3
    movi    a9, g_comp_contact_max_ts; l32i a11, a9, 0
    addi    a10, a2, 4; call8 comp_write_u32_le
    movi    a2, 8
    retw.n
.Lxcpi_idle:
    movi    a2, 0
    retw.n
    .size mc_companion_poll_iter_frame, .-mc_companion_poll_iter_frame

/* ============================================================================
 * u32 mc_companion_handle_frame(NodeState *node, const u8 *in_frame,
 *                               u32 in_len, u8 *out_frame, u32 out_cap)
 *   a2=node, a3=in_frame, a4=in_len, a5=out_frame, a6=out_cap
 *   Stack frame: 576B (locals in sp+0..520; sp+544..575 reserved for window spill)
 *     sp+0..31    secret32 / digest32
 *     sp+32..231  plain_buf (200B)
 *     sp+232..339 sha256_ctx (108B)
 *     sp+340..520 saved command locals
 * ============================================================================ */
    .align 4
    .global mc_companion_handle_frame
    .type mc_companion_handle_frame, @function
mc_companion_handle_frame:
    entry   sp, 576

    movi    a8, 4
    bltu    a4, a8, .Lcf_zero
    bltu    a6, a8, .Lcf_zero
    l8ui    a8, a3, 0
    movi    a9, COMP_FRAME_IN
    bne     a8, a9, .Lcf_zero

    l8ui    a8, a3, 1
    l8ui    a9, a3, 2; slli a9, a9, 8; or a7, a8, a9
    beqz    a7, .Lcf_zero
    movi    a8, COMP_MAX_FRAME_SIZE
    bltu    a8, a7, .Lcf_zero
    addi    a8, a7, 3
    bltu    a4, a8, .Lcf_zero

    call8   mc_companion_init_channels

    /* Keep a2=node, a3=cmd_ptr(in_frame+3), a4=cmd_len(a7), a5=out_frame, a6=out_cap, a7=out_body(a5+3) */
    mov     a4, a7
    addi    a3, a3, 3
    addi    a7, a5, 3

    l8ui    a8, a3, 0
    movi    a9, CMD_APP_START;               beq a8, a9, .Lcmd_app_start
    movi    a9, CMD_SEND_TXT_MSG;            beq a8, a9, .Lcmd_send_txt_msg
    movi    a9, CMD_SEND_CHANNEL_TXT_MSG;    beq a8, a9, .Lcmd_send_chan_txt
    movi    a9, CMD_GET_CONTACTS;            beq a8, a9, .Lcmd_get_contacts
    movi    a9, CMD_GET_DEVICE_TIME;         beq a8, a9, .Lcmd_get_time
    movi    a9, CMD_SET_DEVICE_TIME;         beq a8, a9, .Lcmd_set_time
    movi    a9, CMD_SEND_SELF_ADVERT;        beq a8, a9, .Lcmd_send_self_advert
    movi    a9, CMD_SET_ADVERT_NAME;         beq a8, a9, .Lcmd_set_name
    movi    a9, CMD_ADD_UPDATE_CONTACT;      beq a8, a9, .Lcmd_add_upd_contact
    movi    a9, CMD_SYNC_NEXT_MESSAGE;       beq a8, a9, .Lcmd_sync_msg
    movi    a9, CMD_SET_RADIO_PARAMS;        beq a8, a9, .Lcmd_set_radio
    movi    a9, CMD_SET_RADIO_TX_POWER;      beq a8, a9, .Lcmd_set_tx
    movi    a9, CMD_RESET_PATH;              beq a8, a9, .Lcmd_reset_path
    movi    a9, CMD_SET_ADVERT_LATLON;       beq a8, a9, .Lcmd_set_latlon
    movi    a9, CMD_REMOVE_CONTACT;          beq a8, a9, .Lcmd_remove_contact
    movi    a9, CMD_SHARE_CONTACT;           beq a8, a9, .Lcmd_share_contact
    movi    a9, CMD_EXPORT_CONTACT;          beq a8, a9, .Lcmd_export_contact
    movi    a9, CMD_IMPORT_CONTACT;          beq a8, a9, .Lcmd_import_contact
    movi    a9, CMD_REBOOT;                  beq a8, a9, .Lcmd_reboot
    movi    a9, CMD_GET_BATT_AND_STORAGE;    beq a8, a9, .Lcmd_get_batt
    movi    a9, CMD_SET_TUNING_PARAMS;       beq a8, a9, .Lcmd_set_tuning
    movi    a9, CMD_DEVICE_QUERY;            beq a8, a9, .Lcmd_device_query
    movi    a9, CMD_EXPORT_PRIVATE_KEY;      beq a8, a9, .Lcmd_export_prv
    movi    a9, CMD_IMPORT_PRIVATE_KEY;      beq a8, a9, .Lcmd_import_prv
    movi    a9, CMD_SEND_RAW_DATA;           beq a8, a9, .Lcmd_send_raw_data
    movi    a9, CMD_SEND_LOGIN;              beq a8, a9, .Lcmd_send_login
    movi    a9, CMD_SEND_STATUS_REQ;         beq a8, a9, .Lcmd_send_status_req
    movi    a9, CMD_HAS_CONNECTION;          beq a8, a9, .Lcmd_has_conn
    movi    a9, CMD_LOGOUT;                  beq a8, a9, .Lcmd_logout
    movi    a9, CMD_GET_CONTACT_BY_KEY;      beq a8, a9, .Lcmd_get_contact_by_key
    movi    a9, CMD_GET_CHANNEL;             beq a8, a9, .Lcmd_get_channel
    movi    a9, CMD_SET_CHANNEL;             beq a8, a9, .Lcmd_set_channel
    movi    a9, CMD_SIGN_START;              beq a8, a9, .Lcmd_sign_start
    movi    a9, CMD_SIGN_DATA;               beq a8, a9, .Lcmd_sign_data
    movi    a9, CMD_SIGN_FINISH;             beq a8, a9, .Lcmd_sign_finish
    movi    a9, CMD_SEND_TRACE_PATH;         beq a8, a9, .Lcmd_send_trace_path
    movi    a9, CMD_SET_DEVICE_PIN;          beq a8, a9, .Lcmd_set_pin
    movi    a9, CMD_SET_OTHER_PARAMS;        beq a8, a9, .Lcmd_set_other_params
    movi    a9, CMD_SEND_TELEMETRY_REQ;      beq a8, a9, .Lcmd_send_telem_req
    movi    a9, CMD_GET_CUSTOM_VARS;         beq a8, a9, .Lcmd_get_custom_vars
    movi    a9, CMD_SET_CUSTOM_VAR;          beq a8, a9, .Lcmd_set_custom_var
    movi    a9, CMD_GET_ADVERT_PATH;         beq a8, a9, .Lcmd_get_advert_path
    movi    a9, CMD_GET_TUNING_PARAMS;       beq a8, a9, .Lcmd_get_tuning
    movi    a9, CMD_SEND_BINARY_REQ;         beq a8, a9, .Lcmd_send_binary_req
    movi    a9, CMD_FACTORY_RESET;           beq a8, a9, .Lcmd_factory_reset
    movi    a9, CMD_SEND_PATH_DISCOVERY_REQ; beq a8, a9, .Lcmd_send_path_disc
    movi    a9, CMD_SET_FLOOD_SCOPE;         beq a8, a9, .Lcmd_set_flood_scope_54
    movi    a9, CMD_SEND_CONTROL_DATA;       beq a8, a9, .Lcmd_send_control_data
    movi    a9, CMD_GET_STATS;               beq a8, a9, .Lcmd_get_stats
    movi    a9, CMD_SEND_ANON_REQ;           beq a8, a9, .Lcmd_send_anon_req
    movi    a9, CMD_SET_AUTOADD_CONFIG;      beq a8, a9, .Lcmd_set_autoadd
    movi    a9, CMD_GET_AUTOADD_CONFIG;      beq a8, a9, .Lcmd_get_autoadd
    movi    a9, CMD_GET_ALLOWED_REPEAT_FREQ; beq a8, a9, .Lcmd_get_allowed_freq
    movi    a9, CMD_SET_PATH_HASH_MODE;      beq a8, a9, .Lcmd_set_hash_mode
    movi    a9, CMD_SEND_CHANNEL_DATA;       beq a8, a9, .Lcmd_send_chan_data
    movi    a9, CMD_SET_DEFAULT_FLOOD_SCOPE; beq a8, a9, .Lcmd_set_flood_scope
    movi    a9, CMD_GET_DEFAULT_FLOOD_SCOPE; beq a8, a9, .Lcmd_get_flood_scope
    movi    a9, CMD_SEND_RAW_PACKET;         beq a8, a9, .Lcmd_send_raw_pkt
    movi    a9, CMD_RUN_CLI_COMMAND;         beq a8, a9, .Lcmd_run_cli
    movi    a9, MCRS_OPCODE;                 beq a8, a9, .Lcmd_mcrs

.Lcmd_unsup:
    movi    a8, ERR_CODE_UNSUPPORTED_CMD
    j       .Lcmd_err

/* --- 1. CMD_APP_START --- */
.Lcmd_app_start:
    movi    a8, 0; movi a9, g_comp_contact_iter; s32i a8, a9, 0
    movi    a8, 2; bltu a4, a8, 1f
    l8ui    a8, a3, 1; movi a9, g_comp_app_ver; s32i a8, a9, 0
1:  addi    a8, a2, NODE_OFF_NAME
    movi    a9, 0; movi a10, 31
2:  beq     a9, a10, 3f
    add     a11, a8, a9; l8ui a12, a11, 0; beqz a12, 3f
    addi    a9, a9, 1; j 2b
3:  addi    a4, a9, 58
    addi    a10, a4, 3; bltu a6, a10, .Lcf_zero
    movi    a8, RESP_CODE_SELF_INFO; s8i a8, a7, 0
    l8ui    a8, a2, NODE_OFF_ROLE
    bnez    a8, 4f; movi a8, MC_ADV_TYPE_CHAT
4:  s8i     a8, a7, 1
    l8ui    a8, a2, NODE_OFF_RADIO + RCFG_OFF_TX_POWER; s8i a8, a7, 2
    movi    a8, 22; s8i a8, a7, 3
    addi    a10, a7, 4; addi a11, a2, NODE_OFF_PUB_KEY; movi a12, 32; call8 comp_memcpy
    addi    a10, a7, 36; l32i a11, a2, NODE_OFF_LAT; call8 comp_write_u32_le
    addi    a10, a7, 40; l32i a11, a2, NODE_OFF_LON; call8 comp_write_u32_le
    movi    a8, g_comp_multi_acks; l8ui a8, a8, 0; s8i a8, a7, 44
    movi    a8, g_comp_loc_policy; l8ui a8, a8, 0; s8i a8, a7, 45
    movi    a8, g_comp_telem_mode; l8ui a8, a8, 0; s8i a8, a7, 46
    movi    a8, g_comp_manual_add; l8ui a8, a8, 0; s8i a8, a7, 47
    l32i    a10, a2, NODE_OFF_RADIO + RCFG_OFF_FREQ_HZ; movi a11, 1000; call8 xt_udiv32
    mov     a11, a10; addi a10, a7, 48; call8 comp_write_u32_le
    addi    a10, a7, 52; l32i a11, a2, NODE_OFF_RADIO + RCFG_OFF_BW_HZ; call8 comp_write_u32_le
    l8ui    a8, a2, NODE_OFF_RADIO + RCFG_OFF_SF; s8i a8, a7, 56
    l8ui    a8, a2, NODE_OFF_RADIO + RCFG_OFF_CR; s8i a8, a7, 57
    addi    a12, a4, -58; beqz a12, .Lcf_finish
    addi    a10, a7, 58; addi a11, a2, NODE_OFF_NAME; call8 comp_memcpy
    j       .Lcf_finish

/* --- 2. CMD_SEND_TXT_MSG (2): [2, txt_type, attempt, ts4, pub6, text...] --- */
.Lcmd_send_txt_msg:
    movi    a8, 14; bltu a4, a8, .Lcmd_err_arg
    movi    a8, 13; bltu a6, a8, .Lcf_zero
    l8ui    a8, a3, 1               /* txt_type */
    movi    a9, MC_TXT_TYPE_PLAIN;    beq a8, a9, .Lstm_t_ok
    movi    a9, MC_TXT_TYPE_CLI_DATA; beq a8, a9, .Lstm_t_ok
    movi    a9, 3;                    beq a8, a9, .Lstm_t_ok /* TXT_TYPE_CLI_COMMAND = 3 */
    j       .Lcmd_unsup
.Lstm_t_ok:
    addi    a10, a3, 7
    call8   comp_find_contact6
    XLEA    a9, sp, 340
    s32i    a10, a9, 0              /* [340] = slot_or_0 */
    beqz    a10, .Lstm_chk_nbr
    s32i    a10, a9, 4              /* [344] = pub32 */
    j       .Lstm_have_peer
.Lstm_chk_nbr:
    l32i    a8, a2, NODE_OFF_NEIGHBOR_COUNT
    movi    a10, NEIGHBOR_MAX; bgeu a10, a8, 1f; mov a8, a10
1:  movi    a10, NODE_OFF_NEIGHBORS; add a10, a2, a10
    movi    a11, 0
2:  bgeu    a11, a8, .Lcmd_err_not_found
    s32i    a8, a9, 8; s32i a10, a9, 12; s32i a11, a9, 16
    mov     a11, a10; addi a10, a3, 7; movi a12, 6; call8 comp_memeq
    XLEA    a9, sp, 340
    bnez    a10, 3f
    l32i    a8, a9, 8; l32i a10, a9, 12; l32i a11, a9, 16
    addi    a10, a10, NEIGHBOR_STRIDE; addi a11, a11, 1; j 2b
3:  l32i    a10, a9, 12; s32i a10, a9, 4

.Lstm_have_peer:
    /* Measure C-string length of text at a3[13..a4), enforce <= 160 (158 if plain & attempt > 3) */
    movi    a8, 0                   /* text_len */
    movi    a10, 13
1:  bgeu    a10, a4, 2f
    add     a11, a3, a10; l8ui a11, a11, 0
    beqz    a11, 2f
    addi    a8, a8, 1; addi a10, a10, 1; j 1b
2:  movi    a10, 160; bltu a10, a8, .Lcmd_err_table_full
    l8ui    a10, a3, 1              /* txt_type */
    bnez    a10, 3f
    l8ui    a10, a3, 2              /* attempt */
    movi    a11, 3; bgeu a11, a10, 3f
    movi    a10, 158; bltu a10, a8, .Lcmd_err_table_full
3:  XLEA    a9, sp, 340
    s32i    a8, a9, 8               /* [348] = text_len */

    addi    a10, a2, NODE_OFF_PRV_KEY
    l32i    a11, a9, 4              /* peer pub32 */
    mov     a12, sp                 /* secret32 at sp+0 */
    call8   mc_ed25519_key_exchange
    beqz    a10, .Lcmd_err_table_full

    addi    a10, sp, 32; movi a11, 184; call8 comp_memzero

    /* Timestamp: plain uses frame ts (or rtc_sec if 0); CLI_DATA/CLI_COMMAND uses comp_unique_ts */
    l8ui    a8, a3, 1
    bnez    a8, .Lstm_uniq_ts
    addi    a10, a3, 3
    call8   comp_read_u32_le
    bnez    a10, .Lstm_have_ts
    l32i    a10, a2, NODE_OFF_RTC_SEC
    j       .Lstm_have_ts
.Lstm_uniq_ts:
    mov     a10, a2
    call8   comp_unique_ts
.Lstm_have_ts:
    mov     a11, a10
    addi    a10, sp, 32
    call8   comp_write_u32_le

    addi    a10, sp, 32
    l8ui    a11, a3, 1              /* txt_type */
    l8ui    a12, a3, 2; extui a12, a12, 0, 2
    slli    a13, a11, 2; or a13, a13, a12
    s8i     a13, a10, 4

    XLEA    a9, sp, 340; l32i a12, a9, 8
    beqz    a12, 4f
    addi    a10, sp, 37; addi a11, a3, 13; call8 comp_memcpy
4:  XLEA    a9, sp, 340; l32i a8, a9, 8; addi a8, a8, 5
    s32i    a8, a9, 12              /* [352] = plain_len */

    /* ACK = SHA256(plain[0..5+text_len] || node->pub_key[0..31])[0..3] LE ONLY for txt_type == 0! */
    l8ui    a8, a3, 1
    bnez    a8, .Lstm_noack

    XLEA    a10, sp, 232; call8 mc_sha256_init
    XLEA    a10, sp, 232; addi a11, sp, 32
    XLEA    a9, sp, 340; l32i a12, a9, 12; call8 mc_sha256_update
    XLEA    a10, sp, 232; addi a11, a2, NODE_OFF_PUB_KEY; movi a12, 32; call8 mc_sha256_update
    XLEA    a10, sp, 232; XLEA a11, sp, 360; call8 mc_sha256_final
    XLEA    a10, sp, 360; call8 comp_read_u32_le
    XLEA    a9, sp, 340; s32i a10, a9, 16   /* [356] = ack_u32 */

    /* If attempt > 3 on TXT_TYPE_PLAIN, append [0, attempt] AFTER hashing (cmd.rs:909-912)! */
    l8ui    a11, a3, 2
    movi    a12, 3; bgeu a12, a11, 5f
    l32i    a12, a9, 12
    addi    a13, sp, 32; add a13, a13, a12
    movi    a14, 0; s8i a14, a13, 0
    s8i     a11, a13, 1
    addi    a12, a12, 2; s32i a12, a9, 12
5:
    movi    a8, mc_ack_table_add
    beqz    a8, .Lstm_route
    movi    a10, 0                  /* default g_mcrs_ack_table */
    l32i    a11, a9, 16
    l32i    a12, a2, NODE_OFF_UPTIME_MS
    l32i    a13, a9, 4              /* peer pub32 (first 6B = prefix6) */
    callx8  a8
    j       .Lstm_route

.Lstm_noack:
    XLEA    a9, sp, 340
    movi    a8, 0; s32i a8, a9, 16  /* ack_u32 = 0 */

.Lstm_route:
    XLEA    a9, sp, 340
    l32i    a10, a9, 0              /* slot_or_0 */
    l32i    a11, a9, 4              /* pub32 */
    movi    a12, MC_PT_TXT_MSG
    call8   comp_prep_peer_route
    XLEA    a9, sp, 340; s32i a10, a9, 20   /* [360] = sent_flag */

    movi    a8, g_comp_tx_pkt
    l32i    a10, a9, 4; l8ui a10, a10, 0; s8i a10, a8, (PKT_OFF_PAYLOAD + 0)
    l8ui    a10, a2, NODE_OFF_PUB_KEY;    s8i a10, a8, (PKT_OFF_PAYLOAD + 1)
    mov     a10, sp
    addi    a11, a8, (PKT_OFF_PAYLOAD + 2)
    addi    a12, sp, 32
    l32i    a13, a9, 12             /* plain_len */
    call8   mc_encrypt_then_mac
    beqz    a10, .Lcmd_err_arg
    addi    a10, a10, 2
    movi    a8, g_comp_tx_pkt
    s16i    a10, a8, PKT_OFF_PAYLOAD_LEN

    call8   comp_finalize_tc
    mov     a10, a2; call8 comp_queue_tx

    XLEA    a9, sp, 340
    movi    a8, RESP_CODE_SENT; s8i a8, a7, 0
    l32i    a8, a9, 20;         s8i a8, a7, 1
    addi    a10, a7, 2; l32i a11, a9, 16; call8 comp_write_u32_le
    movi    a8, g_comp_tx_pkt; l16ui a11, a8, PKT_OFF_PAYLOAD_LEN; addi a11, a11, 4
    addi    a10, a2, NODE_OFF_RADIO; call8 mc_radio_airtime_ms
    XLEA    a9, sp, 340; l32i a8, a9, 20
    bnez    a8, 2f
    slli    a11, a10, 2; movi a8, 2000; add a11, a11, a8; j 3f
2:  slli    a11, a10, 4; movi a8, 4000; add a11, a11, a8
3:  addi    a10, a7, 6; call8 comp_write_u32_le
    movi    a4, 10
    j       .Lcf_finish

/* --- 3. CMD_SEND_CHANNEL_TXT_MSG (3): [3, txt_type, chan_idx, ts4, text...] --- */
.Lcmd_send_chan_txt:
    movi    a8, 7; bltu a4, a8, .Lcmd_err_arg
    l8ui    a8, a3, 1; bnez a8, .Lcmd_unsup
    l8ui    a8, a3, 2
    movi    a9, COMP_MAX_CHANNELS; bgeu a8, a9, .Lcmd_err_not_found
    movi    a9, COMP_CHAN_STRIDE; mull a8, a8, a9
    movi    a9, g_comp_channels; add a8, a9, a8
    l8ui    a9, a8, 0; beqz a9, .Lcmd_err_not_found
    XLEA    a9, sp, 340; s32i a8, a9, 0     /* [340] = chan_slot */

    addi    a10, sp, 32; movi a11, 184; call8 comp_memzero
    addi    a10, a3, 3; call8 comp_read_u32_le
    bnez    a10, .Lsct_ts_ok
    l32i    a10, a2, NODE_OFF_RTC_SEC
.Lsct_ts_ok:
    mov     a11, a10; addi a10, sp, 32; call8 comp_write_u32_le
    addi    a10, sp, 32
    movi    a11, 0; s8i a11, a10, 4

    movi    a11, 5
    addi    a12, a2, NODE_OFF_NAME
    l8ui    a13, a12, 0; beqz a13, 1f
    movi    a13, 0
0:  movi    a14, 31; bgeu a13, a14, 2f
    add     a14, a12, a13; l8ui a14, a14, 0; beqz a14, 2f
    add     a15, a10, a11; s8i a14, a15, 0
    addi    a11, a11, 1; addi a13, a13, 1; j 0b
2:  movi    a14, ':'; add a15, a10, a11; s8i a14, a15, 0; addi a11, a11, 1
    movi    a14, ' '; add a15, a10, a11; s8i a14, a15, 0; addi a11, a11, 1
1:  addi    a12, a4, -7
    movi    a13, 0
3:  bgeu    a13, a12, 4f
    movi    a14, 165; bgeu a11, a14, 4f
    addi    a14, a3, 7; add a14, a14, a13; l8ui a14, a14, 0; beqz a14, 4f
    add     a15, a10, a11; s8i a14, a15, 0
    addi    a11, a11, 1; addi a13, a13, 1; j 3b
4:  XLEA    a9, sp, 340; s32i a11, a9, 4    /* [344] = plain_len */

    movi    a10, 0; movi a11, 0; movi a12, MC_PT_GRP_TXT
    call8   comp_prep_peer_route

    XLEA    a9, sp, 340
    l32i    a8, a9, 0               /* chan_slot */
    movi    a11, g_comp_tx_pkt
    l8ui    a12, a8, 1; s8i a12, a11, (PKT_OFF_PAYLOAD + 0)
    addi    a10, a8, 36             /* secret */
    addi    a11, a11, (PKT_OFF_PAYLOAD + 1)
    addi    a12, sp, 32
    l32i    a13, a9, 4
    call8   mc_encrypt_then_mac
    beqz    a10, .Lcmd_err_arg
    addi    a10, a10, 1
    movi    a11, g_comp_tx_pkt
    s16i    a10, a11, PKT_OFF_PAYLOAD_LEN

    call8   comp_finalize_tc
    mov     a10, a2; call8 comp_queue_tx
    j       .Lcmd_ok

/* --- 62. CMD_SEND_CHANNEL_DATA: [62, idx, path_len, opt_path..., dt_lo, dt_hi, payload...] --- */
.Lcmd_send_chan_data:
    movi    a8, 5; bltu a4, a8, .Lcmd_err_arg
    l8ui    a8, a3, 1
    movi    a9, COMP_MAX_CHANNELS; bgeu a8, a9, .Lcmd_err_not_found
    movi    a9, COMP_CHAN_STRIDE; mull a8, a8, a9
    movi    a9, g_comp_channels; add a8, a9, a8
    l8ui    a9, a8, 0; beqz a9, .Lcmd_err_not_found
    XLEA    a9, sp, 340; s32i a8, a9, 0     /* [340] = chan_slot */

    l8ui    a8, a3, 2               /* path_len */
    s32i    a8, a9, 4               /* [344] = path_len */
    movi    a10, OUT_PATH_UNKNOWN
    bne     a8, a10, .Lscd_direct

    movi    a10, 3                  /* off = 3 */
    s32i    a10, a9, 8
    movi    a10, 0; movi a11, 0; movi a12, MC_PT_GRP_DATA
    call8   comp_prep_peer_route
    j       .Lscd_build

.Lscd_direct:
    extui   a10, a8, 6, 2
    movi    a11, 3; beq a10, a11, .Lcmd_err_arg
    addi    a10, a10, 1
    extui   a11, a8, 0, 6
    mull    a10, a10, a11           /* path_bytes */
    movi    a11, 65; bgeu a10, a11, .Lcmd_err_arg
    addi    a11, a10, 5
    bltu    a4, a11, .Lcmd_err_arg
    addi    a11, a10, 3
    XLEA    a9, sp, 340
    s32i    a11, a9, 8              /* [348] = off = 3 + path_bytes */
    s32i    a10, a9, 12             /* [352] = path_bytes */

    movi    a10, g_comp_tx_pkt; movi a11, 16; call8 comp_memzero
    XLEA    a9, sp, 340
    movi    a10, g_comp_tx_pkt
    movi    a11, ((MC_PT_GRP_DATA << 2) | MC_ROUTE_DIRECT)
    s8i     a11, a10, PKT_OFF_HEADER
    l32i    a11, a9, 4; s8i a11, a10, PKT_OFF_PATH_LEN
    addi    a10, a10, PKT_OFF_PATH; addi a11, a3, 3; l32i a12, a9, 12
    call8   comp_memcpy

.Lscd_build:
    XLEA    a9, sp, 340
    l32i    a8, a9, 8               /* off */
    addi    a10, a8, 2              /* payload_off = off + 2 */
    sub     a11, a4, a10            /* data_len */
    movi    a12, MAX_GROUP_DATA_LENGTH
    bltu    a12, a11, .Lcmd_err_arg

    addi    a12, sp, 32             /* plain_buf */
    add     a13, a3, a8
    l8ui    a14, a13, 0
    l8ui    a15, a13, 1
    or      a10, a14, a15
    beqz    a10, .Lcmd_err_arg      /* data_type == 0 is reserved -> ILLEGAL_ARG */
    s8i     a14, a12, 0
    s8i     a15, a12, 1
    s8i     a11, a12, 2             /* payload.len() as u8 */
    s32i    a11, a9, 16             /* [356] = data_len */
    beqz    a11, 1f
    addi    a10, sp, 35
    addi    a11, a3, 2; add a11, a11, a8
    l32i    a12, a9, 16
    call8   comp_memcpy
1:

    XLEA    a9, sp, 340
    l32i    a8, a9, 0               /* chan_slot */
    movi    a11, g_comp_tx_pkt
    l8ui    a12, a8, 1; s8i a12, a11, (PKT_OFF_PAYLOAD + 0)
    addi    a10, a8, 36
    addi    a11, a11, (PKT_OFF_PAYLOAD + 1)
    addi    a12, sp, 32
    l32i    a13, a9, 16; addi a13, a13, 3
    call8   mc_encrypt_then_mac
    beqz    a10, .Lcmd_err_arg
    addi    a10, a10, 1
    movi    a11, g_comp_tx_pkt
    s16i    a10, a11, PKT_OFF_PAYLOAD_LEN

    call8   comp_finalize_tc
    mov     a10, a2; call8 comp_queue_tx
    j       .Lcmd_ok

/* --- 4. CMD_GET_CONTACTS --- */
.Lcmd_get_contacts:
    movi    a8, 8; bltu a6, a8, .Lcf_zero
    movi    a10, 0
    movi    a8, 5; bltu a4, a8, 1f
    addi    a10, a3, 1; call8 comp_read_u32_le
1:  movi    a8, g_comp_contact_since; s32i a10, a8, 0
    movi    a8, g_comp_contact_max_ts; movi a9, 0; s32i a9, a8, 0
    movi    a8, g_comp_contact_iter;   movi a9, 1; s32i a9, a8, 0
    movi    a8, RESP_CODE_CONTACTS_START; s8i a8, a7, 0
    movi    a8, g_comp_contact_cnt; l32i a11, a8, 0
    addi    a10, a7, 1; call8 comp_write_u32_le
    movi    a4, 5; j .Lcf_finish

/* --- 5 & 6. CMD_GET/SET_DEVICE_TIME --- */
.Lcmd_get_time:
    movi    a8, 8; bltu a6, a8, .Lcf_zero
    movi    a8, RESP_CODE_CURR_TIME; s8i a8, a7, 0
    addi    a10, a7, 1; l32i a11, a2, NODE_OFF_RTC_SEC; call8 comp_write_u32_le
    movi    a4, 5; j .Lcf_finish

.Lcmd_set_time:
    movi    a8, 5; bltu a4, a8, .Lcmd_err_arg
    addi    a10, a3, 1; call8 comp_read_u32_le
    s32i    a10, a2, NODE_OFF_RTC_SEC
    movi    a8, mc_timesync_note_set; beqz a8, 1f
    mov     a10, a2; movi a11, TIME_CLOCK_APPROX; callx8 a8
1:  movi    a8, g_comp_ts_dirty; movi a9, 1; s8i a9, a8, 0
    j       .Lcmd_ok

/* --- 7. CMD_SEND_SELF_ADVERT --- */
.Lcmd_send_self_advert:
    l16ui   a8, a2, NODE_OFF_FLAGS
    movi    a9, NODE_FLAG_ADVERT
    or      a8, a8, a9
    movi    a9, ~NODE_FLAG_ADVERT_FLOOD
    and     a8, a8, a9
    movi    a9, 2; bltu a4, a9, 1f
    l8ui    a9, a3, 1; beqz a9, 1f
    movi    a9, NODE_FLAG_ADVERT_FLOOD; or a8, a8, a9
1:  s16i    a8, a2, NODE_OFF_FLAGS
    j       .Lcmd_ok

/* --- 8. CMD_SET_ADVERT_NAME --- */
.Lcmd_set_name:
    movi    a8, 2; bltu a4, a8, .Lcmd_err_arg
    addi    a8, a4, -1
    movi    a9, 31; bgeu a9, a8, 1f; mov a8, a9
1:  addi    a10, a3, 1; addi a11, a2, NODE_OFF_NAME
2:  beqz    a8, 3f
    l8ui    a12, a10, 0; beqz a12, 3f
    s8i     a12, a11, 0; addi a10, a10, 1; addi a11, a11, 1; addi a8, a8, -1; j 2b
3:  movi    a12, 0; s8i a12, a11, 0
    j       .Lcmd_ok

/* --- 9. CMD_ADD_UPDATE_CONTACT: [9, wire147] --- */
.Lcmd_add_upd_contact:
    movi    a8, 148; bltu a4, a8, .Lcmd_err_arg
    addi    a10, a3, 1; call8 comp_find_contact32
    bnez    a10, 1f
    movi    a8, g_comp_contact_cnt; l32i a9, a8, 0
    movi    a11, COMP_MAX_CONTACTS
    bltu    a9, a11, 2f
    movi    a8, ERR_CODE_TABLE_FULL; j .Lcmd_err
2:  addi    a11, a9, 1; s32i a11, a8, 0
    movi    a8, COMP_CONT_STRIDE; mull a9, a9, a8
    movi    a8, g_comp_contacts; add a10, a8, a9
1:  mov     a11, a10
    addi    a10, a3, 1
    l32i    a12, a2, NODE_OFF_RTC_SEC
    call8   comp_unpack_contact147
    j       .Lcmd_ok

/* --- 10. CMD_SYNC_NEXT_MESSAGE --- */
.Lcmd_sync_msg:
    mov     a10, a7; addi a11, a6, -3
    call8   mc_companion_pop_msg
    beqz    a10, 1f
    mov     a4, a10; j .Lcf_finish
1:  movi    a8, RESP_CODE_NO_MORE_MSGS; s8i a8, a7, 0
    movi    a4, 1; j .Lcf_finish

/* --- 11 & 12. CMD_SET_RADIO_PARAMS / TX_POWER --- */
.Lcmd_set_radio:
    movi    a8, 11; bltu a4, a8, .Lcmd_err_arg
    addi    a10, a3, 1; call8 comp_read_u32_le
    movi    a8, 150000; bltu a10, a8, .Lcmd_err_arg
    movi    a8, 2500000; bltu a8, a10, .Lcmd_err_arg
    XLEA    a9, sp, 340; s32i a10, a9, 0
    addi    a10, a3, 5; call8 comp_read_u32_le
    movi    a8, 7000; bltu a10, a8, .Lcmd_err_arg
    movi    a8, 500000; bltu a8, a10, .Lcmd_err_arg
    XLEA    a9, sp, 340; s32i a10, a9, 4
    l8ui    a8, a3, 9
    movi    a11, 5; bltu a8, a11, .Lcmd_err_arg
    movi    a11, 12; bltu a11, a8, .Lcmd_err_arg
    l8ui    a10, a3, 10
    movi    a11, 5; bltu a10, a11, .Lcmd_err_arg
    movi    a11, 8; bltu a11, a10, .Lcmd_err_arg

    l32i    a11, a9, 0; movi a12, 1000; mull a11, a11, a12
    s32i    a11, a2, NODE_OFF_RADIO + RCFG_OFF_FREQ_HZ
    l32i    a11, a9, 4
    s32i    a11, a2, NODE_OFF_RADIO + RCFG_OFF_BW_HZ
    s8i     a8, a2, NODE_OFF_RADIO + RCFG_OFF_SF
    s8i     a10, a2, NODE_OFF_RADIO + RCFG_OFF_CR
    movi    a11, 32; movi a12, 8; bgeu a12, a8, 1f; movi a11, 16
1:  s16i    a11, a2, NODE_OFF_RADIO + RCFG_OFF_PREAMBLE
    l16ui   a11, a2, NODE_OFF_FLAGS
    movi    a12, NODE_FLAG_RADIO_DIRTY; or a11, a11, a12
    movi    a12, 12; bltu a4, a12, 2f
    movi    a12, -2; and a11, a11, a12
    l8ui    a12, a3, 11; beqz a12, 2f; movi a12, 1; or a11, a11, a12
2:  s16i    a11, a2, NODE_OFF_FLAGS
    j       .Lcmd_ok

.Lcmd_set_tx:
    movi    a8, 2; bltu a4, a8, .Lcmd_err_arg
    l8ui    a8, a3, 1; slli a8, a8, 24; srai a8, a8, 24
    movi    a9, -9; blt a8, a9, .Lcmd_err_arg
    movi    a9, 22; blt a9, a8, .Lcmd_err_arg
    s8i     a8, a2, NODE_OFF_RADIO + RCFG_OFF_TX_POWER
    l16ui   a8, a2, NODE_OFF_FLAGS
    movi    a9, NODE_FLAG_RADIO_DIRTY; or a8, a8, a9
    s16i    a8, a2, NODE_OFF_FLAGS
    j       .Lcmd_ok

/* --- 13. CMD_RESET_PATH: [13, pub32] --- */
.Lcmd_reset_path:
    movi    a8, 33; bltu a4, a8, .Lcmd_err_arg
    addi    a10, a3, 1; call8 comp_find_contact32
    beqz    a10, .Lcmd_err_not_found
    movi    a8, OUT_PATH_UNKNOWN; s8i a8, a10, 66
    addi    a10, a10, 67; movi a11, 64; call8 comp_memzero
    j       .Lcmd_ok

/* --- 14. CMD_SET_ADVERT_LATLON: [14, lat4, lon4] --- */
.Lcmd_set_latlon:
    movi    a8, 9; bltu a4, a8, .Lcmd_err_arg
    addi    a10, a3, 1; call8 comp_read_u32_le; s32i a10, a2, NODE_OFF_LAT
    addi    a10, a3, 5; call8 comp_read_u32_le; s32i a10, a2, NODE_OFF_LON
    j       .Lcmd_ok

/* --- 15. CMD_REMOVE_CONTACT: [15, pub32] --- */
.Lcmd_remove_contact:
    movi    a8, 33; bltu a4, a8, .Lcmd_err_arg
    addi    a10, a3, 1; call8 comp_find_contact32
    beqz    a10, .Lcmd_err_not_found
    movi    a8, g_comp_contact_cnt; l32i a9, a8, 0; addi a9, a9, -1; s32i a9, a8, 0
    movi    a8, COMP_CONT_STRIDE; mull a9, a9, a8
    movi    a8, g_comp_contacts; add a9, a8, a9
    beq     a10, a9, .Lcmd_ok
    mov     a11, a9; movi a12, COMP_CONT_STRIDE; call8 comp_memcpy
    j       .Lcmd_ok

/* --- 16, 17, 18. CMD_SHARE / EXPORT / IMPORT_CONTACT --- */
.Lcmd_share_contact:
    movi    a8, 33; bltu a4, a8, .Lcmd_err_arg
    addi    a10, a3, 1; call8 comp_find_contact32
    beqz    a10, .Lcmd_err_not_found
    XLEA    a9, sp, 340; s32i a10, a9, 0
    movi    a10, g_comp_tx_pkt; movi a11, 16; call8 comp_memzero
    XLEA    a9, sp, 340; l32i a8, a9, 0
    movi    a10, 0
1:  movi    a11, 31; bgeu a10, a11, 2f
    addi    a11, a8, 32; add a11, a11, a10; l8ui a11, a11, 0; beqz a11, 2f
    addi    a10, a10, 1; j 1b
2:  s32i    a10, a9, 4              /* name_len */
    addi    a10, sp, 68             /* app_data at sp+68 */
    l8ui    a11, a8, 64; extui a11, a11, 0, 4
    /* Check if any byte in lat/lon [139..146] is non-zero (unaligned safe!) */
    movi    a13, 0; movi    a14, 0
3:  movi    a15, 8; bgeu a13, a15, 31f
    XLEA    a15, a8, 139; add a15, a15, a13; l8ui a15, a15, 0
    or      a14, a14, a15
    addi    a12, a10, 1; add a12, a12, a13; s8i a15, a12, 0
    addi    a13, a13, 1; j 3b
31: movi    a12, 1
    beqz    a14, 4f
    movi    a15, MC_ADV_LATLON_MASK; or a11, a11, a15
    movi    a12, 9
4:  l32i    a13, a9, 4              /* name_len */
    beqz    a13, 6f
    movi    a15, MC_ADV_NAME_MASK; or a11, a11, a15
    movi    a14, 0
5:  bgeu    a14, a13, 6f
    movi    a15, 32; bgeu a12, a15, 6f
    addi    a15, a8, 32; add a15, a15, a14; l8ui a15, a15, 0
    add     a9, a10, a12; s8i a15, a9, 0
    addi    a12, a12, 1; addi a14, a14, 1; j 5b
6:  s8i     a11, a10, 0             /* flags, app_len = a12 */
    XLEA    a9, sp, 340; s32i a12, a9, 8    /* [348] = app_len */
    movi    a10, g_comp_tx_pkt
    movi    a11, ((MC_PT_ADVERT << 2) | MC_ROUTE_FLOOD); s8i a11, a10, PKT_OFF_HEADER
    addi    a11, a12, 100; s16i a11, a10, PKT_OFF_PAYLOAD_LEN
    addi    a10, a10, PKT_OFF_PAYLOAD; l32i a11, a9, 0; movi a12, 32; call8 comp_memcpy
    movi    a10, g_comp_tx_pkt; addi a10, a10, (PKT_OFF_PAYLOAD + 32)
    l32i    a11, a2, NODE_OFF_RTC_SEC; call8 comp_write_u32_le
    movi    a8, g_comp_tx_pkt; XLEA a10, a8, (PKT_OFF_PAYLOAD + 36); movi a11, 64; call8 comp_memzero
    XLEA    a9, sp, 340; l32i a12, a9, 8
    movi    a8, g_comp_tx_pkt; XLEA a10, a8, (PKT_OFF_PAYLOAD + 100); addi a11, sp, 68; call8 comp_memcpy
    mov     a10, a2; call8 comp_queue_tx
    j       .Lcmd_ok

.Lcmd_export_contact:
    movi    a8, 176; bltu a6, a8, .Lcf_zero
    movi    a8, 33; bltu a4, a8, .Lexp_self
    /* Search g_comp_adv_blobs (8 * 184B: +0 pub32, +32 len(u16), +36 raw[148]) */
    movi    a8, g_comp_adv_blobs
    movi    a9, 0
1:  movi    a10, COMP_ADV_BLOB_SLOTS; bgeu a9, a10, 2f
    XLEA    a11, sp, 340; s32i a8, a11, 0; s32i a9, a11, 4
    mov     a10, a8; addi a11, a3, 1; movi a12, 32; call8 comp_memeq
    XLEA    a11, sp, 340; l32i a8, a11, 0; l32i a9, a11, 4
    bnez    a10, .Lexp_blob_hit
    addi    a8, a8, COMP_ADV_BLOB_STRIDE; addi a9, a9, 1; j 1b
2:  addi    a10, a3, 1; call8 comp_find_contact32
    beqz    a10, .Lcmd_err_not_found
    XLEA    a9, sp, 340; s32i a10, a9, 0
    movi    a8, RESP_CODE_EXPORT_CONTACT; s8i a8, a7, 0
    movi    a8, ((MC_PT_ADVERT << 2) | MC_ROUTE_FLOOD); s8i a8, a7, 1
    movi    a8, 0; s8i a8, a7, 2
    addi    a10, a7, 3; l32i a11, a9, 0; movi a12, 32; call8 comp_memcpy
    XLEA    a9, sp, 340; l32i a8, a9, 0; XLEA a10, a8, 131; call8 comp_read_u32_le
    mov     a11, a10; addi a10, a7, 35; call8 comp_write_u32_le
    addi    a10, a7, 39; movi a11, 64; call8 comp_memzero
    XLEA    a9, sp, 340; l32i a8, a9, 0
    l8ui    a10, a8, 64; extui a10, a10, 0, 4; movi a11, MC_ADV_NAME_MASK; or a10, a10, a11
    s8i     a10, a7, 103
    movi    a11, 104; movi a12, 0
3:  movi    a13, 31; bgeu a12, a13, 4f
    addi    a13, a8, 32; add a13, a13, a12; l8ui a13, a13, 0; beqz a13, 4f
    add     a14, a7, a11; s8i a13, a14, 0
    addi    a11, a11, 1; addi a12, a12, 1; j 3b
4:  mov     a4, a11; j .Lcf_finish
.Lexp_blob_hit:
    l16ui   a9, a8, 32; beqz a9, .Lcmd_err_not_found
    movi    a10, RESP_CODE_EXPORT_CONTACT; s8i a10, a7, 0
    XLEA    a11, sp, 340; s32i a9, a11, 8
    addi    a10, a7, 1; addi a11, a8, 36; mov a12, a9; call8 comp_memcpy
    XLEA    a11, sp, 340; l32i a9, a11, 8; addi a4, a9, 1
    j       .Lcf_finish
.Lexp_self:
    mov     a10, a2; movi a11, g_comp_tx_pkt; call8 mc_advert_build_packet
    beqz    a10, .Lcmd_err_arg
    movi    a10, g_comp_tx_pkt; addi a11, a7, 1; call8 mc_packet_encode
    blti    a10, 1, .Lcmd_err_arg
    movi    a8, RESP_CODE_EXPORT_CONTACT; s8i a8, a7, 0
    addi    a4, a10, 1; j .Lcf_finish

.Lcmd_import_contact:
    movi    a8, 103; bltu a4, a8, .Lcmd_err_arg
    addi    a10, a3, 1; addi a11, a4, -1; movi a12, g_comp_tx_pkt
    call8   mc_packet_parse
    beqz    a10, .Lcmd_err_arg
    movi    a10, g_comp_tx_pkt; call8 mc_advert_verify_packet
    beqz    a10, .Lcmd_err_arg
    mov     a10, a2; movi a11, g_comp_tx_pkt; movi a12, 1
    call8   mc_companion_upsert_advert
    beqz    a10, .Lcmd_err_arg
    j       .Lcmd_ok

/* --- 19, 20, 21, 22 --- */
.Lcmd_reboot:
    l16ui   a8, a2, NODE_OFF_FLAGS
    movi    a9, NODE_FLAG_REBOOT; or a8, a8, a9
    s16i    a8, a2, NODE_OFF_FLAGS
    j       .Lcmd_ok

.Lcmd_get_batt:
    movi    a8, 14; bltu a6, a8, .Lcf_zero
    movi    a8, RESP_CODE_BATT_STORAGE; s8i a8, a7, 0
    l16ui   a8, a2, NODE_OFF_BATT_MV
    s8i     a8, a7, 1; extui a9, a8, 8, 8; s8i a9, a7, 2
    addi    a10, a7, 3; movi a11, 0;  call8 comp_write_u32_le
    addi    a10, a7, 7; movi a11, 64; call8 comp_write_u32_le
    movi    a4, 11; j .Lcf_finish

.Lcmd_set_tuning:
    movi    a8, 9; bltu a4, a8, .Lcmd_err_arg
    addi    a10, a3, 1; call8 comp_read_u32_le; movi a8, g_comp_rx_delay; s32i a10, a8, 0
    addi    a10, a3, 5; call8 comp_read_u32_le; movi a8, g_comp_af_x1000; s32i a10, a8, 0
    j       .Lcmd_ok

.Lcmd_get_tuning:
    movi    a8, 12; bltu a6, a8, .Lcf_zero
    movi    a8, RESP_CODE_TUNING_PARAMS; s8i a8, a7, 0
    movi    a8, g_comp_rx_delay; l32i a11, a8, 0; addi a10, a7, 1; call8 comp_write_u32_le
    movi    a8, g_comp_af_x1000; l32i a11, a8, 0; addi a10, a7, 5; call8 comp_write_u32_le
    movi    a4, 9; j .Lcf_finish

.Lcmd_device_query:
    movi    a8, 85; bltu a6, a8, .Lcf_zero
    movi    a8, 2; bltu a4, a8, 1f
    l8ui    a8, a3, 1; movi a9, g_comp_app_ver; s32i a8, a9, 0
1:  movi    a8, RESP_CODE_DEVICE_INFO; s8i a8, a7, 0
    movi    a8, 14; s8i a8, a7, 1
    movi    a8, (COMP_MAX_CONTACTS / 2); s8i a8, a7, 2
    movi    a8, COMP_MAX_CHANNELS;       s8i a8, a7, 3
    movi    a8, g_comp_pin; l32i a11, a8, 0; addi a10, a7, 4; call8 comp_write_u32_le
    addi    a10, a7, 8;  movi a11, .Lcomp_build_date; movi a12, 12; call8 comp_write_padded
    addi    a10, a7, 20; movi a11, .Lcomp_mfr;        movi a12, 40; call8 comp_write_padded
    addi    a10, a7, 60; movi a11, .Lcomp_fw_ver;     movi a12, 20; call8 comp_write_padded
    l16ui   a8, a2, NODE_OFF_FLAGS; extui a8, a8, 0, 1; s8i a8, a7, 80
    movi    a8, g_comp_hash_mode; l8ui a8, a8, 0; s8i a8, a7, 81
    movi    a4, 82; j .Lcf_finish

/* --- 23 & 24. CMD_EXPORT / IMPORT_PRIVATE_KEY --- */
.Lcmd_export_prv:
    movi    a8, 68; bltu a6, a8, .Lcf_zero
    movi    a8, RESP_CODE_PRIVATE_KEY; s8i a8, a7, 0
    addi    a10, a7, 1; addi a11, a2, NODE_OFF_PRV_KEY; movi a12, 64; call8 comp_memcpy
    movi    a4, 65; j .Lcf_finish

.Lcmd_import_prv:
    movi    a8, 65; bltu a4, a8, .Lcmd_err_arg
    movi    a8, 0; movi a9, 0
1:  movi    a10, 32; bgeu a8, a10, 2f
    addi    a10, a3, 1; add a10, a10, a8; l8ui a10, a10, 0; or a9, a9, a10
    addi    a8, a8, 1; j 1b
2:  beqz    a9, .Lcmd_err_arg
    l8ui    a8, a3, 1; extui a8, a8, 0, 3; bnez a8, .Lcmd_err_arg
    l8ui    a8, a3, 32; movi a9, 0xC0; and a8, a8, a9; movi a9, 0x40; bne a8, a9, .Lcmd_err_arg
    addi    a10, a2, NODE_OFF_PRV_KEY; addi a11, a3, 1; movi a12, 64; call8 comp_memcpy
    addi    a10, a2, NODE_OFF_PRV_KEY; addi a11, a2, NODE_OFF_PUB_KEY; call8 mc_ed25519_derive_pub
    j       .Lcmd_ok

/* --- 25. CMD_SEND_RAW_DATA: [25, path_len, path..., payload...] --- */
.Lcmd_send_raw_data:
    movi    a8, 3; bltu a4, a8, .Lcmd_err_arg
    l8ui    a8, a3, 1
    movi    a9, 64; bltu a9, a8, .Lcmd_err_arg
    addi    a9, a8, 2; bltu a4, a9, .Lcmd_err_arg
    sub     a10, a4, a9; beqz a10, .Lcmd_err_arg
    movi    a11, MC_MAX_PACKET_PAYLOAD; bltu a11, a10, .Lcmd_err_arg
    XLEA    a11, sp, 340
    s32i    a8, a11, 0; s32i a9, a11, 4; s32i a10, a11, 8
    movi    a10, g_comp_tx_pkt; movi a11, 16; call8 comp_memzero
    XLEA    a11, sp, 340
    l32i    a8, a11, 0; l32i a9, a11, 4; l32i a10, a11, 8
    movi    a12, g_comp_tx_pkt
    movi    a13, ((MC_PT_RAW_CUSTOM << 2) | MC_ROUTE_FLOOD)
    beqz    a8, 1f; movi a13, ((MC_PT_RAW_CUSTOM << 2) | MC_ROUTE_DIRECT)
1:  s8i     a13, a12, PKT_OFF_HEADER
    s8i     a8, a12, PKT_OFF_PATH_LEN
    s16i    a10, a12, PKT_OFF_PAYLOAD_LEN
    addi    a10, a12, PKT_OFF_PATH; addi a11, a3, 2; mov a12, a8; call8 comp_memcpy
    XLEA    a11, sp, 340; l32i a9, a11, 4; l32i a12, a11, 8
    movi    a10, g_comp_tx_pkt; addi a10, a10, PKT_OFF_PAYLOAD; add a11, a3, a9; call8 comp_memcpy
    mov     a10, a2; call8 comp_queue_tx
    j       .Lcmd_ok

/* --- 26. CMD_SEND_LOGIN: [26, pub32, password...] --- */
.Lcmd_send_login:
    movi    a8, 33; bltu a4, a8, .Lcmd_err_arg
    movi    a8, 13; bltu a6, a8, .Lcf_zero
    addi    a10, a2, NODE_OFF_PRV_KEY; addi a11, a3, 1; mov a12, sp
    call8   mc_ed25519_key_exchange
    beqz    a10, .Lcmd_err_arg
    addi    a10, a3, 1; call8 comp_find_contact32
    XLEA    a9, sp, 340; s32i a10, a9, 0
    mov     a12, a10                /* save slot */
    addi    a10, sp, 32; l32i a11, a2, NODE_OFF_RTC_SEC; call8 comp_write_u32_le
    addi    a8, a4, -33
    movi    a9, 15; bgeu a9, a8, 1f; mov a8, a9
1:  XLEA    a9, sp, 340; s32i a8, a9, 4
    addi    a10, sp, 36; addi a11, a3, 33; mov a12, a8; call8 comp_memcpy
    XLEA    a9, sp, 340; l32i a8, a9, 4
    addi    a10, sp, 36; add a10, a10, a8; movi a11, 0; s8i a11, a10, 0
    l32i    a10, a9, 0; addi a11, a3, 1; movi a12, MC_PT_ANON_REQ
    call8   comp_prep_peer_route
    XLEA    a9, sp, 340; s32i a10, a9, 8
    movi    a8, g_comp_tx_pkt
    l8ui    a10, a3, 1; s8i a10, a8, PKT_OFF_PAYLOAD
    addi    a10, a8, (PKT_OFF_PAYLOAD + 1); addi a11, a2, NODE_OFF_PUB_KEY; movi a12, 32; call8 comp_memcpy
    XLEA    a9, sp, 340; l32i a13, a9, 4; addi a13, a13, 5
    mov     a10, sp; movi a11, g_comp_tx_pkt; addi a11, a11, (PKT_OFF_PAYLOAD + 33); addi a12, sp, 32
    call8   mc_encrypt_then_mac
    beqz    a10, .Lcmd_err_arg
    addi    a10, a10, 33
    movi    a8, g_comp_tx_pkt; s16i a10, a8, PKT_OFF_PAYLOAD_LEN
    call8   comp_finalize_tc
    mov     a10, a2; call8 comp_queue_tx
    movi    a10, g_comp_pending_login; addi a11, a3, 1; movi a12, 6; call8 comp_memcpy
    movi    a8, g_comp_pending_login_ok; movi a9, 1; s32i a9, a8, 0
    XLEA    a9, sp, 340; l32i a8, a9, 8
    movi    a10, RESP_CODE_SENT; s8i a10, a7, 0; s8i a8, a7, 1
    addi    a10, a7, 2; addi a11, a3, 1; movi a12, 4; call8 comp_memcpy
    addi    a10, a7, 6; movi a11, 5000; call8 comp_write_u32_le
    movi    a4, 10; j .Lcf_finish

/* --- 27. CMD_SEND_STATUS_REQ: [27, pub32] --- */
.Lcmd_send_status_req:
    movi    a8, 33; bltu a4, a8, .Lcmd_err_arg
    movi    a8, 13; bltu a6, a8, .Lcf_zero
    movi    a8, g_comp_tag_ctr; l32i a9, a8, 0; addi a10, a9, 1; bnez a10, 1f; movi a10, 1
1:  s32i    a10, a8, 0
    movi    a8, g_comp_pending_status; s32i a9, a8, 0
    addi    a10, sp, 32; mov a11, a9; call8 comp_write_u32_le
    addi    a8, sp, 32
    movi    a9, REQ_TYPE_GET_STATUS; s8i a9, a8, 4
    XLEA    a9, sp, 340; movi a10, 5; s32i a10, a9, 4
    j       .Lsend_req_common

/* --- 28 & 29. CMD_HAS_CONNECTION / CMD_LOGOUT --- */
.Lcmd_has_conn:
    movi    a8, 33; bltu a4, a8, .Lcmd_err_arg
    movi    a8, g_comp_conns; movi a9, 0
1:  movi    a10, COMP_CONN_SLOTS; bgeu a9, a10, .Lcmd_err_not_found
    l8ui    a10, a8, 0; beqz a10, 2f
    XLEA    a11, sp, 340; s32i a8, a11, 0; s32i a9, a11, 4
    addi    a10, a8, 2; addi a11, a3, 1; movi a12, 6; call8 comp_memeq
    XLEA    a11, sp, 340; l32i a8, a11, 0; l32i a9, a11, 4
    bnez    a10, .Lcmd_ok
2:  addi    a8, a8, COMP_CONN_STRIDE; addi a9, a9, 1; j 1b

.Lcmd_logout:
    movi    a8, 33; bltu a4, a8, .Lcmd_err_arg
    movi    a8, g_comp_conns; movi a9, 0
1:  movi    a10, COMP_CONN_SLOTS; bgeu a9, a10, .Lcmd_ok
    l8ui    a10, a8, 0; beqz a10, 2f
    XLEA    a11, sp, 340; s32i a8, a11, 0; s32i a9, a11, 4
    addi    a10, a8, 2; addi a11, a3, 1; movi a12, 6; call8 comp_memeq
    XLEA    a11, sp, 340; l32i a8, a11, 0; l32i a9, a11, 4
    beqz    a10, 2f
    movi    a10, 0; s8i a10, a8, 0
2:  addi    a8, a8, COMP_CONN_STRIDE; addi a9, a9, 1; j 1b

/* --- 30. CMD_GET_CONTACT_BY_KEY --- */
.Lcmd_get_contact_by_key:
    movi    a8, 33; bltu a4, a8, .Lcmd_err_arg
    movi    a8, 151; bltu a6, a8, .Lcf_zero
    addi    a10, a3, 1; call8 comp_find_contact32
    beqz    a10, .Lcmd_err_not_found
    movi    a8, RESP_CODE_CONTACT; s8i a8, a7, 0
    addi    a11, a7, 1; call8 comp_pack_contact147
    movi    a4, 148; j .Lcf_finish

/* --- 31 & 32. CMD_GET / SET_CHANNEL --- */
.Lcmd_get_channel:
    movi    a8, 2; bltu a4, a8, .Lcmd_err_arg
    l8ui    a8, a3, 1
    movi    a9, COMP_MAX_CHANNELS; bgeu a8, a9, .Lcmd_err_not_found
    movi    a9, 53; bltu a6, a9, .Lcf_zero
    movi    a9, RESP_CODE_CHANNEL_INFO; s8i a9, a7, 0
    s8i     a8, a7, 1
    movi    a9, COMP_CHAN_STRIDE; mull a8, a8, a9
    movi    a9, g_comp_channels; add a8, a9, a8
    XLEA    a9, sp, 340; s32i a8, a9, 0
    addi    a10, a7, 2; addi a11, a8, 4; movi a12, 32; call8 comp_write_padded
    XLEA    a9, sp, 340; l32i a8, a9, 0
    addi    a10, a7, 34; addi a11, a8, 36; movi a12, 16; call8 comp_memcpy
    movi    a4, 50; j .Lcf_finish

.Lcmd_set_channel:
    movi    a8, 50; bltu a4, a8, .Lcmd_err_arg
    movi    a8, 66; bgeu a4, a8, .Lcmd_unsup
    l8ui    a10, a3, 1
    movi    a8, COMP_MAX_CHANNELS; bgeu a10, a8, .Lcmd_err_not_found
    addi    a11, a3, 2; addi a12, a3, 34; movi a13, 16
    call8   mc_companion_set_channel
    j       .Lcmd_ok

/* --- 33, 34, 35. CMD_SIGN_START / DATA / FINISH --- */
.Lcmd_sign_start:
    movi    a8, 9; bltu a6, a8, .Lcf_zero
    movi    a8, 1; movi a9, g_sign_active; s32i a8, a9, 0
    movi    a8, 0; movi a9, g_sign_len;    s32i a8, a9, 0
    movi    a9, g_sign_total; s32i a8, a9, 0
    movi    a8, RESP_CODE_SIGN_START; s8i a8, a7, 0
    movi    a8, 0;                    s8i a8, a7, 1
    addi    a10, a7, 2; movi a11, COMP_SIGN_MAX; call8 comp_write_u32_le
    movi    a4, 6; j .Lcf_finish

.Lcmd_sign_data:
    movi    a8, g_sign_active; l32i a8, a8, 0; beqz a8, .Lcmd_err_bad_state
    movi    a8, 2; bltu a4, a8, .Lcmd_err_arg
    addi    a8, a4, -1
    movi    a9, g_sign_len; l32i a10, a9, 0
    add     a11, a10, a8
    movi    a12, COMP_SIGN_MAX; bltu a12, a11, .Lcmd_err_table_full
    s32i    a11, a9, 0
    movi    a9, g_sign_buf; add a10, a9, a10; addi a11, a3, 1; mov a12, a8
    call8   comp_memcpy
    j       .Lcmd_ok

.Lcmd_sign_finish:
    movi    a8, g_sign_active; l32i a9, a8, 0; beqz a9, .Lcmd_err_bad_state
    movi    a9, 0; s32i a9, a8, 0
    movi    a8, 68; bltu a6, a8, .Lcf_zero
    movi    a8, RESP_CODE_SIGNATURE; s8i a8, a7, 0
    addi    a10, a2, NODE_OFF_PRV_KEY
    addi    a11, a2, NODE_OFF_PUB_KEY
    movi    a12, g_sign_buf
    movi    a8, g_sign_len; l32i a13, a8, 0
    addi    a14, a7, 1
    call8   mc_ed25519_sign
    movi    a4, 65; j .Lcf_finish

/* --- 36. CMD_SEND_TRACE_PATH: [36, tag4, auth4, flags1, hops...] --- */
.Lcmd_send_trace_path:
    movi    a8, 10; bltu a4, a8, .Lcmd_err_arg
    movi    a8, 13; bltu a6, a8, .Lcf_zero
    addi    a8, a4, -10
    movi    a9, 64; bltu a9, a8, .Lcmd_err_arg
    XLEA    a9, sp, 340; s32i a8, a9, 0
    movi    a10, g_comp_tx_pkt; movi a11, 16; call8 comp_memzero
    XLEA    a9, sp, 340; l32i a8, a9, 0
    movi    a10, g_comp_tx_pkt
    movi    a11, ((MC_PT_TRACE << 2) | MC_ROUTE_DIRECT); s8i a11, a10, PKT_OFF_HEADER
    movi    a11, 0; s8i a11, a10, PKT_OFF_PATH_LEN
    addi    a11, a8, 9; s16i a11, a10, PKT_OFF_PAYLOAD_LEN
    addi    a10, a10, PKT_OFF_PAYLOAD; addi a11, a3, 1; mov a12, a8; addi a12, a12, 9
    call8   comp_memcpy
    mov     a10, a2; call8 comp_queue_tx
    movi    a8, RESP_CODE_SENT; s8i a8, a7, 0
    movi    a8, 0;              s8i a8, a7, 1
    addi    a10, a7, 2; addi a11, a3, 1; movi a12, 4; call8 comp_memcpy
    addi    a10, a7, 6; movi a11, 5000; call8 comp_write_u32_le
    movi    a4, 10; j .Lcf_finish

/* --- 37 & 38. CMD_SET_DEVICE_PIN / OTHER_PARAMS --- */
.Lcmd_set_pin:
    movi    a8, 5; bltu a4, a8, .Lcmd_err_arg
    addi    a10, a3, 1; call8 comp_read_u32_le; movi a8, g_comp_pin; s32i a10, a8, 0
    j       .Lcmd_ok

.Lcmd_set_other_params:
    movi    a8, 2; bltu a4, a8, .Lcmd_err_arg
    l8ui    a8, a3, 1; movi a9, g_comp_manual_add; s8i a8, a9, 0
    movi    a8, 3; bltu a4, a8, 1f; l8ui a8, a3, 2; movi a9, g_comp_telem_mode; s8i a8, a9, 0
1:  movi    a8, 4; bltu a4, a8, 2f; l8ui a8, a3, 3; movi a9, g_comp_loc_policy; s8i a8, a9, 0
2:  movi    a8, 5; bltu a4, a8, .Lcmd_ok; l8ui a8, a3, 4; movi a9, g_comp_multi_acks; s8i a8, a9, 0
    j       .Lcmd_ok

/* --- 39. CMD_SEND_TELEMETRY_REQ --- */
.Lcmd_send_telem_req:
    movi    a8, 5; bltu a4, a8, .Ltelem_self
    movi    a8, 36; bltu a4, a8, .Lcmd_err_arg
    movi    a8, 13; bltu a6, a8, .Lcf_zero
    l32i    a11, a2, NODE_OFF_RTC_SEC; bnez a11, 1f; movi a11, 1
1:  movi    a8, g_comp_pending_telem; s32i a11, a8, 0
    addi    a10, sp, 32; call8 comp_write_u32_le
    addi    a8, sp, 32
    movi    a9, REQ_TYPE_GET_TELEMETRY; s8i a9, a8, 4
    movi    a9, 0; s8i a9, a8, 5; s8i a9, a8, 6; s8i a9, a8, 7; s8i a9, a8, 8
    XLEA    a9, sp, 340; movi a10, 9; s32i a10, a9, 4
    addi    a3, a3, 3               /* shift so a3+1 == pub32 */
    j       .Lsend_req_common

.Ltelem_self:
    movi    a8, 16; bltu a6, a8, .Lcf_zero
    movi    a8, PUSH_CODE_TELEMETRY_RESPONSE; s8i a8, a7, 0
    movi    a8, 0; s8i a8, a7, 1
    addi    a10, a7, 2; addi a11, a2, NODE_OFF_PUB_KEY; movi a12, 6; call8 comp_memcpy
    movi    a8, 1; s8i a8, a7, 8
    movi    a8, LPP_VOLTAGE; s8i a8, a7, 9
    l16ui   a10, a2, NODE_OFF_BATT_MV; addi a10, a10, 5; movi a11, 10; call8 xt_udiv32
    extui   a8, a10, 8, 8; s8i a8, a7, 10; s8i a10, a7, 11
    movi    a4, 12; j .Lcf_finish

/* --- 40, 41, 42 --- */
.Lcmd_get_custom_vars:
    movi    a8, RESP_CODE_CUSTOM_VARS; s8i a8, a7, 0
    movi    a8, g_comp_custom_vars
    l8ui    a9, a8, 0
    bnez    a9, 3f
    movi    a9, g_comp_screen_mode; l8ui a9, a9, 0
    movi    a8, .Lcv_def_auto
    beqi    a9, 0, 3f
    movi    a8, .Lcv_def_manual
    beqi    a9, 1, 3f
    movi    a8, .Lcv_def_off
3:  movi    a9, 0
1:  movi    a10, 127; bgeu a9, a10, 2f
    add     a10, a8, a9; l8ui a10, a10, 0; beqz a10, 2f
    addi    a11, a7, 1; add a11, a11, a9; s8i a10, a11, 0
    addi    a9, a9, 1; j 1b
2:  addi    a4, a9, 1; j .Lcf_finish

.Lcmd_set_custom_var:
    movi    a8, 2; bltu a4, a8, .Lcmd_err_arg
    addi    a8, a4, -1
    movi    a9, 127; bgeu a9, a8, 1f; mov a8, a9
1:  movi    a10, g_comp_custom_vars; addi a11, a3, 1; mov a12, a8
    XLEA    a9, sp, 340; s32i a8, a9, 0
    call8   comp_memcpy
    XLEA    a9, sp, 340; l32i a8, a9, 0
    movi    a10, g_comp_custom_vars; add a10, a10, a8; movi a11, 0; s8i a11, a10, 0
    /* Parse "screen:<auto|on|1|manual|off|0>" into g_comp_screen_mode + g_comp_screen_dirty */
    movi    a9, 8; bltu a8, a9, .Lcmd_ok
    movi    a10, g_comp_custom_vars
    l8ui    a11, a10, 0; movi a12, 's'; bne a11, a12, .Lcmd_ok
    l8ui    a11, a10, 1; movi a12, 'c'; bne a11, a12, .Lcmd_ok
    l8ui    a11, a10, 6; movi a12, ':'; bne a11, a12, .Lcmd_ok
    l8ui    a11, a10, 7
    movi    a13, 0
    movi    a12, 'a'; beq a11, a12, 2f
    movi    a12, '1'; beq a11, a12, 2f
    movi    a12, 'm'; bne a11, a12, 3f; movi a13, 1; j 2f
3:  movi    a12, '0'; bne a11, a12, 4f; movi a13, 2; j 2f
4:  movi    a12, 'o'; bne a11, a12, .Lcmd_ok
    l8ui    a11, a10, 8
    movi    a12, 'n'; beq a11, a12, 2f
    movi    a12, 'f'; bne a11, a12, .Lcmd_ok
    movi    a13, 2
2:  movi    a10, g_comp_screen_mode;  s8i a13, a10, 0
    movi    a10, g_comp_screen_dirty; movi a13, 1; s8i a13, a10, 0
    j       .Lcmd_ok

.Lcmd_get_advert_path:
    movi    a8, 34; bltu a4, a8, .Lcmd_err_arg
    movi    a8, g_comp_adv_paths; movi a9, 0
1:  movi    a10, COMP_ADV_PATH_SLOTS; bgeu a9, a10, .Lcmd_err_not_found
    l32i    a10, a8, 8; beqz a10, 2f
    XLEA    a11, sp, 340; s32i a8, a11, 0; s32i a9, a11, 4
    mov     a10, a8; addi a11, a3, 2; movi a12, 7; call8 comp_memeq
    XLEA    a11, sp, 340; l32i a8, a11, 0; l32i a9, a11, 4
    bnez    a10, .Lgap_hit
2:  addi    a8, a8, COMP_ADV_PATH_STRIDE; addi a9, a9, 1; j 1b
.Lgap_hit:
    l8ui    a9, a8, 7
    extui   a10, a9, 6, 2; addi a10, a10, 1; extui a11, a9, 0, 6; mull a10, a10, a11
    movi    a11, 64; bgeu a11, a10, 3f; mov a10, a11
3:  addi    a11, a10, 9; bltu a6, a11, .Lcf_zero
    XLEA    a11, sp, 340; s32i a8, a11, 0; s32i a10, a11, 8
    movi    a11, RESP_CODE_ADVERT_PATH; s8i a11, a7, 0
    addi    a10, a7, 1; l32i a11, a8, 8; call8 comp_write_u32_le
    XLEA    a11, sp, 340; l32i a8, a11, 0; l32i a12, a11, 8
    l8ui    a9, a8, 7; s8i a9, a7, 5
    addi    a10, a7, 6; addi a11, a8, 12; call8 comp_memcpy
    XLEA    a11, sp, 340; l32i a10, a11, 8; addi a4, a10, 6
    j       .Lcf_finish

/* --- 50, 51, 52 --- */
.Lcmd_send_binary_req:
    movi    a8, 34; bltu a4, a8, .Lcmd_err_arg
    movi    a8, 13; bltu a6, a8, .Lcf_zero
    addi    a8, a4, -33
    movi    a9, 140; bltu a9, a8, .Lcmd_err_arg
    XLEA    a9, sp, 340; addi a10, a8, 4; s32i a10, a9, 4; s32i a8, a9, 12
    l32i    a11, a2, NODE_OFF_RTC_SEC; bnez a11, 1f; movi a11, 1
1:  movi    a8, g_comp_pending_req; s32i a11, a8, 0
    addi    a10, sp, 32; call8 comp_write_u32_le
    XLEA    a9, sp, 340; l32i a12, a9, 12
    addi    a10, sp, 36; addi a11, a3, 33; call8 comp_memcpy

.Lsend_req_common:
    addi    a10, a2, NODE_OFF_PRV_KEY; addi a11, a3, 1; mov a12, sp
    call8   mc_ed25519_key_exchange
    beqz    a10, .Lcmd_err_arg
    addi    a10, a3, 1; call8 comp_find_contact32
    addi    a11, a3, 1; movi a12, MC_PT_REQ
    call8   comp_prep_peer_route
    XLEA    a9, sp, 340; s32i a10, a9, 8
    movi    a8, g_comp_tx_pkt
    l8ui    a10, a3, 1; s8i a10, a8, (PKT_OFF_PAYLOAD + 0)
    l8ui    a10, a2, NODE_OFF_PUB_KEY; s8i a10, a8, (PKT_OFF_PAYLOAD + 1)
    mov     a10, sp; addi a11, a8, (PKT_OFF_PAYLOAD + 2); addi a12, sp, 32; l32i a13, a9, 4
    call8   mc_encrypt_then_mac
    beqz    a10, .Lcmd_err_arg
    addi    a10, a10, 2
    movi    a8, g_comp_tx_pkt; s16i a10, a8, PKT_OFF_PAYLOAD_LEN
    call8   comp_finalize_tc
    mov     a10, a2; call8 comp_queue_tx
    XLEA    a9, sp, 340; l32i a8, a9, 8
    movi    a10, RESP_CODE_SENT; s8i a10, a7, 0; s8i a8, a7, 1
    addi    a10, a7, 2; addi a11, sp, 32; movi a12, 4; call8 comp_memcpy
    addi    a10, a7, 6; movi a11, 5000; call8 comp_write_u32_le
    movi    a4, 10; j .Lcf_finish

.Lcmd_factory_reset:
    movi    a8, 0
    movi    a9, g_comp_contact_cnt;  s32i a8, a9, 0
    movi    a9, g_msgq_count;        s32i a8, a9, 0
    movi    a9, g_msgq_head;         s32i a8, a9, 0
    movi    a9, g_comp_chan_inited;  s32i a8, a9, 0
    call8   mc_companion_init_channels
    j       .Lcmd_reboot

.Lcmd_send_path_disc:
    movi    a8, 34; bltu a4, a8, .Lcmd_err_arg
    l8ui    a8, a3, 1; bnez a8, .Lcmd_err_arg
    movi    a8, 13; bltu a6, a8, .Lcf_zero
    addi    a3, a3, 1               /* skip reserved byte -> a3+1 = pub32 */
    /* Require known contact or neighbor (cmd.rs:795) */
    addi    a10, a3, 1; call8 comp_find_contact32
    bnez    a10, .Lspd_peer_ok
    l32i    a8, a2, NODE_OFF_NEIGHBOR_COUNT
    movi    a10, NEIGHBOR_MAX; bgeu a10, a8, 1f; mov a8, a10
1:  movi    a10, NODE_OFF_NEIGHBORS; add a10, a2, a10
    movi    a11, 0
2:  bgeu    a11, a8, .Lcmd_err_not_found
    XLEA    a9, sp, 340; s32i a8, a9, 0; s32i a10, a9, 4; s32i a11, a9, 8
    mov     a11, a10; addi a10, a3, 1; movi a12, 32; call8 comp_memeq
    XLEA    a9, sp, 340
    bnez    a10, .Lspd_peer_ok
    l32i    a8, a9, 0; l32i a10, a9, 4; l32i a11, a9, 8
    addi    a10, a10, NEIGHBOR_STRIDE; addi a11, a11, 1; j 2b
.Lspd_peer_ok:
    addi    a10, a2, NODE_OFF_PRV_KEY; addi a11, a3, 1; mov a12, sp
    call8   mc_ed25519_key_exchange
    beqz    a10, .Lcmd_err_table_full
    mov     a10, a2; call8 comp_unique_ts
    mov     a11, a10
    movi    a8, g_comp_pending_disc; s32i a11, a8, 0
    XLEA    a9, sp, 340; s32i a11, a9, 0
    addi    a10, sp, 32; call8 comp_write_u32_le
    addi    a8, sp, 32
    movi    a9, REQ_TYPE_GET_TELEMETRY; s8i a9, a8, 4
    movi    a9, 0xFE;                   s8i a9, a8, 5
    movi    a9, 0; s8i a9, a8, 6; s8i a9, a8, 7; s8i a9, a8, 8
    XLEA    a9, sp, 340; l32i a11, a9, 0; movi a10, 0x5A; xor a11, a11, a10
    addi    a10, sp, 41; call8 comp_write_u32_le
    movi    a10, 0; addi a11, a3, 1; movi a12, MC_PT_REQ
    call8   comp_prep_peer_route
    movi    a8, g_comp_tx_pkt
    l8ui    a10, a3, 1; s8i a10, a8, (PKT_OFF_PAYLOAD + 0)
    l8ui    a10, a2, NODE_OFF_PUB_KEY; s8i a10, a8, (PKT_OFF_PAYLOAD + 1)
    mov     a10, sp; addi a11, a8, (PKT_OFF_PAYLOAD + 2); addi a12, sp, 32; movi a13, 13
    call8   mc_encrypt_then_mac
    beqz    a10, .Lcmd_err_arg
    addi    a10, a10, 2
    movi    a8, g_comp_tx_pkt; s16i a10, a8, PKT_OFF_PAYLOAD_LEN
    call8   comp_finalize_tc
    mov     a10, a2; call8 comp_queue_tx
    movi    a8, RESP_CODE_SENT; s8i a8, a7, 0
    movi    a8, 1;              s8i a8, a7, 1
    addi    a10, a7, 2; addi a11, sp, 32; movi a12, 4; call8 comp_memcpy
    addi    a10, a7, 6; movi a11, 5000; call8 comp_write_u32_le
    movi    a4, 10; j .Lcf_finish

/* --- 54, 55, 56, 57, 58, 59, 60, 61, 65 --- */
.Lcmd_set_flood_scope_54:
    movi    a8, 2; bltu a4, a8, .Lcmd_err_arg
    l8ui    a8, a3, 1
    movi    a9, 1; beq a8, a9, .Lsfs54_unsc
    bnez    a8, .Lcmd_err_arg
    movi    a9, g_comp_send_unscoped; s8i a8, a9, 0
    movi    a9, 18; bltu a4, a9, .Lsfs54_zero
    movi    a10, g_comp_send_scope; addi a11, a3, 2; movi a12, 16
    call8   comp_memcpy
    j       .Lcmd_ok
.Lsfs54_zero:
    movi    a10, g_comp_send_scope; movi a11, 16; call8 comp_memzero
    j       .Lcmd_ok
.Lsfs54_unsc:
    movi    a8, g_comp_send_unscoped; movi a9, 1; s8i a9, a8, 0
    j       .Lcmd_ok

/* --- 57. CMD_SEND_ANON_REQ: [57, pub32, data...] --- */
.Lcmd_send_anon_req:
    movi    a8, 34; bltu a4, a8, .Lcmd_err_arg
    movi    a8, 13; bltu a6, a8, .Lcf_zero
    addi    a8, a4, -33
    movi    a9, 130; bltu a9, a8, .Lcmd_err_table_full
    XLEA    a9, sp, 340; s32i a8, a9, 4     /* [344] = extra_len */
    addi    a10, a2, NODE_OFF_PRV_KEY; addi a11, a3, 1; mov a12, sp
    call8   mc_ed25519_key_exchange
    beqz    a10, .Lcmd_err_table_full
    addi    a10, a3, 1; call8 comp_find_contact32
    XLEA    a9, sp, 340; s32i a10, a9, 0    /* [340] = slot_or_0 */
    mov     a10, a2; call8 comp_unique_ts
    mov     a11, a10
    movi    a8, g_comp_pending_req; s32i a11, a8, 0
    addi    a10, sp, 32; call8 comp_write_u32_le
    XLEA    a9, sp, 340; l32i a12, a9, 4
    addi    a10, sp, 36; addi a11, a3, 33; call8 comp_memcpy
    XLEA    a9, sp, 340; l32i a10, a9, 0
    beqz    a10, .Lsar_direct0
    addi    a11, a3, 1; movi a12, MC_PT_ANON_REQ
    call8   comp_prep_peer_route
    XLEA    a9, sp, 340; s32i a10, a9, 8    /* [348] = sent_flag */
    j       .Lsar_enc
.Lsar_direct0:
    movi    a10, g_comp_tx_pkt; movi a11, 16; call8 comp_memzero
    movi    a8, g_comp_tx_pkt
    movi    a10, ((MC_PT_ANON_REQ << 2) | MC_ROUTE_DIRECT)
    s8i     a10, a8, PKT_OFF_HEADER
    movi    a10, 0; s8i a10, a8, PKT_OFF_PATH_LEN
    XLEA    a9, sp, 340; s32i a10, a9, 8
.Lsar_enc:
    movi    a8, g_comp_tx_pkt
    l8ui    a10, a3, 1; s8i a10, a8, PKT_OFF_PAYLOAD
    addi    a10, a8, (PKT_OFF_PAYLOAD + 1); addi a11, a2, NODE_OFF_PUB_KEY; movi a12, 32; call8 comp_memcpy
    XLEA    a9, sp, 340; l32i a13, a9, 4; addi a13, a13, 4
    mov     a10, sp; movi a11, g_comp_tx_pkt; addi a11, a11, (PKT_OFF_PAYLOAD + 33); addi a12, sp, 32
    call8   mc_encrypt_then_mac
    beqz    a10, .Lcmd_err_arg
    addi    a10, a10, 33
    movi    a8, g_comp_tx_pkt; s16i a10, a8, PKT_OFF_PAYLOAD_LEN
    call8   comp_finalize_tc
    mov     a10, a2; call8 comp_queue_tx
    XLEA    a9, sp, 340; l32i a8, a9, 8
    movi    a10, RESP_CODE_SENT; s8i a10, a7, 0; s8i a8, a7, 1
    addi    a10, a7, 2; addi a11, sp, 32; movi a12, 4; call8 comp_memcpy
    addi    a10, a7, 6; movi a11, 5000; call8 comp_write_u32_le
    movi    a4, 10; j .Lcf_finish

.Lcmd_send_control_data:
    movi    a8, 2; bltu a4, a8, .Lcmd_err_arg
    l8ui    a8, a3, 1; movi a9, 0x80; bltu a8, a9, .Lcmd_err_arg
    addi    a8, a4, -1
    movi    a9, MC_MAX_PACKET_PAYLOAD; bltu a9, a8, .Lcmd_err_arg
    XLEA    a9, sp, 340; s32i a8, a9, 0
    movi    a10, g_comp_tx_pkt; movi a11, 16; call8 comp_memzero
    XLEA    a9, sp, 340; l32i a8, a9, 0
    movi    a10, g_comp_tx_pkt
    movi    a11, ((MC_PT_CONTROL << 2) | MC_ROUTE_DIRECT); s8i a11, a10, PKT_OFF_HEADER
    s16i    a8, a10, PKT_OFF_PAYLOAD_LEN
    addi    a10, a10, PKT_OFF_PAYLOAD; addi a11, a3, 1; mov a12, a8; call8 comp_memcpy
    mov     a10, a2; call8 comp_queue_tx
    j       .Lcmd_ok

.Lcmd_get_stats:
    movi    a8, 2; bltu a4, a8, .Lcmd_err_arg
    l8ui    a8, a3, 1
    beqz    a8, .Lgs_core
    movi    a9, 1; beq a8, a9, .Lgs_radio
    movi    a9, 2; beq a8, a9, .Lgs_pkts
    j       .Lcmd_err_arg
.Lgs_core:
    movi    a8, 14; bltu a6, a8, .Lcf_zero
    movi    a8, RESP_CODE_STATS; s8i a8, a7, 0; movi a8, 0; s8i a8, a7, 1
    l16ui   a8, a2, NODE_OFF_BATT_MV; s8i a8, a7, 2; extui a9, a8, 8, 8; s8i a9, a7, 3
    l32i    a10, a2, NODE_OFF_UPTIME_MS; movi a11, 1000; call8 xt_udiv32
    mov     a11, a10; addi a10, a7, 4; call8 comp_write_u32_le
    l32i    a8, a2, NODE_OFF_ERR_COUNT; s8i a8, a7, 8; extui a9, a8, 8, 8; s8i a9, a7, 9
    movi    a8, g_msgq_count; l32i a8, a8, 0; s8i a8, a7, 10
    movi    a4, 11; j .Lcf_finish
.Lgs_radio:
    movi    a8, 17; bltu a6, a8, .Lcf_zero
    mov     a10, a7; movi a11, 14; call8 comp_memzero
    movi    a8, RESP_CODE_STATS; s8i a8, a7, 0; movi a8, 1; s8i a8, a7, 1
    movi    a8, 0x90; s8i a8, a7, 2; movi a8, 0xFF; s8i a8, a7, 3
    movi    a4, 14; j .Lcf_finish
.Lgs_pkts:
    movi    a8, 37; bltu a6, a8, .Lcf_zero
    mov     a10, a7; movi a11, 34; call8 comp_memzero
    movi    a8, RESP_CODE_STATS; s8i a8, a7, 0; movi a8, 2; s8i a8, a7, 1
    addi    a10, a7, 2;  l32i a11, a2, NODE_OFF_RX_COUNT; call8 comp_write_u32_le
    addi    a10, a7, 6;  l32i a11, a2, NODE_OFF_TX_COUNT; call8 comp_write_u32_le
    addi    a10, a7, 10; l32i a11, a2, NODE_OFF_TX_COUNT; call8 comp_write_u32_le
    addi    a10, a7, 18; l32i a11, a2, NODE_OFF_RX_COUNT; call8 comp_write_u32_le
    addi    a10, a7, 26; l32i a11, a2, NODE_OFF_ERR_COUNT; call8 comp_write_u32_le
    movi    a4, 34; j .Lcf_finish

.Lcmd_set_autoadd:
    movi    a8, 2; bltu a4, a8, .Lcmd_err_arg
    l8ui    a8, a3, 1; movi a9, g_comp_autoadd_cfg; s8i a8, a9, 0
    movi    a8, 3; bltu a4, a8, .Lcmd_ok
    l8ui    a8, a3, 2; movi a9, g_comp_autoadd_hops; s8i a8, a9, 0
    j       .Lcmd_ok

.Lcmd_get_autoadd:
    movi    a8, 6; bltu a6, a8, .Lcf_zero
    movi    a8, RESP_CODE_AUTOADD_CONFIG; s8i a8, a7, 0
    movi    a8, g_comp_autoadd_cfg;  l8ui a8, a8, 0; s8i a8, a7, 1
    movi    a8, g_comp_autoadd_hops; l8ui a8, a8, 0; s8i a8, a7, 2
    movi    a4, 3; j .Lcf_finish

.Lcmd_get_allowed_freq:
    movi    a8, 28; bltu a6, a8, .Lcf_zero
    movi    a8, RESP_CODE_ALLOWED_REPEAT_FREQ; s8i a8, a7, 0
    addi    a10, a7, 1;  movi a11, 433000; call8 comp_write_u32_le
    addi    a10, a7, 5;  movi a11, 435000; call8 comp_write_u32_le
    addi    a10, a7, 9;  movi a11, 868000; call8 comp_write_u32_le
    addi    a10, a7, 13; movi a11, 870000; call8 comp_write_u32_le
    addi    a10, a7, 17; movi a11, 902000; call8 comp_write_u32_le
    addi    a10, a7, 21; movi a11, 928000; call8 comp_write_u32_le
    movi    a4, 25; j .Lcf_finish

/* --- 65. CMD_SEND_RAW_PACKET: [65, priority, raw_wire_pkt...] --- */
.Lcmd_send_raw_pkt:
    movi    a8, 4; bltu a4, a8, .Lcmd_err_arg
    addi    a10, a3, 2
    addi    a11, a4, -2
    movi    a12, g_comp_tx_pkt
    call8   mc_packet_parse
    beqz    a10, .Lcmd_err_arg
    mov     a10, a2; call8 comp_queue_tx
    j       .Lcmd_ok

.Lcmd_set_hash_mode:
    movi    a8, 3; bltu a4, a8, .Lcmd_err_arg
    l8ui    a8, a3, 1; bnez a8, .Lcmd_err_arg
    l8ui    a8, a3, 2; movi a9, 2; bltu a9, a8, .Lcmd_err_arg
    movi    a9, g_comp_hash_mode; s8i a8, a9, 0
    j       .Lcmd_ok

/* --- 63 & 64. CMD_SET/GET_DEFAULT_FLOOD_SCOPE --- */
.Lcmd_set_flood_scope:
    movi    a8, 1; beq a4, a8, .Lsfs_clear
    movi    a8, 48; bltu a4, a8, .Lcmd_err_arg
    addi    a8, a3, 1; movi a9, 0; movi a10, 31
.Lsfs_scan:
    beq     a9, a10, .Lcmd_err_arg
    add     a11, a8, a9; l8ui a12, a11, 0; beqz a12, .Lsfs_scanned
    addi    a9, a9, 1; j .Lsfs_scan
.Lsfs_scanned:
    beqz    a9, .Lcmd_err_arg
    XLEA    a11, sp, 340; s32i a9, a11, 0
    movi    a10, g_comp_scope_name; mov a11, a8; mov a12, a9; call8 comp_memcpy
    XLEA    a11, sp, 340; l32i a9, a11, 0
    movi    a10, g_comp_scope_name; add a10, a10, a9; movi a11, 0; s8i a11, a10, 0
    movi    a10, g_comp_scope_key; addi a11, a3, 32; movi a12, 16; call8 comp_memcpy
    movi    a8, g_comp_send_unscoped; movi a9, 0; s8i a9, a8, 0
    j       .Lcmd_ok
.Lsfs_clear:
    movi    a10, g_comp_scope_name; movi a11, 32; call8 comp_memzero
    movi    a10, g_comp_scope_key;  movi a11, 16; call8 comp_memzero
    j       .Lcmd_ok

.Lcmd_get_flood_scope:
    movi    a8, g_comp_scope_name; l8ui a8, a8, 0; beqz a8, .Lgfs_empty
    movi    a8, 51; bltu a6, a8, .Lcf_zero
    movi    a8, RESP_CODE_DEFAULT_FLOOD_SCOPE; s8i a8, a7, 0
    addi    a10, a7, 1; movi a11, g_comp_scope_name; movi a12, 31; call8 comp_write_padded
    addi    a10, a7, 32; movi a11, g_comp_scope_key; movi a12, 16; call8 comp_memcpy
    movi    a4, 48; j .Lcf_finish
.Lgfs_empty:
    movi    a8, RESP_CODE_DEFAULT_FLOOD_SCOPE; s8i a8, a7, 0
    movi    a4, 1; j .Lcf_finish

/* --- 66. CMD_RUN_CLI_COMMAND: [66, utf8...] -> [29, opt "xx|", reply...] --- */
.Lcmd_run_cli:
    movi    a8, 2; bltu a4, a8, .Lcmd_err_arg
    movi    a8, 10; bltu a6, a8, .Lcf_zero
    addi    a8, a3, 1               /* p */
    addi    a9, a4, -1              /* len */
1:  beqz    a9, 2f
    l8ui    a10, a8, 0
    movi    a11, ' ';  beq a10, a11, 3f
    movi    a11, '\t'; beq a10, a11, 3f
    j       2f
3:  addi    a8, a8, 1; addi a9, a9, -1; j 1b
2:  beqz    a9, 4f
    add     a10, a8, a9; addi a10, a10, -1; l8ui a10, a10, 0
    movi    a11, ' ';  beq a10, a11, 5f
    movi    a11, '\r'; beq a10, a11, 5f
    movi    a11, '\n'; beq a10, a11, 5f
    j       4f
5:  addi    a9, a9, -1; j 2b
4:  movi    a10, RESP_CODE_CLI_REPLY; s8i a10, a7, 0
    movi    a10, 1                  /* out_pos = 1 */
    movi    a11, 4; bltu a9, a11, .Lrcli_nopfx
    l8ui    a11, a8, 2; movi a12, '|'; bne a11, a12, .Lrcli_nopfx
    l8ui    a11, a8, 0; s8i a11, a7, 1
    l8ui    a11, a8, 1; s8i a11, a7, 2
    s8i     a12, a7, 3
    movi    a10, 4
    addi    a8, a8, 3; addi a9, a9, -3
.Lrcli_nopfx:
    XLEA    a11, sp, 340
    s32i    a8, a11, 0; s32i a9, a11, 4; s32i a10, a11, 8
    /* "ver" */
    movi    a12, 3; bne a9, a12, 1f
    mov     a10, a8; movi a11, .Lcli_ver; call8 comp_memeq
    beqz    a10, 1f
    movi    a11, .Lcomp_fw_ver; j .Lrcli_emit
1:  XLEA    a11, sp, 340; l32i a8, a11, 0; l32i a9, a11, 4
    movi    a12, 5; bne a9, a12, 2f
    mov     a10, a8; movi a11, .Lcli_board; call8 comp_memeq
    beqz    a10, 2f
    movi    a11, .Lcli_board_ans; j .Lrcli_emit
2:  XLEA    a11, sp, 340; l32i a8, a11, 0; l32i a9, a11, 4
    movi    a12, 15; bne a9, a12, 3f
    mov     a10, a8; movi a11, .Lcli_get_fg; call8 comp_memeq
    beqz    a10, 3f
    movi    a8, g_comp_fg_en; l8ui a8, a8, 0
    movi    a11, .Lcli_on; bnez a8, .Lrcli_emit; movi a11, .Lcli_off; j .Lrcli_emit
3:  XLEA    a11, sp, 340; l32i a8, a11, 0; l32i a9, a11, 4
    movi    a12, 17; bltu a9, a12, 4f
    mov     a10, a8; movi a11, .Lcli_set_fg; movi a12, 16; call8 comp_memeq
    beqz    a10, 4f
    XLEA    a11, sp, 340; l32i a8, a11, 0; l8ui a8, a8, 16
    movi    a9, 1
    movi    a10, '0'; bne a8, a10, 31f; movi a9, 0
31: movi    a10, 'f'; l32i a12, a11, 0; l8ui a12, a12, 17; bne a12, a10, 32f; movi a9, 0
32: movi    a10, g_comp_fg_en; s8i a9, a10, 0
    movi    a11, .Lcli_ok; j .Lrcli_emit
4:  movi    a11, .Lcli_unknown
.Lrcli_emit:
    XLEA    a12, sp, 340; l32i a10, a12, 8
1:  l8ui    a8, a11, 0; beqz a8, 2f
    addi    a9, a10, 4; bgeu a9, a6, 2f
    add     a9, a7, a10; s8i a8, a9, 0
    addi    a10, a10, 1; addi a11, a11, 1; j 1b
2:  mov     a4, a10; j .Lcf_finish

/* --- 0x70 MCRS --- */
.Lcmd_mcrs:
    movi    a8, mc_mcrs_handle_cmd; beqz a8, .Lcmd_unsup
    mov     a10, a2; mov a11, a3; mov a12, a4; mov a13, a7; addi a14, a6, -3
    callx8  a8
    beqz    a10, .Lcf_zero
    mov     a4, a10; j .Lcf_finish

/* --- Common Responses --- */
.Lcmd_ok:
    movi    a8, RESP_CODE_OK; s8i a8, a7, 0
    movi    a4, 1; j .Lcf_finish

.Lcmd_err_not_found:
    movi    a8, ERR_CODE_NOT_FOUND; j .Lcmd_err
.Lcmd_err_table_full:
    movi    a8, ERR_CODE_TABLE_FULL; j .Lcmd_err
.Lcmd_err_bad_state:
    movi    a8, ERR_CODE_BAD_STATE; j .Lcmd_err
.Lcmd_err_arg:
    movi    a8, ERR_CODE_ILLEGAL_ARG
.Lcmd_err:
    movi    a9, 5; bltu a6, a9, .Lcf_zero
    movi    a9, RESP_CODE_ERR; s8i a9, a7, 0
    s8i     a8, a7, 1
    movi    a4, 2

.Lcf_finish:
    movi    a8, COMP_FRAME_OUT; s8i a8, a5, 0
    s8i     a4, a5, 1
    extui   a8, a4, 8, 8;       s8i a8, a5, 2
    addi    a2, a4, 3
    retw.n

.Lcf_zero:
    movi    a2, 0
    retw.n
    .size mc_companion_handle_frame, .-mc_companion_handle_frame

/* ============================================================================
 * u32 mc_companion_upsert_advert(NodeState *node, const Packet *pkt, u32 force_add)
 *   a2=node, a3=pkt, a4=force_add -> 0=err/full, 1=existing, 2=added, 3=manual_defer
 * ============================================================================ */
    .align 4
    .global mc_companion_upsert_advert
    .type mc_companion_upsert_advert, @function
mc_companion_upsert_advert:
    entry   sp, 224
    beqz    a2, .Lcua_ret0
    beqz    a3, .Lcua_ret0
    l16ui   a5, a3, PKT_OFF_PAYLOAD_LEN
    movi    a8, 100; bltu a5, a8, .Lcua_ret0
    movi    a8, 132; bltu a8, a5, .Lcua_ret0

    addi    a6, a3, PKT_OFF_PAYLOAD /* pub32 */
    addi    a10, a6, 32; call8 comp_read_u32_le
    s32i    a10, sp, 0              /* [0] = adv_ts */

    /* Record AdvertPath entry */
    movi    a8, g_comp_adv_path_next; l32i a9, a8, 0
    addi    a11, a9, 1; extui a11, a11, 0, 4; s32i a11, a8, 0
    movi    a8, COMP_ADV_PATH_STRIDE; mull a9, a9, a8
    movi    a8, g_comp_adv_paths; add a9, a8, a9
    s32i    a9, sp, 4
    mov     a10, a9; mov a11, a6; movi a12, 7; call8 comp_memcpy
    l32i    a9, sp, 4
    l8ui    a8, a3, PKT_OFF_PATH_LEN; s8i a8, a9, 7
    l32i    a8, a2, NODE_OFF_RTC_SEC; bnez a8, 1f; l32i a8, sp, 0
1:  s32i    a8, a9, 8
    addi    a10, a9, 12; addi a11, a3, PKT_OFF_PATH; movi a12, 64; call8 comp_memcpy

    /* Record raw advert blob */
    movi    a8, g_comp_adv_blob_next; l32i a9, a8, 0
    addi    a11, a9, 1; extui a11, a11, 0, 3; s32i a11, a8, 0
    movi    a8, COMP_ADV_BLOB_STRIDE; mull a9, a9, a8
    movi    a8, g_comp_adv_blobs; add a9, a8, a9
    s32i    a9, sp, 4
    mov     a10, a9; mov a11, a6; movi a12, 32; call8 comp_memcpy
    l32i    a9, sp, 4
    mov     a10, a3; addi a11, a9, 36; call8 mc_packet_encode
    l32i    a9, sp, 4
    bgez    a10, 2f; movi a10, 0
2:  s16i    a10, a9, 32

    /* Parse app_data[0..app_len) */
    addi    a7, a5, -100            /* app_len */
    movi    a8, MC_ADV_TYPE_CHAT; s32i a8, sp, 8   /* [8] = adv_type */
    movi    a8, 0; s32i a8, sp, 12; s32i a8, sp, 16 /* [12]=lat, [16]=lon */
    addi    a10, sp, 32; movi a11, 32; call8 comp_memzero

    beqz    a7, .Lcua_lookup
    XLEA    a8, a3, (PKT_OFF_PAYLOAD + 100)
    l8ui    a9, a8, 0               /* flags */
    extui   a10, a9, 0, 4; s32i a10, sp, 8
    movi    a11, 1                  /* idx */
    extui   a10, a9, 4, 1; beqz a10, 3f
    addi    a10, a11, 8; bltu a7, a10, 3f
    add     a10, a8, a11; s32i a8, sp, 20; s32i a9, sp, 24; s32i a11, sp, 28
    call8   comp_read_u32_le; s32i a10, sp, 12
    l32i    a8, sp, 20; l32i a11, sp, 28; add a10, a8, a11; addi a10, a10, 4
    call8   comp_read_u32_le; s32i a10, sp, 16
    l32i    a8, sp, 20; l32i a9, sp, 24; l32i a11, sp, 28; addi a11, a11, 8
3:  extui   a10, a9, 5, 1; beqz a10, 4f; addi a11, a11, 2
4:  extui   a10, a9, 6, 1; beqz a10, 5f; addi a11, a11, 2
5:  extui   a10, a9, 7, 1; beqz a10, .Lcua_lookup
    bgeu    a11, a7, .Lcua_lookup
    sub     a12, a7, a11
    movi    a10, 31; bgeu a10, a12, 6f; mov a12, a10
6:  addi    a10, sp, 32; add a11, a8, a11; call8 comp_memcpy

.Lcua_lookup:
    mov     a10, a6; call8 comp_find_contact32
    bnez    a10, .Lcua_upd
    bnez    a4, .Lcua_alloc
    movi    a8, g_comp_manual_add; l8ui a8, a8, 0
    movi    a9, g_comp_autoadd_cfg; l8ui a9, a9, 0; or a8, a8, a9
    extui   a8, a8, 0, 1
    beqz    a8, .Lcua_alloc
    movi    a2, 3
    retw.n

.Lcua_alloc:
    movi    a8, g_comp_contact_cnt; l32i a9, a8, 0
    movi    a10, COMP_MAX_CONTACTS; bgeu a9, a10, .Lcua_ret0
    addi    a10, a9, 1; s32i a10, a8, 0
    movi    a8, COMP_CONT_STRIDE; mull a9, a9, a8
    movi    a8, g_comp_contacts; add a7, a8, a9
    mov     a10, a7; movi a11, COMP_CONT_STRIDE; call8 comp_memzero
    mov     a10, a7; mov a11, a6; movi a12, 32; call8 comp_memcpy
    movi    a8, OUT_PATH_UNKNOWN; s8i a8, a7, 66
    movi    a5, 2
    j       .Lcua_fill

.Lcua_upd:
    mov     a7, a10
    movi    a5, 1

.Lcua_fill:
    l8ui    a8, sp, 32; beqz a8, 1f
    addi    a10, a7, 32; addi a11, sp, 32; movi a12, 32; call8 comp_memcpy
1:  l32i    a8, sp, 8; s8i a8, a7, 64
    XLEA    a10, a7, 131; l32i a11, sp, 0; call8 comp_write_u32_le
    l32i    a11, a2, NODE_OFF_RTC_SEC; bnez a11, 2f; l32i a11, sp, 0
2:  XLEA    a10, a7, 135; call8 comp_write_u32_le
    XLEA    a10, a7, 139; l32i a11, sp, 12; call8 comp_write_u32_le
    XLEA    a10, a7, 143; l32i a11, sp, 16; call8 comp_write_u32_le
    mov     a2, a5
    retw.n

.Lcua_ret0:
    movi    a2, 0
    retw.n
    .size mc_companion_upsert_advert, .-mc_companion_upsert_advert

/* ============================================================================
 * RX Helpers for mc_companion_rx_packet
 * ============================================================================ */

/* Decrypt contact/neighbor 1-byte src_hash packet (a2=node, a3=pkt, a4=out_sec32,
 * a5=out_pub32, a6=out_plain, a7=out_from32) -> returns a2=dec_len (>0) or 0,
 * writes matched contact slot ptr (or 0) to [out_from32 + 32]! */
    .align 4
    .type rx_decrypt_from_peer, @function
rx_decrypt_from_peer:
    entry   sp, 64
    l16ui   a8, a3, PKT_OFF_PAYLOAD_LEN
    movi    a9, 4; bltu a8, a9, .Lrdp_fail
    movi    a9, MC_MAX_PACKET_PAYLOAD; bltu a9, a8, .Lrdp_fail
    l8ui    a9, a3, (PKT_OFF_PAYLOAD + 0)
    l8ui    a10, a2, NODE_OFF_PUB_KEY
    bne     a9, a10, .Lrdp_fail

    l8ui    a9, a3, (PKT_OFF_PAYLOAD + 1)
    s32i    a8, sp, 0               /* pay_len */
    s32i    a9, sp, 4               /* src_hash */

    movi    a10, g_comp_contact_cnt; l32i a10, a10, 0
    s32i    a10, sp, 8              /* contact_cnt */
    l32i    a11, a2, NODE_OFF_NEIGHBOR_COUNT
    movi    a12, NEIGHBOR_MAX; bgeu a12, a11, 1f; mov a11, a12
1:  add     a11, a10, a11
    s32i    a11, sp, 12             /* total */
    movi    a12, 0
    s32i    a12, sp, 16             /* idx */

.Lrdp_loop:
    l32i    a12, sp, 16; l32i a11, sp, 12
    bgeu    a12, a11, .Lrdp_fail
    l32i    a10, sp, 8
    bgeu    a12, a10, .Lrdp_nbr
    movi    a13, COMP_CONT_STRIDE; mull a13, a12, a13
    movi    a14, g_comp_contacts; add a13, a14, a13
    s32i    a13, sp, 20             /* slot_or_0 */
    s32i    a13, sp, 24             /* cand_pub */
    j       .Lrdp_try
.Lrdp_nbr:
    sub     a13, a12, a10
    movi    a14, NEIGHBOR_STRIDE; mull a13, a13, a14
    movi    a14, NODE_OFF_NEIGHBORS; add a14, a2, a14; add a13, a14, a13
    movi    a14, 0; s32i a14, sp, 20
    s32i    a13, sp, 24

.Lrdp_try:
    l32i    a13, sp, 24; l8ui a14, a13, 0
    l32i    a9, sp, 4; bne a14, a9, .Lrdp_next
    addi    a10, a2, NODE_OFF_PRV_KEY; mov a11, a13; mov a12, a4
    call8   mc_ed25519_key_exchange
    beqz    a10, .Lrdp_next
    mov     a10, a4; mov a11, a6; addi a12, a3, (PKT_OFF_PAYLOAD + 2)
    l32i    a13, sp, 0; addi a13, a13, -2
    call8   mc_mac_then_decrypt
    movi    a8, 1
    blt     a10, a8, .Lrdp_next     /* SIGNED check because Xtensa returns -1 on MAC fail! */

    s32i    a10, sp, 28             /* dec_len */
    mov     a10, a5; l32i a11, sp, 24; movi a12, 32; call8 comp_memcpy
    l32i    a13, sp, 20
    s32i    a13, a7, 32             /* [out_from32 + 32] = contact_slot */
    beqz    a13, 2f
    l8ui    a8, a13, 32; beqz a8, 2f
    mov     a10, a7; addi a11, a13, 32; movi a12, 32; call8 comp_memcpy
    l32i    a2, sp, 28
    retw.n
2:  mov     a10, a7; movi a11, .Lcomp_anon_name; movi a12, 32; call8 comp_write_padded
    l32i    a2, sp, 28
    retw.n

.Lrdp_next:
    l32i    a12, sp, 16; addi a12, a12, 1; s32i a12, sp, 16; j .Lrdp_loop
.Lrdp_fail:
    movi    a2, 0
    retw.n
    .size rx_decrypt_from_peer, .-rx_decrypt_from_peer

/* Build return ACK or PATH packet (a2=rx_sp, a3=extra_type, a4=extra_ptr, a5=extra_len)
 * rx_sp layout: +0 secret32, +32 sender_pub32, +436 out_ack_pkt, +440 from32 (+472 contact_slot),
 *               +496 node, +500 pkt */
    .align 4
    .type rx_build_return_pkt, @function
rx_build_return_pkt:
    entry   sp, 224
    XLEA    a6, a2, 436; l32i a6, a6, 0 /* out_ack_pkt */
    beqz    a6, .Lrbr_done
    XLEA    a7, a2, 500; l32i a7, a7, 0 /* pkt */

    s32i    a6, sp, 176
    s32i    a7, sp, 180
    mov     a10, a6; movi a11, 16; call8 comp_memzero
    l32i    a6, sp, 176
    l32i    a7, sp, 180

    /* Check if incoming was flood from a known contact */
    l8ui    a8, a7, PKT_OFF_HEADER; extui a8, a8, 0, 2
    movi    a9, 1; bltu a9, a8, .Lrbr_no_path
    XLEA    a8, a2, 472; l32i a8, a8, 0 /* contact_slot */
    beqz    a8, .Lrbr_no_path
    l8ui    a9, a7, PKT_OFF_PATH_LEN
    extui   a10, a9, 0, 6           /* hash_count */
    movi    a11, MC_PT_ACK
    bne     a3, a11, 1f
    beqz    a10, .Lrbr_no_path      /* Guard 2: 0-hop ACK -> plain 4B MC_PT_ACK */
1:  extui   a11, a9, 6, 2
    movi    a12, 3; beq a11, a12, .Lrbr_no_path
    addi    a11, a11, 1; mull a11, a11, a10 /* path_bytes */
    add     a12, a11, a5; addi a12, a12, 2
    movi    a13, 158; bltu a13, a12, .Lrbr_no_path

    s8i     a9, sp, 0
    s32i    a11, sp, 184
    addi    a10, sp, 1; addi a11, a7, PKT_OFF_PATH; l32i a12, sp, 184
    call8   comp_memcpy
    l32i    a11, sp, 184
    addi    a8, a11, 1
    add     a9, sp, a8; s8i a3, a9, 0
    addi    a8, a8, 1
    s32i    a8, sp, 188
    add     a10, sp, a8; mov a11, a4; mov a12, a5; call8 comp_memcpy
    l32i    a6, sp, 176
    l32i    a8, sp, 188; add a13, a8, a5
    mov     a10, a2; addi a11, a6, (PKT_OFF_PAYLOAD + 2); mov a12, sp
    call8   mc_encrypt_then_mac
    beqz    a10, .Lrbr_done
    l32i    a6, sp, 176
    addi    a10, a10, 2; s16i a10, a6, PKT_OFF_PAYLOAD_LEN
    movi    a8, ((MC_PT_PATH << 2) | MC_ROUTE_FLOOD); s8i a8, a6, PKT_OFF_HEADER
    l8ui    a8, a2, 32; s8i a8, a6, (PKT_OFF_PAYLOAD + 0)
    XLEA    a9, a2, 496; l32i a9, a9, 0; l8ui a8, a9, NODE_OFF_PUB_KEY
    s8i     a8, a6, (PKT_OFF_PAYLOAD + 1)
    retw.n

.Lrbr_no_path:
    movi    a8, MC_PT_ACK; bne a3, a8, .Lrbr_resp
    movi    a8, ((MC_PT_ACK << 2) | MC_ROUTE_FLOOD); s8i a8, a6, PKT_OFF_HEADER
    movi    a8, 4; s16i a8, a6, PKT_OFF_PAYLOAD_LEN
    addi    a10, a6, PKT_OFF_PAYLOAD; mov a11, a4; movi a12, 4; call8 comp_memcpy
    retw.n

.Lrbr_resp:
    XLEA    a8, a2, 472; l32i a8, a8, 0 /* slot_or_0 */
    movi    a9, ((MC_PT_RESPONSE << 2) | MC_ROUTE_FLOOD)
    beqz    a8, 2f
    l8ui    a10, a8, 66; movi a11, OUT_PATH_UNKNOWN; beq a10, a11, 2f
    extui   a11, a10, 6, 2; movi a12, 3; beq a11, a12, 2f
    addi    a11, a11, 1; extui a12, a10, 0, 6; mull a11, a11, a12
    movi    a12, 65; bgeu a11, a12, 2f
    movi    a9, ((MC_PT_RESPONSE << 2) | MC_ROUTE_DIRECT)
    s8i     a10, a6, PKT_OFF_PATH_LEN
    s32i    a9, sp, 184
    addi    a10, a6, PKT_OFF_PATH; addi a11, a8, 67; mov a12, a11
    /* Wait: a11 was overwritten! Compute path_bytes cleanly: */
    l8ui    a10, a8, 66; extui a12, a10, 6, 2; addi a12, a12, 1; extui a13, a10, 0, 6; mull a12, a12, a13
    addi    a10, a6, PKT_OFF_PATH; addi a11, a8, 67; call8 comp_memcpy
    l32i    a6, sp, 176; l32i a9, sp, 184
2:  s8i     a9, a6, PKT_OFF_HEADER
    mov     a10, a2; addi a11, a6, (PKT_OFF_PAYLOAD + 2); mov a12, a4; mov a13, a5
    call8   mc_encrypt_then_mac
    beqz    a10, .Lrbr_done
    l32i    a6, sp, 176
    addi    a10, a10, 2; s16i a10, a6, PKT_OFF_PAYLOAD_LEN
    l8ui    a8, a2, 32; s8i a8, a6, (PKT_OFF_PAYLOAD + 0)
    XLEA    a9, a2, 496; l32i a9, a9, 0; l8ui a8, a9, NODE_OFF_PUB_KEY
    s8i     a8, a6, (PKT_OFF_PAYLOAD + 1)
.Lrbr_done:
    retw.n
    .size rx_build_return_pkt, .-rx_build_return_pkt

/* Record active login connection for sender_pub32 at [a2 + 32] */
    .align 4
    .type rx_record_conn, @function
rx_record_conn:
    entry   sp, 32
    movi    a3, g_comp_conns; movi a4, 0
1:  movi    a5, COMP_CONN_SLOTS; bgeu a4, a5, 2f
    l8ui    a5, a3, 0; beqz a5, 3f
    addi    a10, a3, 2; addi a11, a2, 32; movi a12, 6; call8 comp_memeq
    bnez    a10, 3f
    addi    a3, a3, COMP_CONN_STRIDE; addi a4, a4, 1; j 1b
2:  movi    a3, g_comp_conns
3:  movi    a5, 1; s8i a5, a3, 0
    addi    a10, a3, 2; addi a11, a2, 32; movi a12, 6; call8 comp_memcpy
    retw.n
    .size rx_record_conn, .-rx_record_conn

/* ============================================================================
 * u32 mc_companion_rx_packet(NodeState *node, const Packet *pkt,
 *                            u8 *out_push_frame, Packet *out_ack_pkt)
 *   a2=node, a3=pkt, a4=out_push_frame, a5=out_ack_pkt -> push frame len (or 0)
 *   Stack frame: 688B (locals in sp+0..616; sp+656..687 reserved for window spill)
 *     sp+0..31    secret32
 *     sp+32..63   sender_pub32
 *     sp+64..247  plain_buf (184B)
 *     sp+248..431 frame_buf (184B)
 *     sp+432      out_push_frame
 *     sp+436      out_ack_pkt
 *     sp+440..471 from32
 *     sp+472      contact_slot
 *     sp+476      ts_u32
 *     sp+480      txt_type
 *     sp+484      ext_attempt
 *     sp+488..595 sha256_ctx (108B)
 *     sp+596      node
 *     sp+600      pkt
 *     sp+604..624 scratch
 *   Note: also store node at sp+496? Wait: sha256_ctx is at sp+504..611 so
 *         sp+496=node and sp+500=pkt stay intact for rx_build_return_pkt!
 * ============================================================================ */
    .align 4
    .global mc_companion_rx_packet
    .type mc_companion_rx_packet, @function
mc_companion_rx_packet:
    entry   sp, 688
    beqz    a2, .Lrx_none
    beqz    a3, .Lrx_none
    XLEA    a8, sp, 432
    s32i    a4, a8, 0               /* [432] = out_push_frame */
    s32i    a5, a8, 4               /* [436] = out_ack_pkt */
    s32i    a2, a8, 64              /* [496] = node */
    s32i    a3, a8, 68              /* [500] = pkt */
    beqz    a5, 1f
    movi    a9, 0; s16i a9, a5, PKT_OFF_PAYLOAD_LEN
1:
    call8   mc_companion_init_channels

    l8ui    a8, a3, PKT_OFF_HEADER
    extui   a8, a8, MC_PH_TYPE_SHIFT, 4
    movi    a9, MC_PT_GRP_DATA;   beq a8, a9, .Lrx_grp_data
    movi    a9, MC_PT_GRP_TXT;    beq a8, a9, .Lrx_grp_txt
    movi    a9, MC_PT_TXT_MSG;    beq a8, a9, .Lrx_txt_msg
    movi    a9, MC_PT_ADVERT;     beq a8, a9, .Lrx_advert
    movi    a9, MC_PT_ACK;        beq a8, a9, .Lrx_ack
    movi    a9, MC_PT_REQ;        beq a8, a9, .Lrx_req
    movi    a9, MC_PT_RESPONSE;   beq a8, a9, .Lrx_response
    movi    a9, MC_PT_PATH;       beq a8, a9, .Lrx_path
    movi    a9, MC_PT_TRACE;      beq a8, a9, .Lrx_trace
    movi    a9, MC_PT_CONTROL;    beq a8, a9, .Lrx_control
    movi    a9, MC_PT_RAW_CUSTOM; beq a8, a9, .Lrx_raw_custom
    j       .Lrx_none

/* --- GRP_DATA (0x06) -> RESP_CODE_CHANNEL_DATA_RECV (27) --- */
.Lrx_grp_data:
    l16ui   a5, a3, PKT_OFF_PAYLOAD_LEN
    movi    a8, 4; bltu a5, a8, .Lrx_none
    movi    a8, MC_MAX_PACKET_PAYLOAD; bltu a8, a5, .Lrx_none
    l8ui    a6, a3, PKT_OFF_PAYLOAD /* chan_hash */
    movi    a7, 0
.Lrx_gd_ch:
    movi    a8, COMP_MAX_CHANNELS; bgeu a7, a8, .Lrx_none
    movi    a8, COMP_CHAN_STRIDE; mull a8, a7, a8
    movi    a9, g_comp_channels; add a8, a9, a8
    l8ui    a9, a8, 0; beqz a9, .Lrx_gd_nxt
    l8ui    a9, a8, 1; bne a9, a6, .Lrx_gd_nxt
    addi    a10, a8, 36; addi a11, sp, 64; addi a12, a3, (PKT_OFF_PAYLOAD + 1); addi a13, a5, -1
    call8   mc_mac_then_decrypt
    movi    a8, 3
    bge     a10, a8, .Lrx_gd_dec
.Lrx_gd_nxt:
    addi    a7, a7, 1; j .Lrx_gd_ch
.Lrx_gd_dec:
    /* a10 = dec_len, a7 = chan_idx */
    addi    a6, sp, 64
    l8ui    a8, a6, 2               /* data_len */
    addi    a9, a8, 3; bltu a10, a9, .Lrx_none
    movi    a9, MAX_CHANNEL_DATA_LENGTH; bltu a9, a8, .Lrx_none

    XLEA    a5, sp, 248
    movi    a9, RESP_CODE_CHANNEL_DATA_RECV; s8i a9, a5, 0
    l8ui    a9, a3, PKT_OFF_SNR;  s8i a9, a5, 1
    movi    a9, 0;                s8i a9, a5, 2
                                  s8i a9, a5, 3
    s8i     a7, a5, 4
    l8ui    a9, a3, PKT_OFF_HEADER; extui a9, a9, 0, 2
    movi    a10, 1; movi a11, OUT_PATH_UNKNOWN; bltu a10, a9, 1f; l8ui a11, a3, PKT_OFF_PATH_LEN
1:  s8i     a11, a5, 5
    l8ui    a9, a6, 0; s8i a9, a5, 6
    l8ui    a9, a6, 1; s8i a9, a5, 7
    s8i     a8, a5, 8
    XLEA    a9, sp, 604; s32i a8, a9, 0
    addi    a10, a5, 9; addi a11, a6, 3; mov a12, a8; call8 comp_memcpy
    XLEA    a9, sp, 604; l32i a8, a9, 0
    mov     a10, a5; addi a11, a8, 9; call8 mc_companion_push_msg
    j       .Lrx_emit_msg_waiting

/* --- GRP_TXT (0x05) -> RESP_CODE_CHANNEL_MSG_V3 (17) / V1 (8) --- */
.Lrx_grp_txt:
    l16ui   a5, a3, PKT_OFF_PAYLOAD_LEN
    movi    a8, 4; bltu a5, a8, .Lrx_none
    movi    a8, MC_MAX_PACKET_PAYLOAD; bltu a8, a5, .Lrx_none
    l8ui    a6, a3, PKT_OFF_PAYLOAD
    movi    a7, 0
.Lrx_gt_ch:
    movi    a8, COMP_MAX_CHANNELS; bgeu a7, a8, .Lrx_none
    movi    a8, COMP_CHAN_STRIDE; mull a8, a7, a8
    movi    a9, g_comp_channels; add a8, a9, a8
    l8ui    a9, a8, 0; beqz a9, .Lrx_gt_nxt
    l8ui    a9, a8, 1; bne a9, a6, .Lrx_gt_nxt
    addi    a10, a8, 36; addi a11, sp, 64; addi a12, a3, (PKT_OFF_PAYLOAD + 1); addi a13, a5, -1
    call8   mc_mac_then_decrypt
    movi    a8, 5
    bge     a10, a8, .Lrx_gt_dec
.Lrx_gt_nxt:
    addi    a7, a7, 1; j .Lrx_gt_ch
.Lrx_gt_dec:
    mov     a5, a10                 /* dec_len */
    addi    a6, sp, 64
    l8ui    a8, a6, 4; srli a8, a8, 2
    movi    a9, 1; bltu a9, a8, .Lrx_none
    XLEA    a9, sp, 480; s32i a8, a9, 0

    XLEA    a4, sp, 248             /* frame_buf */
    movi    a9, g_comp_app_ver; l32i a9, a9, 0
    movi    a10, 3; bltu a9, a10, 1f
    movi    a9, RESP_CODE_CHANNEL_MSG_V3; s8i a9, a4, 0
    l8ui    a9, a3, PKT_OFF_SNR; s8i a9, a4, 1
    movi    a9, 0; s8i a9, a4, 2; s8i a9, a4, 3
    movi    a9, 4; j 2f
1:  movi    a9, RESP_CODE_CHANNEL_MSG_RX; s8i a9, a4, 0; movi a9, 1
2:  add     a10, a4, a9; s8i a7, a10, 0
    l8ui    a11, a3, PKT_OFF_HEADER; extui a11, a11, 0, 2
    movi    a12, 1; movi a13, OUT_PATH_UNKNOWN; bltu a12, a11, 3f; l8ui a13, a3, PKT_OFF_PATH_LEN
3:  s8i     a13, a10, 1
    s8i     a8, a10, 2
    addi    a9, a9, 3
    XLEA    a11, sp, 604; s32i a9, a11, 0
    add     a10, a4, a9; mov a11, a6; movi a12, 4; call8 comp_memcpy
    XLEA    a11, sp, 604; l32i a9, a11, 0; addi a9, a9, 4

    movi    a10, 5
4:  bgeu    a10, a5, 5f
    movi    a11, COMP_MAX_FRAME_SIZE; bgeu a9, a11, 5f
    add     a11, a6, a10; l8ui a11, a11, 0; beqz a11, 5f
    add     a12, a4, a9; s8i a11, a12, 0
    addi    a9, a9, 1; addi a10, a10, 1; j 4b
5:  addi    a7, a10, -5             /* msg_len */
    XLEA    a11, sp, 604; s32i a7, a11, 0
    mov     a10, a4; mov a11, a9; call8 mc_companion_push_msg

    XLEA    a11, sp, 480; l32i a8, a11, 0
    bnez    a8, .Lrx_emit_msg_waiting
    /* chan_idx was saved in a4[4] (or recompute slot from a4[4]): V3 has chan_idx at a4[4], V1 at a4[1] */
    movi    a9, g_comp_app_ver; l32i a9, a9, 0
    movi    a10, 3; movi a11, 4; bgeu a9, a10, 6f; movi a11, 1
6:  add     a11, a4, a11; l8ui a11, a11, 0  /* chan_idx */
    movi    a12, COMP_CHAN_STRIDE; mull a11, a11, a12
    movi    a12, g_comp_channels; add a11, a12, a11; addi a11, a11, 4 /* chan->name */
    XLEA    a13, sp, 604; l32i a7, a13, 0   /* msg_len */
    l32i    a10, a2, NODE_OFF_RTC_SEC
    bnez    a10, 8f; mov a10, a6; s32i a11, a13, 4; call8 comp_read_u32_le; XLEA a13, sp, 604; l32i a11, a13, 4; l32i a7, a13, 0
8:  addi    a12, a6, 5; mov a13, a7
    call8   mc_companion_record_ui_msg
    j       .Lrx_emit_msg_waiting

/* --- TXT_MSG (0x02): PLAIN, CLI_DATA(reactions!), SIGNED, CLI_CMD, PEER_DATA(0x38) --- */
.Lrx_txt_msg:
    mov     a10, a2; mov a11, a3; mov a12, sp; addi a13, sp, 32; addi a14, sp, 64; XLEA a15, sp, 440
    call8   rx_decrypt_from_peer
    movi    a8, 5; blt a10, a8, .Lrx_none
    mov     a5, a10                 /* dec_len */
    addi    a10, sp, 64; call8 comp_read_u32_le
    XLEA    a9, sp, 476; s32i a10, a9, 0    /* [476] = ts */
    l8ui    a8, sp, 68; srli a8, a8, 2
    s32i    a8, a9, 4                       /* [480] = txt_type */

    beqz    a8, .Lrx_dm_txt
    movi    a9, MC_TXT_TYPE_CLI_DATA;     beq a8, a9, .Lrx_dm_txt
    movi    a9, MC_TXT_TYPE_SIGNED_PLAIN; beq a8, a9, .Lrx_dm_sig
    movi    a9, MC_TXT_TYPE_CLI_COMMAND;  beq a8, a9, .Lrx_dm_txt
    movi    a9, MC_TXT_TYPE_PEER_DATA;    beq a8, a9, .Lrx_dm_pd
    j       .Lrx_none

.Lrx_dm_pd:
    movi    a8, 8; blt a5, a8, .Lrx_none
    l8ui    a8, sp, 69; l8ui a9, sp, 70; slli a9, a9, 8; or a6, a8, a9 /* app_id */
    beqz    a6, .Lrx_none
    l8ui    a7, sp, 71              /* pay_len */
    movi    a8, MCRS_MAX_PEER_DATA_LEN; bltu a8, a7, .Lrx_none
    addi    a8, a7, 8; bltu a5, a8, .Lrx_none
    movi    a9, 0; bgeu a8, a5, 1f; addi a10, sp, 64; add a10, a10, a8; l8ui a9, a10, 0
1:  XLEA    a10, sp, 484; s8i a9, a10, 0

    XLEA    a8, sp, 472; l32i a8, a8, 0
    beqz    a8, 2f
    l32i    a11, a2, NODE_OFF_RTC_SEC; XLEA a10, a8, 135; call8 comp_write_u32_le
2:  movi    a8, g_comp_fg_en; l8ui a8, a8, 0; beqz a8, .Lrx_pd_q
    movi    a8, mc_flood_guard_check; beqz a8, .Lrx_pd_q
    movi    a10, g_comp_fg_state
    movi    a11, 0                  /* op = 0 (PEER_DATA dedup) */
    addi    a12, sp, 32
    XLEA    a9, sp, 476; l32i a13, a9, 0
    addi    a14, sp, 72
    slli    a15, a6, 16; or a15, a15, a7
    callx8  a8
    bnez    a10, .Lrx_pd_ack

.Lrx_pd_q:
    XLEA    a4, sp, 248
    movi    a8, MCRS_OPCODE;            s8i a8, a4, 0
    movi    a8, MCRS_SUB_SYNC_PEER_DATA; s8i a8, a4, 1
    l8ui    a8, a3, PKT_OFF_SNR;        s8i a8, a4, 2
    addi    a10, a4, 3; addi a11, sp, 32; movi a12, 6; call8 comp_memcpy
    l8ui    a8, a3, PKT_OFF_HEADER; extui a8, a8, 0, 2
    movi    a9, 1; movi a10, OUT_PATH_UNKNOWN; bltu a9, a8, 3f; l8ui a10, a3, PKT_OFF_PATH_LEN
3:  s8i     a10, a4, 9
    addi    a10, a4, 10; addi a11, sp, 64; movi a12, 4; call8 comp_memcpy
    addi    a10, a4, 14; addi a11, sp, 69; addi a12, a7, 3; call8 comp_memcpy
    movi    a8, mc_mcrs_push_peer_data; bnez a8, 4f
    movi    a8, mc_mcrs_queue_peer_data; beqz a8, .Lrx_pd_ack
4:  mov     a10, a4; addi a11, a7, 17; callx8 a8

.Lrx_pd_ack:
    XLEA    a10, sp, 504; call8 mc_sha256_init
    XLEA    a10, sp, 504; addi a11, sp, 64; addi a12, a7, 8; call8 mc_sha256_update
    XLEA    a10, sp, 504; XLEA a11, sp, 484; movi a12, 1; call8 mc_sha256_update
    XLEA    a10, sp, 504; addi a11, sp, 32; movi a12, 32; call8 mc_sha256_update
    XLEA    a10, sp, 504; XLEA a11, sp, 248; call8 mc_sha256_final
    mov     a10, sp; movi a11, MC_PT_ACK; XLEA a12, sp, 248; movi a13, 4
    call8   rx_build_return_pkt

    XLEA    a8, sp, 432; l32i a8, a8, 0; beqz a8, .Lrx_none
    movi    a9, COMP_FRAME_OUT;             s8i a9, a8, 0
    movi    a9, 2;                          s8i a9, a8, 1
    movi    a9, 0;                          s8i a9, a8, 2
    movi    a9, MCRS_PUSH_OPCODE;           s8i a9, a8, 3
    movi    a9, MCRS_SUB_PEER_DATA_WAITING; s8i a9, a8, 4
    movi    a2, 5
    retw.n

.Lrx_dm_sig:
    movi    a8, 9; blt a5, a8, .Lrx_none
    movi    a6, 9; j .Lrx_dm_fmt
.Lrx_dm_txt:
    movi    a6, 5
.Lrx_dm_fmt:
    XLEA    a4, sp, 248
    movi    a8, g_comp_app_ver; l32i a8, a8, 0
    movi    a9, 3; bltu a8, a9, 1f
    movi    a8, RESP_CODE_CONTACT_MSG_V3; s8i a8, a4, 0
    l8ui    a8, a3, PKT_OFF_SNR;          s8i a8, a4, 1
    movi    a8, 0; s8i a8, a4, 2; s8i a8, a4, 3; movi a7, 4; j 2f
1:  movi    a8, RESP_CODE_CONTACT_MSG_RX; s8i a8, a4, 0; movi a7, 1
2:  add     a10, a4, a7; addi a11, sp, 32; movi a12, 6; call8 comp_memcpy
    addi    a7, a7, 6
    l8ui    a8, a3, PKT_OFF_HEADER; extui a8, a8, 0, 2
    movi    a9, 1; movi a10, OUT_PATH_UNKNOWN; bltu a9, a8, 3f; l8ui a10, a3, PKT_OFF_PATH_LEN
3:  add     a8, a4, a7; s8i a10, a8, 0
    XLEA    a9, sp, 480; l32i a9, a9, 0; s8i a9, a8, 1
    addi    a7, a7, 2
    add     a10, a4, a7; addi a11, sp, 64; movi a12, 4; call8 comp_memcpy
    addi    a7, a7, 4
    movi    a8, 9; bne a6, a8, 4f
    add     a10, a4, a7; addi a11, sp, 69; movi a12, 4; call8 comp_memcpy
    addi    a7, a7, 4
4:  mov     a8, a6
5:  bgeu    a8, a5, 6f
    movi    a9, COMP_MAX_FRAME_SIZE; bgeu a7, a9, 6f
    addi    a9, sp, 64; add a9, a9, a8; l8ui a9, a9, 0; beqz a9, 6f
    add     a10, a4, a7; s8i a9, a10, 0
    addi    a7, a7, 1; addi a8, a8, 1; j 5b
6:  XLEA    a9, sp, 604; s32i a8, a9, 0     /* text_end */
    mov     a10, a4; mov a11, a7; call8 mc_companion_push_msg

    /* CLI_DATA(1) reactions & CLI_COMMAND(3): NO auto-ACK and NO UI msg ring! */
    XLEA    a9, sp, 480; l32i a8, a9, 0
    beqz    a8, .Lrx_dm_ui
    movi    a9, MC_TXT_TYPE_SIGNED_PLAIN; beq a8, a9, .Lrx_dm_ui
    j       .Lrx_emit_msg_waiting

.Lrx_dm_ui:
    XLEA    a9, sp, 472; l32i a8, a9, 0
    beqz    a8, 1f
    XLEA    a10, a8, 135; l32i a11, a2, NODE_OFF_RTC_SEC; call8 comp_write_u32_le
1:  l32i    a10, a2, NODE_OFF_RTC_SEC
    bnez    a10, 2f; XLEA a9, sp, 476; l32i a10, a9, 0
2:  XLEA    a11, sp, 440
    addi    a12, sp, 64; add a12, a12, a6
    XLEA    a9, sp, 604; l32i a8, a9, 0
    sub     a13, a8, a6
    call8   mc_companion_record_ui_msg

    XLEA    a10, sp, 504; call8 mc_sha256_init
    XLEA    a9, sp, 604; l32i a12, a9, 0
    XLEA    a10, sp, 504; addi a11, sp, 64; call8 mc_sha256_update
    XLEA    a9, sp, 480; l32i a8, a9, 0
    movi    a9, MC_TXT_TYPE_SIGNED_PLAIN
    addi    a11, sp, 32; bne a8, a9, 3f; addi a11, a2, NODE_OFF_PUB_KEY
3:  XLEA    a10, sp, 504; movi a12, 32; call8 mc_sha256_update
    XLEA    a10, sp, 504; XLEA a11, sp, 248; call8 mc_sha256_final
    mov     a10, sp; movi a11, MC_PT_ACK; XLEA a12, sp, 248; movi a13, 4
    call8   rx_build_return_pkt
    j       .Lrx_emit_msg_waiting

/* --- ADVERT (0x04) --- */
.Lrx_advert:
    mov     a10, a3; call8 mc_advert_verify_packet
    beqz    a10, .Lrx_none
    mov     a10, a2; mov a11, a3; movi a12, 0; call8 mc_companion_upsert_advert
    mov     a5, a10
    XLEA    a8, sp, 432; l32i a6, a8, 0
    beqz    a6, .Lrx_none
    beqz    a5, .Lrx_adv_full
    movi    a8, 3; beq a5, a8, .Lrx_adv_new
    movi    a8, COMP_FRAME_OUT;   s8i a8, a6, 0
    movi    a8, 33;               s8i a8, a6, 1
    movi    a8, 0;                s8i a8, a6, 2
    movi    a8, PUSH_CODE_ADVERT; s8i a8, a6, 3
    addi    a10, a6, 4; addi a11, a3, PKT_OFF_PAYLOAD; movi a12, 32; call8 comp_memcpy
    movi    a2, 36; retw.n
.Lrx_adv_full:
    movi    a8, COMP_FRAME_OUT;          s8i a8, a6, 0
    movi    a8, 1;                       s8i a8, a6, 1
    movi    a8, 0;                       s8i a8, a6, 2
    movi    a8, PUSH_CODE_CONTACTS_FULL; s8i a8, a6, 3
    movi    a2, 4; retw.n
.Lrx_adv_new:
    movi    a10, 0; XLEA a11, sp, 248; movi a12, 148; s32i a10, a11, 0
    addi    a10, sp, 64; movi a11, 152; call8 comp_memzero
    addi    a10, sp, 64; addi a11, a3, PKT_OFF_PAYLOAD; movi a12, 32; call8 comp_memcpy
    movi    a8, OUT_PATH_UNKNOWN; s8i a8, sp, (64 + 66)
    l8ui    a8, a3, PKT_OFF_HEADER; extui a8, a8, 0, 2
    movi    a9, 1; bltu a9, a8, 1f
    l8ui    a8, a3, PKT_OFF_PATH_LEN; s8i a8, sp, (64 + 66)
    XLEA    a10, sp, (64 + 67); addi a11, a3, PKT_OFF_PATH; movi a12, 64; call8 comp_memcpy
1:  movi    a8, COMP_FRAME_OUT;       s8i a8, a6, 0
    movi    a8, 148;                  s8i a8, a6, 1
    movi    a8, 0;                    s8i a8, a6, 2
    movi    a8, PUSH_CODE_NEW_ADVERT; s8i a8, a6, 3
    addi    a10, sp, 64; addi a11, a6, 4; call8 comp_pack_contact147
    movi    a2, 151; retw.n

/* --- ACK (0x03) --- */
.Lrx_ack:
    l16ui   a8, a3, PKT_OFF_PAYLOAD_LEN
    movi    a9, 4; bltu a8, a9, .Lrx_none
    addi    a10, a3, PKT_OFF_PAYLOAD; call8 comp_read_u32_le
    mov     a5, a10
.Lrx_ack_val:
    movi    a8, mc_ack_table_match; beqz a8, .Lrx_none
    movi    a10, 0
    mov     a11, a5
    XLEA    a12, sp, 476            /* out_sent_ms */
    addi    a13, sp, 32             /* out_pfx6 */
    callx8  a8
    beqz    a10, .Lrx_none

    movi    a8, mc_flood_guard_check; beqz a8, 1f
    movi    a10, g_comp_fg_state; movi a11, 2; addi a12, sp, 32
    l32i    a13, a2, NODE_OFF_UPTIME_MS; movi a14, 0; movi a15, 0
    callx8  a8
1:  XLEA    a8, sp, 432; l32i a6, a8, 0; beqz a6, .Lrx_none
    movi    a8, COMP_FRAME_OUT;           s8i a8, a6, 0
    movi    a8, 9;                        s8i a8, a6, 1
    movi    a8, 0;                        s8i a8, a6, 2
    movi    a8, PUSH_CODE_SEND_CONFIRMED; s8i a8, a6, 3
    addi    a10, a6, 4; mov a11, a5; call8 comp_write_u32_le
    l32i    a11, a2, NODE_OFF_UPTIME_MS; XLEA a8, sp, 476; l32i a8, a8, 0; sub a11, a11, a8
    addi    a10, a6, 8; call8 comp_write_u32_le
    movi    a2, 12; retw.n

/* --- REQ (0x00) --- */
.Lrx_req:
    mov     a10, a2; mov a11, a3; mov a12, sp; addi a13, sp, 32; addi a14, sp, 64; XLEA a15, sp, 440
    call8   rx_decrypt_from_peer
    movi    a8, 5; blt a10, a8, .Lrx_none
    XLEA    a10, sp, 248; movi a11, 64; call8 comp_memzero
    XLEA    a5, sp, 248
    addi    a10, a5, 0; addi a11, sp, 64; movi a12, 4; call8 comp_memcpy
    l8ui    a8, sp, 68
    movi    a9, REQ_TYPE_GET_STATUS;    beq a8, a9, .Lrx_req_st
    movi    a9, REQ_TYPE_GET_TELEMETRY; beq a8, a9, .Lrx_req_tl
    movi    a9, REQ_TYPE_KEEP_ALIVE;    beq a8, a9, .Lrx_req_ka
    j       .Lrx_none
.Lrx_req_st:
    l16ui   a8, a2, NODE_OFF_BATT_MV; s8i a8, a5, 4; extui a9, a8, 8, 8; s8i a9, a5, 5
    addi    a10, a5, 12; l32i a11, a2, NODE_OFF_RX_COUNT; call8 comp_write_u32_le
    addi    a10, a5, 16; l32i a11, a2, NODE_OFF_TX_COUNT; call8 comp_write_u32_le
    movi    a13, 56; j .Lrx_req_send
.Lrx_req_tl:
    movi    a8, 1; s8i a8, a5, 4; movi a8, LPP_VOLTAGE; s8i a8, a5, 5
    l16ui   a10, a2, NODE_OFF_BATT_MV; addi a10, a10, 5; movi a11, 10; call8 xt_udiv32
    extui   a8, a10, 8, 8; s8i a8, a5, 6; s8i a10, a5, 7
    movi    a13, 8; j .Lrx_req_send
.Lrx_req_ka:
    movi    a13, 4
.Lrx_req_send:
    mov     a10, sp; movi a11, MC_PT_RESPONSE; mov a12, a5
    call8   rx_build_return_pkt
    j       .Lrx_none

/* --- RESPONSE (0x01) --- */
.Lrx_response:
    mov     a10, a2; mov a11, a3
    call8   mc_companion_ota_check_rx
    bnez    a10, .Lrx_none
    mov     a10, a2; mov a11, a3; mov a12, sp; addi a13, sp, 32; addi a14, sp, 64; XLEA a15, sp, 440
    call8   rx_decrypt_from_peer
    movi    a8, 4; blt a10, a8, .Lrx_none
    mov     a5, a10                 /* resp_len */
    addi    a6, sp, 64              /* resp_ptr */
.Lrx_rsp_body:
    XLEA    a8, sp, 432; l32i a4, a8, 0; beqz a4, .Lrx_none
    mov     a10, a6; call8 comp_read_u32_le
    mov     a7, a10                 /* tag */

    movi    a8, g_comp_pending_login_ok; l32i a9, a8, 0; beqz a9, .Lrx_rsp_st
    s32i    a8, sp, 608
    movi    a10, g_comp_pending_login; addi a11, sp, 32; movi a12, 6; call8 comp_memeq
    beqz    a10, .Lrx_rsp_st
    l32i    a8, sp, 608; movi a9, 0; s32i a9, a8, 0
    movi    a8, 6; bltu a5, a8, 1f
    l8ui    a8, a6, 4; movi a9, 'O'; bne a8, a9, 1f
    l8ui    a8, a6, 5; movi a9, 'K'; bne a8, a9, 1f
    mov     a10, sp; call8 rx_record_conn
    movi    a8, COMP_FRAME_OUT;          s8i a8, a4, 0
    movi    a8, 8;                       s8i a8, a4, 1
    movi    a8, 0;                       s8i a8, a4, 2
    movi    a8, PUSH_CODE_LOGIN_SUCCESS; s8i a8, a4, 3
    s8i     a8, a4, 4; movi a8, 0; s8i a8, a4, 4
    addi    a10, a4, 5; addi a11, sp, 32; movi a12, 6; call8 comp_memcpy
    movi    a2, 11; retw.n
1:  movi    a8, 5; bltu a5, a8, .Lrx_rsp_lfail
    l8ui    a8, a6, 4; bnez a8, .Lrx_rsp_lfail
    mov     a10, sp; call8 rx_record_conn
    movi    a8, COMP_FRAME_OUT;          s8i a8, a4, 0
    movi    a8, 14;                      s8i a8, a4, 1
    movi    a8, 0;                       s8i a8, a4, 2
    movi    a8, PUSH_CODE_LOGIN_SUCCESS; s8i a8, a4, 3
    movi    a8, 0; movi a9, 7; bltu a5, a9, 11f; l8ui a8, a6, 6
11: s8i     a8, a4, 4
    addi    a10, a4, 5; addi a11, sp, 32; movi a12, 6; call8 comp_memcpy
    addi    a10, a4, 11; mov a11, a7; call8 comp_write_u32_le
    movi    a8, 0; movi a9, 8;  bltu a5, a9, 12f; l8ui a8, a6, 7
12: s8i     a8, a4, 15
    movi    a8, 0; movi a9, 13; bltu a5, a9, 13f; l8ui a8, a6, 12
13: s8i     a8, a4, 16
    movi    a2, 17; retw.n
.Lrx_rsp_lfail:
    movi    a8, COMP_FRAME_OUT;       s8i a8, a4, 0
    movi    a8, 8;                    s8i a8, a4, 1
    movi    a8, 0;                    s8i a8, a4, 2
    movi    a8, PUSH_CODE_LOGIN_FAIL; s8i a8, a4, 3
    s8i     a8, a4, 4; movi a8, 0; s8i a8, a4, 4
    addi    a10, a4, 5; addi a11, sp, 32; movi a12, 6; call8 comp_memcpy
    movi    a2, 11; retw.n

.Lrx_rsp_st:
    movi    a8, 5; bltu a5, a8, .Lrx_rsp_bin
    movi    a8, g_comp_pending_status; l32i a9, a8, 0
    beqz    a9, .Lrx_rsp_tl
    /* Match sender tag at a7 (or at a6+4) */
    beq     a9, a7, 1f
    addi    a10, a6, 4; call8 comp_read_u32_le
    movi    a8, g_comp_pending_status; l32i a9, a8, 0
    bne     a9, a10, .Lrx_rsp_tl
1:  movi    a9, 0; s32i a9, a8, 0
    movi    a9, PUSH_CODE_STATUS_RESPONSE; j .Lrx_rsp_pfx6
.Lrx_rsp_tl:
    movi    a8, g_comp_pending_telem; l32i a9, a8, 0
    beqz    a9, .Lrx_rsp_rq; bne a9, a7, .Lrx_rsp_rq
    movi    a9, 0; s32i a9, a8, 0
    movi    a9, PUSH_CODE_TELEMETRY_RESPONSE
.Lrx_rsp_pfx6:
    addi    a8, a5, -4
    movi    a10, 168; bgeu a10, a8, 1f; mov a8, a10
1:  addi    a10, a8, 8
    movi    a11, COMP_FRAME_OUT; s8i a11, a4, 0
    s8i     a10, a4, 1; movi a11, 0; s8i a11, a4, 2; s8i a9, a4, 3; s8i a11, a4, 4
    XLEA    a9, sp, 604; s32i a8, a9, 0
    addi    a10, a4, 5; addi a11, sp, 32; movi a12, 6; call8 comp_memcpy
    XLEA    a9, sp, 604; l32i a12, a9, 0
    addi    a10, a4, 11; addi a11, a6, 4; call8 comp_memcpy
    XLEA    a9, sp, 604; l32i a8, a9, 0; addi a2, a8, 11
    retw.n
.Lrx_rsp_rq:
    movi    a8, g_comp_pending_req; l32i a9, a8, 0; bne a9, a7, .Lrx_rsp_bin
    movi    a9, 0; s32i a9, a8, 0
.Lrx_rsp_bin:
    movi    a8, 174; bgeu a8, a5, 1f; mov a5, a8
1:  addi    a8, a5, 2
    movi    a9, COMP_FRAME_OUT;            s8i a9, a4, 0
    s8i     a8, a4, 1; movi a9, 0;         s8i a9, a4, 2
    movi    a9, PUSH_CODE_BINARY_RESPONSE; s8i a9, a4, 3
    s8i     a9, a4, 4; movi a9, 0;         s8i a9, a4, 4
    addi    a10, a4, 5; mov a11, a6; mov a12, a5; call8 comp_memcpy
    addi    a2, a5, 5; retw.n

/* --- PATH (0x08) --- */
.Lrx_path:
    mov     a10, a2; mov a11, a3; mov a12, sp; addi a13, sp, 32; addi a14, sp, 64; XLEA a15, sp, 440
    call8   rx_decrypt_from_peer
    movi    a8, 2; blt a10, a8, .Lrx_none
    mov     a5, a10                 /* dec_len */
    l8ui    a6, sp, 64              /* ret_plen */
    extui   a8, a6, 6, 2; movi a9, 3; beq a8, a9, .Lrx_none
    addi    a8, a8, 1; extui a9, a6, 0, 6; mull a7, a8, a9 /* path_bytes */
    movi    a8, 64; bltu a8, a7, .Lrx_none
    addi    a8, a7, 2; bltu a5, a8, .Lrx_none

    XLEA    a8, sp, 472; l32i a8, a8, 0
    beqz    a8, 1f
    s8i     a6, a8, 66
    XLEA    a9, sp, 604; s32i a8, a9, 0
    addi    a10, a8, 67; movi a11, 64; call8 comp_memzero
    XLEA    a9, sp, 604; l32i a8, a9, 0
    addi    a10, a8, 67; addi a11, sp, 65; mov a12, a7; call8 comp_memcpy
1:  addi    a8, sp, 65; add a8, a8, a7
    l8ui    a9, a8, 0               /* extra_type */
    addi    a6, a8, 1               /* extra_ptr */
    sub     a5, a5, a7; addi a5, a5, -2 /* extra_len */

    movi    a8, MC_PT_ACK; bne a9, a8, 2f
    movi    a8, 4; bltu a5, a8, .Lrx_path_upd
    mov     a10, a6; call8 comp_read_u32_le
    mov     a5, a10; j .Lrx_ack_val
2:  movi    a8, MC_PT_RESPONSE; bne a9, a8, .Lrx_path_upd
    movi    a8, 4; bltu a5, a8, .Lrx_path_upd
    movi    a8, g_comp_pending_disc; l32i a9, a8, 0; beqz a9, .Lrx_rsp_body
    mov     a10, a6; call8 comp_read_u32_le
    movi    a8, g_comp_pending_disc; l32i a9, a8, 0; bne a9, a10, .Lrx_rsp_body
    movi    a9, 0; s32i a9, a8, 0
    XLEA    a8, sp, 432; l32i a4, a8, 0; beqz a4, .Lrx_none
    l8ui    a8, sp, 64              /* ret_plen */
    l8ui    a9, a3, PKT_OFF_PATH_LEN
    extui   a10, a9, 6, 2; movi a11, 3; bne a10, a11, 21f; movi a9, 0; movi a10, 0
21: addi    a10, a10, 1; extui a11, a9, 0, 6; mull a10, a10, a11 /* in_bytes */
    movi    a11, 64; bgeu a11, a10, 22f; mov a10, a11
22: add     a11, a7, a10; addi a11, a11, 10
    movi    a12, COMP_FRAME_OUT;             s8i a12, a4, 0
    s8i     a11, a4, 1; movi a12, 0;         s8i a12, a4, 2
    movi    a12, PUSH_CODE_PATH_DISCOVERY_RESP; s8i a12, a4, 3
    s8i     a12, a4, 4; movi a12, 0;         s8i a12, a4, 4
    XLEA    a12, sp, 604; s32i a8, a12, 0; s32i a9, a12, 4; s32i a10, a12, 8
    addi    a10, a4, 5; addi a11, sp, 32; movi a12, 6; call8 comp_memcpy
    XLEA    a12, sp, 604; l32i a8, a12, 0
    s8i     a8, a4, 11
    addi    a10, a4, 12; addi a11, sp, 65; mov a12, a7; call8 comp_memcpy
    XLEA    a12, sp, 604; l32i a9, a12, 4; l32i a10, a12, 8
    addi    a8, a7, 12; add a11, a4, a8; s8i a9, a11, 0
    addi    a8, a8, 1
    s32i    a8, a12, 12
    mov     a12, a10; add a10, a4, a8; addi a11, a3, PKT_OFF_PATH; call8 comp_memcpy
    XLEA    a12, sp, 604; l32i a8, a12, 12; l32i a10, a12, 8
    add     a2, a8, a10; retw.n

.Lrx_path_upd:
    XLEA    a8, sp, 432; l32i a4, a8, 0; beqz a4, .Lrx_none
    movi    a8, COMP_FRAME_OUT;         s8i a8, a4, 0
    movi    a8, 33;                     s8i a8, a4, 1
    movi    a8, 0;                      s8i a8, a4, 2
    movi    a8, PUSH_CODE_PATH_UPDATED; s8i a8, a4, 3
    addi    a10, a4, 4; addi a11, sp, 32; movi a12, 32; call8 comp_memcpy
    movi    a2, 36; retw.n

/* --- TRACE (0x09) -> PUSH_CODE_TRACE_DATA (0x89) --- */
.Lrx_trace:
    XLEA    a8, sp, 432; l32i a4, a8, 0; beqz a4, .Lrx_none
    l16ui   a5, a3, PKT_OFF_PAYLOAD_LEN
    movi    a8, 9; bltu a5, a8, .Lrx_none
    l8ui    a6, a3, PKT_OFF_PATH_LEN; movi a8, 64; bgeu a8, a6, 1f; mov a6, a8
1:  addi    a7, a5, -9; add a7, a7, a6; movi a8, 120; bgeu a8, a7, 2f; mov a7, a8
2:  addi    a8, a7, 12
    movi    a9, COMP_FRAME_OUT;       s8i a9, a4, 0
    s8i     a8, a4, 1; movi a9, 0;    s8i a9, a4, 2
    movi    a9, PUSH_CODE_TRACE_DATA; s8i a9, a4, 3
    s8i     a9, a4, 4; movi a9, 0;    s8i a9, a4, 4
    s8i     a6, a4, 5
    l8ui    a8, a3, (PKT_OFF_PAYLOAD + 8); s8i a8, a4, 6
    addi    a10, a4, 7; addi a11, a3, PKT_OFF_PAYLOAD; movi a12, 8; call8 comp_memcpy
    addi    a10, a4, 15; addi a11, a3, (PKT_OFF_PAYLOAD + 9); sub a12, a7, a6; call8 comp_memcpy
    addi    a8, a7, 15; sub a8, a8, a6
    XLEA    a9, sp, 604; s32i a8, a9, 0
    add     a10, a4, a8; addi a11, a3, PKT_OFF_PATH; mov a12, a6; call8 comp_memcpy
    XLEA    a9, sp, 604; l32i a8, a9, 0; add a8, a8, a6
    l8ui    a9, a3, PKT_OFF_SNR; add a10, a4, a8; s8i a9, a10, 0
    addi    a2, a8, 1; retw.n

/* --- CONTROL (0x0B) -> PUSH_CODE_CONTROL_DATA (0x8E) --- */
.Lrx_control:
    XLEA    a8, sp, 432; l32i a4, a8, 0; beqz a4, .Lrx_none
    l16ui   a5, a3, PKT_OFF_PAYLOAD_LEN; beqz a5, .Lrx_none
    l8ui    a8, a3, PKT_OFF_PAYLOAD; movi a9, 0x80; bltu a8, a9, .Lrx_none
    movi    a8, 172; bgeu a8, a5, 1f; mov a5, a8
1:  addi    a8, a5, 4
    movi    a9, COMP_FRAME_OUT;         s8i a9, a4, 0
    s8i     a8, a4, 1; movi a9, 0;      s8i a9, a4, 2
    movi    a9, PUSH_CODE_CONTROL_DATA; s8i a9, a4, 3
    l8ui    a9, a3, PKT_OFF_SNR;        s8i a9, a4, 4
    l8ui    a9, a3, PKT_OFF_RSSI; neg a9, a9; s8i a9, a4, 5
    l8ui    a9, a3, PKT_OFF_PATH_LEN;   s8i a9, a4, 6
    addi    a10, a4, 7; addi a11, a3, PKT_OFF_PAYLOAD; mov a12, a5; call8 comp_memcpy
    addi    a2, a5, 7; retw.n

/* --- RAW_CUSTOM (0x0F) -> PUSH_CODE_RAW_DATA (0x84) --- */
.Lrx_raw_custom:
    XLEA    a8, sp, 432; l32i a4, a8, 0; beqz a4, .Lrx_none
    l16ui   a5, a3, PKT_OFF_PAYLOAD_LEN; beqz a5, .Lrx_none
    movi    a8, 172; bgeu a8, a5, 1f; mov a5, a8
1:  addi    a8, a5, 4
    movi    a9, COMP_FRAME_OUT;     s8i a9, a4, 0
    s8i     a8, a4, 1; movi a9, 0;  s8i a9, a4, 2
    movi    a9, PUSH_CODE_RAW_DATA; s8i a9, a4, 3
    l8ui    a9, a3, PKT_OFF_SNR;    s8i a9, a4, 4
    l8ui    a9, a3, PKT_OFF_RSSI; neg a9, a9; s8i a9, a4, 5
    movi    a9, 0xFF;               s8i a9, a4, 6
    addi    a10, a4, 7; addi a11, a3, PKT_OFF_PAYLOAD; mov a12, a5; call8 comp_memcpy
    addi    a2, a5, 7; retw.n

.Lrx_emit_msg_waiting:
    XLEA    a8, sp, 432; l32i a4, a8, 0; beqz a4, .Lrx_none
    movi    a8, COMP_FRAME_OUT;        s8i a8, a4, 0
    movi    a8, 1;                     s8i a8, a4, 1
    movi    a8, 0;                     s8i a8, a4, 2
    movi    a8, PUSH_CODE_MSG_WAITING; s8i a8, a4, 3
    movi    a2, 4
    retw.n

.Lrx_none:
    movi    a2, 0
    retw.n
    .size mc_companion_rx_packet, .-mc_companion_rx_packet

/* ============================================================================
 * Companion MCRS/MCLG Flash Loader (ESP32-S3)
 * ============================================================================ */
    .align 4
    .type cpk_match_pfx, @function
cpk_match_pfx:
    entry   sp, 16
1:  l8ui    a8, a3, 0; beqz a8, 2f
    l8ui    a9, a2, 0; bne a8, a9, 3f
    addi    a3, a3, 1; addi a2, a2, 1; j 1b
2:  retw.n
3:  movi    a2, 0; retw.n
    .size cpk_match_pfx, .-cpk_match_pfx

    .align 4
    .type cpk_parse_scaled, @function
cpk_parse_scaled:
    entry   sp, 32
    mov     a4, a2; mov a5, a3; movi a6, 0; movi a7, 10
1:  l8ui    a8, a4, 0; addi a9, a8, -'0'; bgeu a9, a7, 2f
    mull    a6, a6, a7; add a6, a6, a9; addi a4, a4, 1; j 1b
2:  mull    a6, a6, a5; movi a9, '.'; bne a8, a9, 4f; addi a4, a4, 1
3:  mov     a10, a5; movi a11, 10; call8 xt_udiv32; mov a5, a10; beqz a5, 4f
    l8ui    a8, a4, 0; addi a4, a4, 1; addi a9, a8, -'0'; bgeu a9, a7, 4f
    mull    a9, a9, a5; add a6, a6, a9; j 3b
4:  mov     a2, a6; retw.n
    .size cpk_parse_scaled, .-cpk_parse_scaled

    .align 4
    .type cpk_parse_i32, @function
cpk_parse_i32:
    entry   sp, 16
    mov     a3, a2; movi a2, 0; movi a4, 0; movi a5, 10
    l8ui    a8, a3, 0; movi a9, '-'; bne a8, a9, 1f; movi a4, 1; addi a3, a3, 1
1:  l8ui    a8, a3, 0; addi a3, a3, 1; addi a9, a8, -'0'; bgeu a9, a5, 2f
    mull    a2, a2, a5; add a2, a2, a9; j 1b
2:  beqz    a4, 3f; neg a2, a2
3:  retw.n
    .size cpk_parse_i32, .-cpk_parse_i32

    .align 4
    .type cpk_hex_nib, @function
cpk_hex_nib:
    entry   sp, 16
    addi    a8, a2, -'0'; movi a9, 10; bltu a8, a9, 1f
    movi    a9, 0x20; or a2, a2, a9
    addi    a8, a2, -'a'; movi a9, 6; bgeu a8, a9, 2f; addi a8, a8, 10
1:  mov     a2, a8; retw.n
2:  movi    a2, -1; retw.n
    .size cpk_hex_nib, .-cpk_hex_nib

    .align 4
    .type cpk_parse_fps, @function
cpk_parse_fps:
    entry   sp, 32
    mov     a4, a2; mov a5, a3; movi a6, 0
1:  movi    a8, 4; bgeu a6, a8, 5f; movi a7, 0
2:  movi    a8, 32; bgeu a7, a8, 4f
    l8ui    a10, a4, 0; call8 cpk_hex_nib; bltz a10, 5f; slli a8, a10, 4; s32i a8, sp, 0
    l8ui    a10, a4, 1; call8 cpk_hex_nib; bltz a10, 5f; l32i a8, sp, 0; or a8, a8, a10
    add     a9, a5, a7; s8i a8, a9, 0; addi a4, a4, 2; addi a7, a7, 1; j 2b
4:  addi    a5, a5, 32; addi a6, a6, 1
    l8ui    a8, a4, 0; movi a9, ','; bne a8, a9, 5f; addi a4, a4, 1; j 1b
5:  mov     a2, a6; retw.n
    .size cpk_parse_fps, .-cpk_parse_fps

    .align 4
    .global mc_companion_load_mcrs_flash
    .type mc_companion_load_mcrs_flash, @function
mc_companion_load_mcrs_flash:
    entry   sp, 64
    movi    a8, 0; s32i a8, sp, 0
    movi    a8, g_comp_ota_policy
    movi    a9, g_comp_ota_roots;  s32i a9, a8, 0
    movi    a9, 0;                 s32i a9, a8, 4
    movi    a9, g_comp_ota_owners; s32i a9, a8, 8
    movi    a9, 0;                 s32i a9, a8, 12
    s32i    a9, a8, 16
    movi    a9, MCRS_ROLE_COMPANION; s8i a9, a8, 17
    movi    a9, 0;                 s32i a9, a8, 20

    call8   mc_companion_init_channels

    movi    a8, mc_storage_load_pair_safe
    beqz    a8, .Lxcm_done

    mov     a10, a3; mov a11, a4; movi a9, 0x1000; add a12, a4, a9; mov a13, a6; movi a14, 128
    callx8  a8
    movi    a9, 96; bne a10, a9, .Lxcm_done
    mov     a10, a2; mov a11, a6; movi a12, 64; call8 comp_memcpy
    addi    a10, a2, NODE_OFF_PUB_KEY; addi a11, a6, 64; movi a12, 32; call8 comp_memcpy
    movi    a8, 1; s32i a8, sp, 0

    mov     a10, a3; movi a9, 0x6000; add a11, a4, a9; movi a9, 0x7000; add a12, a4, a9; mov a13, a6; movi a14, 32
    movi    a8, mc_storage_load_pair_safe; callx8 a8
    movi    a9, 4; blt a10, a9, .Lxcm_prefs
    mov     a7, a10
    mov     a10, a6; call8 comp_read_u32_le; s32i a10, sp, 4
    movi    a9, 8; bne a7, a9, .Lxcm_clk_set
    movi    a9, 0x6000; add a7, a4, a9
    l32i    a10, a3, 12; mov a11, a7; mov a12, a6; movi a13, 24; l32i a8, a3, 0; callx8 a8
    l32i    a8, a6, 0; movi a9, 0x5352434D; movi a14, 0; bne a8, a9, 1f; l32i a14, a6, 4
1:  s32i    a14, sp, 12
    l32i    a10, a3, 12; movi a9, 0x7000; add a11, a4, a9; mov a12, a6; movi a13, 24; l32i a8, a3, 0; callx8 a8
    l32i    a8, a6, 0; movi a9, 0x5352434D; bne a8, a9, .Lxcm_clk_rd
    l32i    a11, a6, 4; l32i a14, sp, 12; beqz a14, 2f
    sub     a12, a11, a14; bltz a12, .Lxcm_clk_rd; beqz a12, .Lxcm_clk_rd
2:  movi    a9, 0x7000; add a7, a4, a9
.Lxcm_clk_rd:
    l32i    a10, a3, 12; mov a11, a7; mov a12, a6; movi a13, 4096; l32i a8, a3, 0; callx8 a8
    beqz    a10, .Lxcm_clk_set
    movi    a8, 24; movi a9, 4096
.Lxcm_cj:
    bgeu    a8, a9, .Lxcm_clk_set
    add     a10, a6, a8; l32i a11, a10, 0; l32i a12, a10, 4; movi a13, -1
    bne     a11, a13, 1f; beq a12, a13, .Lxcm_clk_set
1:  xor     a14, a11, a13; bne a12, a14, 2f; s32i a11, sp, 4
2:  addi    a8, a8, 8; j .Lxcm_cj
.Lxcm_clk_set:
    l32i    a8, sp, 4; addi a8, a8, 1
    l32i    a9, a2, NODE_OFF_RTC_SEC; bgeu a9, a8, .Lxcm_prefs; s32i a8, a2, NODE_OFF_RTC_SEC

.Lxcm_prefs:
    mov     a10, a3; movi a9, 0x2000; add a11, a4, a9; movi a9, 0x3000; add a12, a4, a9; mov a13, a6; movi a14, 3072
    movi    a8, mc_storage_load_pair_safe; callx8 a8
    blti    a10, 1, .Lxcm_ch
    add     a8, a6, a10; movi a9, 0; s8i a9, a8, 0; s32i a6, sp, 4
.Lxcm_line:
    l32i    a7, sp, 4; l8ui a8, a7, 0; beqz a8, .Lxcm_ch
    movi    a9, '\r'; beq a8, a9, .Lxcm_sk1
    movi    a9, '\n'; beq a8, a9, .Lxcm_sk1
    mov     a9, a7
1:  l8ui    a8, a9, 0; beqz a8, 2f
    movi    a10, '\r'; beq a8, a10, 2f
    movi    a10, '\n'; beq a8, a10, 2f
    addi    a9, a9, 1; j 1b
2:  mov     a11, a9; beqz a8, 3f; movi a10, 0; s8i a10, a9, 0; addi a11, a9, 1
3:  s32i    a11, sp, 8
    mov a10, a7; movi a11, .Lcpk_name;      call8 cpk_match_pfx; bnez a10, .Lxcm_k_name
    mov a10, a7; movi a11, .Lcpk_freq;      call8 cpk_match_pfx; bnez a10, .Lxcm_k_freq
    mov a10, a7; movi a11, .Lcpk_bw;        call8 cpk_match_pfx; bnez a10, .Lxcm_k_bw
    mov a10, a7; movi a11, .Lcpk_sf;        call8 cpk_match_pfx; bnez a10, .Lxcm_k_sf
    mov a10, a7; movi a11, .Lcpk_cr;        call8 cpk_match_pfx; bnez a10, .Lxcm_k_cr
    mov a10, a7; movi a11, .Lcpk_tx;        call8 cpk_match_pfx; bnez a10, .Lxcm_k_tx
    mov a10, a7; movi a11, .Lcpk_rxgain;    call8 cpk_match_pfx; bnez a10, .Lxcm_k_rxgain
    mov a10, a7; movi a11, .Lcpk_ota_root;  call8 cpk_match_pfx; bnez a10, .Lxcm_k_root
    mov a10, a7; movi a11, .Lcpk_ota_owner; call8 cpk_match_pfx; bnez a10, .Lxcm_k_owner
    mov a10, a7; movi a11, .Lcpk_tz_off;    call8 cpk_match_pfx; bnez a10, .Lxcm_k_tz
    mov a10, a7; movi a11, .Lcpk_show_clk;  call8 cpk_match_pfx; bnez a10, .Lxcm_k_sclk
    mov a10, a7; movi a11, .Lcpk_time_sync; call8 cpk_match_pfx; bnez a10, .Lxcm_k_tsync
    mov a10, a7; movi a11, .Lcpk_time_key;  call8 cpk_match_pfx; bnez a10, .Lxcm_k_tkey
    j       .Lxcm_next
.Lxcm_k_name:
    l8ui    a8, a10, 0; beqz a8, .Lxcm_next
    addi    a11, a2, NODE_OFF_NAME; movi a12, 0
1:  movi    a13, 31; bgeu a12, a13, 2f; add a8, a10, a12; l8ui a8, a8, 0; beqz a8, 2f
    add     a9, a11, a12; s8i a8, a9, 0; addi a12, a12, 1; j 1b
2:  add     a9, a11, a12; movi a8, 0; s8i a8, a9, 0; j .Lxcm_next
.Lxcm_k_freq:
    movi    a11, 1000000; call8 cpk_parse_scaled
    movi    a8, 150000000; bltu a10, a8, .Lxcm_next
    movi    a8, 0x9502F900; bltu a8, a10, .Lxcm_next
    s32i    a10, a2, NODE_OFF_RADIO + RCFG_OFF_FREQ_HZ; j .Lxcm_next
.Lxcm_k_bw:
    movi    a11, 1000; call8 cpk_parse_scaled
    movi    a8, 7000; bltu a10, a8, .Lxcm_next
    movi    a8, 500000; bltu a8, a10, .Lxcm_next
    s32i    a10, a2, NODE_OFF_RADIO + RCFG_OFF_BW_HZ; j .Lxcm_next
.Lxcm_k_sf:
    movi    a11, 1; call8 cpk_parse_scaled
    movi    a8, 5; bltu a10, a8, .Lxcm_next
    movi    a8, 12; bltu a8, a10, .Lxcm_next
    s8i     a10, a2, NODE_OFF_RADIO + RCFG_OFF_SF
    movi    a8, 32; movi a9, 8; bgeu a9, a10, 1f; movi a8, 16
1:  s16i    a8, a2, NODE_OFF_RADIO + RCFG_OFF_PREAMBLE; j .Lxcm_next
.Lxcm_k_cr:
    movi    a11, 1; call8 cpk_parse_scaled
    movi    a8, 5; bltu a10, a8, .Lxcm_next
    movi    a8, 8; bltu a8, a10, .Lxcm_next
    s8i     a10, a2, NODE_OFF_RADIO + RCFG_OFF_CR; j .Lxcm_next
.Lxcm_k_tx:
    call8   cpk_parse_i32
    movi    a8, -9; blt a10, a8, .Lxcm_next
    movi    a8, 22; blt a8, a10, .Lxcm_next
    s8i     a10, a2, NODE_OFF_RADIO + RCFG_OFF_TX_POWER; j .Lxcm_next
.Lxcm_k_rxgain:
    movi    a11, 1; call8 cpk_parse_scaled
    l8ui    a8, a2, NODE_OFF_RADIO + RCFG_OFF_FLAGS; movi a9, -2; and a8, a8, a9
    beqz    a10, 1f; movi a9, 1; or a8, a8, a9
1:  s8i     a8, a2, NODE_OFF_RADIO + RCFG_OFF_FLAGS; j .Lxcm_next
.Lxcm_k_root:
    movi    a11, g_comp_ota_roots; call8 cpk_parse_fps
    movi    a8, g_comp_ota_policy; s32i a10, a8, 4; j .Lxcm_next
.Lxcm_k_owner:
    movi    a11, g_comp_ota_owners; call8 cpk_parse_fps
    movi    a8, g_comp_ota_policy; s32i a10, a8, 12; j .Lxcm_next
.Lxcm_k_tz:
    movi    a8, 0; l8ui a9, a10, 0
    movi    a11, '-'; bne a9, a11, 1f; movi a8, 1; addi a10, a10, 1; j 2f
1:  movi    a11, '+'; bne a9, a11, 2f; addi a10, a10, 1
2:  s32i    a8, sp, 12
    movi    a11, 3600; call8 cpk_parse_scaled
    movi    a8, 50400; bgeu a8, a10, 3f; mov a10, a8
3:  l32i    a8, sp, 12; beqz a8, 4f; neg a10, a10
4:  movi    a8, g_comp_tz_sec; s32i a10, a8, 0; j .Lxcm_next
.Lxcm_k_sclk:
    movi    a11, 1; call8 cpk_parse_scaled
    beqz    a10, 1f; movi a10, 1
1:  movi    a8, g_comp_ui_show_clock; s8i a10, a8, 0; j .Lxcm_next
.Lxcm_k_tsync:
    movi    a11, 1; call8 cpk_parse_scaled
    movi    a8, mc_timesync_set_mode; beqz a8, .Lxcm_next
    callx8  a8; j .Lxcm_next
.Lxcm_k_tkey:
    addi    a11, sp, 16; call8 cpk_parse_fps
    beqz    a10, .Lxcm_next
    movi    a8, mc_timesync_set_key; beqz a8, .Lxcm_next
    addi    a10, sp, 16; callx8 a8
.Lxcm_next:
    l32i    a9, sp, 8; s32i a9, sp, 4; j .Lxcm_line
.Lxcm_sk1:
    addi    a7, a7, 1; s32i a7, sp, 4; j .Lxcm_line

.Lxcm_ch:
    mov     a10, a3; movi a9, 0x4000; add a11, a4, a9; movi a9, 0x5000; add a12, a4, a9; mov a13, a6; movi a14, 3072
    movi    a8, mc_storage_load_pair_safe; callx8 a8
    movi    a9, 65; blt a10, a9, .Lxcm_layout
    s32i    a10, sp, 4; movi a7, 0
1:  l32i    a8, sp, 4; addi a9, a7, 65; bltu a8, a9, .Lxcm_layout
    add     a9, a6, a7; l8ui a10, a9, 0; addi a11, a9, 1; addi a12, a9, 33; movi a13, 32
    call8   mc_companion_set_channel
    addi    a7, a7, 65; j 1b

.Lxcm_layout:
    mov     a10, a3; movi a9, 0xA000; add a11, a4, a9; movi a9, 0xB000; add a12, a4, a9; mov a13, a6; movi a14, 32
    movi    a8, mc_storage_load_pair_safe; callx8 a8
    movi    a7, 0x28000
    movi    a9, 4; bne a10, a9, .Lxcm_mclg
    l32i    a8, a6, 0; movi a9, 0x676E6972; bne a8, a9, .Lxcm_mclg
    movi    a7, 0x14000
.Lxcm_mclg:
    bgeu    a7, a5, .Lxcm_done
    add     a7, a4, a7; add a8, a4, a5; s32i a8, sp, 12
    movi    a9, 0; s32i a9, sp, 16; s32i a9, sp, 20; s32i a9, sp, 24
.Lxcm_scan:
    l32i    a8, sp, 12; addi a9, a7, 16; bltu a8, a9, .Lxcm_lrecs
    l32i    a10, a3, 12; mov a11, a7; mov a12, a6; movi a13, 16; l32i a8, a3, 0; callx8 a8
    beqz    a10, .Lxcm_lrecs
    l32i    a8, a6, 0; movi a9, 0x474C434D; beq a8, a9, .Lxcm_hok
    srli    a7, a7, 12; addi a7, a7, 1; slli a7, a7, 12; j .Lxcm_scan
.Lxcm_hok:
    l32i    a9, a6, 4; l32i a10, a6, 8; addi a11, a7, 16; add a12, a11, a10
    l32i    a8, sp, 12; bltu a8, a12, .Lxcm_lrecs
    l32i    a13, sp, 16; beqz a13, 1f; sub a14, a9, a13; bltz a14, 2f; beqz a14, 2f
1:  s32i    a9, sp, 16; s32i a11, sp, 20; s32i a10, sp, 24
2:  addi    a10, a10, 19; movi a8, -4; and a10, a10, a8; add a7, a7, a10; j .Lxcm_scan

.Lxcm_lrecs:
    l32i    a7, sp, 20; l32i a8, sp, 24; s32i a8, sp, 12
    movi    a9, COMP_CONT_DISK_LEN; bltu a8, a9, .Lxcm_done
    movi    a4, 0
.Lxcm_clp:
    l32i    a8, sp, 12; movi a9, COMP_CONT_DISK_LEN; bltu a8, a9, .Lxcm_cset
    movi    a9, COMP_MAX_CONTACTS; bgeu a4, a9, .Lxcm_cset
    movi    a9, COMP_CONT_STRIDE; mull a9, a4, a9; movi a10, g_comp_contacts; add a12, a10, a9
    l32i    a10, a3, 12; mov a11, a7; movi a13, COMP_CONT_DISK_LEN; l32i a9, a3, 0; callx8 a9
    beqz    a10, .Lxcm_cset
    addi    a7, a7, COMP_CONT_DISK_LEN
    l32i    a8, sp, 12; movi a9, -COMP_CONT_DISK_LEN; add a8, a8, a9; s32i a8, sp, 12
    addi    a4, a4, 1; j .Lxcm_clp
.Lxcm_cset:
    movi    a8, g_comp_contact_cnt; s32i a4, a8, 0
.Lxcm_done:
    l32i    a2, sp, 0
    retw.n
    .size mc_companion_load_mcrs_flash, .-mc_companion_load_mcrs_flash

/* ============================================================================
 * Companion On-Device OTA Check Engine & Advert Feedback Timer (Xtensa LX7)
 * ============================================================================ */
    .align 4
    .global mc_companion_note_advert
    .type mc_companion_note_advert, @function
mc_companion_note_advert:
    entry   sp, 16
    movi    a8, g_ui_adv_feedback
    movi    a9, 1
    s8i     a9, a8, 0
    movi    a8, g_ota_chk_ctx
    s8i     a9, a8, 23
    movi    a10, 0
    beqz    a2, 1f
    l32i    a10, a2, NODE_OFF_UPTIME_MS
1:  s32i    a10, a8, 16
    movi    a8, g_comp_screen_dirty
    s8i     a9, a8, 0
    retw.n
    .size mc_companion_note_advert, .-mc_companion_note_advert

    .align 4
    .global mc_companion_ota_check_poll
    .type mc_companion_ota_check_poll, @function
mc_companion_ota_check_poll:
    entry   sp, 16
    beqz    a2, .Lxocp_ret0
    l32i    a3, a2, NODE_OFF_UPTIME_MS
    movi    a4, g_ota_chk_ctx
    movi    a2, 0

    movi    a5, g_ui_adv_feedback
    l8ui    a6, a5, 0
    bnez    a6, .Lxocp_adv_on
    movi    a6, 0
    s8i     a6, a4, 23
    j       .Lxocp_chk
.Lxocp_adv_on:
    l8ui    a6, a4, 23
    bnez    a6, 1f
    movi    a6, 1
    s8i     a6, a4, 23
    s32i    a3, a4, 16
    j       .Lxocp_chk
1:  l32i    a6, a4, 16
    sub     a6, a3, a6
    movi    a7, 625
    slli    a7, a7, 2               /* 2500 ms */
    bltu    a6, a7, .Lxocp_chk
    movi    a6, 0
    s8i     a6, a5, 0
    s8i     a6, a4, 23
    movi    a2, 1

.Lxocp_chk:
    l8ui    a5, a4, 20
    beqz    a5, .Lxocp_done
    l32i    a5, a4, 0
    sub     a5, a3, a5
    l32i    a6, a4, 4
    bltu    a5, a6, .Lxocp_done
    l8ui    a5, a4, 21
    movi    a6, 0
    s8i     a6, a4, 20
    movi    a6, g_ui_ota_chk
    s8i     a5, a6, 0
    movi    a2, 1

.Lxocp_done:
    beqz    a2, 2f
    movi    a5, g_comp_screen_dirty
    movi    a6, 1
    s8i     a6, a5, 0
2:  retw.n
.Lxocp_ret0:
    movi    a2, 0
    retw.n
    .size mc_companion_ota_check_poll, .-mc_companion_ota_check_poll

    .align 4
    .global mc_companion_ota_check_trigger
    .type mc_companion_ota_check_trigger, @function
mc_companion_ota_check_trigger:
    /* Stack 160B (16B aligned):
     *   sp+0..63    info_buf / sha_buf / pkt_hash
     *   sp+64..103  plain_buf[40]
     *   sp+104      ota_sess
     *   sp+108      out_pkt
     *   sp+112      best_nb
     *   sp+116      best_ct
     */
    entry   sp, 160
    beqz    a2, .Lxoct_ret0
    s32i    a3, sp, 104
    s32i    a4, sp, 108

    movi    a8, g_ui_ota_chk
    movi    a9, OTA_CHK_CHECKING
    s8i     a9, a8, 0
    movi    a8, g_comp_screen_dirty
    movi    a9, 1
    s8i     a9, a8, 0

    movi    a3, g_ota_chk_ctx
    movi    a8, g_comp_ota_policy
    l32i    a8, a8, 4
    bnez    a8, .Lxoct_scan_nb
    movi    a6, OTA_CHK_NO_ROOT
    j       .Lxoct_arm_local

.Lxoct_scan_nb:
    l32i    a4, a2, NODE_OFF_NEIGHBOR_COUNT
    movi    a8, NEIGHBOR_MAX
    bgeu    a8, a4, 1f
    mov     a4, a8
1:  movi    a8, 0
    s32i    a8, sp, 112             /* best_nb = NULL */
    s32i    a8, sp, 116             /* best_ct = NULL */
    movi    a5, -128                /* best_snr */
    movi    a6, NODE_OFF_NEIGHBORS
    add     a6, a2, a6              /* nb_ptr */
    movi    a7, 0                   /* nb_idx */

.Lxoct_nb_lp:
    bgeu    a7, a4, .Lxoct_nb_done
    l8ui    a8, a6, 38              /* hops */
    bnez    a8, .Lxoct_nb_nxt

    mov     a10, a6
    call8   comp_find_contact32     /* a10 = matched_ct or 0 */

    l8ui    a8, a6, 39
    extui   a8, a8, 0, 4
    movi    a9, MC_ADV_TYPE_REPEATER
    beq     a8, a9, .Lxoct_is_rptr
    beqz    a10, .Lxoct_nb_nxt
    l8ui    a8, a10, 64
    bne     a8, a9, .Lxoct_nb_nxt

.Lxoct_is_rptr:
    l8ui    a8, a6, 36
    slli    a8, a8, 24
    srai    a8, a8, 24              /* signed snr */
    l32i    a9, sp, 112
    beqz    a9, .Lxoct_nb_win
    bge     a5, a8, .Lxoct_nb_nxt   /* if best_snr >= snr -> skip */
.Lxoct_nb_win:
    mov     a5, a8
    s32i    a6, sp, 112
    s32i    a10, sp, 116

.Lxoct_nb_nxt:
    addi    a6, a6, NEIGHBOR_STRIDE
    addi    a7, a7, 1
    j       .Lxoct_nb_lp

.Lxoct_nb_done:
    l32i    a4, sp, 112             /* best_nb */
    beqz    a4, .Lxoct_no_rptr
    l32i    a5, sp, 108             /* out_pkt */
    beqz    a5, .Lxoct_no_rptr

    addi    a10, a2, NODE_OFF_PRV_KEY
    mov     a11, a4
    addi    a12, a3, 24
    call8   mc_ed25519_key_exchange
    beqz    a10, .Lxoct_no_rptr

    movi    a8, g_ui_ota_src
    beqz    a8, .Lxoct_src_done
    l32i    a9, sp, 116             /* best_ct */
    beqz    a9, .Lxoct_src_hex
    l8ui    a10, a9, 32
    beqz    a10, .Lxoct_src_hex
    addi    a9, a9, 32
    movi    a10, 0
    movi    a11, 23
2:  bgeu    a10, a11, 3f
    add     a12, a9, a10; l8ui a12, a12, 0
    beqz    a12, 3f
    add     a13, a8, a10; s8i a12, a13, 0
    addi    a10, a10, 1; j 2b
3:  add     a13, a8, a10; movi a12, 0; s8i a12, a13, 0
    j       .Lxoct_src_done

.Lxoct_src_hex:
    movi    a9, .Ls_hex_upper
    movi    a10, '#'; s8i a10, a8, 0
    l8ui    a11, a4, 0
    extui   a10, a11, 4, 4; add a10, a9, a10; l8ui a10, a10, 0; s8i a10, a8, 1
    extui   a10, a11, 0, 4; add a10, a9, a10; l8ui a10, a10, 0; s8i a10, a8, 2
    l8ui    a11, a4, 1
    extui   a10, a11, 4, 4; add a10, a9, a10; l8ui a10, a10, 0; s8i a10, a8, 3
    extui   a10, a11, 0, 4; add a10, a9, a10; l8ui a10, a10, 0; s8i a10, a8, 4
    movi    a10, 0; s8i a10, a8, 5

.Lxoct_src_done:
    addi    a10, sp, 64; movi a11, 40; call8 comp_memzero
    addi    a6, sp, 64              /* plain_buf */

    l32i    a8, a3, 12; addi a8, a8, 1; s32i a8, a3, 12
    s32i    a8, sp, 0
    l32i    a8, a2, NODE_OFF_UPTIME_MS; s32i a8, sp, 4
    addi    a10, sp, 8; addi a11, a2, NODE_OFF_PUB_KEY; movi a12, 32; call8 comp_memcpy
    mov     a10, sp; movi a11, 40; mov a12, sp
    call8   mc_sha256

    mov     a10, sp; call8 comp_read_u32_le
    bnez    a10, 4f; movi a10, 1
4:  s32i    a10, a3, 8              /* ctx.tag */
    mov     a11, a10; mov a10, a6; call8 comp_write_u32_le
    movi    a8, ANON_REQ_TYPE_FW_QUERY; s8i a8, a6, 4
    movi    a8, 0; s8i a8, a6, 5

    movi    a7, 160; slli a7, a7, 10 /* max_file = 163840 */
    l32i    a10, sp, 104            /* ota_sess */
    beqz    a10, .Lxoct_meta_fb
    movi    a8, mc_ota_handle_req
    beqz    a8, .Lxoct_meta_fb
    movi    a11, REQ_TYPE_OTA_INFO
    movi    a12, 0; movi a13, 0; mov a14, sp; movi a15, 64
    callx8  a8
    movi    a8, 26; bltu a10, a8, .Lxoct_meta_fb
    add     a9, sp, a10; addi a9, a9, -20
    l8ui    a8, a9, 12; s8i a8, a6, 6
    l8ui    a8, a9, 13; s8i a8, a6, 7
    addi    a10, a6, 8; addi a11, a9, 14; movi a12, 4; call8 comp_memcpy
    addi    a10, a6, 12; mov a11, a9; movi a12, 12; call8 comp_memcpy
    addi    a10, sp, 1; call8 comp_read_u32_le
    beqz    a10, .Lxoct_meta_done
    bgeu    a10, a7, .Lxoct_meta_done
    mov     a7, a10
    j       .Lxoct_meta_done

.Lxoct_meta_fb:
    l8ui    a8, a2, NODE_OFF_BOARD_ID
    movi    a9, 10; bgeu a9, a8, 5f; movi a8, 0
5:  movi    a9, .Lb_mcrs_board_map; add a9, a9, a8; l8ui a8, a9, 0
    s8i     a8, a6, 6
    movi    a8, MCRS_ROLE_COMPANION; s8i a8, a6, 7

.Lxoct_meta_done:
    movi    a8, g_comp_fw_chan; l8ui a8, a8, 0; extui a8, a8, 0, 1
    movi    a9, 0x80; or a8, a8, a9
    s8i     a8, a6, 24

    movi    a8, g_comp_ota_policy
    l32i    a9, a8, 12; beqz a9, .Lxoct_no_owner
    l32i    a11, a8, 8; beqz a11, .Lxoct_no_owner
    addi    a10, a6, 25; movi a12, 8; call8 comp_memcpy
.Lxoct_no_owner:
    addi    a10, a6, 33; mov a11, a7; call8 comp_write_u32_le

    movi    a8, 0; s32i a8, a5, 0; s32i a8, a5, 4; s32i a8, a5, 8
    addi    a10, a3, 24
    addi    a11, a5, (PKT_OFF_PAYLOAD + 33)
    mov     a12, a6
    movi    a13, 37
    call8   mc_encrypt_then_mac
    beqz    a10, .Lxoct_no_rptr

    addi    a10, a10, 33
    s16i    a10, a5, PKT_OFF_PAYLOAD_LEN
    movi    a8, ((MC_PT_ANON_REQ << 2) | MC_ROUTE_DIRECT)
    s8i     a8, a5, PKT_OFF_HEADER
    movi    a8, 0
    s8i     a8, a5, PKT_OFF_PATH_LEN

    l8ui    a8, a4, 0
    s8i     a8, a5, PKT_OFF_PAYLOAD
    s8i     a8, a3, 22              /* ctx.rptr_pub0 */
    addi    a10, a5, (PKT_OFF_PAYLOAD + 1)
    addi    a11, a2, NODE_OFF_PUB_KEY
    movi    a12, 32
    call8   comp_memcpy

    mov     a10, a5; mov a11, sp; call8 mc_packet_hash
    movi    a10, NODE_OFF_SEEN; add a10, a2, a10; mov a11, sp; call8 mc_seen_check_add
    l16ui   a8, a2, NODE_OFF_FLAGS
    movi    a9, NODE_FLAG_TX_PENDING
    or      a8, a8, a9
    s16i    a8, a2, NODE_OFF_FLAGS

    l32i    a8, a2, NODE_OFF_UPTIME_MS; s32i a8, a3, 0
    movi    a8, 1000; slli a8, a8, 3; s32i a8, a3, 4 /* 8000 ms */
    movi    a8, OTA_CHK_NO_REPLY; s8i a8, a3, 21
    movi    a8, 2; s8i a8, a3, 20
    movi    a2, 1
    retw.n

.Lxoct_no_rptr:
    movi    a6, OTA_CHK_NO_RPTR
.Lxoct_arm_local:
    movi    a8, g_ui_ota_src
    beqz    a8, 6f; movi a9, 0; s8i a9, a8, 0
6:  l32i    a8, a2, NODE_OFF_UPTIME_MS; s32i a8, a3, 0
    movi    a8, 600; s32i a8, a3, 4
    s8i     a6, a3, 21
    movi    a8, 1; s8i a8, a3, 20
.Lxoct_ret0:
    movi    a2, 0
    retw.n
    .size mc_companion_ota_check_trigger, .-mc_companion_ota_check_trigger

    .align 4
    .global mc_companion_ota_check_rx
    .type mc_companion_ota_check_rx, @function
mc_companion_ota_check_rx:
    entry   sp, 256
    beqz    a2, .Lxocr_ret0
    beqz    a3, .Lxocr_ret0
    movi    a4, g_ota_chk_ctx
    l8ui    a8, a4, 20
    movi    a9, 2
    bne     a8, a9, .Lxocr_ret0

    l8ui    a8, a3, PKT_OFF_HEADER
    extui   a8, a8, MC_PH_TYPE_SHIFT, 4
    movi    a9, MC_PT_RESPONSE
    bne     a8, a9, .Lxocr_ret0

    l16ui   a5, a3, PKT_OFF_PAYLOAD_LEN
    movi    a8, 20; bltu a5, a8, .Lxocr_ret0
    movi    a8, MC_MAX_PACKET_PAYLOAD; bltu a8, a5, .Lxocr_ret0

    l8ui    a8, a3, PKT_OFF_PAYLOAD
    l8ui    a9, a2, NODE_OFF_PUB_KEY
    bne     a8, a9, .Lxocr_ret0
    l8ui    a8, a3, (PKT_OFF_PAYLOAD + 1)
    l8ui    a9, a4, 22
    bne     a8, a9, .Lxocr_ret0

    addi    a10, a4, 24
    mov     a11, sp
    addi    a12, a3, (PKT_OFF_PAYLOAD + 2)
    addi    a13, a5, -2
    call8   mc_mac_then_decrypt
    movi    a8, 5; blt a10, a8, .Lxocr_ret0
    mov     a6, a10                 /* dec_len */

    mov     a10, sp; call8 comp_read_u32_le
    l32i    a8, a4, 8
    bne     a10, a8, .Lxocr_ret0

    movi    a8, 0; s8i a8, a4, 20

    l8ui    a8, sp, 4
    beqz    a8, .Lxocr_ready
    movi    a9, 1; beq a8, a9, .Lxocr_fetching
    movi    a9, 2; beq a8, a9, .Lxocr_uptodate
    movi    a9, 6; beq a8, a9, .Lxocr_toolarge
    movi    a7, OTA_CHK_UNAVAIL
    j       .Lxocr_commit

.Lxocr_fetching:
    movi    a7, OTA_CHK_FETCHING; j .Lxocr_commit
.Lxocr_uptodate:
    movi    a7, OTA_CHK_UP_TO_DATE; j .Lxocr_commit
.Lxocr_toolarge:
    movi    a7, OTA_CHK_TOO_LARGE; j .Lxocr_commit

.Lxocr_ready:
    movi    a8, 18; blt a6, a8, .Lxocr_unavail
    addi    a10, sp, 5; call8 comp_read_u32_le
    movi    a8, 160; slli a8, a8, 10
    bltu    a8, a10, .Lxocr_toolarge

    movi    a8, g_ui_ota_ver
    beqz    a8, .Lxocr_ready_ok
    l8ui    a12, sp, 17
    addi    a9, a6, -18
    bgeu    a9, a12, 1f; mov a12, a9
1:  movi    a9, 31; bgeu a9, a12, 2f; mov a12, a9
2:  s32i    a8, sp, 192
    s32i    a12, sp, 196
    mov     a10, a8; addi a11, sp, 18; call8 comp_memcpy
    l32i    a8, sp, 192; l32i a12, sp, 196
    add     a8, a8, a12; movi a9, 0; s8i a9, a8, 0
.Lxocr_ready_ok:
    movi    a7, OTA_CHK_AVAILABLE; j .Lxocr_commit
.Lxocr_unavail:
    movi    a7, OTA_CHK_UNAVAIL

.Lxocr_commit:
    movi    a8, g_ui_ota_chk; s8i a7, a8, 0
    movi    a8, g_comp_screen_dirty; movi a9, 1; s8i a9, a8, 0
    movi    a2, 1
    retw.n
.Lxocr_ret0:
    movi    a2, 0
    retw.n
    .size mc_companion_ota_check_rx, .-mc_companion_ota_check_rx
