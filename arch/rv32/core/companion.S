/* ============================================================================
 * MeshCore Pure Assembly (RV32IMAC) — Companion Binary Frame Protocol (v14)
 * Implements:
 *   mc_companion_handle_frame(NodeState *node, const u8 *in_frame, u32 in_len,
 *                             u8 *out_frame, u32 out_cap) -> u32 out_len
 * Framing:
 *   Input:  '<' (0x3C) | len_lo | len_hi | payload[0..len]
 *   Output: '>' (0x3E) | len_lo | len_hi | resp[0..len]
 * ============================================================================ */

.include "meshcore_consts.inc"

.equ COMP_FW_VER_CODE,          14
.equ COMP_ERR_UNSUPPORTED,      1
.equ COMP_ERR_ILLEGAL_ARG,      6

.equ CMD_SET_DEFAULT_FLOOD_SCOPE, 63
.equ CMD_GET_DEFAULT_FLOOD_SCOPE, 64
.equ RESP_CODE_DEFAULT_FLOOD_SCOPE, 28
.equ COMP_MAX_CHANNELS,           8
.equ COMP_CHAN_STRIDE,            68
.equ COMP_MAX_CONTACTS,           64
.equ COMP_CONT_DISK_LEN,          151

.weak mc_mcrs_handle_cmd
.weak mc_storage_load_pair_safe
.weak mc_timesync_note_set
.weak mc_timesync_set_mode
.weak mc_timesync_set_key

.equ NODE_FLAG_ADVERT_PENDING,  0x0100
.equ NODE_FLAG_REBOOT_PENDING,  0x0200
.equ NODE_FLAG_RADIO_DIRTY,     0x0400
.equ NODE_FLAG_ADVERT_FLOOD,    0x0800

.section .bss.companion_scope, "aw", @nobits
.align 2
.Lcomp_scope_name:  .space 32
.Lcomp_scope_key:   .space 16
.globl g_comp_channels
g_comp_channels:    .space (COMP_MAX_CHANNELS * COMP_CHAN_STRIDE)
g_comp_chan_inited: .space 4
.globl g_comp_contacts
g_comp_contacts:    .space (COMP_MAX_CONTACTS * 152)
.globl g_comp_contact_cnt
g_comp_contact_cnt: .space 4
g_comp_contact_iter:.space 4

.balign 4
.globl g_comp_ota_policy
g_comp_ota_policy:  .space 24
.globl g_comp_ota_roots
g_comp_ota_roots:   .space 128
.globl g_comp_ota_owners
g_comp_ota_owners:  .space 128
.globl g_comp_tz_sec
g_comp_tz_sec:      .space 4
.globl g_comp_ui_show_clock
g_comp_ui_show_clock: .space 1
.globl g_comp_ts_dirty
g_comp_ts_dirty:    .space 1
.balign 4

.section .rodata.companion_v14, "a", @progbits
.Lcomp_build_date:  .asciz "2026-12-03"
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

/* ----------------------------------------------------------------------------
 * Internal helpers writing payload bytes into (s3 = out_frame, s4 = total_pos,
 * s5 = out_cap). Header bytes [0..2] are reserved and finalized at the end.
 * ---------------------------------------------------------------------------- */
.section .text.mc_companion_handle_frame, "ax", @progbits
.balign 4

.Lcomp_put8:
    bgeu    s4, s5, .Lcomp_put8_done
    add     t0, s3, s4
    sb      a0, 0(t0)
    addi    s4, s4, 1
.Lcomp_put8_done:
    ret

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

/* Copy a1 bytes from a0 */
.Lcomp_put_bytes:
    mv      t0, a0
    mv      t1, a1
.Lcpb_loop:
    beqz    t1, .Lcpb_done
    bgeu    s4, s5, .Lcpb_done
    lbu     t2, 0(t0)
    add     t3, s3, s4
    sb      t2, 0(t3)
    addi    s4, s4, 1
    addi    t0, t0, 1
    addi    t1, t1, -1
    j       .Lcpb_loop
.Lcpb_done:
    ret

/* Copy NUL-terminated string a0, NUL-padded to fixed width a1 */
.Lcomp_put_padded:
    mv      t0, a0
    mv      t1, a1
    li      t2, 0                       /* ended flag */
.Lcpp_loop:
    beqz    t1, .Lcpp_done
    bgeu    s4, s5, .Lcpp_done
    bnez    t2, .Lcpp_zero
    lbu     t3, 0(t0)
    bnez    t3, .Lcpp_store
    li      t2, 1
.Lcpp_zero:
    li      t3, 0
    j       .Lcpp_write
.Lcpp_store:
    addi    t0, t0, 1
.Lcpp_write:
    add     t4, s3, s4
    sb      t3, 0(t4)
    addi    s4, s4, 1
    addi    t1, t1, -1
    j       .Lcpp_loop
.Lcpp_done:
    ret

/* Read unaligned u32 LE from address a0 -> a0 */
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

