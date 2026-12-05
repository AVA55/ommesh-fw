/* ============================================================================
 * MeshCore Pure ARM Thumb-2 — Repeater Telemetry Push Engine (v1.19 #3892, #3936)
 *   - REQ_TYPE_SUBSCRIBE (0x08) / REQ_TYPE_UNSUBSCRIBE (0x09)
 *   - Raw LPP delta comparison (exact integer equivalent of float scaling)
 *   - #3936: LPP_GPS (0x88) movement tracking via integer spherical distance
 *   - #4014: Shared RO logins cannot subscribe to GPS deltas & have GPS stripped
 * ============================================================================ */
    .syntax unified
    .thumb
    .include "meshcore_consts.inc"

    .bss
    .align 2
    .global g_telem_subs
g_telem_subs:
    .space (TELEM_SUB_MAX * TELEM_SUB_STRIDE)

    .text

/* Helper: u32 _tp_lpp_size(u8 type) -> data byte size (1, 2, 4, or 9) */
    .type _tp_lpp_size, %function
    .thumb_func
_tp_lpp_size:
    cmp     r0, #0x00; beq 1f       /* DIGITAL_IN */
    cmp     r0, #0x01; beq 1f       /* DIGITAL_OUT */
    cmp     r0, #0x66; beq 1f       /* PRESENCE */
    cmp     r0, #0x68; beq 1f       /* HUMIDITY */
    cmp     r0, #0x82; beq 4f       /* LPP_DISTANCE */
    cmp     r0, #0x88; beq 9f       /* LPP_GPS */
    movs    r0, #2
    bx      lr
1:  movs    r0, #1
    bx      lr
4:  movs    r0, #4
    bx      lr
9:  movs    r0, #9
    bx      lr

/* Helper: const u8 *_tp_find_lpp(const u8 *buf, u32 len, u8 ch, u8 type) -> val ptr or NULL */
    .type _tp_find_lpp, %function
    .thumb_func
_tp_find_lpp:
    push    {r4-r7, lr}
    mov     r4, r0                  /* buf */
    mov     r5, r1                  /* len */
    mov     r6, r2                  /* ch */
    mov     r7, r3                  /* type */
    movs    r3, #0                  /* i */
1:  adds    r0, r3, #2
    cmp     r0, r5
    bhs     2f
    ldrb    r1, [r4, r3]            /* cur_ch */
    adds    r2, r3, #1
    ldrb    r2, [r4, r2]            /* cur_type */
    push    {r1, r2, r3}
    mov     r0, r2
    bl      _tp_lpp_size
    mov     r12, r0                 /* sz */
    pop     {r1, r2, r3}
    adds    r0, r3, #2
    add     r0, r0, r12
    cmp     r0, r5
    bhi     2f
    cmp     r1, r6
    bne     3f
    cmp     r2, r7
    bne     3f
    adds    r0, r4, r3
    adds    r0, r0, #2
    pop     {r4-r7, pc}
3:  adds    r3, r3, #2
    add     r3, r3, r12
    b       1b
2:  movs    r0, #0
    pop     {r4-r7, pc}

/* Helper: i32 _tp_read_val(const u8 *p, u8 type, u32 sz) -> signed/unsigned BE int */
    .type _tp_read_val, %function
    .thumb_func
