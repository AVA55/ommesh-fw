/* ============================================================================
 * MeshCore Pure Xtensa LX7 Assembly — Companion v14 Binary Frame Handler
 * Windowed ABI, dc232b + ESP32-S3 compatible.
 * Wire format: '<' len_lo len_hi cmd...  ->  '>' len_lo len_hi resp...
 * ============================================================================ */

#undef BOARD_HELTEC_V4
#undef BOARD_HELTEC_V3
#undef BOARD_HELTEC_PAPER
#undef BOARD_T3S3
#include "meshcore_consts.inc"

.equ CMD_SET_DEFAULT_FLOOD_SCOPE,   63
.equ CMD_GET_DEFAULT_FLOOD_SCOPE,   64
.equ RESP_CODE_DEFAULT_FLOOD_SCOPE, 28
.equ COMP_MAX_CHANNELS,             8
.equ COMP_CHAN_STRIDE,              68
.equ COMP_MAX_CONTACTS,             64
.equ COMP_CONT_DISK_LEN,            151

    .weak mc_mcrs_handle_cmd
    .weak mc_storage_load_pair_safe
    .weak mc_timesync_note_set
    .weak mc_timesync_set_mode
    .weak mc_timesync_set_key

    .bss
    .align 4
g_comp_scope_name:  .space 32
g_comp_scope_key:   .space 16
    .global g_comp_channels
g_comp_channels:    .space COMP_MAX_CHANNELS * COMP_CHAN_STRIDE
g_comp_chan_inited: .space 4
    .global g_comp_contacts
g_comp_contacts:    .space COMP_MAX_CONTACTS * 152
    .global g_comp_contact_cnt
g_comp_contact_cnt: .space 4
g_comp_contact_iter:.space 4

    .global g_comp_ota_policy
    .global g_comp_ota_roots
    .global g_comp_ota_owners
g_comp_ota_policy:  .space 24
g_comp_ota_roots:   .space 128
g_comp_ota_owners:  .space 128
    .global g_comp_tz_sec
    .global g_comp_ui_show_clock
    .global g_comp_ts_dirty
g_comp_tz_sec:      .space 4
g_comp_ui_show_clock: .space 1
g_comp_ts_dirty:    .space 1
    .align 4

    .section .rodata
    .align 4
.Lcomp_build_date:  .asciz "2026-12-03"
.Lcomp_mfr:         .asciz "MeshCore-ASM Xtensa ESP32-S3"
.Lcomp_fw_ver:      .asciz "v1.18.0-asm"
.Lcomp_pub_name:    .asciz "Public"
.Lcomp_pub_psk:     .byte 0x8b, 0x33, 0x87, 0xe9, 0xc5, 0xcd, 0xea, 0x6a
                    .byte 0xc9, 0xe5, 0xed, 0xba, 0xa1, 0x15, 0xcd, 0x72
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

    .text

/* Helper: read u32 LE from unaligned address a2 -> a2 */
    .align 4
    .type comp_read_u32_le, @function
comp_read_u32_le:
    entry   sp, 16
    l8ui    a8, a2, 0
    l8ui    a9, a2, 1
    slli    a9, a9, 8
    or      a8, a8, a9
    l8ui    a9, a2, 2
    slli    a9, a9, 16
    or      a8, a8, a9
    l8ui    a9, a2, 3
    slli    a9, a9, 24
    or      a2, a8, a9
    retw.n
    .size comp_read_u32_le, .-comp_read_u32_le

/* Helper: write u32 LE a3 to unaligned address a2 */
    .align 4
    .type comp_write_u32_le, @function
comp_write_u32_le:
    entry   sp, 16
    s8i     a3, a2, 0
    extui   a8, a3, 8, 8
    s8i     a8, a2, 1
    extui   a8, a3, 16, 8
    s8i     a8, a2, 2
    extui   a8, a3, 24, 8
    s8i     a8, a2, 3
    retw.n
    .size comp_write_u32_le, .-comp_write_u32_le

/* Helper: write NUL-padded fixed string (a2=dst, a3=cstr, a4=width) */
    .align 4
    .type comp_write_padded, @function
comp_write_padded:
    entry   sp, 16
    movi    a8, 0                   /* i = 0 */
    movi    a9, 0                   /* hit_nul = 0 */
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


/* ----------------------------------------------------------------------------
 * u32 mc_companion_handle_frame(NodeState *node, const u8 *in_frame,
 *                               u32 in_len, u8 *out_frame, u32 out_cap)
 *   a2 = node, a3 = in_frame, a4 = in_len, a5 = out_frame, a6 = out_cap
 *   Returns total output frame length (3 + resp_body_len), or 0 on error.
 * ---------------------------------------------------------------------------- */
    .align 4
    .global mc_companion_handle_frame
    .type mc_companion_handle_frame, @function