/* ----------------------------------------------------------------------------
 * u32 mc_companion_handle_frame(NodeState *node, const u8 *in_frame, u32 in_len,
 *                               u8 *out_frame, u32 out_cap)
 *   a0 = node, a1 = in_frame, a2 = in_len, a3 = out_frame, a4 = out_cap
 * ---------------------------------------------------------------------------- */
.globl mc_companion_handle_frame
.type mc_companion_handle_frame, @function
mc_companion_handle_frame:
    /* Basic validation */
    beqz    a0, .Lcomp_zero_ret
    beqz    a1, .Lcomp_zero_ret
    beqz    a3, .Lcomp_zero_ret
    li      t0, 4
    bltu    a2, t0, .Lcomp_zero_ret
    li      t0, 4
    bltu    a4, t0, .Lcomp_zero_ret

    /* Check start marker '<' (0x3C) */
    lbu     t0, 0(a1)
    li      t1, COMP_FRAME_IN
    bne     t0, t1, .Lcomp_zero_ret

    /* Read payload_len (LE u16) */
    lbu     t0, 1(a1)
    lbu     t1, 2(a1)
    slli    t1, t1, 8
    or      t0, t0, t1                  /* plen */
    beqz    t0, .Lcomp_zero_ret
    /* FIX #49: drop frames whose payload exceeds COMP_MAX_FRAME_SIZE (176 B) */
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

    mv      s0, a0                      /* s0 = node */
    addi    s1, a1, 3                   /* s1 = payload ptr */
    mv      s2, t0                      /* s2 = plen */
    mv      s3, a3                      /* s3 = out_frame */
    li      s4, 3                       /* s4 = write cursor (after 3B header) */
    mv      s5, a4                      /* s5 = out_cap */

    /* Dispatch on cmd = payload[0] */
    lbu     t0, 0(s1)

    li      t1, CMD_APP_START
    beq     t0, t1, .Lcmd_app_start
    li      t1, CMD_DEVICE_QUERY
    beq     t0, t1, .Lcmd_device_query
    li      t1, CMD_GET_DEVICE_TIME
    beq     t0, t1, .Lcmd_get_time
    li      t1, CMD_SET_DEVICE_TIME
    beq     t0, t1, .Lcmd_set_time
    li      t1, CMD_SET_ADVERT_NAME
    beq     t0, t1, .Lcmd_set_name
    li      t1, CMD_SET_RADIO_PARAMS
    beq     t0, t1, .Lcmd_set_radio
    li      t1, CMD_SET_RADIO_TX_POWER
    beq     t0, t1, .Lcmd_set_tx_power
    li      t1, CMD_SEND_SELF_ADVERT
    beq     t0, t1, .Lcmd_send_advert
    li      t1, CMD_GET_CONTACTS
    beq     t0, t1, .Lcmd_get_contacts
    li      t1, CMD_SYNC_NEXT_MESSAGE
    beq     t0, t1, .Lcmd_sync_msg
    li      t1, CMD_GET_BATT_AND_STORAGE
    beq     t0, t1, .Lcmd_get_batt
    li      t1, CMD_EXPORT_PRIVATE_KEY
    beq     t0, t1, .Lcmd_export_prv
    li      t1, CMD_REBOOT
    beq     t0, t1, .Lcmd_do_reboot
    li      t1, CMD_GET_CHANNEL
    beq     t0, t1, .Lcmd_get_channel
    li      t1, CMD_SET_CHANNEL
    beq     t0, t1, .Lcmd_set_channel
    li      t1, CMD_SET_DEFAULT_FLOOD_SCOPE
    beq     t0, t1, .Lcmd_set_flood_scope
    li      t1, CMD_GET_DEFAULT_FLOOD_SCOPE
    beq     t0, t1, .Lcmd_get_flood_scope
    li      t1, MCRS_OPCODE
    beq     t0, t1, .Lcmd_mcrs

    /* Unsupported command */
    li      a0, RESP_CODE_ERR
    call    .Lcomp_put8
    li      a0, COMP_ERR_UNSUPPORTED
    call    .Lcomp_put8
    j       .Lcomp_finalize

/* --- CMD_APP_START (1) -> RESP_CODE_SELF_INFO (5) --- */
.Lcmd_app_start:
    li      a0, RESP_CODE_SELF_INFO
    call    .Lcomp_put8
    lbu     a0, NODE_OFF_ROLE(s0)
    bnez    a0, .Las_role_ok
    li      a0, MC_ADV_TYPE_CHAT