_tp_read_val:
    cmp     r0, #0
    beq     .Lrv_zero
    cmp     r2, #1
    beq     .Lrv_1
    cmp     r2, #4
    beq     .Lrv_4
    /* 2-byte BE (signed for LPP_ANALOG_IN=0x02, LPP_TEMPERATURE=0x67) */
    ldrb    r3, [r0, #0]
    ldrb    r2, [r0, #1]
    orr     r3, r2, r3, lsl #8
    cmp     r1, #0x02
    beq     .Lrv_sx16
    cmp     r1, #0x67
    beq     .Lrv_sx16
    mov     r0, r3
    bx      lr
.Lrv_sx16:
    sxth    r0, r3
    bx      lr
.Lrv_1:
    ldrb    r0, [r0, #0]
    bx      lr
.Lrv_4:
    ldrb    r3, [r0, #0]
    ldrb    r2, [r0, #1]; orr r3, r2, r3, lsl #8
    ldrb    r2, [r0, #2]; orr r3, r2, r3, lsl #8
    ldrb    r2, [r0, #3]; orr r0, r2, r3, lsl #8
    bx      lr
.Lrv_zero:
    movs    r0, #0
    bx      lr

/* Helper: i32 _tp_read_s24_be(const u8 *p) */
    .type _tp_read_s24_be, %function
    .thumb_func
_tp_read_s24_be:
    ldrb    r1, [r0, #0]
    ldrb    r2, [r0, #1]
    ldrb    r3, [r0, #2]
    lsls    r1, r1, #24
    orr     r1, r1, r2, lsl #16
    orr     r1, r1, r3, lsl #8
    asrs    r0, r1, #8
    bx      lr

/* Helper: u32 _tp_has_gps_delta(const u8 *deltas, u32 len) -> 1/0 (#4014) */
    .type _tp_has_gps_delta, %function
    .thumb_func
_tp_has_gps_delta:
    push    {r4-r6, lr}
    mov     r4, r0
    mov     r5, r1
    movs    r6, #0
1:  adds    r0, r6, #2
    cmp     r0, r5
    bhs     2f
    adds    r1, r6, #1
    ldrb    r0, [r4, r1]
    cmp     r0, #LPP_GPS
    beq     3f
    bl      _tp_lpp_size
    adds    r6, r6, #2
    add     r6, r6, r0
    b       1b
2:  movs    r0, #0
    pop     {r4-r6, pc}
3:  movs    r0, #1
    pop     {r4-r6, pc}

/* ============================================================================
 * void mc_telem_sub_reset(void)
 * ============================================================================ */
    .section .text.mc_telem_push, "ax", %progbits
    .balign 4
    .global mc_telem_sub_reset
    .type mc_telem_sub_reset, %function
    .thumb_func
mc_telem_sub_reset:
    ldr     r0, =g_telem_subs
    movs    r1, #0
    movw    r2, #(TELEM_SUB_MAX * TELEM_SUB_STRIDE)
1:  str     r1, [r0], #4
    subs    r2, r2, #4
    bhi     1b
    bx      lr
    .size mc_telem_sub_reset, . - mc_telem_sub_reset

/* ============================================================================
 * u32 mc_telem_handle_sub(NodeState *node, const u8 *acl_slot,
 *                         const u8 *payload, u32 pay_len, u8 *reply_after_ts)
 * Returns extra reply bytes after 4B timestamp (4 on valid/err, 0 if denied).
 * ============================================================================ */
    .balign 4
    .global mc_telem_handle_sub
    .type mc_telem_handle_sub, %function
    .thumb_func
mc_telem_handle_sub:
    push    {r4-r10, lr}            /* 32B -> reply_after_ts at [sp,#32] */
    mov     r4, r0                  /* node */
    mov     r5, r1                  /* acl_slot (+0 pub32, +32 perm, +33 shared) */
    mov     r6, r2                  /* payload */
    mov     r7, r3                  /* pay_len */
    ldr     r8, [sp, #32]           /* reply_after_ts */

    cmp     r5, #0
    beq     .Lts_ret0
    ldrb    r0, [r5, #32]           /* perm */
    ands    r0, r0, #PERM_ACL_ROLE_MASK
    cmp     r0, #PERM_ACL_RO
    blo     .Lts_ret0
    cmp     r7, #8
    blo     .Lts_ret0

    /* Validate min_deltas_len in [3..24] and pay_len >= 8 + min_deltas_len */
    ldrb    r9, [r6, #7]            /* min_deltas_len */
    cmp     r9, #3
    blo     .Lts_err_reply
    cmp     r9, #24
    bhi     .Lts_err_reply
    adds    r0, r9, #8
    cmp     r7, r0
    blo     .Lts_err_reply

    /* #4014: shared RO login cannot subscribe to LPP_GPS movement alerts */
    ldrb    r10, [r5, #33]          /* shared_login */
    cmp     r10, #0
    beq     1f
    adds    r0, r6, #8
    mov     r1, r9
    bl      _tp_has_gps_delta
    cmp     r0, #0
    bne     .Lts_err_reply
1:
    /* Find existing slot by pub32, else first free/expired slot, else slot 0 */
    ldr     r1, =g_telem_subs
    movs    r2, #0                  /* i */
    movs    r7, #0                  /* free_slot = NULL */
    ldr     r12, [r4, #NODE_OFF_RTC_SEC]
.Lts_scan:
    cmp     r2, #TELEM_SUB_MAX
    bhs     .Lts_pick
    /* Compare pub32 */
    movs    r3, #0
2:  ldrb    r0, [r1, r3]
    push    {r2}
    ldrb    r2, [r5, r3]
    cmp     r0, r2
    pop     {r2}
    bne     .Lts_chk_free
    adds    r3, r3, #1
    cmp     r3, #32
    blo     2b
    mov     r7, r1                  /* matched existing slot */
    b       .Lts_fill
.Lts_chk_free:
    cmp     r7, #0
    bne     .Lts_next
    ldr     r0, [r1, #36]           /* expiry_sec */
    cmp     r0, #0
    beq     .Lts_take_free
    cmp     r12, r0
    bhi     .Lts_take_free
    b       .Lts_next
.Lts_take_free:
    mov     r7, r1
.Lts_next:
    adds    r1, r1, #TELEM_SUB_STRIDE
    adds    r2, r2, #1
    b       .Lts_scan
.Lts_pick:
    cmp     r7, #0
    bne     .Lts_fill
    ldr     r7, =g_telem_subs
.Lts_fill:
    /* Zero slot */
    movs    r0, #0
    movs    r1, #0
3:  str     r0, [r7, r1]
    adds    r1, r1, #4
    cmp     r1, #TELEM_SUB_STRIDE
    blo     3b
    /* Copy pub32 */
    movs    r1, #0
4:  ldrb    r0, [r5, r1]
    strb    r0, [r7, r1]
    adds    r1, r1, #1
    cmp     r1, #32
    blo     4b
    /* push_tag = u32_le(payload+0) */
    ldrb    r0, [r6, #0]
    ldrb    r1, [r6, #1]; orr r0, r0, r1, lsl #8
    ldrb    r1, [r6, #2]; orr r0, r0, r1, lsl #16
    ldrb    r1, [r6, #3]; orr r0, r0, r1, lsl #24
    str     r0, [r7, #32]
    /* timeout_secs = min(u16_le(payload+4), TELEM_SUBSCRIBE_MAX_SECS) */
    ldrb    r0, [r6, #4]
    ldrb    r1, [r6, #5]; orr r0, r0, r1, lsl #8
    movw    r1, #TELEM_SUBSCRIBE_MAX_SECS
    cmp     r0, r1
    it      hi
    movhi   r0, r1
    ldr     r2, [r4, #NODE_OFF_RTC_SEC]
    add     r2, r2, r0
    str     r2, [r7, #36]           /* expiry_sec */
    strb    r9, [r7, #40]           /* min_deltas_len */
    strb    r10, [r7, #41]          /* shared_login */
    /* Copy min_deltas */
    movs    r1, #0
5:  cmp     r1, r9
    bhs     6f
    adds    r2, r6, #8
    ldrb    r3, [r2, r1]
    adds    r2, r7, #44
    strb    r3, [r2, r1]
    adds    r1, r1, #1
    b       5b
6:  /* Reply: [timeout_le16, 0, 0] */
    strb    r0, [r8, #0]
    lsrs    r1, r0, #8
    strb    r1, [r8, #1]
    movs    r1, #0
    strb    r1, [r8, #2]
    strb    r1, [r8, #3]
    movs    r0, #4
    pop     {r4-r10, pc}

.Lts_err_reply:
    movs    r0, #0
    strb    r0, [r8, #0]
    strb    r0, [r8, #1]
    strb    r0, [r8, #2]
    strb    r0, [r8, #3]
    movs    r0, #4
    pop     {r4-r10, pc}
.Lts_ret0:
    movs    r0, #0
    pop     {r4-r10, pc}
    .size mc_telem_handle_sub, . - mc_telem_handle_sub

/* ============================================================================
 * u32 mc_telem_handle_unsub(NodeState *node, const u8 *acl_slot, u8 *reply_after_ts)
 * Returns 10 (total 14B reply) or 0 if denied.
 * ============================================================================ */
    .balign 4
    .global mc_telem_handle_unsub
    .type mc_telem_handle_unsub, %function
    .thumb_func
mc_telem_handle_unsub:
    push    {r4-r6, lr}
    cmp     r1, #0
    beq     .Ltu_ret0
    ldrb    r3, [r1, #32]
    ands    r3, r3, #PERM_ACL_ROLE_MASK
    cmp     r3, #PERM_ACL_RO
    blo     .Ltu_ret0

    ldr     r4, =g_telem_subs
    movs    r5, #0
1:  cmp     r5, #TELEM_SUB_MAX
    bhs     .Ltu_reply
    movs    r6, #0
2:  ldrb    r3, [r4, r6]
    ldrb    r12, [r1, r6]
    cmp     r3, r12
    bne     3f
    adds    r6, r6, #1
    cmp     r6, #32
    blo     2b
    movs    r3, #0
    str     r3, [r4, #32]
    str     r3, [r4, #36]
    strb    r3, [r4, #40]
    b       .Ltu_reply
3:  adds    r4, r4, #TELEM_SUB_STRIDE
    adds    r5, r5, #1
    b       1b
.Ltu_reply:
    movs    r3, #0
    strb    r3, [r2, #0]; strb r3, [r2, #1]; strb r3, [r2, #2]; strb r3, [r2, #3]
    strb    r3, [r2, #4]; strb r3, [r2, #5]; strb r3, [r2, #6]; strb r3, [r2, #7]
    ldr     r3, [r0, #NODE_OFF_UPTIME_MS]
    strb    r3, [r2, #8]
    lsrs    r3, r3, #8
    strb    r3, [r2, #9]
    movs    r0, #10
    pop     {r4-r6, pc}
.Ltu_ret0:
    movs    r0, #0
    pop     {r4-r6, pc}
    .size mc_telem_handle_unsub, . - mc_telem_handle_unsub

/* ============================================================================
 * u32 mc_telem_push_check(NodeState *node, const u8 *lpp_buf, u32 lpp_len,
 *                         u8 *out_pub32, u8 *out_resp, u32 out_cap)
 * Returns push response payload length (8 + tlen) if a subscriber triggered, else 0.
 * ============================================================================ */
    .balign 4
    .global mc_telem_push_check
    .type mc_telem_push_check, %function
    .thumb_func
mc_telem_push_check:
    push    {r4-r11, lr}            /* 36B -> out_resp=[sp,#36], out_cap=[sp,#40] */
    sub     sp, sp, #20             /* 56B (8B aligned): sp+0=out_pub32, sp+4=sub_idx, sp+8=changed, sp+12=cur_i, sp+16=cur_sz */
    mov     r4, r0                  /* node */
    mov     r5, r1                  /* lpp_buf */
    mov     r6, r2                  /* lpp_len */
    str     r3, [sp, #0]            /* out_pub32 */

    movs    r0, #0
    str     r0, [sp, #4]
.Ltpc_sub_lp:
    ldr     r0, [sp, #4]
    cmp     r0, #TELEM_SUB_MAX
    bhs     .Ltpc_none
    ldr     r7, =g_telem_subs
    movs    r1, #TELEM_SUB_STRIDE
    mla     r7, r0, r1, r7          /* r7 = sub */
    ldr     r1, [r7, #36]           /* expiry_sec */
    cmp     r1, #0
    beq     .Ltpc_sub_nxt
    ldr     r2, [r4, #NODE_OFF_RTC_SEC]
    cmp     r2, r1
    bhi     .Ltpc_sub_nxt
    ldrb    r8, [r7, #40]           /* r8 = min_deltas_len */
    cmp     r8, #3
    blo     .Ltpc_sub_nxt

    /* Check each monitored LPP entry in sub->min_deltas[0..r8) */
    movs    r9, #0                  /* i */
    movs    r0, #0
    str     r0, [sp, #8]            /* changed = 0 */
.Ltpc_chk_lp:
    adds    r0, r9, #2
    cmp     r0, r8
    bhs     .Ltpc_chk_done
    adds    r1, r7, #44
    ldrb    r10, [r1, r9]           /* ch */
    adds    r2, r9, #1
    ldrb    r11, [r1, r2]           /* type */
    mov     r0, r11
    bl      _tp_lpp_size
    str     r0, [sp, #16]           /* sz */
    adds    r1, r9, #2
    add     r1, r1, r0
    cmp     r1, r8
    bhi     .Ltpc_chk_done

    /* Find current value in lpp_buf */
    mov     r0, r5
    mov     r1, r6
    mov     r2, r10
    mov     r3, r11
    bl      _tp_find_lpp            /* r0 = curr_ptr or 0 */
    mov     r10, r0                 /* save curr_ptr */

    cmp     r11, #LPP_GPS
    beq     .Ltpc_gps_cmp

    /* Scalar LPP comparison */
    mov     r0, r10
    mov     r1, r11
    ldr     r2, [sp, #16]
    bl      _tp_read_val
    mov     r10, r0                 /* curr_val */

    adds    r0, r7, #68
    adds    r0, r0, r9
    adds    r0, r0, #2              /* prev_telem + i + 2 */
    mov     r1, r11
    ldr     r2, [sp, #16]
    bl      _tp_read_val            /* r0 = prev_val */
    subs    r10, r10, r0
    it      lt
    rsblt   r10, r10, #0            /* |curr - prev| */

    adds    r0, r7, #44
    adds    r0, r0, r9
    adds    r0, r0, #2              /* min_deltas + i + 2 */
    mov     r1, r11
    ldr     r2, [sp, #16]
    bl      _tp_read_val            /* r0 = min_delta */
    cmp     r10, r0
    ble     .Ltpc_chk_nxt
    movs    r0, #1
    str     r0, [sp, #8]
    b       .Ltpc_chk_done

.Ltpc_gps_cmp:
    /* #3936: min_deltas+i+2 = 4B BE LPP_DISTANCE (mm); prev/curr = 9B LPP_GPS */
    adds    r0, r7, #44
    adds    r0, r0, r9
    adds    r0, r0, #2
    movs    r1, #LPP_DISTANCE
    movs    r2, #4
    bl      _tp_read_val
    str     r0, [sp, #12]           /* min_dist_mm */

    /* Read curr_lat, curr_lon (0 if missing) */
    movs    r2, #0
    movs    r3, #0
    cmp     r10, #0
    beq     1f
    mov     r0, r10
    bl      _tp_read_s24_be
    push    {r0}
    adds    r0, r10, #3
    bl      _tp_read_s24_be
    mov     r3, r0                  /* curr_lon */
    pop     {r2}                    /* curr_lat */
1:  push    {r2, r3}
    adds    r0, r7, #68
    adds    r0, r0, r9
    adds    r0, r0, #2
    bl      _tp_read_s24_be
    mov     r10, r0                 /* prev_lat */
    adds    r0, r7, #68
    adds    r0, r0, r9
    adds    r0, r0, #5
    bl      _tp_read_s24_be
    mov     r11, r0                 /* prev_lon */
    pop     {r2, r3}                /* r2=curr_lat, r3=curr_lon */

    /* dlat = |curr_lat - prev_lat|, dlon = |curr_lon - prev_lon| */
    subs    r0, r2, r10
    it      lt
    rsblt   r0, r0, #0              /* dlat */
    subs    r1, r3, r11
    it      lt
    rsblt   r1, r1, #0              /* dlon */
    ldr     r12, =300000
    cmp     r0, r12
    bhi     .Ltpc_gps_moved
    cmp     r1, r12
    bhi     .Ltpc_gps_moved
    /* dy_mm = dlat * 11132 */
    movw    r12, #11132
    mul     r0, r0, r12             /* dy_mm */
    /* lat_deg = |curr_lat| / 10000; cos_1024 = clamp(1024 - lat_deg^2 * 155 / 1000, 64, 1024) */
    cmp     r2, #0
    it      lt
    rsblt   r2, r2, #0
    movw    r3, #10000
    udiv    r2, r2, r3              /* lat_deg */
    mul     r2, r2, r2
    movs    r3, #155
    mul     r2, r2, r3
    movw    r3, #1000
    udiv    r2, r2, r3
    movw    r3, #1024
    subs    r2, r3, r2
    cmp     r2, #64
    it      lt
    movlt   r2, #64
    /* dx_mm = ((dlon * 11132) >> 10) * cos_1024 */
    mul     r1, r1, r12
    lsrs    r1, r1, #10
    mul     r1, r1, r2              /* dx_mm */
    /* Octagonal dist_mm = max(dx, dy) + (min(dx, dy) * 3) >> 3 */
    cmp     r0, r1
    bhs     2f
    mov     r2, r1                  /* max */
    mov     r3, r0                  /* min */
    b       3f
2:  mov     r2, r0
    mov     r3, r1
3:  add     r3, r3, r3, lsl #1      /* min * 3 */
    add     r2, r2, r3, lsr #3      /* dist_mm */
    ldr     r3, [sp, #12]           /* min_dist_mm */
    cmp     r2, r3
    bls     .Ltpc_chk_nxt
.Ltpc_gps_moved:
    movs    r0, #1
    str     r0, [sp, #8]
    b       .Ltpc_chk_done

.Ltpc_chk_nxt:
    ldr     r0, [sp, #16]
    adds    r9, r9, #2
    add     r9, r9, r0
    b       .Ltpc_chk_lp

.Ltpc_chk_done:
    ldr     r0, [sp, #8]
    cmp     r0, #0
    beq     .Ltpc_sub_nxt

    /* Triggered! Snapshot all monitored LPP values into sub->prev_telem */
    movs    r9, #0
.Ltpc_snap_lp:
    adds    r0, r9, #2
    cmp     r0, r8
    bhs     .Ltpc_emit
    adds    r1, r7, #44
    ldrb    r10, [r1, r9]           /* ch */
    adds    r2, r9, #1
    ldrb    r11, [r1, r2]           /* type */
    mov     r0, r11
    bl      _tp_lpp_size
    str     r0, [sp, #16]
    adds    r1, r9, #2
    add     r1, r1, r0
    cmp     r1, r8
    bhi     .Ltpc_emit
    adds    r2, r7, #68
    strb    r10, [r2, r9]
    adds    r3, r9, #1
    strb    r11, [r2, r3]
    mov     r0, r5
    mov     r1, r6
    mov     r2, r10
    mov     r3, r11
    bl      _tp_find_lpp
    adds    r2, r7, #68
    adds    r2, r2, r9
    adds    r2, r2, #2              /* dst */
    ldr     r3, [sp, #16]           /* sz */
    movs    r1, #0
1:  cmp     r1, r3
    bhs     2f
    cmp     r0, #0
    ite     ne
    ldrbne  r12, [r0, r1]
    moveq   r12, #0
    strb    r12, [r2, r1]
    adds    r1, r1, #1
    b       1b
2:  adds    r9, r9, #2
    add     r9, r9, r3
    b       .Ltpc_snap_lp

.Ltpc_emit:
    ldr     r0, [r7, #92]
    adds    r0, r0, #1
    str     r0, [r7, #92]
    /* Copy pub32 if out_pub32 != NULL */
    ldr     r1, [sp, #0]
    cmp     r1, #0
    beq     1f
    movs    r0, #0
2:  ldrb    r2, [r7, r0]
    strb    r2, [r1, r0]
    adds    r0, r0, #1
    cmp     r0, #32
    blo     2b
1:  /* Build out_resp: [push_tag(4) | rtc_sec(4) | lpp_data (strip GPS if shared_login)] */
    ldr     r8, [sp, #(20 + 36)]    /* out_resp */
    ldr     r9, [sp, #(20 + 40)]    /* out_cap */
    cmp     r9, #8
    blo     .Ltpc_none
    ldr     r0, [r7, #32]           /* push_tag */
    strb    r0, [r8, #0]
    lsrs    r1, r0, #8;  strb r1, [r8, #1]
    lsrs    r1, r0, #16; strb r1, [r8, #2]
    lsrs    r1, r0, #24; strb r1, [r8, #3]
    ldr     r0, [r4, #NODE_OFF_RTC_SEC]
    strb    r0, [r8, #4]
    lsrs    r1, r0, #8;  strb r1, [r8, #5]
    lsrs    r1, r0, #16; strb r1, [r8, #6]
    lsrs    r1, r0, #24; strb r1, [r8, #7]

    movs    r10, #8                 /* out_pos */
    ldrb    r11, [r7, #41]          /* shared_login */
    movs    r7, #0                  /* src_i */
.Ltpc_cp_lpp:
    adds    r0, r7, #2
    cmp     r0, r6
    bhs     .Ltpc_done
    adds    r1, r7, #1
    ldrb    r0, [r5, r1]            /* type */
    push    {r0}
    bl      _tp_lpp_size
    mov     r2, r0                  /* sz */
    pop     {r0}                    /* type */
    adds    r3, r2, #2              /* rec_len */
    add     r1, r7, r3
    cmp     r1, r6
    bhi     .Ltpc_done
    /* Strip LPP_GPS if shared_login != 0 (#4014) */
    cmp     r11, #0
    beq     1f
    cmp     r0, #LPP_GPS
    beq     .Ltpc_cp_skip
1:  add     r1, r10, r3
    cmp     r1, r9
    bhi     .Ltpc_done
    movs    r1, #0
2:  cmp     r1, r3
    bhs     3f
    add     r12, r7, r1
    ldrb    r12, [r5, r12]
    add     r2, r10, r1
    strb    r12, [r8, r2]
    adds    r1, r1, #1
    b       2b
3:  add     r10, r10, r3
.Ltpc_cp_skip:
    add     r7, r7, r3
    b       .Ltpc_cp_lpp

.Ltpc_done:
    mov     r0, r10
    add     sp, sp, #20
    pop     {r4-r11, pc}

.Ltpc_sub_nxt:
    ldr     r0, [sp, #4]
    adds    r0, r0, #1
    str     r0, [sp, #4]
    b       .Ltpc_sub_lp

.Ltpc_none:
    movs    r0, #0
    add     sp, sp, #20
    pop     {r4-r11, pc}
    .size mc_telem_push_check, . - mc_telem_push_check
    .ltorg