mc_companion_handle_frame:
    entry   sp, 48

    /* Validate input frame: in_len >= 4, in[0] == '<', payload_len >= 1, 3 + payload_len <= in_len */
    movi    a8, 4
    bltu    a4, a8, .Lcf_zero
    bltu    a6, a8, .Lcf_zero
    l8ui    a8, a3, 0
    movi    a9, COMP_FRAME_IN
    bne     a8, a9, .Lcf_zero

    l8ui    a8, a3, 1
    l8ui    a9, a3, 2
    slli    a9, a9, 8
    or      a7, a8, a9              /* a7 = payload_len */
    beqz    a7, .Lcf_zero
    /* FIX #49: Drop frames exceeding COMP_MAX_FRAME_SIZE (176 bytes) */
    movi    a8, COMP_MAX_FRAME_SIZE
    bltu    a8, a7, .Lcf_zero
    addi    a8, a7, 3
    bltu    a4, a8, .Lcf_zero

    /* Advance a3 to command payload (in_frame + 3) */
    addi    a3, a3, 3
    l8ui    a8, a3, 0               /* a8 = cmd code */
    s32i    a8, sp, 0               /* save cmd code */

    /* Dispatch table */
    movi    a9, CMD_APP_START
    beq     a8, a9, .Lcmd_app_start
    movi    a9, CMD_DEVICE_QUERY
    beq     a8, a9, .Lcmd_device_query
    movi    a9, CMD_GET_DEVICE_TIME
    beq     a8, a9, .Lcmd_get_time
    movi    a9, CMD_SET_DEVICE_TIME
    beq     a8, a9, .Lcmd_set_time
    movi    a9, CMD_SET_ADVERT_NAME
    beq     a8, a9, .Lcmd_set_name
    movi    a9, CMD_SET_RADIO_PARAMS
    beq     a8, a9, .Lcmd_set_radio
    movi    a9, CMD_SET_RADIO_TX_POWER
    beq     a8, a9, .Lcmd_set_tx
    movi    a9, CMD_SEND_SELF_ADVERT
    beq     a8, a9, .Lcmd_ok
    movi    a9, CMD_GET_CONTACTS
    beq     a8, a9, .Lcmd_get_contacts
    movi    a9, CMD_SYNC_NEXT_MESSAGE
    beq     a8, a9, .Lcmd_sync_msg
    movi    a9, CMD_GET_BATT_AND_STORAGE
    beq     a8, a9, .Lcmd_get_batt
    movi    a9, CMD_EXPORT_PRIVATE_KEY
    beq     a8, a9, .Lcmd_export_prv
    movi    a9, CMD_REBOOT
    beq     a8, a9, .Lcmd_ok
    movi    a9, CMD_GET_CHANNEL
    beq     a8, a9, .Lcmd_get_channel
    movi    a9, CMD_SET_CHANNEL
    beq     a8, a9, .Lcmd_set_channel
    movi    a9, CMD_SET_DEFAULT_FLOOD_SCOPE
    beq     a8, a9, .Lcmd_set_flood_scope
    movi    a9, CMD_GET_DEFAULT_FLOOD_SCOPE
    beq     a8, a9, .Lcmd_get_flood_scope
    movi    a9, MCRS_OPCODE
    beq     a8, a9, .Lcmd_mcrs

.Lcmd_unsup:
    /* Unsupported command -> [RESP_CODE_ERR, 1] */
    movi    a8, 1
    j       .Lcmd_err

/* --- 1. CMD_APP_START -> RESP_CODE_SELF_INFO --- */
.Lcmd_app_start:
    /* Measure name_len (0..31) */
    addi    a8, a2, NODE_OFF_NAME
    movi    a9, 0
    movi    a10, 31
.Las_nlen:
    beq     a9, a10, .Las_nlen_done
    add     a11, a8, a9
    l8ui    a12, a11, 0
    beqz    a12, .Las_nlen_done
    addi    a9, a9, 1
    j       .Las_nlen
.Las_nlen_done:
    /* body_len = 58 + name_len; check 3 + body_len <= out_cap */
    addi    a4, a9, 58              /* a4 = body_len */
    addi    a10, a4, 3
    bltu    a6, a10, .Lcf_zero

    addi    a7, a5, 3               /* dst = out_frame + 3 */
    movi    a8, RESP_CODE_SELF_INFO
    s8i     a8, a7, 0
    l8ui    a8, a2, NODE_OFF_ROLE
    bnez    a8, .Las_role_ok
    movi    a8, MC_ADV_TYPE_CHAT
.Las_role_ok:
    s8i     a8, a7, 1
    l8ui    a8, a2, NODE_OFF_RADIO + RCFG_OFF_TX_POWER
    s8i     a8, a7, 2
    movi    a8, 22                  /* max_tx_power_dbm */
    s8i     a8, a7, 3

    /* [4..35] pub_key (32B) */
    addi    a10, a2, NODE_OFF_PUB_KEY
    addi    a11, a7, 4
    movi    a12, MC_PUB_KEY_SIZE
.Las_cp_pub:
    l8ui    a13, a10, 0
    s8i     a13, a11, 0
    addi    a10, a10, 1
    addi    a11, a11, 1
    addi    a12, a12, -1
    bnez    a12, .Las_cp_pub

    /* [36..39] lat, [40..43] lon */
    addi    a10, a7, 36
    l32i    a11, a2, NODE_OFF_LAT
    call8   comp_write_u32_le
    addi    a10, a7, 40
    l32i    a11, a2, NODE_OFF_LON
    call8   comp_write_u32_le

    /* [44..47] multi_acks, advert_loc_policy, telemetry_mode, manual_add */
    movi    a8, 0
    s8i     a8, a7, 44
    s8i     a8, a7, 45
    s8i     a8, a7, 46
    s8i     a8, a7, 47

    /* [48..51] freq_khz = freq_hz / 1000 */
    l32i    a10, a2, NODE_OFF_RADIO + RCFG_OFF_FREQ_HZ
    movi    a11, 1000
    call8   xt_udiv32
    mov     a11, a10
    addi    a10, a7, 48
    call8   comp_write_u32_le

    /* [52..55] bw_hz */
    addi    a10, a7, 52
    l32i    a11, a2, NODE_OFF_RADIO + RCFG_OFF_BW_HZ
    call8   comp_write_u32_le

    /* [56] sf, [57] cr */
    l8ui    a8, a2, NODE_OFF_RADIO + RCFG_OFF_SF
    s8i     a8, a7, 56
    l8ui    a8, a2, NODE_OFF_RADIO + RCFG_OFF_CR
    s8i     a8, a7, 57

    /* [58..] node_name (name_len = a4 - 58 bytes) */
    addi    a12, a4, -58
    beqz    a12, .Lcf_finish
    addi    a10, a2, NODE_OFF_NAME
    addi    a11, a7, 58