.Las_role_ok:
    call    .Lcomp_put8
    lbu     a0, (NODE_OFF_RADIO + RCFG_OFF_TX_POWER)(s0)
    call    .Lcomp_put8
    li      a0, 22                      /* max_tx_power */
    call    .Lcomp_put8
    addi    a0, s0, NODE_OFF_PUB_KEY
    li      a1, MC_PUB_KEY_SIZE
    call    .Lcomp_put_bytes
    lw      a0, NODE_OFF_LAT(s0)
    call    .Lcomp_put32_le
    lw      a0, NODE_OFF_LON(s0)
    call    .Lcomp_put32_le
    li      a0, 0                       /* multi_acks */
    call    .Lcomp_put8
    li      a0, 0                       /* advert_loc_policy */
    call    .Lcomp_put8
    li      a0, 0                       /* telemetry_modes */
    call    .Lcomp_put8
    li      a0, 0                       /* manual_add_contacts */
    call    .Lcomp_put8
    lw      a0, (NODE_OFF_RADIO + RCFG_OFF_FREQ_HZ)(s0)
    li      t0, 1000
    divu    a0, a0, t0                  /* freq in kHz */
    call    .Lcomp_put32_le
    lw      a0, (NODE_OFF_RADIO + RCFG_OFF_BW_HZ)(s0)
    call    .Lcomp_put32_le             /* bw in Hz */
    lbu     a0, (NODE_OFF_RADIO + RCFG_OFF_SF)(s0)
    call    .Lcomp_put8
    lbu     a0, (NODE_OFF_RADIO + RCFG_OFF_CR)(s0)
    call    .Lcomp_put8
    /* Append node_name (NUL-terminated, up to 31 bytes) */
    addi    t0, s0, NODE_OFF_NAME
    li      t1, 0
    li      t2, 31
.Las_name_len:
    bgeu    t1, t2, .Las_name_emit
    add     t3, t0, t1
    lbu     t4, 0(t3)
    beqz    t4, .Las_name_emit
    addi    t1, t1, 1
    j       .Las_name_len
.Las_name_emit:
    mv      a0, t0
    mv      a1, t1
    call    .Lcomp_put_bytes
    j       .Lcomp_finalize

/* --- CMD_DEVICE_QUERY (22) -> RESP_CODE_DEVICE_INFO (13) --- */
.Lcmd_device_query:
    li      a0, RESP_CODE_DEVICE_INFO
    call    .Lcomp_put8
    li      a0, COMP_FW_VER_CODE        /* 14 */
    call    .Lcomp_put8
    li      a0, (NEIGHBOR_MAX / 2)      /* max_contacts / 2 */
    call    .Lcomp_put8
    li      a0, 4                       /* max_group_channels */
    call    .Lcomp_put8
    li      a0, 0                       /* ble_pin u32 */
    call    .Lcomp_put32_le
    la      a0, .Lcomp_build_date
    li      a1, 12
    call    .Lcomp_put_padded
    la      a0, .Lcomp_mfr
    li      a1, 40
    call    .Lcomp_put_padded
    la      a0, .Lcomp_fw_ver
    li      a1, 20
    call    .Lcomp_put_padded
    lhu     a0, NODE_OFF_FLAGS(s0)
    andi    a0, a0, 1                   /* repeat_enabled */
    call    .Lcomp_put8
    li      a0, 0                       /* path_hash_mode */
    call    .Lcomp_put8
    j       .Lcomp_finalize

/* --- CMD_GET_DEVICE_TIME (5) -> RESP_CODE_CURR_TIME (9) --- */
.Lcmd_get_time:
    li      a0, RESP_CODE_CURR_TIME
    call    .Lcomp_put8
    lw      a0, NODE_OFF_RTC_SEC(s0)
    call    .Lcomp_put32_le
    j       .Lcomp_finalize

/* --- CMD_SET_DEVICE_TIME (6) --- */
.Lcmd_set_time:
    li      t0, 5
    bltu    s2, t0, .Lcomp_err_arg
    addi    a0, s1, 1
    call    .Lcomp_get32_le
    lw      t0, NODE_OFF_RTC_SEC(s0)
    bltu    a0, t0, .Lcomp_err_arg
    sw      a0, NODE_OFF_RTC_SEC(s0)
    la      t0, mc_timesync_note_set
    beqz    t0, 1f
    mv      a0, s0
    li      a1, TIME_CLOCK_APPROX
    jalr    ra, t0, 0
1:  la      t0, g_comp_ts_dirty
    li      t1, 1
    sb      t1, 0(t0)
    j       .Lcomp_ok

/* --- CMD_SET_ADVERT_NAME (8) --- */
.Lcmd_set_name:
    li      t0, 2
    bltu    s2, t0, .Lcomp_err_arg
    addi    t0, s2, -1
    li      t1, 31
    bleu    t0, t1, .Lcsn_len_ok
    mv      t0, t1
.Lcsn_len_ok:
    addi    t2, s1, 1
    addi    t3, s0, NODE_OFF_NAME
.Lcsn_copy:
    beqz    t0, .Lcsn_term
    lbu     t4, 0(t2)
    beqz    t4, .Lcsn_term
    sb      t4, 0(t3)
    addi    t2, t2, 1
    addi    t3, t3, 1
    addi    t0, t0, -1
    j       .Lcsn_copy
.Lcsn_term:
    sb      zero, 0(t3)
    j       .Lcomp_ok

