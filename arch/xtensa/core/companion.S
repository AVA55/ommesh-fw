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

    .weak mc_mcrs_handle_cmd

    .bss
    .align 4
g_comp_scope_name:  .space 32
g_comp_scope_key:   .space 16

    .section .rodata
    .align 4
.Lcomp_build_date:  .asciz "2026-12-03"
.Lcomp_mfr:         .asciz "MeshCore-ASM Xtensa ESP32-S3"
.Lcomp_fw_ver:      .asciz "v1.18.0-asm"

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
    addi    a10, a7, 1
    l32i    a11, a2, NODE_OFF_NEIGHBOR_COUNT
    call8   comp_write_u32_le
    j       .Lcf_finish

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