.Las_cp_name:
    l8ui    a13, a10, 0
    s8i     a13, a11, 0
    addi    a10, a10, 1
    addi    a11, a11, 1
    addi    a12, a12, -1
    bnez    a12, .Las_cp_name
    j       .Lcf_finish

/* --- 2. CMD_DEVICE_QUERY -> RESP_CODE_DEVICE_INFO (82 bytes) --- */
.Lcmd_device_query:
    movi    a4, 82
    movi    a8, 85                  /* 3 + 82 */
    bltu    a6, a8, .Lcf_zero

    addi    a7, a5, 3
    movi    a8, RESP_CODE_DEVICE_INFO
    s8i     a8, a7, 0
    movi    a8, 14                  /* FIRMWARE_VER_CODE = v14 */
    s8i     a8, a7, 1
    movi    a8, NEIGHBOR_MAX        /* max_contacts / 2 */
    s8i     a8, a7, 2
    movi    a8, 8                   /* max_group_channels */
    s8i     a8, a7, 3

    /* [4..7] ble_pin = 0 */
    addi    a10, a7, 4
    movi    a11, 0
    call8   comp_write_u32_le

    /* [8..19] build_date (12B), [20..59] manufacturer (40B), [60..79] fw_ver (20B) */
    addi    a10, a7, 8
    movi    a11, .Lcomp_build_date
    movi    a12, 12
    call8   comp_write_padded

    addi    a10, a7, 20
    movi    a11, .Lcomp_mfr
    movi    a12, 40
    call8   comp_write_padded

    addi    a10, a7, 60
    movi    a11, .Lcomp_fw_ver
    movi    a12, 20
    call8   comp_write_padded

    /* [80] repeat_enabled, [81] path_hash_mode = 0 */
    l16ui   a8, a2, NODE_OFF_FLAGS
    extui   a8, a8, 0, 1
    s8i     a8, a7, 80
    movi    a8, 0
    s8i     a8, a7, 81
    j       .Lcf_finish

/* --- 3. CMD_GET_DEVICE_TIME -> [RESP_CODE_CURR_TIME, rtc_sec(4)] --- */
.Lcmd_get_time:
    movi    a4, 5
    movi    a8, 8
    bltu    a6, a8, .Lcf_zero
    addi    a7, a5, 3
    movi    a8, RESP_CODE_CURR_TIME
    s8i     a8, a7, 0
    addi    a10, a7, 1
    l32i    a11, a2, NODE_OFF_RTC_SEC
    call8   comp_write_u32_le
    j       .Lcf_finish

/* --- 4. CMD_SET_DEVICE_TIME -> OK / ERR --- */
.Lcmd_set_time:
    movi    a8, 5
    bltu    a7, a8, .Lcmd_err_arg
    addi    a10, a3, 1
    call8   comp_read_u32_le
    s32i    a10, a2, NODE_OFF_RTC_SEC
    movi    a8, mc_timesync_note_set
    beqz    a8, 1f
    mov     a10, a2
    movi    a11, TIME_CLOCK_APPROX
    callx8  a8
1:  movi    a8, g_comp_ts_dirty
    movi    a9, 1
    s8i     a9, a8, 0
    j       .Lcmd_ok

/* --- 5. CMD_SET_ADVERT_NAME -> OK / ERR --- */
.Lcmd_set_name:
    movi    a8, 2
    bltu    a7, a8, .Lcmd_err_arg
    addi    a8, a7, -1              /* raw name len */
    movi    a9, 31
    bgeu    a9, a8, .Lcsn_len_ok
    mov     a8, a9
.Lcsn_len_ok:
    addi    a10, a3, 1
    addi    a11, a2, NODE_OFF_NAME
.Lcsn_cp:
    beqz    a8, .Lcsn_nul
    l8ui    a12, a10, 0
    beqz    a12, .Lcsn_nul
    s8i     a12, a11, 0
    addi    a10, a10, 1
    addi    a11, a11, 1
    addi    a8, a8, -1
    j       .Lcsn_cp
.Lcsn_nul:
    movi    a12, 0
    s8i     a12, a11, 0
    j       .Lcmd_ok

/* --- 6. CMD_SET_RADIO_PARAMS -> OK / ERR --- */
.Lcmd_set_radio:
    movi    a8, 11
    bltu    a7, a8, .Lcmd_err_arg

    addi    a10, a3, 1
    call8   comp_read_u32_le        /* freq_khz */
    mov     a4, a10                 /* save freq_khz in a4 */
    movi    a8, 150000
    bltu    a4, a8, .Lcmd_err_arg
    movi    a8, 2500000
    bltu    a8, a4, .Lcmd_err_arg

    addi    a10, a3, 5
    call8   comp_read_u32_le        /* bw_hz */
    s32i    a10, sp, 4              /* save bw_hz */
    movi    a8, 7000
    bltu    a10, a8, .Lcmd_err_arg
    movi    a8, 500000
    bltu    a8, a10, .Lcmd_err_arg

    l8ui    a8, a3, 9               /* sf */
    movi    a9, 5
    bltu    a8, a9, .Lcmd_err_arg
    movi    a9, 12
    bltu    a9, a8, .Lcmd_err_arg

    l8ui    a9, a3, 10              /* cr */
    movi    a10, 5
    bltu    a9, a10, .Lcmd_err_arg
    movi    a10, 8
    bltu    a10, a9, .Lcmd_err_arg

    /* Store validated radio params */
    movi    a10, 1000
    mull    a10, a4, a10            /* freq_hz = freq_khz * 1000 */
    s32i    a10, a2, NODE_OFF_RADIO + RCFG_OFF_FREQ_HZ
    l32i    a10, sp, 4
    s32i    a10, a2, NODE_OFF_RADIO + RCFG_OFF_BW_HZ
    s8i     a8, a2, NODE_OFF_RADIO + RCFG_OFF_SF
    s8i     a9, a2, NODE_OFF_RADIO + RCFG_OFF_CR
    movi    a10, 32
    movi    a11, 8
    bgeu    a11, a8, .Lcsr_pre
    movi    a10, 16