/* --- CMD_SET_RADIO_PARAMS (11) --- */
.Lcmd_set_radio:
    li      t0, 11
    bltu    s2, t0, .Lcomp_err_arg
    addi    a0, s1, 1
    call    .Lcomp_get32_le
    mv      s6, a0                      /* freq_khz */
    addi    a0, s1, 5
    call    .Lcomp_get32_le             /* a0 = bw_hz */
    lbu     t2, 9(s1)                   /* sf */
    lbu     t3, 10(s1)                  /* cr */

    /* Validate ranges */
    li      t0, 150000
    bltu    s6, t0, .Lcomp_err_arg
    li      t0, 2500000
    bgtu    s6, t0, .Lcomp_err_arg
    li      t0, 7000
    bltu    a0, t0, .Lcomp_err_arg
    li      t0, 500000
    bgtu    a0, t0, .Lcomp_err_arg
    li      t0, 5
    bltu    t2, t0, .Lcomp_err_arg
    li      t0, 12
    bgtu    t2, t0, .Lcomp_err_arg
    li      t0, 5
    bltu    t3, t0, .Lcomp_err_arg
    li      t0, 8
    bgtu    t3, t0, .Lcomp_err_arg

    /* Store updated RadioParams */
    li      t0, 1000
    mul     t1, s6, t0                  /* freq_hz */
    sw      t1, (NODE_OFF_RADIO + RCFG_OFF_FREQ_HZ)(s0)
    sw      a0, (NODE_OFF_RADIO + RCFG_OFF_BW_HZ)(s0)
    sb      t2, (NODE_OFF_RADIO + RCFG_OFF_SF)(s0)
    sb      t3, (NODE_OFF_RADIO + RCFG_OFF_CR)(s0)
    li      t0, 8
    li      t1, 32
    bleu    t2, t0, .Lcsr_pre_ok
    li      t1, 16
.Lcsr_pre_ok:
    sh      t1, (NODE_OFF_RADIO + RCFG_OFF_PREAMBLE)(s0)

    lhu     t0, NODE_OFF_FLAGS(s0)
    ori     t0, t0, NODE_FLAG_RADIO_DIRTY
    sh      t0, NODE_OFF_FLAGS(s0)
    j       .Lcomp_ok

/* --- CMD_SET_RADIO_TX_POWER (12) --- */
.Lcmd_set_tx_power:
    li      t0, 2
    bltu    s2, t0, .Lcomp_err_arg
    lb      t0, 1(s1)                   /* signed i8 power */
    li      t1, -9
    blt     t0, t1, .Lcomp_err_arg
    li      t1, 22
    bgt     t0, t1, .Lcomp_err_arg
    sb      t0, (NODE_OFF_RADIO + RCFG_OFF_TX_POWER)(s0)
    lhu     t1, NODE_OFF_FLAGS(s0)
    ori     t1, t1, NODE_FLAG_RADIO_DIRTY
    sh      t1, NODE_OFF_FLAGS(s0)
    j       .Lcomp_ok

/* --- CMD_SEND_SELF_ADVERT (7) --- */
.Lcmd_send_advert:
    lhu     t0, NODE_OFF_FLAGS(s0)
    ori     t0, t0, NODE_FLAG_ADVERT_PENDING
    li      t1, 2
    bltu    s2, t1, .Lcsa_store
    lbu     t2, 1(s1)
    li      t1, 1
    bne     t2, t1, .Lcsa_store
    li      t1, NODE_FLAG_ADVERT_FLOOD
    or      t0, t0, t1
.Lcsa_store:
    sh      t0, NODE_OFF_FLAGS(s0)
    j       .Lcomp_ok

/* --- CMD_GET_CONTACTS (4) -> RESP_CODE_CONTACTS_START (2) + count --- */
.Lcmd_get_contacts:
    li      a0, RESP_CODE_CONTACTS_START
    call    .Lcomp_put8
    la      t0, g_comp_contact_cnt
    lw      a0, 0(t0)
    beqz    a0, 1f
    la      t1, g_comp_contact_iter
    li      t2, 1
    sw      t2, 0(t1)
    call    .Lcomp_put32_le
    j       .Lcomp_finalize
1:  lw      a0, NODE_OFF_NEIGHBOR_COUNT(s0)
    call    .Lcomp_put32_le
    j       .Lcomp_finalize

/* --- CMD_GET_CHANNEL (31) -> RESP_CODE_CHANNEL_INFO (18) + idx(1) + name(32) + key(16) --- */
.Lcmd_get_channel:
    call    mc_companion_init_channels
    li      t0, 2
    bltu    s2, t0, .Lcomp_err_arg
    lbu     t1, 1(s1)
    li      t0, COMP_MAX_CHANNELS
    bgeu    t1, t0, .Lcomp_err_arg
    li      a0, RESP_CODE_CHANNEL_INFO
    call    .Lcomp_put8
    lbu     a0, 1(s1)
    call    .Lcomp_put8
    lbu     t1, 1(s1)
    li      t2, COMP_CHAN_STRIDE
    mul     t1, t1, t2
    la      t0, g_comp_channels
    add     s6, t0, t1
    addi    a0, s6, 4
    li      a1, 32
    call    .Lcomp_put_padded
    addi    a0, s6, 36
    li      a1, 16
    call    .Lcomp_put_bytes
    j       .Lcomp_finalize

