/* ============================================================================
 * MeshCore Pure ARM Thumb-2 — Companion Binary Protocol v14 Frame Handler
 * Input:  '<' (0x3C) + len_lo + len_hi + payload[0..len-1]
 * Output: '>' (0x3E) + len_lo + len_hi + resp[0..rlen-1]
 * ============================================================================ */
    .syntax unified
    .thumb
    .include "meshcore_consts.inc"

    .equ CMD_SET_DEFAULT_FLOOD_SCOPE,  63
    .equ CMD_GET_DEFAULT_FLOOD_SCOPE,  64
    .equ RESP_CODE_DEFAULT_FLOOD_SCOPE, 24

    .bss
    .align 2
g_comp_scope_name:  .space 32
g_comp_scope_key:   .space 16

    .text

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


/* ----------------------------------------------------------------------------
 * u32 mc_companion_handle_frame(NodeState *node, const u8 *in_frame, u32 in_len,
 *                               u8 *out_frame, u32 out_cap)
 * Args: r0=node, r1=in_frame, r2=in_len, r3=out_frame, [sp+0]=out_cap
 * Returns total output frame length (3 + resp_body_len), or 0 on bad framing.
 * ---------------------------------------------------------------------------- */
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

    /* Output body starts at out_frame + 3; body_cap = out_cap - 3 */
    add     r8, r7, #3
    movs    r9, #0                  /* body_pos = 0 */
    sub     r10, r10, #3

    /* Dispatch on cmd = payload[0] */
    ldrb    r0, [r5, #0]

    cmp     r0, #CMD_APP_START
    beq     .Lcmd_app_start
    cmp     r0, #CMD_DEVICE_QUERY
    beq     .Lcmd_device_query
    cmp     r0, #CMD_GET_DEVICE_TIME
    beq     .Lcmd_get_time
    cmp     r0, #CMD_SET_DEVICE_TIME
    beq     .Lcmd_set_time
    cmp     r0, #CMD_SET_ADVERT_NAME
    beq     .Lcmd_set_name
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
    cmp     r0, #CMD_REBOOT
    beq     .Lcmd_reboot
    cmp     r0, #CMD_SET_DEFAULT_FLOOD_SCOPE
    beq     .Lcmd_set_flood_scope
    cmp     r0, #CMD_GET_DEFAULT_FLOOD_SCOPE
    beq     .Lcmd_get_flood_scope
    cmp     r0, #MCRS_OPCODE
    beq     .Lcmd_mcrs

    /* Unsupported command -> [RESP_CODE_ERR, 1] */
    movs    r0, #RESP_CODE_ERR
    bl      _cmp_put8
    movs    r0, #1
    bl      _cmp_put8
    b       .Lcmp_finish

/* --- CMD_DEVICE_QUERY (22) -> RESP_CODE_DEVICE_INFO (13) --- */
.Lcmd_device_query:
    movs    r0, #RESP_CODE_DEVICE_INFO
    bl      _cmp_put8
    movs    r0, #14                 /* protocol/firmware ver code (v14) */
    bl      _cmp_put8
    movs    r0, #16                 /* max_contacts / 2 */
    bl      _cmp_put8
    movs    r0, #8                  /* max_channels */
    bl      _cmp_put8
    ldr     r0, =123456             /* default BLE PIN */
    bl      _cmp_put32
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
    movs    r0, #0                  /* path_hash_mode = 0 (1-byte) */
    bl      _cmp_put8
    b       .Lcmp_finish

/* --- CMD_APP_START (1) -> RESP_CODE_SELF_INFO (5) --- */
.Lcmd_app_start:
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
    movs    r0, #0                  /* multi_acks */
    bl      _cmp_put8
    movs    r0, #0                  /* advert_loc_policy */
    bl      _cmp_put8
    movs    r0, #0                  /* telemetry_modes */
    bl      _cmp_put8
    movs    r0, #0                  /* manual_add_contacts */
    bl      _cmp_put8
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
    b       .Lcmp_ok

/* --- CMD_SEND_SELF_ADVERT (7) --- */
.Lcmd_send_advert:
    ldrh    r0, [r4, #NODE_OFF_FLAGS]
    orr     r0, r0, #0x0100         /* pending advert flag */
    strh    r0, [r4, #NODE_OFF_FLAGS]
    b       .Lcmp_ok

/* --- CMD_GET_CONTACTS (4) -> RESP_CODE_CONTACTS_START (2) + u32 count --- */
.Lcmd_get_contacts:
    movs    r0, #RESP_CODE_CONTACTS_START
    bl      _cmp_put8
    ldr     r0, [r4, #NODE_OFF_NEIGHBOR_COUNT]
    bl      _cmp_put32
    b       .Lcmp_finish

/* --- CMD_SYNC_NEXT_MESSAGE (10) -> RESP_CODE_NO_MORE_MSGS (10) --- */
.Lcmd_sync_msg:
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
    orr     r0, r0, #0x0200         /* pending reboot flag */
    strh    r0, [r4, #NODE_OFF_FLAGS]
    b       .Lcmp_ok

/* --- CMD_SET_DEFAULT_FLOOD_SCOPE (63) — Phase 2 #57 ---
 * len == 1: clear default scope; 2..47: reject truncated with ERR_CODE_ILLEGAL_ARG(2);
 * len >= 48: validate 1..30-byte NUL-terminated name + 16-byte key.
 */
.Lcmd_set_flood_scope:
    cmp     r6, #1
    beq     .Lsfs_clear
    cmp     r6, #48                 /* 1 + 31 + 16 */
    blo     .Lcmp_err_arg
    /* Measure c_str length in payload[1..31] (31 bytes; must be 1..30) */
    adds    r1, r5, #1
    movs    r2, #0
.Lsfs_scan:
    cmp     r2, #31
    bhs     .Lcmp_err_arg           /* no NUL within 31 bytes -> len >= 31 -> illegal */
    ldrb    r0, [r1, r2]
    cbz     r0, .Lsfs_got_len
    adds    r2, r2, #1
    b       .Lsfs_scan
.Lsfs_got_len:
    cmp     r2, #0
    beq     .Lcmp_err_arg       /* empty name -> illegal */
    /* Store scope name + NUL */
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
    /* Store 16-byte scope key from payload[32..47] */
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
    cbz     r1, .Lcmp_finish
    movs    r1, #31
    bl      _cmp_put_padded
    ldr     r0, =g_comp_scope_key
    movs    r1, #16
    bl      _cmp_put_bytes
    b       .Lcmp_finish

/* --- MCRS_OPCODE (0x70) -> dispatch to mc_mcrs_handle_cmd --- */
.Lcmd_mcrs:
    sub     sp, sp, #8              /* keep 8-byte stack alignment */
    str     r10, [sp, #0]           /* 5th arg: out_cap (body_cap) */
    mov     r0, r4                  /* node */
    mov     r1, r5                  /* in (starts with 0x70) */
    mov     r2, r6                  /* in_len */
    mov     r3, r8                  /* out (body_base) */
    bl      mc_mcrs_handle_cmd
    add     sp, sp, #8
    cbz     r0, .Lcmp_unsup_mcrs
    mov     r9, r0
    b       .Lcmp_finish
.Lcmp_unsup_mcrs:
    movs    r0, #RESP_CODE_ERR
    bl      _cmp_put8
    movs    r0, #1
    bl      _cmp_put8
    b       .Lcmp_finish

.Lcmp_ok:
    movs    r0, #RESP_CODE_OK
    bl      _cmp_put8
    b       .Lcmp_finish

.Lcmp_err_arg:
    movs    r0, #RESP_CODE_ERR
    bl      _cmp_put8
    movs    r0, #2                  /* ERR_CODE_ILLEGAL_ARG */
    bl      _cmp_put8

.Lcmp_finish:
    /* Write header: '>' + body_len (LE16) */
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

/* Weak fallback when mcrs_ext.S is not linked (overridden by strong mc_mcrs_handle_cmd) */
    .weak mc_mcrs_handle_cmd
    .type mc_mcrs_handle_cmd, %function
    .thumb_func
mc_mcrs_handle_cmd:
    movs    r0, #0
    bx      lr
    .size mc_mcrs_handle_cmd, . - mc_mcrs_handle_cmd

    .section .rodata
.Ls_cmp_build:  .asciz "2026-12-03"
.Ls_cmp_mfr:    .asciz "MeshCore ASM"
.Ls_cmp_fw:     .asciz "v1.18.0-asm"