.Lcsr_pre:
    s16i    a10, a2, NODE_OFF_RADIO + RCFG_OFF_PREAMBLE
    j       .Lcmd_ok

/* --- 7. CMD_SET_RADIO_TX_POWER -> OK / ERR --- */
.Lcmd_set_tx:
    movi    a8, 2
    bltu    a7, a8, .Lcmd_err_arg
    l8ui    a8, a3, 1
    slli    a8, a8, 24
    srai    a8, a8, 24              /* sign-extend i8 */
    movi    a9, -9
    blt     a8, a9, .Lcmd_err_arg
    movi    a9, 22
    blt     a9, a8, .Lcmd_err_arg
    s8i     a8, a2, NODE_OFF_RADIO + RCFG_OFF_TX_POWER
    j       .Lcmd_ok

/* --- 9. CMD_GET_CONTACTS -> [RESP_CODE_CONTACTS_START, count(4)] --- */
.Lcmd_get_contacts:
    movi    a4, 5
    movi    a8, 8
    bltu    a6, a8, .Lcf_zero
    addi    a7, a5, 3
    movi    a8, RESP_CODE_CONTACTS_START
    s8i     a8, a7, 0
    movi    a8, g_comp_contact_cnt
    l32i    a11, a8, 0
    beqz    a11, 1f
    movi    a8, g_comp_contact_iter
    movi    a9, 1
    s32i    a9, a8, 0
    addi    a10, a7, 1
    call8   comp_write_u32_le
    j       .Lcf_finish
1:  addi    a10, a7, 1
    l32i    a11, a2, NODE_OFF_NEIGHBOR_COUNT
    call8   comp_write_u32_le
    j       .Lcf_finish

/* --- 9b. CMD_GET_CHANNEL (31) -> [18, idx(1), name(32), key(16)] --- */
.Lcmd_get_channel:
    call8   mc_companion_init_channels
    movi    a8, 2
    bltu    a7, a8, .Lcmd_err_arg
    l8ui    a8, a3, 1
    bgeui   a8, COMP_MAX_CHANNELS, .Lcmd_err_arg
    movi    a4, 50
    movi    a9, 53
    bltu    a6, a9, .Lcf_zero
    addi    a7, a5, 3
    movi    a9, RESP_CODE_CHANNEL_INFO
    s8i     a9, a7, 0
    s8i     a8, a7, 1
    movi    a9, COMP_CHAN_STRIDE
    mull    a8, a8, a9
    movi    a9, g_comp_channels
    add     a8, a9, a8
    s32i    a8, sp, 4
    addi    a10, a7, 2
    addi    a11, a8, 4
    movi    a12, 32
    call8   comp_write_padded
    l32i    a8, sp, 4
    addi    a8, a8, 36
    addi    a9, a7, 34
    movi    a10, 16
1:  l8ui    a11, a8, 0; s8i a11, a9, 0
    addi    a8, a8, 1; addi a9, a9, 1; addi a10, a10, -1; bnez a10, 1b
    j       .Lcf_finish

/* --- 9c. CMD_SET_CHANNEL (32) -> [32, idx, name32, key16] --- */
.Lcmd_set_channel:
    call8   mc_companion_init_channels
    movi    a8, 50
    bltu    a7, a8, .Lcmd_err_arg
    movi    a8, 66
    bgeu    a7, a8, .Lcmd_unsup
    l8ui    a10, a3, 1
    bgeui   a10, COMP_MAX_CHANNELS, .Lcmd_err_arg
    addi    a11, a3, 2
    addi    a12, a3, 34
    movi    a13, 16
    call8   mc_companion_set_channel
    j       .Lcmd_ok

/* --- 10. CMD_SYNC_NEXT_MESSAGE -> [RESP_CODE_NO_MORE_MSGS] --- */
.Lcmd_sync_msg:
    movi    a4, 1
    addi    a7, a5, 3
    movi    a8, RESP_CODE_NO_MORE_MSGS
    s8i     a8, a7, 0
    j       .Lcf_finish

/* --- 11. CMD_GET_BATT_AND_STORAGE -> [12, batt_mv(2), used=0(4), total=64(4)] --- */
.Lcmd_get_batt:
    movi    a4, 11
    movi    a8, 14
    bltu    a6, a8, .Lcf_zero
    addi    a7, a5, 3
    movi    a8, RESP_CODE_BATT_STORAGE
    s8i     a8, a7, 0
    l16ui   a8, a2, NODE_OFF_BATT_MV
    s8i     a8, a7, 1
    extui   a9, a8, 8, 8
    s8i     a9, a7, 2
    addi    a10, a7, 3
    movi    a11, 0                  /* used_kb = 0 */
    call8   comp_write_u32_le
    addi    a10, a7, 7
    movi    a11, 64                 /* total_kb = 64 */
    call8   comp_write_u32_le
    j       .Lcf_finish

/* --- 12. CMD_EXPORT_PRIVATE_KEY -> [RESP_CODE_PRIVATE_KEY, prv_key(64)] --- */
.Lcmd_export_prv:
    movi    a4, 65
    movi    a8, 68
    bltu    a6, a8, .Lcf_zero
    addi    a7, a5, 3
    movi    a8, RESP_CODE_PRIVATE_KEY
    s8i     a8, a7, 0
    addi    a10, a2, NODE_OFF_PRV_KEY
    addi    a11, a7, 1
    movi    a12, MC_PRV_KEY_SIZE
.Lcep_cp:
    l8ui    a13, a10, 0
    s8i     a13, a11, 0
    addi    a10, a10, 1
    addi    a11, a11, 1
    addi    a12, a12, -1
    bnez    a12, .Lcep_cp
    j       .Lcf_finish