/* --- CMD_SET_CHANNEL (32) -> [32, idx, name32, key16] --- */
.Lcmd_set_channel:
    call    mc_companion_init_channels
    li      t0, 50
    bltu    s2, t0, .Lcomp_err_arg
    li      t0, 66
    bgeu    s2, t0, .Lcomp_err_arg
    lbu     a0, 1(s1)
    li      t0, COMP_MAX_CHANNELS
    bgeu    a0, t0, .Lcomp_err_arg
    addi    a1, s1, 2
    addi    a2, s1, 34
    li      a3, 16
    call    mc_companion_set_channel
    j       .Lcomp_ok

/* --- CMD_SYNC_NEXT_MESSAGE (10) -> RESP_CODE_NO_MORE_MSGS (10) --- */
.Lcmd_sync_msg:
    li      a0, RESP_CODE_NO_MORE_MSGS
    call    .Lcomp_put8
    j       .Lcomp_finalize

/* --- CMD_GET_BATT_AND_STORAGE (20) -> RESP_CODE_BATT_STORAGE (12) --- */
.Lcmd_get_batt:
    li      a0, RESP_CODE_BATT_STORAGE
    call    .Lcomp_put8
    lhu     a0, NODE_OFF_BATT_MV(s0)
    call    .Lcomp_put16_le
    li      a0, 0                       /* used_kb */
    call    .Lcomp_put32_le
    li      a0, 64                      /* total_kb */
    call    .Lcomp_put32_le
    j       .Lcomp_finalize

/* --- CMD_EXPORT_PRIVATE_KEY (23) -> RESP_CODE_PRIVATE_KEY (14) + prv64 --- */
.Lcmd_export_prv:
    li      a0, RESP_CODE_PRIVATE_KEY
    call    .Lcomp_put8
    addi    a0, s0, NODE_OFF_PRV_KEY
    li      a1, MC_PRV_KEY_SIZE
    call    .Lcomp_put_bytes
    j       .Lcomp_finalize

/* --- CMD_REBOOT (19) --- */
.Lcmd_do_reboot:
    li      t0, 1
    beq     s2, t0, .Lcrb_accept
    li      t0, 7
    bltu    s2, t0, .Lcomp_err_arg
    addi    t0, s1, 1
    la      t1, .Lcomp_reboot_kw
    li      t2, 6
.Lcrb_cmp:
    lbu     t3, 0(t0)
    lbu     t4, 0(t1)
    bne     t3, t4, .Lcomp_err_arg
    addi    t0, t0, 1
    addi    t1, t1, 1
    addi    t2, t2, -1
    bnez    t2, .Lcrb_cmp
.Lcrb_accept:
    lhu     t0, NODE_OFF_FLAGS(s0)
    ori     t0, t0, NODE_FLAG_REBOOT_PENDING
    sh      t0, NODE_OFF_FLAGS(s0)
    j       .Lcomp_ok

/* --- CMD_SET_DEFAULT_FLOOD_SCOPE (63) — FIX #57 ---
 * Accepts plen == 1 (clear scope) or plen >= 48 (1 + 31B name + 16B key).
 * Strictly rejects truncated 2..47 byte frames with RESP_CODE_ERR! */
.Lcmd_set_flood_scope:
    li      t0, 1
    beq     s2, t0, .Lsfs_clear
    li      t0, 48
    bltu    s2, t0, .Lcomp_err_arg      /* FIX #57: reject 2..47B truncated scope! */
    /* Validate non-empty NUL-terminated name in payload[1..32] (len 1..30) */
    lbu     t0, 1(s1)
    beqz    t0, .Lcomp_err_arg
    li      t1, 0                       /* idx 0..30 */
    li      t2, 31
.Lsfs_find_nul:
    bgeu    t1, t2, .Lcomp_err_arg      /* no NUL in 31B -> name_len >= 31 -> reject */
    addi    t3, s1, 1
    add     t3, t3, t1
    lbu     t4, 0(t3)
    beqz    t4, .Lsfs_name_ok
    addi    t1, t1, 1
    j       .Lsfs_find_nul
.Lsfs_name_ok:
    /* Copy 31B name (NUL-terminated) and 16B key */
    la      t2, .Lcomp_scope_name
    addi    t3, s1, 1
    li      t4, 0
.Lsfs_cp_name:
    lbu     t5, 0(t3)
    sb      t5, 0(t2)
    addi    t2, t2, 1
    addi    t3, t3, 1
    addi    t4, t4, 1
    li      t5, 31
    bltu    t4, t5, .Lsfs_cp_name
    sb      zero, 0(t2)
    la      t2, .Lcomp_scope_key
    addi    t3, s1, 32
    li      t4, 16
.Lsfs_cp_key:
    lbu     t5, 0(t3)
    sb      t5, 0(t2)
    addi    t2, t2, 1
    addi    t3, t3, 1
    addi    t4, t4, -1
    bnez    t4, .Lsfs_cp_key
    j       .Lcomp_ok

