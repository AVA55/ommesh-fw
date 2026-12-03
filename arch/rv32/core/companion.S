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

.weak mc_mcrs_handle_cmd

.equ NODE_FLAG_ADVERT_PENDING,  0x0100
.equ NODE_FLAG_REBOOT_PENDING,  0x0200
.equ NODE_FLAG_RADIO_DIRTY,     0x0400
.equ NODE_FLAG_ADVERT_FLOOD,    0x0800

.section .bss.companion_scope, "aw", @nobits
.align 2
.Lcomp_scope_name:  .space 32
.Lcomp_scope_key:   .space 16

.section .rodata.companion_v14, "a", @progbits
.Lcomp_build_date:  .asciz "2026-12-03"
.Lcomp_mfr:         .asciz "XIAO ESP32-C6 LR2021"
.Lcomp_fw_ver:      .asciz "v1.18.0-asm"
.Lcomp_reboot_kw:   .ascii "reboot"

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
    lw      a0, NODE_OFF_NEIGHBOR_COUNT(s0)
    call    .Lcomp_put32_le
    j       .Lcomp_finalize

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