/* --- 13. CMD_SET_DEFAULT_FLOOD_SCOPE (63) — FIX #57 --- */
.Lcmd_set_flood_scope:
    movi    a8, 1
    beq     a7, a8, .Lsfs_clear
    /* Reject truncated payloads 2..47 bytes (must be 1 or >= 48) */
    movi    a8, 48
    bltu    a7, a8, .Lcmd_err_arg

    /* Validate name in cmd[1..31]: non-empty and < 31 bytes (NUL present) */
    addi    a8, a3, 1
    movi    a9, 0
    movi    a10, 31
.Lsfs_scan:
    beq     a9, a10, .Lcmd_err_arg
    add     a11, a8, a9
    l8ui    a12, a11, 0
    beqz    a12, .Lsfs_scanned
    addi    a9, a9, 1
    j       .Lsfs_scan
.Lsfs_scanned:
    beqz    a9, .Lcmd_err_arg

    /* Store name + NUL into g_comp_scope_name */
    movi    a11, g_comp_scope_name
    mov     a12, a9
.Lsfs_cp_name:
    l8ui    a13, a8, 0
    s8i     a13, a11, 0
    addi    a8, a8, 1
    addi    a11, a11, 1
    addi    a12, a12, -1
    bnez    a12, .Lsfs_cp_name
    movi    a13, 0
    s8i     a13, a11, 0

    /* Store 16-byte key from cmd[32..47] into g_comp_scope_key */
    addi    a8, a3, 32
    movi    a11, g_comp_scope_key
    movi    a12, 16
.Lsfs_cp_key:
    l8ui    a13, a8, 0
    s8i     a13, a11, 0
    addi    a8, a8, 1
    addi    a11, a11, 1
    addi    a12, a12, -1
    bnez    a12, .Lsfs_cp_key
    j       .Lcmd_ok

.Lsfs_clear:
    movi    a8, g_comp_scope_name
    movi    a9, 0
    s8i     a9, a8, 0
    movi    a8, g_comp_scope_key
    movi    a10, 16
.Lsfs_clr_k:
    s8i     a9, a8, 0
    addi    a8, a8, 1
    addi    a10, a10, -1
    bnez    a10, .Lsfs_clr_k
    j       .Lcmd_ok

/* --- 14. CMD_GET_DEFAULT_FLOOD_SCOPE (64) --- */
.Lcmd_get_flood_scope:
    movi    a8, g_comp_scope_name
    l8ui    a8, a8, 0
    beqz    a8, .Lgfs_empty
    movi    a4, 48
    movi    a8, 51
    bltu    a6, a8, .Lcf_zero
    addi    a7, a5, 3
    movi    a8, RESP_CODE_DEFAULT_FLOOD_SCOPE
    s8i     a8, a7, 0
    addi    a10, a7, 1
    movi    a11, g_comp_scope_name
    movi    a12, 31
    call8   comp_write_padded
    movi    a8, g_comp_scope_key
    addi    a9, a7, 32
    movi    a10, 16
.Lgfs_cp_k:
    l8ui    a11, a8, 0
    s8i     a11, a9, 0
    addi    a8, a8, 1
    addi    a9, a9, 1
    addi    a10, a10, -1
    bnez    a10, .Lgfs_cp_k
    j       .Lcf_finish
.Lgfs_empty:
    movi    a4, 1
    addi    a7, a5, 3
    movi    a8, RESP_CODE_DEFAULT_FLOOD_SCOPE
    s8i     a8, a7, 0
    j       .Lcf_finish

/* --- 15. MCRS v3 Extension Opcode 0x70 -> mc_mcrs_handle_cmd --- */
.Lcmd_mcrs:
    movi    a8, mc_mcrs_handle_cmd
    beqz    a8, .Lcmd_unsup
    mov     a10, a2                 /* node */
    mov     a11, a3                 /* in ([0x70, subcmd, ...]) */
    mov     a12, a7                 /* in_len */
    addi    a13, a5, 3              /* out = out_frame + 3 */
    addi    a14, a6, -3             /* out_cap = out_cap - 3 */
    callx8  a8
    beqz    a10, .Lcf_zero
    mov     a4, a10                 /* body_len */
    j       .Lcf_finish

/* --- Common OK / ERR / Frame Wrap --- */
.Lcmd_ok:
    movi    a4, 1
    addi    a7, a5, 3
    movi    a8, RESP_CODE_OK
    s8i     a8, a7, 0
    j       .Lcf_finish

.Lcmd_err_arg:
    movi    a8, 6                   /* ERR_CODE_ILLEGAL_ARG */
.Lcmd_err:
    movi    a4, 2
    movi    a9, 5
    bltu    a6, a9, .Lcf_zero
    addi    a7, a5, 3
    movi    a9, RESP_CODE_ERR
    s8i     a9, a7, 0
    s8i     a8, a7, 1

.Lcf_finish:
    /* Write framing header: '>' len_lo len_hi, return 3 + a4 */
    movi    a8, COMP_FRAME_OUT
    s8i     a8, a5, 0
    s8i     a4, a5, 1
    extui   a8, a4, 8, 8
    s8i     a8, a5, 2
    addi    a2, a4, 3
    retw.n

.Lcf_zero:
    movi    a2, 0
    retw.n
    .size mc_companion_handle_frame, .-mc_companion_handle_frame

/* ============================================================================
 * Companion Channel Table, Contact Iterator & MCRS/MCLG Loader (ESP32-S3)
 * ZERO muluh / mulsh / quou / remu instructions!
 * ============================================================================ */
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
    entry   sp, 16
    bgeui   a2, COMP_MAX_CHANNELS, .Lxcsc_out
    movi    a8, COMP_CHAN_STRIDE
    mull    a8, a2, a8
    movi    a9, g_comp_channels
    add     a9, a9, a8
    movi    a8, 1
    s8i     a8, a9, 0
    movi    a8, 0
    movi    a10, 0                  /* hit_nul */