.Lsfs_clear:
    la      t0, .Lcomp_scope_name
    sb      zero, 0(t0)
    la      t0, .Lcomp_scope_key
    sw      zero, 0(t0)
    sw      zero, 4(t0)
    sw      zero, 8(t0)
    sw      zero, 12(t0)
    j       .Lcomp_ok

/* --- CMD_GET_DEFAULT_FLOOD_SCOPE (64) --- */
.Lcmd_get_flood_scope:
    li      a0, RESP_CODE_DEFAULT_FLOOD_SCOPE
    call    .Lcomp_put8
    la      t0, .Lcomp_scope_name
    lbu     t1, 0(t0)
    beqz    t1, .Lcomp_finalize
    mv      a0, t0
    li      a1, 31
    call    .Lcomp_put_padded
    la      a0, .Lcomp_scope_key
    li      a1, 16
    call    .Lcomp_put_bytes
    j       .Lcomp_finalize

/* --- MCRS v3 Extension Opcode (0x70) -> mc_mcrs_handle_cmd --- */
.Lcmd_mcrs:
    la      t0, mc_mcrs_handle_cmd
    beqz    t0, .Lcmd_mcrs_unsup
    mv      a0, s0                      /* node */
    mv      a1, s1                      /* payload (starts with 0x70) */
    mv      a2, s2                      /* plen */
    addi    a3, s3, 3                   /* out payload buffer */
    addi    a4, s5, -3                  /* out payload cap */
    jalr    ra, t0, 0
    beqz    a0, .Lcmd_mcrs_unsup
    add     s4, s4, a0
    j       .Lcomp_finalize
.Lcmd_mcrs_unsup:
    li      a0, RESP_CODE_ERR
    call    .Lcomp_put8
    li      a0, COMP_ERR_UNSUPPORTED
    call    .Lcomp_put8
    j       .Lcomp_finalize

.Lcomp_ok:
    li      a0, RESP_CODE_OK
    call    .Lcomp_put8
    j       .Lcomp_finalize

.Lcomp_err_arg:
    li      a0, RESP_CODE_ERR
    call    .Lcomp_put8
    li      a0, COMP_ERR_ILLEGAL_ARG
    call    .Lcomp_put8

.Lcomp_finalize:
    /* Write '>' header + payload_len (LE u16) at out_frame[0..2] */
    li      t0, COMP_FRAME_OUT
    sb      t0, 0(s3)
    addi    t1, s4, -3                  /* resp_payload_len */
    sb      t1, 1(s3)
    srli    t1, t1, 8
    sb      t1, 2(s3)
    mv      a0, s4

    lw      ra, 44(sp)
    lw      s0, 40(sp)
    lw      s1, 36(sp)
    lw      s2, 32(sp)
    lw      s3, 28(sp)
    lw      s4, 24(sp)
    lw      s5, 20(sp)
    lw      s6, 16(sp)
    addi    sp, sp, 48
    ret

.Lcomp_zero_ret:
    li      a0, 0
    ret
.size mc_companion_handle_frame, .-mc_companion_handle_frame

/* ============================================================================
 * Companion Channel Table, Contact Iterator & MCRS/MCLG Loader (ESP32-C6)
 * ============================================================================ */
.section .text.mc_companion_channels, "ax", @progbits
.balign 4
.globl mc_companion_init_channels
.type mc_companion_init_channels, @function
mc_companion_init_channels:
    la      t0, g_comp_chan_inited
    lw      t1, 0(t0)
    bnez    t1, .Lcic_ret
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
.Lcic_ret:
    ret
.size mc_companion_init_channels, .-mc_companion_init_channels

.globl mc_companion_set_channel
.type mc_companion_set_channel, @function
mc_companion_set_channel:
    /* a0=idx, a1=name32, a2=secret, a3=secret_len */
    li      t0, COMP_MAX_CHANNELS
    bgeu    a0, t0, .Lcsc_out
    li      t0, COMP_CHAN_STRIDE
    mul     t0, a0, t0
    la      t1, g_comp_channels
    add     t1, t1, t0
    li      t2, 1
    sb      t2, 0(t1)
    li      t2, 0
    li      t3, 0                   /* hit_nul */
1:  li      t4, 32
    bgeu    t2, t4, 3f
    li      t5, 0
    bnez    t3, 2f
    add     t6, a1, t2
    lbu     t5, 0(t6)
    bnez    t5, 2f
    li      t3, 1
2:  addi    t6, t1, 4
    add     t6, t6, t2
    sb      t5, 0(t6)
    addi    t2, t2, 1
    j       1b
3:  sb      zero, 35(t1)
    li      t2, 0
4:  li      t4, 32
    bgeu    t2, t4, .Lcsc_out
    li      t5, 0
    bgeu    t2, a3, 5f
    add     t6, a2, t2
    lbu     t5, 0(t6)
5:  addi    t6, t1, 36
    add     t6, t6, t2
    sb      t5, 0(t6)
    addi    t2, t2, 1
    j       4b