1:  bgeui   a8, 32, 3f
    movi    a11, 0
    bnez    a10, 2f
    add     a12, a3, a8
    l8ui    a11, a12, 0
    bnez    a11, 2f
    movi    a10, 1
2:  addi    a12, a9, 4
    add     a12, a12, a8
    s8i     a11, a12, 0
    addi    a8, a8, 1
    j       1b
3:  movi    a11, 0
    s8i     a11, a9, 35
    movi    a8, 0
4:  bgeui   a8, 32, .Lxcsc_out
    movi    a11, 0
    bgeu    a8, a5, 5f
    add     a12, a4, a8
    l8ui    a11, a12, 0
5:  addi    a12, a9, 36
    add     a12, a12, a8
    s8i     a11, a12, 0
    addi    a8, a8, 1
    j       4b
.Lxcsc_out:
    retw.n
    .size mc_companion_set_channel, .-mc_companion_set_channel

    .align 4
    .global mc_companion_poll_iter_frame
    .type mc_companion_poll_iter_frame, @function
mc_companion_poll_iter_frame:
    /* a2 = out_frame -> a2 = total_len (0 if idle) */
    entry   sp, 16
    movi    a8, g_comp_contact_iter
    l32i    a9, a8, 0
    beqz    a9, .Lxcpi_idle
    movi    a10, g_comp_contact_cnt
    l32i    a10, a10, 0
    addi    a11, a9, -1
    bgeu    a11, a10, .Lxcpi_end

    addi    a9, a9, 1
    s32i    a9, a8, 0
    movi    a8, COMP_FRAME_OUT; s8i a8, a2, 0
    movi    a8, 148;            s8i a8, a2, 1
    movi    a8, 0;              s8i a8, a2, 2
    movi    a8, RESP_CODE_CONTACT; s8i a8, a2, 3

    movi    a8, 152
    mull    a11, a11, a8
    movi    a8, g_comp_contacts
    add     a11, a8, a11

    movi    a8, 0
1:  add     a9, a11, a8; l8ui a9, a9, 0; addi a10, a2, 4; add a10, a10, a8; s8i a9, a10, 0
    addi    a8, a8, 1; bltui a8, 32, 1b
    l8ui    a9, a11, 64; s8i a9, a2, 36
    l8ui    a9, a11, 65; s8i a9, a2, 37
    l8ui    a9, a11, 66; s8i a9, a2, 38
    movi    a8, 0
2:  addi    a9, a11, 67; add a9, a9, a8; l8ui a9, a9, 0; addi a10, a2, 39; add a10, a10, a8; s8i a9, a10, 0
    addi    a8, a8, 1; bltui a8, 64, 2b
    movi    a8, 0
3:  addi    a9, a11, 32; add a9, a9, a8; l8ui a9, a9, 0; addi a10, a2, 103; add a10, a10, a8; s8i a9, a10, 0
    addi    a8, a8, 1; movi a12, 32; bltu a8, a12, 3b
    movi    a8, 0
4:  addi    a9, a11, 131; add a9, a9, a8; l8ui a9, a9, 0; addi a10, a2, 135; add a10, a10, a8; s8i a9, a10, 0
    addi    a9, a11, 139; add a9, a9, a8; l8ui a9, a9, 0; addi a10, a2, 139; add a10, a10, a8; s8i a9, a10, 0
    addi    a9, a11, 143; add a9, a9, a8; l8ui a9, a9, 0; addi a10, a2, 143; add a10, a10, a8; s8i a9, a10, 0
    addi    a9, a11, 135; add a9, a9, a8; l8ui a9, a9, 0; addi a10, a2, 147; add a10, a10, a8; s8i a9, a10, 0
    addi    a8, a8, 1; bltui a8, 4, 4b
    movi    a2, 151
    retw.n

.Lxcpi_end:
    movi    a9, 0
    s32i    a9, a8, 0
    movi    a8, COMP_FRAME_OUT;            s8i a8, a2, 0
    movi    a8, 5;                         s8i a8, a2, 1
    s8i     a9, a2, 2
    movi    a8, RESP_CODE_END_OF_CONTACTS; s8i a8, a2, 3
    s8i     a9, a2, 4; s8i a9, a2, 5; s8i a9, a2, 6; s8i a9, a2, 7
    movi    a2, 8
    retw.n
.Lxcpi_idle:
    movi    a2, 0
    retw.n
    .size mc_companion_poll_iter_frame, .-mc_companion_poll_iter_frame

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
1:  bgeui   a6, 4, 5f; movi a7, 0
2:  bgeui   a7, 32, 4f
    l8ui    a10, a4, 0; call8 cpk_hex_nib; bltz a10, 5f; slli a8, a10, 4; s32i a8, sp, 0
    l8ui    a10, a4, 1; call8 cpk_hex_nib; bltz a10, 5f; l32i a8, sp, 0; or a8, a8, a10
    add     a9, a5, a7; s8i a8, a9, 0; addi a4, a4, 2; addi a7, a7, 1; j 2b
4:  addi    a5, a5, 32; addi a6, a6, 1
    l8ui    a8, a4, 0; movi a9, ','; bne a8, a9, 5f; addi a4, a4, 1; j 1b
5:  mov     a2, a6; retw.n
    .size cpk_parse_fps, .-cpk_parse_fps

/* ============================================================================
 * u32 mc_companion_load_mcrs_flash(NodeState *node=a2, const FlashOps *fl=a3,
 *                                  u32 comp_base=a4, u32 comp_size=a5,
 *                                  u8 *scratch_4k=a6) -> got_id
 * ============================================================================ */
    .align 4
    .global mc_companion_load_mcrs_flash
    .type mc_companion_load_mcrs_flash, @function
mc_companion_load_mcrs_flash:
    entry   sp, 64
    /* sp+0: got_id, sp+4: cur, sp+8: next, sp+12: seq0, sp+16..27: mclg best */
    movi    a8, 0
    s32i    a8, sp, 0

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

    /* 1. CompBlob::Identity (base + 0x0000 / +0x1000) */
    mov     a10, a3
    mov     a11, a4
    movi    a9, 0x1000; add a12, a4, a9
    mov     a13, a6
    movi    a14, 128
    callx8  a8
    movi    a9, 96
    bne     a10, a9, .Lxcm_done

    movi    a8, 0
1:  add     a9, a6, a8; l8ui a10, a9, 0; add a11, a2, a8; s8i a10, a11, 0
    addi    a8, a8, 1; movi a12, 64; bltu a8, a12, 1b
    movi    a8, 0
2:  addi    a9, a8, 64; add a9, a6, a9; l8ui a10, a9, 0
    addi    a11, a2, NODE_OFF_PUB_KEY; add a11, a11, a8; s8i a10, a11, 0
    addi    a8, a8, 1; movi a12, 32; bltu a8, a12, 2b
    movi    a8, 1
    s32i    a8, sp, 0

    /* 2. CompBlob::Clock (base + 0x6000 / +0x7000) + journal */
    mov     a10, a3
    movi    a9, 0x6000; add a11, a4, a9
    movi    a9, 0x7000; add a12, a4, a9
    mov     a13, a6
    movi    a14, 32
    movi    a8, mc_storage_load_pair_safe
    callx8  a8
    movi    a9, 4
    blt     a10, a9, .Lxcm_prefs
    mov     a7, a10
    l8ui    a8, a6, 0
    l8ui    a9, a6, 1; slli a9, a9, 8; or a8, a8, a9
    l8ui    a9, a6, 2; slli a9, a9, 16; or a8, a8, a9
    l8ui    a9, a6, 3; slli a9, a9, 24; or a8, a8, a9
    s32i    a8, sp, 4               /* latest epoch */

    bnei    a7, 8, .Lxcm_clk_set
    movi    a9, 0x6000; add a7, a4, a9
    l32i    a10, a3, 12; mov a11, a7; mov a12, a6; movi a13, 24
    l32i    a8, a3, 0; callx8 a8
    l32i    a8, a6, 0; movi a9, 0x5352434D; movi a14, 0
    bne     a8, a9, 1f; l32i a14, a6, 4
1:  s32i    a14, sp, 12
    l32i    a10, a3, 12; movi a9, 0x7000; add a11, a4, a9; mov a12, a6; movi a13, 24
    l32i    a8, a3, 0; callx8 a8
    l32i    a8, a6, 0; movi a9, 0x5352434D; bne a8, a9, .Lxcm_clk_rd
    l32i    a11, a6, 4; l32i a14, sp, 12; beqz a14, 2f
    sub     a12, a11, a14; bltz a12, .Lxcm_clk_rd; beqz a12, .Lxcm_clk_rd
2:  movi    a9, 0x7000; add a7, a4, a9

.Lxcm_clk_rd:
    l32i    a10, a3, 12; mov a11, a7; mov a12, a6; movi a13, 4096
    l32i    a8, a3, 0; callx8 a8
    beqz    a10, .Lxcm_clk_set
    movi    a8, 24
    movi    a9, 4096
.Lxcm_cj:
    bgeu    a8, a9, .Lxcm_clk_set
    add     a10, a6, a8
    l32i    a11, a10, 0
    l32i    a12, a10, 4
    movi    a13, -1
    bne     a11, a13, 1f
    beq     a12, a13, .Lxcm_clk_set
1:  xor     a14, a11, a13
    bne     a12, a14, 2f
    s32i    a11, sp, 4
2:  addi    a8, a8, 8
    j       .Lxcm_cj

.Lxcm_clk_set:
    l32i    a8, sp, 4
    addi    a8, a8, 1
    l32i    a9, a2, NODE_OFF_RTC_SEC
    bgeu    a9, a8, .Lxcm_prefs
    s32i    a8, a2, NODE_OFF_RTC_SEC

.Lxcm_prefs:
    mov     a10, a3
    movi    a9, 0x2000; add a11, a4, a9
    movi    a9, 0x3000; add a12, a4, a9
    mov     a13, a6
    movi    a14, 3072
    movi    a8, mc_storage_load_pair_safe
    callx8  a8
    blti    a10, 1, .Lxcm_ch
    add     a8, a6, a10; movi a9, 0; s8i a9, a8, 0
    s32i    a6, sp, 4

.Lxcm_line:
    l32i    a7, sp, 4
    l8ui    a8, a7, 0
    beqz    a8, .Lxcm_ch
    movi    a9, '\r'; beq a8, a9, .Lxcm_sk1
    movi    a9, '\n'; beq a8, a9, .Lxcm_sk1
    mov     a9, a7
1:  l8ui    a8, a9, 0; beqz a8, 2f
    movi    a10, '\r'; beq a8, a10, 2f
    movi    a10, '\n'; beq a8, a10, 2f
    addi    a9, a9, 1; j 1b
2:  mov     a11, a9
    beqz    a8, 3f
    movi    a10, 0; s8i a10, a9, 0; addi a11, a9, 1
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
    movi    a8, 0
    l8ui    a9, a10, 0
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
    movi    a11, g_comp_ota_owners  /* scratch check? use sp-based or g_comp_scope_name? no, stack has 64B: sp+16..47 free here! */
    addi    a11, sp, 16; call8 cpk_parse_fps
    beqz    a10, .Lxcm_next
    movi    a8, mc_timesync_set_key; beqz a8, .Lxcm_next
    addi    a10, sp, 16; callx8 a8

.Lxcm_next:
    l32i    a9, sp, 8; s32i a9, sp, 4; j .Lxcm_line
.Lxcm_sk1:
    addi    a7, a7, 1; s32i a7, sp, 4; j .Lxcm_line