.Lcsc_out:
    ret
.size mc_companion_set_channel, .-mc_companion_set_channel

/* u32 mc_companion_poll_iter_frame(u8 *out_frame) -> total_len (0 if idle) */
.globl mc_companion_poll_iter_frame
.type mc_companion_poll_iter_frame, @function
mc_companion_poll_iter_frame:
    la      t0, g_comp_contact_iter
    lw      t1, 0(t0)               /* 0 = idle, 1..cnt+1 = next */
    beqz    t1, .Lcpi_idle
    la      t2, g_comp_contact_cnt
    lw      t2, 0(t2)
    addi    t3, t1, -1              /* idx = iter - 1 */
    bgeu    t3, t2, .Lcpi_end

    addi    t1, t1, 1
    sw      t1, 0(t0)
    /* Emit '>' len=148 (0x94, 0x00) + RESP_CODE_CONTACT (3) + 147B v14 ContactInfo */
    li      t4, COMP_FRAME_OUT; sb t4, 0(a0)
    li      t4, 148;            sb t4, 1(a0)
    sb      zero, 2(a0)
    li      t4, RESP_CODE_CONTACT; sb t4, 3(a0)

    /* Disk ContactInfo (151B): pub32(0..31), name32(32..63), type(64), flags(65), plen(66),
     * path64(67..130), adv_ts(131..134), lastmod(135..138), lat(139..142), lon(143..146), sync(147..150)
     * v14 wire Contact (147B after code): pub32, type, flags, plen, path64, name32, adv_ts4, lat4, lon4, lastmod4 */
    li      t4, 152
    mul     t3, t3, t4
    la      t4, g_comp_contacts
    add     t4, t4, t3              /* src 151B raw disk record */

    /* pub32 -> out+4..35 */
    li      t5, 0
1:  add     t6, t4, t5; lbu t6, 0(t6); addi a2, a0, 4; add a2, a2, t5; sb t6, 0(a2)
    addi    t5, t5, 1; li a3, 32; bltu t5, a3, 1b
    /* type, flags, plen -> out+36..38 */
    lbu     t6, 64(t4); sb t6, 36(a0)
    lbu     t6, 65(t4); sb t6, 37(a0)
    lbu     t6, 66(t4); sb t6, 38(a0)
    /* path64 -> out+39..102 */
    li      t5, 0
2:  addi    t6, t4, 67; add t6, t6, t5; lbu t6, 0(t6); addi a2, a0, 39; add a2, a2, t5; sb t6, 0(a2)
    addi    t5, t5, 1; li a3, 64; bltu t5, a3, 2b
    /* name32 -> out+103..134 */
    li      t5, 0
3:  addi    t6, t4, 32; add t6, t6, t5; lbu t6, 0(t6); addi a2, a0, 103; add a2, a2, t5; sb t6, 0(a2)
    addi    t5, t5, 1; li a3, 32; bltu t5, a3, 3b
    /* adv_ts(131..134) -> out+135..138; lat(139..142) -> out+139..142; lon(143..146) -> out+143..146; lastmod(135..138) -> out+147..150 */
    li      t5, 0
4:  addi    t6, t4, 131; add t6, t6, t5; lbu t6, 0(t6); addi a2, a0, 135; add a2, a2, t5; sb t6, 0(a2)
    addi    t6, t4, 139; add t6, t6, t5; lbu t6, 0(t6); addi a2, a0, 139; add a2, a2, t5; sb t6, 0(a2)
    addi    t6, t4, 143; add t6, t6, t5; lbu t6, 0(t6); addi a2, a0, 143; add a2, a2, t5; sb t6, 0(a2)
    addi    t6, t4, 135; add t6, t6, t5; lbu t6, 0(t6); addi a2, a0, 147; add a2, a2, t5; sb t6, 0(a2)
    addi    t5, t5, 1; li a3, 4; bltu t5, a3, 4b
    li      a0, 151                 /* 3 + 148 */
    ret

.Lcpi_end:
    sw      zero, 0(t0)
    li      t4, COMP_FRAME_OUT;            sb t4, 0(a0)
    li      t4, 5;                         sb t4, 1(a0)
    sb      zero, 2(a0)
    li      t4, RESP_CODE_END_OF_CONTACTS; sb t4, 3(a0)
    sb      zero, 4(a0); sb zero, 5(a0); sb zero, 6(a0); sb zero, 7(a0)
    li      a0, 8
    ret
.Lcpi_idle:
    li      a0, 0
    ret