.Lxcm_ch:
    mov     a10, a3
    movi    a9, 0x4000; add a11, a4, a9
    movi    a9, 0x5000; add a12, a4, a9
    mov     a13, a6
    movi    a14, 3072
    movi    a8, mc_storage_load_pair_safe
    callx8  a8
    movi    a9, 65
    blt     a10, a9, .Lxcm_layout
    s32i    a10, sp, 4              /* len */
    movi    a7, 0                   /* off */
1:  l32i    a8, sp, 4
    addi    a9, a7, 65
    bltu    a8, a9, .Lxcm_layout
    add     a9, a6, a7
    l8ui    a10, a9, 0
    addi    a11, a9, 1
    addi    a12, a9, 33
    movi    a13, 32
    call8   mc_companion_set_channel
    addi    a7, a7, 65
    j       1b

.Lxcm_layout:
    mov     a10, a3
    movi    a9, 0xA000; add a11, a4, a9
    movi    a9, 0xB000; add a12, a4, a9
    mov     a13, a6
    movi    a14, 32
    movi    a8, mc_storage_load_pair_safe
    callx8  a8
    movi    a7, 0x28000
    bnei    a10, 4, .Lxcm_mclg
    l32i    a8, a6, 0
    movi    a9, 0x676E6972          /* "ring" */
    bne     a8, a9, .Lxcm_mclg
    movi    a7, 0x14000

.Lxcm_mclg:
    bgeu    a7, a5, .Lxcm_done
    add     a7, a4, a7              /* cur_addr */
    add     a8, a4, a5              /* log_end */
    s32i    a8, sp, 12              /* log_end */
    movi    a9, 0
    s32i    a9, sp, 16              /* best_seq */
    s32i    a9, sp, 20              /* best_addr */
    s32i    a9, sp, 24              /* best_len */

.Lxcm_scan:
    l32i    a8, sp, 12
    addi    a9, a7, 16
    bltu    a8, a9, .Lxcm_lrecs
    l32i    a10, a3, 12; mov a11, a7; mov a12, a6; movi a13, 16
    l32i    a8, a3, 0; callx8 a8
    beqz    a10, .Lxcm_lrecs        /* Xtensa FlashOps: 1=ok, 0=err */
    l32i    a8, a6, 0
    movi    a9, 0x474C434D          /* "MCLG" */
    beq     a8, a9, .Lxcm_hok
    srli    a7, a7, 12
    addi    a7, a7, 1
    slli    a7, a7, 12
    j       .Lxcm_scan

.Lxcm_hok:
    l32i    a9, a6, 4               /* seq */
    l32i    a10, a6, 8              /* rlen */
    addi    a11, a7, 16
    add     a12, a11, a10
    l32i    a8, sp, 12
    bltu    a8, a12, .Lxcm_lrecs
    l32i    a13, sp, 16             /* best_seq */
    beqz    a13, 1f
    sub     a14, a9, a13
    bltz    a14, 2f
    beqz    a14, 2f
1:  s32i    a9, sp, 16
    s32i    a11, sp, 20
    s32i    a10, sp, 24
2:  addi    a10, a10, 19
    movi    a8, -4
    and     a10, a10, a8
    add     a7, a7, a10
    j       .Lxcm_scan

.Lxcm_lrecs:
    l32i    a7, sp, 20              /* data_addr */
    l32i    a8, sp, 24              /* rem_len */
    s32i    a8, sp, 12
    movi    a9, COMP_CONT_DISK_LEN
    bltu    a8, a9, .Lxcm_done
    movi    a4, 0                   /* idx (reuse a4 since comp_base no longer needed) */
.Lxcm_clp:
    l32i    a8, sp, 12
    movi    a9, COMP_CONT_DISK_LEN
    bltu    a8, a9, .Lxcm_cset
    bgeui   a4, COMP_MAX_CONTACTS, .Lxcm_cset
    movi    a9, 152
    mull    a9, a4, a9
    movi    a10, g_comp_contacts
    add     a12, a10, a9
    l32i    a10, a3, 12
    mov     a11, a7
    movi    a13, COMP_CONT_DISK_LEN
    l32i    a9, a3, 0
    callx8  a9
    beqz    a10, .Lxcm_cset
    addi    a7, a7, COMP_CONT_DISK_LEN
    l32i    a8, sp, 12
    addi    a8, a8, -COMP_CONT_DISK_LEN
    s32i    a8, sp, 12
    addi    a4, a4, 1
    j       .Lxcm_clp
.Lxcm_cset:
    movi    a8, g_comp_contact_cnt
    s32i    a4, a8, 0

.Lxcm_done:
    l32i    a2, sp, 0
    retw.n
    .size mc_companion_load_mcrs_flash, .-mc_companion_load_mcrs_flash

/* Lookup 32B contact pub_key by 6B prefix (a2=prefix6, a3=out_pub32) -> 1/0 */
    .align 4
    .global mc_companion_find_pub_by_prefix6
    .type mc_companion_find_pub_by_prefix6, @function
mc_companion_find_pub_by_prefix6:
    entry   sp, 16
    movi    a8, g_comp_contact_cnt; l32i a8, a8, 0
    movi    a9, g_comp_contacts
    movi    a10, 0
1:  bgeu    a10, a8, 4f
    movi    a11, 0
2:  add     a12, a9, a11; l8ui a12, a12, 0
    add     a13, a2, a11; l8ui a13, a13, 0
    bne     a12, a13, 3f
    addi    a11, a11, 1; bnei a11, 6, 2b
    movi    a11, 0
5:  add     a12, a9, a11; l8ui a12, a12, 0
    add     a13, a3, a11; s8i  a12, a13, 0
    addi    a11, a11, 1; bnei a11, 32, 5b
    movi    a2, 1; retw.n
3:  addi    a9, a9, 152; addi a10, a10, 1; j 1b
4:  movi    a2, 0; retw.n
    .size mc_companion_find_pub_by_prefix6, .-mc_companion_find_pub_by_prefix6