.size mc_companion_poll_iter_frame, .-mc_companion_poll_iter_frame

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

    mv      s0, a0                  /* node */
    mv      s1, a1                  /* fl */
    mv      s2, a2                  /* comp_base */
    mv      s3, a3                  /* comp_size */
    mv      s4, a4                  /* scratch_4k */
    li      s5, 0                   /* got_id = 0 */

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

    /* 1. CompBlob::Identity (base + 0x0000 / +0x1000) */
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

    /* 2. CompBlob::Clock (base + 0x6000 / +0x7000) + journal */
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
    addi    a1, s0, NODE_OFF_NAME; li a2, 31
    li      t0, 0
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
    /* 4. CompBlob::Channels (base + 0x4000 / +0x5000): N * 65B */
    mv      a0, s1; li t0, 0x4000; add a1, s2, t0; li t0, 0x5000; add a2, s2, t0; mv a3, s4; li a4, 3072
    call    mc_storage_load_pair_safe
    li      t0, 65
    blt     a0, t0, .Lrvc_layout
    mv      s6, a0
    li      s7, 0
1:  addi    t0, s7, 65
    bgtu    t0, s6, .Lrvc_layout
    add     t1, s4, s7
    lbu     a0, 0(t1)
    addi    a1, t1, 1
    addi    a2, t1, 33
    li      a3, 32
    call    mc_companion_set_channel
    addi    s7, s7, 65
    j       1b

.Lrvc_layout:
    /* 5. CompBlob::Layout (+0xA000/+0xB000 == "ring" -> +0x14000, else +0x28000) */
    mv      a0, s1; li t0, 0xA000; add a1, s2, t0; li t0, 0xB000; add a2, s2, t0; mv a3, s4; li a4, 32
    call    mc_storage_load_pair_safe
    li      t0, 0x28000
    li      t1, 4
    bne     a0, t1, .Lrvc_mclg
    lw      t2, 0(s4)
    li      t3, 0x676E6972          /* "ring" */
    bne     t2, t3, .Lrvc_mclg
    li      t0, 0x14000

.Lrvc_mclg:
    bgeu    t0, s3, .Lrvc_done
    add     s6, s2, t0              /* log_start */
    add     s7, s2, s3              /* log_end */
    sw      zero, 0(sp)             /* best_seq = 0 */
    sw      zero, 4(sp)             /* best_addr = 0 */
    sw      zero, 8(sp)             /* best_len = 0 */

.Lrvc_scan:
    addi    t0, s6, 16
    bgtu    t0, s7, .Lrvc_load_recs
    lw      a0, 12(s1); mv a1, s6; mv a2, s4; li a3, 16; lw t2, 0(s1); jalr ra, t2, 0
    bnez    a0, .Lrvc_load_recs
    lw      t0, 0(s4)
    li      t1, 0x474C434D          /* "MCLG" */
    beq     t0, t1, .Lrvc_hdr_ok
    /* Advance to next 4KB sector */
    srli    s6, s6, 12
    addi    s6, s6, 1
    slli    s6, s6, 12
    j       .Lrvc_scan

.Lrvc_hdr_ok:
    lw      t1, 4(s4)               /* seq */
    lw      t2, 8(s4)               /* rlen */
    addi    t3, s6, 16
    add     t4, t3, t2
    bgtu    t4, s7, .Lrvc_load_recs
    lw      t5, 0(sp)               /* best_seq */
    beqz    t5, 1f
    sub     t6, t1, t5
    blez    t6, 2f
1:  sw      t1, 0(sp)
    sw      t3, 4(sp)
    sw      t2, 8(sp)
2:  addi    t2, t2, 19
    andi    t2, t2, -4
    add     s6, s6, t2
    j       .Lrvc_scan

.Lrvc_load_recs:
    lw      s6, 4(sp)               /* data_addr */
    lw      s7, 8(sp)               /* rem_len */
    li      t0, COMP_CONT_DISK_LEN
    bltu    s7, t0, .Lrvc_done
    li      t5, 0                   /* idx */
.Lrvc_cloop:
    li      t0, COMP_CONT_DISK_LEN
    bltu    s7, t0, .Lrvc_cset
    li      t0, COMP_MAX_CONTACTS
    bgeu    t5, t0, .Lrvc_cset
    sw      t5, 12(sp)
    li      t0, 152
    mul     t1, t5, t0
    la      t2, g_comp_contacts
    add     a2, t2, t1
    lw      a0, 12(s1); mv a1, s6; li a3, COMP_CONT_DISK_LEN; lw t2, 0(s1); jalr ra, t2, 0
    lw      t5, 12(sp)
    bnez    a0, .Lrvc_cset
    addi    s6, s6, COMP_CONT_DISK_LEN
    addi    s7, s7, -COMP_CONT_DISK_LEN
    addi    t5, t5, 1
    j       .Lrvc_cloop
.Lrvc_cset:
    la      t0, g_comp_contact_cnt
    sw      t5, 0(t0)

.Lrvc_done:
    mv      a0, s5
    lw      s7, 28(sp)
    lw      s6, 32(sp)
    lw      s5, 36(sp)
    lw      s4, 40(sp)
    lw      s3, 44(sp)
    lw      s2, 48(sp)
    lw      s1, 52(sp)
    lw      s0, 56(sp)
    lw      ra, 60(sp)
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
3:  addi    t1, t1, 152; addi t2, t2, 1; j 1b
4:  li      a0, 0; ret
.size mc_companion_find_pub_by_prefix6, .-mc_companion_find_pub_by_prefix6
