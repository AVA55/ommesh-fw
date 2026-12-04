/* ============================================================================
 * MeshCore Pure ARM Thumb-2 — Repeater Text CLI Parser & Command Handler
 * ============================================================================ */
    .syntax unified
    .thumb
    .include "meshcore_consts.inc"

    .bss
    .align 2
    .global g_rptr_owner_info
g_rptr_owner_info:  .space 128
    .global g_rptr_seen_size
g_rptr_seen_size:   .word 0         /* 0 means default RPTR_SEEN_MIN (160) */
    .global g_rptr_flood_ttl
g_rptr_flood_ttl:   .word 0         /* 0 = off, 5..60 seconds */
    .global g_rptr_af
g_rptr_af:          .word 0         /* 0 means default 1 (50% duty), stored as af+1? No: 0xFF/flag; use g_rptr_af_set */
g_rptr_af_set:      .word 0         /* 0 -> default af=1, 1 -> use g_rptr_af (0..99) */
    .global g_rptr_cli_sender_ts
g_rptr_cli_sender_ts: .word 0
    .global g_rptr_ts_tx_pkt
g_rptr_ts_tx_pkt:   .space PKT_STRUCT_SIZE
    .global g_rptr_ts_tx_ready
g_rptr_ts_tx_ready: .word 0
    .global g_rptr_admin_cnt
g_rptr_admin_cnt:   .word 0
    .global g_rptr_admin_acl
g_rptr_admin_acl:   .space (16 * 40) /* 16 slots x 40B: +0 pub32, +32 perm(u8), +33 plen(u8), +36 last_ts(u32) */
    .global g_rptr_screen_mode
g_rptr_screen_mode: .byte 0
    .global g_rptr_screen_dirty
g_rptr_screen_dirty:.byte 0
    .align 2

    .text

/* ----------------------------------------------------------------------------
 * Small bounded writer helpers operating on (r8=resp, r9=pos, r10=cap)
 * ---------------------------------------------------------------------------- */

/* Append single byte r0 */
    .type _cli_putc, %function
    .thumb_func
_cli_putc:
    cmp     r9, r10
    bhs     1f
    strb    r0, [r8, r9]
    add     r9, r9, #1
1:
    bx      lr

/* Append NUL-terminated string r0 */
    .type _cli_puts, %function
    .thumb_func
_cli_puts:
    push    {r4, lr}
    mov     r4, r0
1:
    ldrb    r0, [r4], #1
    cbz     r0, 2f
    cmp     r9, r10
    bhs     2f
    strb    r0, [r8, r9]
    add     r9, r9, #1
    b       1b
2:
    pop     {r4, pc}

/* Append unsigned decimal u32 r0 */
    .type _cli_put_u32, %function
    .thumb_func
_cli_put_u32:
    push    {r4-r6, lr}
    sub     sp, sp, #16
    mov     r4, sp
    movs    r5, #0
    movs    r6, #10
    cbnz    r0, 1f
    movs    r0, #'0'
    bl      _cli_putc
    b       3f
1:
    udiv    r1, r0, r6
    mls     r2, r1, r6, r0          /* r2 = r0 % 10 */
    adds    r2, r2, #'0'
    strb    r2, [r4, r5]
    adds    r5, r5, #1
    mov     r0, r1
    cmp     r0, #0
    bne     1b
2:
    subs    r5, r5, #1
    ldrb    r0, [r4, r5]
    bl      _cli_putc
    cmp     r5, #0
    bne     2b
3:
    add     sp, sp, #16
    pop     {r4-r6, pc}

/* Append signed decimal i32 r0 */
    .type _cli_put_i32, %function
    .thumb_func
_cli_put_i32:
    push    {r4, lr}
    mov     r4, r0
    cmp     r4, #0
    bge     1f
    movs    r0, #'-'
    bl      _cli_putc
    rsbs    r4, r4, #0
1:
    mov     r0, r4
    bl      _cli_put_u32
    pop     {r4, pc}

/* Append 3-digit zero-padded fractional part (0..999) in r0 */
    .type _cli_put_3dig, %function
    .thumb_func
_cli_put_3dig:
    push    {r4-r5, lr}
    mov     r4, r0
    movs    r5, #100
    udiv    r0, r4, r5
    mls     r4, r0, r5, r4
    adds    r0, r0, #'0'
    bl      _cli_putc
    movs    r5, #10
    udiv    r0, r4, r5
    mls     r4, r0, r5, r4
    adds    r0, r0, #'0'
    bl      _cli_putc
    adds    r0, r4, #'0'
    bl      _cli_putc
    pop     {r4-r5, pc}

/* Append uppercase hex bytes: r0=ptr, r1=len */
    .type _cli_put_hex, %function
    .thumb_func
_cli_put_hex:
    push    {r4-r6, lr}
    mov     r4, r0
    mov     r5, r1
    adr     r6, .Lhex_digits
1:
    cbz     r5, 2f
    ldrb    r2, [r4], #1
    lsrs    r0, r2, #4
    ldrb    r0, [r6, r0]
    bl      _cli_putc
    ands    r0, r2, #0x0F
    ldrb    r0, [r6, r0]
    bl      _cli_putc
    subs    r5, r5, #1
    b       1b
2:
    pop     {r4-r6, pc}

    .align 2
.Lhex_digits:
    .ascii "0123456789ABCDEF"

/* Match exact command: r0=cmd, r1=cmd_len, r2=lit_str (NUL-term) -> r0=1 if equal else 0 */
    .type _cli_eq, %function
    .thumb_func
_cli_eq:
    push    {r4, lr}
    movs    r3, #0
1:
    ldrb    r4, [r2, r3]
    cbz     r4, 2f
    cmp     r3, r1
    bhs     3f
    ldrb    r12, [r0, r3]
    cmp     r12, r4
    bne     3f
    adds    r3, r3, #1
    b       1b
2:
    cmp     r3, r1
    bne     3f
    movs    r0, #1
    pop     {r4, pc}
3:
    movs    r0, #0
    pop     {r4, pc}

/* Match prefix: r0=cmd, r1=cmd_len, r2=prefix_str (NUL-term) -> r0=prefix_len if match else 0 */
    .type _cli_starts, %function
    .thumb_func
_cli_starts:
    push    {r4, lr}
    movs    r3, #0
1:
    ldrb    r4, [r2, r3]
    cbz     r4, 2f
    cmp     r3, r1
    bhs     3f
    ldrb    r12, [r0, r3]
    cmp     r12, r4
    bne     3f
    adds    r3, r3, #1
    b       1b
2:
    mov     r0, r3
    pop     {r4, pc}
3:
    movs    r0, #0
    pop     {r4, pc}

/* Parse signed decimal integer: r0=ptr, r1=len -> r0=value, r1=valid(1/0) */
    .type _cli_parse_i32, %function
    .thumb_func
_cli_parse_i32:
    push    {r4-r6, lr}
    movs    r2, #0                  /* neg */
    movs    r3, #0                  /* acc */
    movs    r4, #0                  /* digits */
    movs    r5, #10

    /* Skip leading spaces */
.Lpi_sp:
    cbz     r1, .Lpi_end
    ldrb    r6, [r0]
    cmp     r6, #' '
    bne     .Lpi_sign
    adds    r0, r0, #1
    subs    r1, r1, #1
    b       .Lpi_sp

.Lpi_sign:
    cmp     r6, #'-'
    bne     .Lpi_plus
    movs    r2, #1
    adds    r0, r0, #1
    subs    r1, r1, #1
    b       .Lpi_dig
.Lpi_plus:
    cmp     r6, #'+'
    bne     .Lpi_dig
    adds    r0, r0, #1
    subs    r1, r1, #1

.Lpi_dig:
    cbz     r1, .Lpi_end
    ldrb    r6, [r0], #1
    subs    r1, r1, #1
    cmp     r6, #'0'
    blo     .Lpi_end
    cmp     r6, #'9'
    bhi     .Lpi_end
    subs    r6, r6, #'0'
    mla     r3, r3, r5, r6
    adds    r4, r4, #1
    b       .Lpi_dig

.Lpi_end:
    cbz     r4, .Lpi_bad
    cbz     r2, .Lpi_pos
    rsbs    r3, r3, #0
.Lpi_pos:
    mov     r0, r3
    movs    r1, #1
    pop     {r4-r6, pc}
.Lpi_bad:
    movs    r0, #0
    movs    r1, #0
    pop     {r4-r6, pc}


/* ----------------------------------------------------------------------------
 * u32 mc_repeater_cli(NodeState *node, const u8 *cmd, u32 cmd_len,
 *                     u8 *resp, u32 resp_cap)
 * Args: r0=node, r1=cmd, r2=cmd_len, r3=resp, [sp+0]=resp_cap
 * ---------------------------------------------------------------------------- */
    .global mc_repeater_cli
    .type mc_repeater_cli, %function
    .thumb_func
mc_repeater_cli:
    push    {r4-r10, lr}            /* 32 bytes -> resp_cap at [sp, #32] */
    mov     r4, r0                  /* r4 = node */
    mov     r5, r1                  /* r5 = cmd */
    mov     r6, r2                  /* r6 = cmd_len */
    mov     r8, r3                  /* r8 = resp */
    movs    r9, #0                  /* r9 = pos */
    ldr     r10, [sp, #32]          /* r10 = cap */

    /* Trim leading spaces */
.Ltrim_l:
    cbz     r6, .Ltrim_r
    ldrb    r0, [r5]
    cmp     r0, #' '
    bne     .Ltrim_r
    adds    r5, r5, #1
    subs    r6, r6, #1
    b       .Ltrim_l

    /* Trim trailing CR/LF/spaces */
.Ltrim_r:
    cbz     r6, .Lcli_empty
    subs    r1, r6, #1
    ldrb    r0, [r5, r1]
    cmp     r0, #'\r'
    beq     .Ltrim_r_drop
    cmp     r0, #'\n'
    beq     .Ltrim_r_drop
    cmp     r0, #' '
    beq     .Ltrim_r_drop
    b       .Lcli_dispatch
.Ltrim_r_drop:
    subs    r6, r6, #1
    b       .Ltrim_r

.Lcli_empty:
    movs    r0, #0
    pop     {r4-r10, pc}

.Lcli_dispatch:
    /* 1. "ver" */
    mov     r0, r5
    mov     r1, r6
    ldr     r2, =.Ls_cmd_ver
    bl      _cli_eq
    cbz     r0, .Lchk_get_name
    ldr     r0, =.Ls_ver_resp
    bl      _cli_puts
    b       .Lcli_done

    /* 2. "get name" */
.Lchk_get_name:
    mov     r0, r5
    mov     r1, r6
    ldr     r2, =.Ls_cmd_get_name
    bl      _cli_eq
    cbz     r0, .Lchk_set_name
    ldr     r0, =.Ls_gt
    bl      _cli_puts
    add     r0, r4, #NODE_OFF_NAME
    bl      _cli_puts
    b       .Lcli_done

    /* 3. "set name <name>" */
.Lchk_set_name:
    mov     r0, r5
    mov     r1, r6
    ldr     r2, =.Ls_cmd_set_name
    bl      _cli_starts
    cbz     r0, .Lchk_get_radio
    add     r1, r5, r0              /* src */
    sub     r2, r6, r0              /* len */
    cmp     r2, #31
    it      hi
    movhi   r2, #31
    add     r3, r4, #NODE_OFF_NAME
    movs    r0, #0
.Lsn_copy:
    cmp     r0, r2
    bhs     .Lsn_term
    ldrb    r7, [r1, r0]
    strb    r7, [r3, r0]
    adds    r0, r0, #1
    b       .Lsn_copy
.Lsn_term:
    movs    r7, #0
    strb    r7, [r3, r0]
    ldr     r0, =.Ls_ok
    bl      _cli_puts
    b       .Lcli_done

    /* 4. "get radio" */
.Lchk_get_radio:
    mov     r0, r5
    mov     r1, r6
    ldr     r2, =.Ls_cmd_get_radio
    bl      _cli_eq
    cbz     r0, .Lchk_set_tx
    ldr     r0, =.Ls_gt
    bl      _cli_puts
    /* freq_mhz = freq_hz / 1_000_000 . (freq_hz % 1_000_000) / 1000 */
    ldr     r7, [r4, #(NODE_OFF_RADIO + RCFG_OFF_FREQ_HZ)]
    ldr     r1, =1000000
    udiv    r0, r7, r1
    mls     r7, r0, r1, r7          /* remainder Hz */
    bl      _cli_put_u32
    movs    r0, #'.'
    bl      _cli_putc
    movw    r1, #1000
    udiv    r0, r7, r1
    bl      _cli_put_3dig
    movs    r0, #','
    bl      _cli_putc
    /* bw_khz = bw_hz / 1000 . (bw_hz % 1000) / 100 */
    ldr     r7, [r4, #(NODE_OFF_RADIO + RCFG_OFF_BW_HZ)]
    movw    r1, #1000
    udiv    r0, r7, r1
    mls     r7, r0, r1, r7
    bl      _cli_put_u32
    movs    r0, #'.'
    bl      _cli_putc
    movs    r1, #100
    udiv    r0, r7, r1
    bl      _cli_put_u32
    movs    r0, #','
    bl      _cli_putc
    ldrb    r0, [r4, #(NODE_OFF_RADIO + RCFG_OFF_SF)]
    bl      _cli_put_u32
    movs    r0, #','
    bl      _cli_putc
    ldrb    r0, [r4, #(NODE_OFF_RADIO + RCFG_OFF_CR)]
    bl      _cli_put_u32
    b       .Lcli_done

    /* 5. "set tx <dbm>" */
.Lchk_set_tx:
    mov     r0, r5
    mov     r1, r6
    ldr     r2, =.Ls_cmd_set_tx
    bl      _cli_starts
    cbz     r0, .Lchk_get_tx
    add     r1, r5, r0
    sub     r2, r6, r0
    mov     r0, r1
    mov     r1, r2
    bl      _cli_parse_i32          /* r0=val, r1=valid */
    cbz     r1, .Ltx_err
    cmp     r0, #-9
    blt     .Ltx_err
    cmp     r0, #22
    bgt     .Ltx_err
    strb    r0, [r4, #(NODE_OFF_RADIO + RCFG_OFF_TX_POWER)]
    ldr     r0, =.Ls_ok
    bl      _cli_puts
    b       .Lcli_done
.Ltx_err:
    ldr     r0, =.Ls_err_range
    bl      _cli_puts
    b       .Lcli_done

    /* 5b. "get tx" */
.Lchk_get_tx:
    mov     r0, r5
    mov     r1, r6
    ldr     r2, =.Ls_cmd_get_tx
    bl      _cli_eq
    cbz     r0, .Lchk_get_freq
    ldr     r0, =.Ls_gt
    bl      _cli_puts
    ldrsb   r0, [r4, #(NODE_OFF_RADIO + RCFG_OFF_TX_POWER)]
    bl      _cli_put_i32
    b       .Lcli_done

    /* 6. "get freq" */
.Lchk_get_freq:
    mov     r0, r5
    mov     r1, r6
    ldr     r2, =.Ls_cmd_get_freq
    bl      _cli_eq
    cbz     r0, .Lchk_clock
    ldr     r0, =.Ls_gt
    bl      _cli_puts
    ldr     r7, [r4, #(NODE_OFF_RADIO + RCFG_OFF_FREQ_HZ)]
    ldr     r1, =1000000
    udiv    r0, r7, r1
    mls     r7, r0, r1, r7
    bl      _cli_put_u32
    movs    r0, #'.'
    bl      _cli_putc
    movw    r1, #1000
    udiv    r0, r7, r1
    bl      _cli_put_3dig
    b       .Lcli_done

    /* 7. "clock" & "clock sync" */
.Lchk_clock:
    mov     r0, r5
    mov     r1, r6
    ldr     r2, =.Ls_cmd_clock_sync
    bl      _cli_starts
    cbz     r0, .Lchk_clock_bare
    /* "clock sync": step forward using g_rptr_cli_sender_ts (+1s) */
    ldr     r1, =g_rptr_cli_sender_ts
    ldr     r2, [r1]
    ldr     r3, [r4, #NODE_OFF_RTC_SEC]
    cmp     r2, r3
    bls     .Lclksync_back
    adds    r2, r2, #1
    str     r2, [r4, #NODE_OFF_RTC_SEC]
    ldr     r12, =mc_timesync_note_set
    cmp     r12, #0
    beq     1f
    mov     r0, r4
    movs    r1, #TIME_CLOCK_APPROX
    blx     r12
1:  ldr     r0, =.Ls_clk_set_ok
    bl      _cli_puts
    ldr     r0, [r4, #NODE_OFF_RTC_SEC]
    bl      _cli_put_u32
    b       .Lcli_done
.Lclksync_back:
    ldr     r0, =.Ls_clk_back_err
    bl      _cli_puts
    b       .Lcli_done

.Lchk_clock_bare:
    mov     r0, r5
    mov     r1, r6
    ldr     r2, =.Ls_cmd_clock
    bl      _cli_eq
    cbz     r0, .Lchk_stats
    ldr     r0, [r4, #NODE_OFF_RTC_SEC]
    bl      _cli_put_u32
    b       .Lcli_done

    /* 8. "stats" */
.Lchk_stats:
    mov     r0, r5
    mov     r1, r6
    ldr     r2, =.Ls_cmd_stats
    bl      _cli_eq
    cbz     r0, .Lchk_neighbors
    ldr     r0, =.Ls_st_rx
    bl      _cli_puts
    ldr     r0, [r4, #NODE_OFF_RX_COUNT]
    bl      _cli_put_u32
    ldr     r0, =.Ls_st_tx
    bl      _cli_puts
    ldr     r0, [r4, #NODE_OFF_TX_COUNT]
    bl      _cli_put_u32
    ldr     r0, =.Ls_st_fwd
    bl      _cli_puts
    ldr     r0, [r4, #NODE_OFF_FWD_COUNT]
    bl      _cli_put_u32
    ldr     r0, =.Ls_st_dup
    bl      _cli_puts
    ldr     r0, [r4, #NODE_OFF_DUP_COUNT]
    bl      _cli_put_u32
    ldr     r0, =.Ls_st_err
    bl      _cli_puts
    ldr     r0, [r4, #NODE_OFF_ERR_COUNT]
    bl      _cli_put_u32
    b       .Lcli_done

    /* 9. "neighbors" */
.Lchk_neighbors:
    mov     r0, r5
    mov     r1, r6
    ldr     r2, =.Ls_cmd_neighbors
    bl      _cli_eq
    cbz     r0, .Lchk_advert
    ldr     r7, [r4, #NODE_OFF_NEIGHBOR_COUNT]
    cbnz    r7, .Lnbr_list
    ldr     r0, =.Ls_none
    bl      _cli_puts
    b       .Lcli_done
.Lnbr_list:
    cmp     r7, #NEIGHBOR_MAX
    it      hi
    movhi   r7, #NEIGHBOR_MAX
    add     r5, r4, #NODE_OFF_NEIGHBORS
    movs    r6, #0
.Lnbr_out:
    cmp     r6, r7
    bhs     .Lcli_done
    cbz     r6, .Lnbr_no_nl
    movs    r0, #'\n'
    bl      _cli_putc
.Lnbr_no_nl:
    mov     r0, r5                  /* 4-byte pubkey prefix (8 hex chars) */
    movs    r1, #4
    bl      _cli_put_hex
    movs    r0, #':'
    bl      _cli_putc
    ldrsb   r0, [r5, #36]           /* snr*4 */
    bl      _cli_put_i32
    adds    r5, r5, #NEIGHBOR_STRIDE
    adds    r6, r6, #1
    b       .Lnbr_out

    /* 10. "advert" */
.Lchk_advert:
    mov     r0, r5
    mov     r1, r6
    ldr     r2, =.Ls_cmd_advert
    bl      _cli_eq
    cbz     r0, .Lchk_prv_key
    /* Set pending advert flag (bit 8 in node->flags) */
    ldrh    r0, [r4, #NODE_OFF_FLAGS]
    orr     r0, r0, #0x0100
    strh    r0, [r4, #NODE_OFF_FLAGS]
    ldr     r0, =.Ls_adv_sent
    bl      _cli_puts
    b       .Lcli_done

    /* 11. "get prv.key" */
.Lchk_prv_key:
    mov     r0, r5
    mov     r1, r6
    ldr     r2, =.Ls_cmd_get_prv
    bl      _cli_eq
    cbz     r0, .Lchk_pub_key
    ldr     r0, =.Ls_gt
    bl      _cli_puts
    add     r0, r4, #NODE_OFF_PRV_KEY
    movs    r1, #MC_PRV_KEY_SIZE
    bl      _cli_put_hex
    b       .Lcli_done

    /* 11b. "get public.key" */
.Lchk_pub_key:
    mov     r0, r5
    mov     r1, r6
    ldr     r2, =.Ls_cmd_get_pub
    bl      _cli_eq
    cbz     r0, .Lchk_reboot
    ldr     r0, =.Ls_gt
    bl      _cli_puts
    add     r0, r4, #NODE_OFF_PUB_KEY
    movs    r1, #MC_PUB_KEY_SIZE
    bl      _cli_put_hex
    b       .Lcli_done

    /* 12. "reboot" */
.Lchk_reboot:
    mov     r0, r5
    mov     r1, r6
    ldr     r2, =.Ls_cmd_reboot
    bl      _cli_eq
    cbz     r0, .Lchk_mcrs
    /* Set pending reboot flag (bit 9 in node->flags) */
    ldrh    r0, [r4, #NODE_OFF_FLAGS]
    orr     r0, r0, #0x0200
    strh    r0, [r4, #NODE_OFF_FLAGS]
    ldr     r0, =.Ls_rebooting
    bl      _cli_puts
    b       .Lcli_done

    /* 13. "mcrs" (Phase 2 MCRS v3 summary) */
.Lchk_mcrs:
    mov     r0, r5
    mov     r1, r6
    ldr     r2, =.Ls_cmd_mcrs
    bl      _cli_eq
    cbz     r0, .Lchk_fw
    ldr     r0, =.Ls_mcrs_resp
    bl      _cli_puts
    b       .Lcli_done

    /* 14. "fw" (Phase 2 OTA status) */
.Lchk_fw:
    mov     r0, r5
    mov     r1, r6
    ldr     r2, =.Ls_cmd_fw
    bl      _cli_eq
    cbz     r0, .Lchk_get_guest
    ldr     r0, =.Ls_fw_resp
    bl      _cli_puts
    b       .Lcli_done

    /* 15. "get guest.password" */
.Lchk_get_guest:
    mov     r0, r5
    mov     r1, r6
    ldr     r2, =.Ls_cmd_get_guest
    bl      _cli_eq
    cbz     r0, .Lchk_set_guest_empty
    ldr     r0, =.Ls_gt
    bl      _cli_puts
    add     r0, r4, #NODE_OFF_GUEST_PASS
    bl      _cli_puts
    b       .Lcli_done

    /* 16. "set guest.password" (exact empty reset #22!) */
.Lchk_set_guest_empty:
    mov     r0, r5
    mov     r1, r6
    ldr     r2, =.Ls_cmd_set_guest_bare
    bl      _cli_eq
    cbz     r0, .Lchk_set_guest
    movs    r0, #0
    strb    r0, [r4, #NODE_OFF_GUEST_PASS]
    ldr     r0, =.Ls_ok
    bl      _cli_puts
    b       .Lcli_done

    /* 16b. "set guest.password <pw>" */
.Lchk_set_guest:
    mov     r0, r5
    mov     r1, r6
    ldr     r2, =.Ls_cmd_set_guest
    bl      _cli_starts
    cbz     r0, .Lchk_get_owner
    add     r1, r5, r0
    sub     r2, r6, r0
    cmp     r2, #15
    it      hi
    movhi   r2, #15
    add     r3, r4, #NODE_OFF_GUEST_PASS
    movs    r0, #0
.Lsg_copy:
    cmp     r0, r2
    bhs     .Lsg_term
    ldrb    r7, [r1, r0]
    strb    r7, [r3, r0]
    adds    r0, r0, #1
    b       .Lsg_copy
.Lsg_term:
    movs    r7, #0
    strb    r7, [r3, r0]
    ldr     r0, =.Ls_ok
    bl      _cli_puts
    b       .Lcli_done

    /* 17. "get owner.info" */
.Lchk_get_owner:
    mov     r0, r5
    mov     r1, r6
    ldr     r2, =.Ls_cmd_get_owner
    bl      _cli_eq
    cbz     r0, .Lchk_set_owner_empty
    ldr     r0, =.Ls_gt
    bl      _cli_puts
    ldr     r0, =g_rptr_owner_info
    bl      _cli_puts
    b       .Lcli_done

    /* 18. "set owner.info" (exact empty reset #22!) */
.Lchk_set_owner_empty:
    mov     r0, r5
    mov     r1, r6
    ldr     r2, =.Ls_cmd_set_owner_bare
    bl      _cli_eq
    cbz     r0, .Lchk_set_owner
    ldr     r3, =g_rptr_owner_info
    movs    r0, #0
    strb    r0, [r3, #0]
    ldr     r0, =.Ls_ok
    bl      _cli_puts
    b       .Lcli_done

    /* 18b. "set owner.info <info>" */
.Lchk_set_owner:
    mov     r0, r5
    mov     r1, r6
    ldr     r2, =.Ls_cmd_set_owner
    bl      _cli_starts
    cbz     r0, .Lchk_get_seen
    add     r1, r5, r0
    sub     r2, r6, r0
    cmp     r2, #120
    it      hi
    movhi   r2, #120
    ldr     r3, =g_rptr_owner_info
    movs    r0, #0
.Lso_copy:
    cmp     r0, r2
    bhs     .Lso_term
    ldrb    r7, [r1, r0]
    strb    r7, [r3, r0]
    adds    r0, r0, #1
    b       .Lso_copy
.Lso_term:
    movs    r7, #0
    strb    r7, [r3, r0]
    ldr     r0, =.Ls_ok
    bl      _cli_puts
    b       .Lcli_done

    /* 19. "get seen.size" */
.Lchk_get_seen:
    mov     r0, r5
    mov     r1, r6
    ldr     r2, =.Ls_cmd_get_seen
    bl      _cli_eq
    cbz     r0, .Lchk_set_seen
    ldr     r0, =.Ls_gt
    bl      _cli_puts
    ldr     r1, =g_rptr_seen_size
    ldr     r0, [r1]
    cbnz    r0, 1f
    movs    r0, #RPTR_SEEN_MIN
1:
    bl      _cli_put_u32
    b       .Lcli_done

    /* 20. "set seen.size <160..512>" */
.Lchk_set_seen:
    mov     r0, r5
    mov     r1, r6
    ldr     r2, =.Ls_cmd_set_seen
    bl      _cli_starts
    cbz     r0, .Lchk_get_fttl
    add     r1, r5, r0
    sub     r2, r6, r0
    mov     r0, r1
    mov     r1, r2
    bl      _cli_parse_i32
    cbz     r1, .Lseen_err
    cmp     r0, #RPTR_SEEN_MIN
    blt     .Lseen_err
    movw    r2, #RPTR_SEEN_MAX
    cmp     r0, r2
    bgt     .Lseen_err
    ldr     r1, =g_rptr_seen_size
    str     r0, [r1]
    mov     r7, r0
    ldr     r0, =.Ls_seen_ok
    bl      _cli_puts
    mov     r0, r7
    bl      _cli_put_u32
    b       .Lcli_done
.Lseen_err:
    ldr     r0, =.Ls_seen_err
    bl      _cli_puts
    b       .Lcli_done

    /* 21. "get flood.ttl" */
.Lchk_get_fttl:
    mov     r0, r5
    mov     r1, r6
    ldr     r2, =.Ls_cmd_get_fttl
    bl      _cli_eq
    cbz     r0, .Lchk_set_fttl
    ldr     r0, =.Ls_gt
    bl      _cli_puts
    ldr     r1, =g_rptr_flood_ttl
    ldr     r0, [r1]
    bl      _cli_put_u32
    b       .Lcli_done

    /* 22. "set flood.ttl <0|off|5..60>" */
.Lchk_set_fttl:
    mov     r0, r5
    mov     r1, r6
    ldr     r2, =.Ls_cmd_set_fttl
    bl      _cli_starts
    cbz     r0, .Lchk_get_dc
    add     r7, r5, r0              /* arg ptr */
    sub     r2, r6, r0              /* arg len */
    /* Check "off" */
    mov     r0, r7
    mov     r1, r2
    ldr     r2, =.Ls_off
    bl      _cli_eq
    cbnz    r0, .Lfttl_zero
    /* Parse integer */
    mov     r0, r7
    sub     r1, r6, #14             /* strlen("set flood.ttl ") = 14 */
    bl      _cli_parse_i32
    cbz     r1, .Lfttl_err
    cmp     r0, #0
    beq     .Lfttl_zero
    cmp     r0, #5
    blt     .Lfttl_err
    cmp     r0, #60
    bgt     .Lfttl_err
    ldr     r1, =g_rptr_flood_ttl
    str     r0, [r1]
    mov     r7, r0
    ldr     r0, =.Ls_fttl_ok
    bl      _cli_puts
    mov     r0, r7
    bl      _cli_put_u32
    movs    r0, #'s'
    bl      _cli_putc
    b       .Lcli_done
.Lfttl_zero:
    ldr     r1, =g_rptr_flood_ttl
    movs    r0, #0
    str     r0, [r1]
    ldr     r0, =.Ls_fttl_off
    bl      _cli_puts
    b       .Lcli_done
.Lfttl_err:
    ldr     r0, =.Ls_fttl_err
    bl      _cli_puts
    b       .Lcli_done

    /* 23. "get dutycycle" / "set dutycycle <1..100>" (#23/#28: af 0..99) */
.Lchk_get_dc:
    mov     r0, r5
    mov     r1, r6
    ldr     r2, =.Ls_cmd_get_dc
    bl      _cli_eq
    cbz     r0, .Lchk_set_dc
    ldr     r0, =.Ls_gt
    bl      _cli_puts
    ldr     r1, =g_rptr_af_set
    ldr     r2, [r1]
    cbz     r2, 1f
    ldr     r1, =g_rptr_af
    ldr     r2, [r1]
    b       2f
1:
    movs    r2, #1                  /* default af = 1 -> 50% */
2:
    adds    r2, r2, #1              /* af + 1 */
    movs    r0, #100
    udiv    r0, r0, r2
    bl      _cli_put_u32
    movs    r0, #'%'
    bl      _cli_putc
    b       .Lcli_done

.Lchk_set_dc:
    mov     r0, r5
    mov     r1, r6
    ldr     r2, =.Ls_cmd_set_dc
    bl      _cli_starts
    cbz     r0, .Lchk_time_sync
    add     r1, r5, r0
    sub     r2, r6, r0
    mov     r0, r1
    mov     r1, r2
    bl      _cli_parse_i32
    cbz     r1, .Ldc_err
    cmp     r0, #1
    blt     .Ldc_err
    cmp     r0, #100
    bgt     .Ldc_err
    /* af = 100 / dc - 1 (dc=1 -> af=99; dc=100 -> af=0) */
    mov     r7, r0
    movs    r1, #100
    udiv    r1, r1, r7
    subs    r1, r1, #1
    ldr     r2, =g_rptr_af
    str     r1, [r2]
    ldr     r2, =g_rptr_af_set
    movs    r3, #1
    str     r3, [r2]
    ldr     r0, =.Ls_ok
    bl      _cli_puts
    b       .Lcli_done
.Ldc_err:
    ldr     r0, =.Ls_dc_err
    bl      _cli_puts
    b       .Lcli_done

    /* 24. Network Time Sync CLI ("time sync", "time <epoch>", "get/set time.sync", "get time.status") */
.Lchk_time_sync:
    mov     r0, r5
    mov     r1, r6
    ldr     r2, =.Ls_cmd_time_sync
    bl      _cli_eq
    cbz     r0, .Lchk_time_epoch
    ldr     r12, =mc_timesync_build_req
    cmp     r12, #0
    beq     .Lts_cli_nogw
    mov     r0, r4
    ldr     r1, =g_rptr_ts_tx_pkt
    blx     r12
    cbz     r0, .Lts_cli_nogw
    ldr     r1, =g_rptr_ts_tx_ready
    movs    r0, #1
    str     r0, [r1]
    ldr     r0, =.Ls_ts_asking
    bl      _cli_puts
    b       .Lcli_done
.Lts_cli_nogw:
    ldr     r0, =.Ls_ts_nogw
    bl      _cli_puts
    b       .Lcli_done

.Lchk_time_epoch:
    mov     r0, r5
    mov     r1, r6
    ldr     r2, =.Ls_cmd_time_sp
    bl      _cli_starts
    cbz     r0, .Lchk_get_tsync
    add     r0, r5, r0
    sub     r1, r6, #5
    bl      _cli_parse_i32
    cbz     r1, .Ltime_ep_err
    mov     r7, r0                  /* secs */
    ldr     r1, [r4, #NODE_OFF_RTC_SEC]
    cmp     r7, r1
    bhi     .Ltime_ep_set
    /* Local serial console (sender_ts == 0) may also correct clock > DEFAULT_EPOCH (1715806200) */
    ldr     r1, =g_rptr_cli_sender_ts
    ldr     r1, [r1]
    cbnz    r1, .Ltime_ep_err
    ldr     r1, =1715806200
    cmp     r7, r1
    bls     .Ltime_ep_err
.Ltime_ep_set:
    str     r7, [r4, #NODE_OFF_RTC_SEC]
    ldr     r12, =mc_timesync_note_set
    cmp     r12, #0
    beq     1f
    mov     r0, r4
    movs    r1, #TIME_CLOCK_APPROX
    blx     r12
1:  ldr     r0, =.Ls_clk_set_ok
    bl      _cli_puts
    mov     r0, r7
    bl      _cli_put_u32
    b       .Lcli_done
.Ltime_ep_err:
    ldr     r0, =.Ls_clk_back_paren
    bl      _cli_puts
    b       .Lcli_done

.Lchk_get_tsync:
    mov     r0, r5
    mov     r1, r6
    ldr     r2, =.Ls_cmd_get_tsync
    bl      _cli_eq
    cbz     r0, .Lchk_set_tsync
    ldr     r0, =.Ls_gt
    bl      _cli_puts
    movs    r0, #TIME_MODE_LISTEN
    ldr     r12, =mc_timesync_get_mode
    cmp     r12, #0
    beq     1f
    blx     r12
1:  cmp     r0, #TIME_MODE_OFF;  beq 2f
    cmp     r0, #TIME_MODE_AUTO; beq 3f
    ldr     r0, =.Ls_ts_listen; bl _cli_puts; b .Lcli_done
2:  ldr     r0, =.Ls_off;       bl _cli_puts; b .Lcli_done
3:  ldr     r0, =.Ls_ts_auto;   bl _cli_puts; b .Lcli_done

.Lchk_set_tsync:
    mov     r0, r5
    mov     r1, r6
    ldr     r2, =.Ls_cmd_set_tsync
    bl      _cli_starts
    cbz     r0, .Lchk_get_tstat
    add     r1, r5, r0
    sub     r2, r6, r0
    ldrb    r3, [r1, #0]
    movs    r0, #TIME_MODE_LISTEN
    cmp     r3, #'0'; it eq; moveq r0, #TIME_MODE_OFF
    cmp     r3, #'2'; it eq; moveq r0, #TIME_MODE_AUTO
    cmp     r3, #'a'; it eq; moveq r0, #TIME_MODE_AUTO
    cmp     r3, #'o'
    bne     1f
    cmp     r2, #3
    bne     1f
    ldrb    r3, [r1, #1]
    cmp     r3, #'f'
    it      eq
    moveq   r0, #TIME_MODE_OFF
1:  ldr     r12, =mc_timesync_set_mode
    cmp     r12, #0
    beq     2f
    blx     r12
2:  ldr     r0, =.Ls_ok
    bl      _cli_puts
    b       .Lcli_done

.Lchk_get_tstat:
    mov     r0, r5
    mov     r1, r6
    ldr     r2, =.Ls_cmd_get_tstat
    bl      _cli_eq
    cbz     r0, .Lchk_get_scr
    ldr     r0, =.Ls_gt
    bl      _cli_puts
    movs    r0, #TIME_CLOCK_UNKNOWN
    ldr     r12, =mc_timesync_get_clock_state
    cmp     r12, #0
    beq     1f
    blx     r12
1:  cmp     r0, #TIME_CLOCK_TRUSTED; beq 2f
    cmp     r0, #TIME_CLOCK_APPROX;  beq 3f
    ldr     r0, =.Ls_ts_st_unk;  bl _cli_puts; b 4f
2:  ldr     r0, =.Ls_ts_st_trst; bl _cli_puts; b 4f
3:  ldr     r0, =.Ls_ts_st_appx; bl _cli_puts
4:  ldr     r0, [r4, #NODE_OFF_RTC_SEC]
    bl      _cli_put_u32
    b       .Lcli_done

.Lchk_get_scr:
    mov     r0, r5
    mov     r1, r6
    ldr     r2, =.Ls_cmd_get_scr
    bl      _cli_eq
    cbz     r0, .Lchk_set_scr
    ldr     r0, =.Ls_gt
    bl      _cli_puts
    ldr     r1, =g_rptr_screen_mode
    ldrb    r0, [r1]
    cmp     r0, #1; beq 1f
    cmp     r0, #2; beq 2f
    ldr     r0, =.Ls_ts_auto;   bl _cli_puts; b .Lcli_done
1:  ldr     r0, =.Ls_manual;    bl _cli_puts; b .Lcli_done
2:  ldr     r0, =.Ls_off;       bl _cli_puts; b .Lcli_done

.Lchk_set_scr:
    mov     r0, r5
    mov     r1, r6
    ldr     r2, =.Ls_cmd_set_scr
    bl      _cli_starts
    cbz     r0, .Lcli_unknown
    add     r1, r5, r0
    sub     r2, r6, r0
    cbz     r2, .Lcli_unknown
    ldrb    r3, [r1, #0]
    movs    r0, #0
    cmp     r3, #'a'; beq 3f
    cmp     r3, #'1'; beq 3f
    cmp     r3, #'m'; it eq; moveq r0, #1; beq 3f
    cmp     r3, #'0'; it eq; moveq r0, #2; beq 3f
    cmp     r3, #'o'; bne .Lcli_unknown
    cmp     r2, #2;   blo .Lcli_unknown
    ldrb    r3, [r1, #1]
    cmp     r3, #'n'; beq 3f
    cmp     r3, #'f'; bne .Lcli_unknown
    movs    r0, #2
3:  ldr     r1, =g_rptr_screen_mode; strb r0, [r1]
    ldr     r1, =g_rptr_screen_dirty; movs r0, #1; strb r0, [r1]
    ldr     r0, =.Ls_ok
    bl      _cli_puts
    b       .Lcli_done

.Lcli_unknown:
    ldr     r0, =.Ls_unknown
    bl      _cli_puts

.Lcli_done:
    mov     r0, r9
    pop     {r4-r10, pc}
    .size mc_repeater_cli, . - mc_repeater_cli

    .section .rodata
.Ls_cmd_ver:        .asciz "ver"
.Ls_ver_resp:       .asciz "v1.18.0-asm"
.Ls_cmd_get_name:   .asciz "get name"
.Ls_cmd_set_name:   .asciz "set name "
.Ls_cmd_get_radio:  .asciz "get radio"
.Ls_cmd_set_tx:     .asciz "set tx "
.Ls_cmd_get_tx:     .asciz "get tx"
.Ls_cmd_get_freq:   .asciz "get freq"
.Ls_cmd_clock:      .asciz "clock"
.Ls_cmd_clock_sync: .asciz "clock sync"
.Ls_clk_set_ok:     .asciz "OK - clock set: "
.Ls_clk_back_err:   .asciz "ERR: clock cannot go backwards"
.Ls_clk_back_paren: .asciz "(ERR: clock cannot go backwards)"
.Ls_cmd_time_sync:  .asciz "time sync"
.Ls_cmd_time_sp:    .asciz "time "
.Ls_cmd_get_tsync:  .asciz "get time.sync"
.Ls_cmd_set_tsync:  .asciz "set time.sync "
.Ls_cmd_get_tstat:  .asciz "get time.status"
.Ls_cmd_get_scr:    .asciz "get screen"
.Ls_cmd_set_scr:    .asciz "set screen "
.Ls_manual:         .asciz "manual"
.Ls_ts_asking:      .asciz "OK - asking gateway"
.Ls_ts_nogw:        .asciz "Error: no gateway heard yet"
.Ls_ts_listen:      .asciz "listen"
.Ls_ts_auto:        .asciz "auto"
.Ls_ts_st_unk:      .asciz "unknown "
.Ls_ts_st_trst:     .asciz "trusted "
.Ls_ts_st_appx:     .asciz "approximate "
.Ls_cmd_stats:      .asciz "stats"
.Ls_cmd_neighbors:  .asciz "neighbors"
.Ls_cmd_advert:     .asciz "advert"
.Ls_cmd_get_prv:    .asciz "get prv.key"
.Ls_cmd_get_pub:    .asciz "get public.key"
.Ls_cmd_reboot:     .asciz "reboot"
.Ls_cmd_mcrs:       .asciz "mcrs"
.Ls_mcrs_resp:      .asciz "> MCRS v3 (v1.18.0-asm local, promicro/repeater, caps 0x3ffff)"
.Ls_cmd_fw:         .asciz "fw"
.Ls_fw_resp:        .asciz "> v1.18.0-asm (no pending update)"
.Ls_cmd_get_guest:  .asciz "get guest.password"
.Ls_cmd_set_guest_bare: .asciz "set guest.password"
.Ls_cmd_set_guest:  .asciz "set guest.password "
.Ls_cmd_get_owner:  .asciz "get owner.info"
.Ls_cmd_set_owner_bare: .asciz "set owner.info"
.Ls_cmd_set_owner:  .asciz "set owner.info "
.Ls_cmd_get_seen:   .asciz "get seen.size"
.Ls_cmd_set_seen:   .asciz "set seen.size "
.Ls_seen_ok:        .asciz "OK - seen table size "
.Ls_seen_err:       .asciz "Error: range is 160-512"
.Ls_cmd_get_fttl:   .asciz "get flood.ttl"
.Ls_cmd_set_fttl:   .asciz "set flood.ttl "
.Ls_off:            .asciz "off"
.Ls_fttl_ok:        .asciz "OK - flood ttl "
.Ls_fttl_off:       .asciz "OK - flood ttl off"
.Ls_fttl_err:       .asciz "Error: 0 (off) or 5-60 seconds"
.Ls_cmd_get_dc:     .asciz "get dutycycle"
.Ls_cmd_set_dc:     .asciz "set dutycycle "
.Ls_dc_err:         .asciz "ERROR: dutycycle must be 1-100"
.Ls_gt:             .asciz "> "
.Ls_ok:             .asciz "OK"
.Ls_err_range:      .asciz "Error: out of range"
.Ls_st_rx:          .asciz "rx="
.Ls_st_tx:          .asciz " tx="
.Ls_st_fwd:         .asciz " fwd="
.Ls_st_dup:         .asciz " dup="
.Ls_st_err:         .asciz " err="
.Ls_none:           .asciz "none"
.Ls_adv_sent:       .asciz "OK - Advert sent"
.Ls_rebooting:      .asciz "OK - rebooting"
.Ls_unknown:        .asciz "Unknown command"

.Lrpk_name:         .asciz "name="
.Lrpk_pass:         .asciz "password="
.Lrpk_gpass:        .asciz "guest_password="
.Lrpk_owner:        .asciz "owner_info="
.Lrpk_freq:         .asciz "freq="
.Lrpk_bw:           .asciz "bw="
.Lrpk_sf:           .asciz "sf="
.Lrpk_cr:           .asciz "cr="
.Lrpk_tx:           .asciz "tx="
.Lrpk_rxgain:       .asciz "rxgain="
.Lrpk_disfwd:       .asciz "disable_fwd="
.Lrpk_af:           .asciz "af="
.Lrpk_seen:         .asciz "seen_size="
.Lrpk_fttl:         .asciz "flood_ttl="
.Lrpk_ota_root:     .asciz "ota_root="
.Lrpk_ota_owner:    .asciz "ota_owner="
.Lrpk_time_sync:    .asciz "time_sync="
.Lrpk_time_key:     .asciz "time_key="
.Lrpk_screen:       .asciz "screen="

/* ============================================================================
 * Read-Only MCRS Repeater Blob Loader (DATA_REGION: 0xDA000 / QSPI / meshcore)
 * u32 mc_repeater_load_mcrs_flash(NodeState *node, const FlashOps *fl,
 *                                 u32 data_base, u8 *scratch_4k)
 * Loads Blob::Identity (0), Blob::Prefs (1), Blob::Acl (2), Blob::Clock (3 + journal).
 * Populates g_rptr_ota_policy (roots/owners) and returns 1 if Identity loaded.
 * ============================================================================ */
    .weak mc_storage_load_pair_safe
    .weak mc_acl_clear
    .weak mc_acl_add
    .weak mc_pass_throttle_check
    .weak mc_timesync_note_set
    .weak mc_timesync_build_req
    .weak mc_timesync_get_mode
    .weak mc_timesync_set_mode
    .weak mc_timesync_get_clock_state
    .weak mc_timesync_set_key

    .section .bss.rptr_ota_pol, "aw", %nobits
    .balign 4
    .global g_rptr_ota_policy
g_rptr_ota_policy:  .space 24
g_rptr_ota_roots:   .space 128
g_rptr_ota_owners:  .space 128

    .section .text.mc_repeater_load_mcrs_flash, "ax", %progbits
    .balign 4
    .global mc_repeater_load_mcrs_flash
    .type mc_repeater_load_mcrs_flash, %function
    .thumb_func
mc_repeater_load_mcrs_flash:
    push    {r4-r11, lr}
    sub     sp, sp, #20
    mov     r4, r0                  /* node */
    mov     r5, r1                  /* fl */
    mov     r7, r2                  /* data_base */
    mov     r6, r3                  /* scratch_4k */
    movs    r8, #0                  /* got_id = 0 */

    /* Init g_rptr_ota_policy */
    ldr     r0, =g_rptr_ota_policy
    ldr     r1, =g_rptr_ota_roots;  str r1, [r0, #0]
    movs    r1, #0;                 str r1, [r0, #4]
    ldr     r2, =g_rptr_ota_owners; str r2, [r0, #8]
    str     r1, [r0, #12]
    str     r1, [r0, #16]
    movs    r2, #MCRS_ROLE_REPEATER
    strb    r2, [r0, #17]
    str     r1, [r0, #20]

    ldr     r12, =mc_storage_load_pair_safe
    cmp     r12, #0
    beq     .Lrml_done

    /* 1. Blob::Identity (base + 0x0000 / +0x1000): prv[64] || pub[32] */
    movs    r0, #128
    str     r0, [sp, #0]
    mov     r0, r5
    mov     r1, r7
    add     r2, r7, #0x1000
    mov     r3, r6
    bl      mc_storage_load_pair_safe
    cmp     r0, #96
    bne     .Lrml_clock
    movs    r1, #0
1:  ldrb    r2, [r6, r1]; strb r2, [r4, r1]; adds r1, r1, #1; cmp r1, #64; blo 1b
    movs    r1, #0
    add     r3, r4, #NODE_OFF_PUB_KEY
2:  adds    r2, r1, #64; ldrb r2, [r6, r2]; strb r2, [r3, r1]; adds r1, r1, #1; cmp r1, #32; blo 2b
    movs    r8, #1

.Lrml_clock:
    /* 2. Blob::Clock (base + 0x6000 / +0x7000) + 8-byte journal scan */
    movs    r0, #32
    str     r0, [sp, #0]
    mov     r0, r5
    add     r1, r7, #0x6000
    add     r2, r7, #0x7000
    mov     r3, r6
    bl      mc_storage_load_pair_safe
    cmp     r0, #4
    blt     .Lrml_prefs
    mov     r10, r0                 /* len (4 or 8) */
    ldrb    r9, [r6, #0]
    ldrb    r1, [r6, #1]; orr r9, r9, r1, lsl #8
    ldrb    r1, [r6, #2]; orr r9, r9, r1, lsl #16
    ldrb    r1, [r6, #3]; orr r9, r9, r1, lsl #24

    cmp     r10, #8
    bne     .Lrml_clk_set
    /* Scan active journal page */
    add     r11, r7, #0x6000
    ldr     r0, [r5, #12]
    mov     r1, r11
    mov     r2, r6
    movs    r3, #24
    ldr     r12, [r5, #0]
    blx     r12
    ldr     r0, [r6, #0]
    ldr     r1, =0x5352434D
    cmp     r0, r1
    ite     eq
    ldreq   r10, [r6, #4]
    movne   r10, #0

    ldr     r0, [r5, #12]
    add     r1, r7, #0x7000
    mov     r2, r6
    movs    r3, #24
    ldr     r12, [r5, #0]
    blx     r12
    ldr     r0, [r6, #0]
    ldr     r1, =0x5352434D
    cmp     r0, r1
    bne     .Lrml_clk_rd
    ldr     r0, [r6, #4]
    cmp     r10, #0
    beq     1f
    subs    r1, r0, r10
    cmp     r1, #0
    ble     .Lrml_clk_rd
1:  add     r11, r7, #0x7000

.Lrml_clk_rd:
    ldr     r0, [r5, #12]
    mov     r1, r11
    mov     r2, r6
    movw    r3, #4096
    ldr     r12, [r5, #0]
    blx     r12
    cmp     r0, #0
    bne     .Lrml_clk_set
    movs    r2, #24
.Lrml_clk_j:
    cmp     r2, #4096
    bhs     .Lrml_clk_set
    ldr     r0, [r6, r2]
    adds    r3, r2, #4
    ldr     r1, [r6, r3]
    adds    r3, r0, #1
    bne     1f
    adds    r3, r1, #1
    beq     .Lrml_clk_set
1:  mvn     r3, r0
    cmp     r1, r3
    it      eq
    moveq   r9, r0
    adds    r2, r2, #8
    b       .Lrml_clk_j

.Lrml_clk_set:
    adds    r9, r9, #1
    ldr     r1, [r4, #NODE_OFF_RTC_SEC]
    cmp     r9, r1
    it      hi
    strhi   r9, [r4, #NODE_OFF_RTC_SEC]

.Lrml_prefs:
    /* 3. Blob::Prefs (base + 0x2000 / +0x3000) */
    movw    r0, #3072
    str     r0, [sp, #0]
    mov     r0, r5
    add     r1, r7, #0x2000
    add     r2, r7, #0x3000
    mov     r3, r6
    bl      mc_storage_load_pair_safe
    cmp     r0, #0
    ble     .Lrml_acl
    movs    r1, #0
    strb    r1, [r6, r0]
    mov     r9, r6

.Lrml_line:
    ldrb    r0, [r9]
    cmp     r0, #0
    beq     .Lrml_acl
    cmp     r0, #'\r'; beq .Lrml_sk1
    cmp     r0, #'\n'; beq .Lrml_sk1

    mov     r10, r9
1:  ldrb    r0, [r10]
    cbz     r0, 2f
    cmp     r0, #'\r'; beq 2f
    cmp     r0, #'\n'; beq 2f
    adds    r10, r10, #1
    b       1b
2:  mov     r11, r10
    cbz     r0, 3f
    movs    r1, #0
    strb    r1, [r10]
    adds    r11, r10, #1
3:
    ldr     r1, =.Lrpk_name;      bl _rpk_pfx; cmp r0, #0; bne .Lrpk_do_name
    ldr     r1, =.Lrpk_pass;      bl _rpk_pfx; cmp r0, #0; bne .Lrpk_do_pass
    ldr     r1, =.Lrpk_gpass;     bl _rpk_pfx; cmp r0, #0; bne .Lrpk_do_gpass
    ldr     r1, =.Lrpk_owner;     bl _rpk_pfx; cmp r0, #0; bne .Lrpk_do_owner
    ldr     r1, =.Lrpk_freq;      bl _rpk_pfx; cmp r0, #0; bne .Lrpk_do_freq
    ldr     r1, =.Lrpk_bw;        bl _rpk_pfx; cmp r0, #0; bne .Lrpk_do_bw
    ldr     r1, =.Lrpk_sf;        bl _rpk_pfx; cmp r0, #0; bne .Lrpk_do_sf
    ldr     r1, =.Lrpk_cr;        bl _rpk_pfx; cmp r0, #0; bne .Lrpk_do_cr
    ldr     r1, =.Lrpk_tx;        bl _rpk_pfx; cmp r0, #0; bne .Lrpk_do_tx
    ldr     r1, =.Lrpk_rxgain;    bl _rpk_pfx; cmp r0, #0; bne .Lrpk_do_rxgain
    ldr     r1, =.Lrpk_disfwd;    bl _rpk_pfx; cmp r0, #0; bne .Lrpk_do_disfwd
    ldr     r1, =.Lrpk_af;        bl _rpk_pfx; cmp r0, #0; bne .Lrpk_do_af
    ldr     r1, =.Lrpk_seen;      bl _rpk_pfx; cmp r0, #0; bne .Lrpk_do_seen
    ldr     r1, =.Lrpk_fttl;      bl _rpk_pfx; cmp r0, #0; bne .Lrpk_do_fttl
    ldr     r1, =.Lrpk_ota_root;  bl _rpk_pfx; cmp r0, #0; bne .Lrpk_do_root
    ldr     r1, =.Lrpk_ota_owner; bl _rpk_pfx; cmp r0, #0; bne .Lrpk_do_otaown
    ldr     r1, =.Lrpk_time_sync; bl _rpk_pfx; cmp r0, #0; bne .Lrpk_do_tsync
    ldr     r1, =.Lrpk_time_key;  bl _rpk_pfx; cmp r0, #0; bne .Lrpk_do_tkey
    ldr     r1, =.Lrpk_screen;    bl _rpk_pfx; cmp r0, #0; bne .Lrpk_do_screen
    b       .Lrml_next

.Lrpk_do_name:
    ldrb    r1, [r0]; cmp r1, #0; beq .Lrml_next
    add     r2, r4, #NODE_OFF_NAME; movs r3, #31
    bl      _rpk_cstr; b .Lrml_next
.Lrpk_do_pass:
    ldrb    r1, [r0]; cmp r1, #0; beq .Lrml_next
    add     r2, r4, #NODE_OFF_ADMIN_PASS; movs r3, #15
    bl      _rpk_cstr; b .Lrml_next
.Lrpk_do_gpass:
    add     r2, r4, #NODE_OFF_GUEST_PASS; movs r3, #15
    bl      _rpk_cstr; b .Lrml_next
.Lrpk_do_owner:
    ldr     r2, =g_rptr_owner_info; movs r3, #120
    bl      _rpk_cstr; b .Lrml_next
.Lrpk_do_freq:
    ldr     r1, =1000000; bl _rpk_scaled
    ldr     r1, =150000000; cmp r0, r1; blo .Lrml_next
    ldr     r1, =2500000000; cmp r0, r1; bhi .Lrml_next
    str     r0, [r4, #(NODE_OFF_RADIO + RCFG_OFF_FREQ_HZ)]; b .Lrml_next
.Lrpk_do_bw:
    movw    r1, #1000; bl _rpk_scaled
    movw    r1, #7000; cmp r0, r1; blo .Lrml_next
    ldr     r1, =500000; cmp r0, r1; bhi .Lrml_next
    str     r0, [r4, #(NODE_OFF_RADIO + RCFG_OFF_BW_HZ)]; b .Lrml_next
.Lrpk_do_sf:
    movs    r1, #1; bl _rpk_scaled
    cmp     r0, #5; blo .Lrml_next
    cmp     r0, #12; bhi .Lrml_next
    strb    r0, [r4, #(NODE_OFF_RADIO + RCFG_OFF_SF)]
    cmp     r0, #8; ite ls; movls r1, #32; movhi r1, #16
    strh    r1, [r4, #(NODE_OFF_RADIO + RCFG_OFF_PREAMBLE)]; b .Lrml_next
.Lrpk_do_cr:
    movs    r1, #1; bl _rpk_scaled
    cmp     r0, #5; blo .Lrml_next
    cmp     r0, #8; bhi .Lrml_next
    strb    r0, [r4, #(NODE_OFF_RADIO + RCFG_OFF_CR)]; b .Lrml_next
.Lrpk_do_tx:
    bl      _rpk_i32
    cmp     r0, #-9; blt .Lrml_next
    cmp     r0, #22; bgt .Lrml_next
    strb    r0, [r4, #(NODE_OFF_RADIO + RCFG_OFF_TX_POWER)]; b .Lrml_next
.Lrpk_do_rxgain:
    movs    r1, #1; bl _rpk_scaled
    ldrb    r1, [r4, #(NODE_OFF_RADIO + RCFG_OFF_FLAGS)]
    cmp     r0, #0; ite ne; orrne r1, r1, #1; biceq r1, r1, #1
    strb    r1, [r4, #(NODE_OFF_RADIO + RCFG_OFF_FLAGS)]; b .Lrml_next
.Lrpk_do_disfwd:
    movs    r1, #1; bl _rpk_scaled
    ldrh    r1, [r4, #NODE_OFF_FLAGS]
    cmp     r0, #0; ite eq; orreq r1, r1, #1; bicne r1, r1, #1
    strh    r1, [r4, #NODE_OFF_FLAGS]; b .Lrml_next
.Lrpk_do_af:
    movs    r1, #1; bl _rpk_scaled
    cmp     r0, #99; bhi .Lrml_next
    ldr     r1, =g_rptr_af; str r0, [r1]
    ldr     r1, =g_rptr_af_set; movs r2, #1; str r2, [r1]; b .Lrml_next
.Lrpk_do_seen:
    movs    r1, #1; bl _rpk_scaled
    cmp     r0, #RPTR_SEEN_MIN; blo .Lrml_next
    movw    r1, #RPTR_SEEN_MAX; cmp r0, r1; bhi .Lrml_next
    ldr     r1, =g_rptr_seen_size; str r0, [r1]; b .Lrml_next
.Lrpk_do_fttl:
    movs    r1, #1; bl _rpk_scaled
    cmp     r0, #60; bhi .Lrml_next
    ldr     r1, =g_rptr_flood_ttl; str r0, [r1]; b .Lrml_next
.Lrpk_do_root:
    ldr     r1, =g_rptr_ota_roots; bl _rpk_fps
    ldr     r1, =g_rptr_ota_policy; str r0, [r1, #4]; b .Lrml_next
.Lrpk_do_otaown:
    ldr     r1, =g_rptr_ota_owners; bl _rpk_fps
    ldr     r1, =g_rptr_ota_policy; str r0, [r1, #12]; b .Lrml_next
.Lrpk_do_tsync:
    movs    r1, #1; bl _rpk_scaled
    ldr     r12, =mc_timesync_set_mode
    cmp     r12, #0
    beq     .Lrml_next
    blx     r12
    b       .Lrml_next
.Lrpk_do_tkey:
    sub     sp, sp, #32
    mov     r1, sp
    bl      _rpk_fps
    cmp     r0, #0
    beq     1f
    ldr     r12, =mc_timesync_set_key
    cmp     r12, #0
    beq     1f
    mov     r0, sp
    blx     r12
1:  add     sp, sp, #32
    b       .Lrml_next
.Lrpk_do_screen:
    movs    r1, #1; bl _rpk_scaled
    cmp     r0, #2; it hi; movhi r0, #0
    ldr     r1, =g_rptr_screen_mode; strb r0, [r1]
    ldr     r1, =g_rptr_screen_dirty; movs r0, #1; strb r0, [r1]

.Lrml_next:
    mov     r9, r11
    b       .Lrml_line
.Lrml_sk1:
    adds    r9, r9, #1
    b       .Lrml_line
    .ltorg

.Lrml_acl:
    /* 4. Blob::Acl (base + 0x4000 / +0x5000): 136-byte records (pub32 @ +0, perm @ +32) */
    ldr     r12, =mc_acl_add
    cmp     r12, #0
    beq     .Lrml_done
    movw    r0, #3584
    str     r0, [sp, #0]
    mov     r0, r5
    add     r1, r7, #0x4000
    add     r2, r7, #0x5000
    mov     r3, r6
    bl      mc_storage_load_pair_safe
    cmp     r0, #136
    blt     .Lrml_done
    mov     r9, r0
    ldr     r12, =mc_acl_clear
    cmp     r12, #0
    beq     1f
    blx     r12
1:  ldr     r0, =g_rptr_admin_cnt
    movs    r1, #0
    str     r1, [r0]
    movs    r10, #0
.Lrml_acl_lp:
    adds    r0, r10, #136
    cmp     r0, r9
    bhi     .Lrml_done
    add     r0, r6, r10             /* pub32 (first 6B = pub6) */
    ldrb    r1, [r0, #32]           /* perm */
    cmp     r1, #0
    beq     2f
    push    {r0-r1}
    bl      mc_acl_add
    pop     {r0-r1}
    movs    r2, #0
    bl      mc_repeater_acl_upsert
2:  adds    r10, r10, #136
    b       .Lrml_acl_lp

.Lrml_done:
    mov     r0, r8
    add     sp, sp, #20
    pop     {r4-r11, pc}
    .ltorg

_rpk_pfx:
    mov     r0, r9
1:  ldrb    r2, [r1], #1
    cbz     r2, 2f
    ldrb    r3, [r0], #1
    cmp     r2, r3
    beq     1b
    movs    r0, #0
2:  bx      lr

_rpk_cstr:
    movs    r12, #0
1:  cmp     r12, r3; bhs 2f
    ldrb    r1, [r0, r12]; cbz r1, 2f
    strb    r1, [r2, r12]; adds r12, r12, #1; b 1b
2:  movs    r1, #0; strb r1, [r2, r12]; bx lr

_rpk_scaled:
    push    {r4-r6, lr}
    mov     r4, r0; mov r5, r1; movs r0, #0; movs r6, #10
1:  ldrb    r2, [r4]; subs r3, r2, #'0'; cmp r3, #9; bhi 2f
    mla     r0, r0, r6, r3; adds r4, r4, #1; b 1b
2:  mul     r0, r0, r5; cmp r2, #'.'; bne 4f; adds r4, r4, #1
3:  udiv    r5, r5, r6; cbz r5, 4f
    ldrb    r2, [r4], #1; subs r3, r2, #'0'; cmp r3, #9; bhi 4f
    mla     r0, r3, r5, r0; b 3b
4:  pop     {r4-r6, pc}

_rpk_i32:
    mov     r1, r0; movs r0, #0; movs r2, #0
    ldrb    r3, [r1]; cmp r3, #'-'; bne 1f; movs r2, #1; adds r1, r1, #1
1:  ldrb    r3, [r1], #1; subs r3, r3, #'0'; cmp r3, #9; bhi 2f
    add     r0, r0, r0, lsl #2; lsls r0, r0, #1; adds r0, r0, r3; b 1b
2:  cbz     r2, 3f; rsbs r0, r0, #0
3:  bx      lr

_rpk_fps:
    push    {r4-r7, lr}
    mov     r4, r0; mov r5, r1; movs r6, #0
1:  cmp     r6, #4; bhs 5f; movs r7, #0
2:  cmp     r7, #32; bhs 4f
    ldrb    r0, [r4, #0]; bl _rpk_nib; cmp r0, #0; blt 5f; lsls r2, r0, #4
    ldrb    r0, [r4, #1]; bl _rpk_nib; cmp r0, #0; blt 5f; orrs r2, r2, r0
    strb    r2, [r5, r7]; adds r4, r4, #2; adds r7, r7, #1; b 2b
4:  adds    r5, r5, #32; adds r6, r6, #1
    ldrb    r0, [r4]; cmp r0, #','; bne 5f; adds r4, r4, #1; b 1b
5:  mov     r0, r6; pop {r4-r7, pc}

_rpk_nib:
    subs    r1, r0, #'0'; cmp r1, #9; bls 1f
    orr     r0, r0, #0x20; subs r1, r0, #'a'; cmp r1, #5; bhi 2f; adds r1, r1, #10
1:  mov     r0, r1; bx lr
2:  mov     r0, #-1; bx lr
    .size mc_repeater_load_mcrs_flash, . - mc_repeater_load_mcrs_flash


/* ============================================================================
 * Over-the-Air Admin Login (ANON_REQ) & Admin CLI / "clock sync" (TXT_MSG)
 * ============================================================================ */

/* void mc_repeater_acl_upsert(const u8 *pub32, u8 perm, u32 last_ts) */
    .section .text.mc_repeater_admin_air, "ax", %progbits
    .balign 4
    .global mc_repeater_acl_upsert
    .type mc_repeater_acl_upsert, %function
    .thumb_func
mc_repeater_acl_upsert:
    push    {r4-r7, lr}
    cbz     r0, .Lrau_done
    ldr     r3, =g_rptr_admin_cnt
    ldr     r4, [r3]
    ldr     r5, =g_rptr_admin_acl
    movs    r6, #0
.Lrau_find:
    cmp     r6, r4
    bhs     .Lrau_add
    movs    r7, #0
1:  ldrb    r12, [r5, r7]
    push    {r1}
    ldrb    r1, [r0, r7]
    cmp     r12, r1
    pop     {r1}
    bne     .Lrau_next
    adds    r7, r7, #1
    cmp     r7, #32
    blo     1b
    b       .Lrau_write
.Lrau_next:
    adds    r5, r5, #40
    adds    r6, r6, #1
    b       .Lrau_find
.Lrau_add:
    cmp     r4, #16
    bhs     .Lrau_write_slot0
    adds    r6, r4, #1
    str     r6, [r3]
    b       .Lrau_copy
.Lrau_write_slot0:
    ldr     r5, =g_rptr_admin_acl
.Lrau_copy:
    movs    r7, #0
2:  ldrb    r12, [r0, r7]
    strb    r12, [r5, r7]
    adds    r7, r7, #1
    cmp     r7, #32
    blo     2b
.Lrau_write:
    strb    r1, [r5, #32]           /* perm */
    str     r2, [r5, #36]           /* last_ts */
.Lrau_done:
    pop     {r4-r7, pc}
    .size mc_repeater_acl_upsert, . - mc_repeater_acl_upsert

/* u32 mc_repeater_rx_admin_pkt(NodeState *node, const Packet *pkt,
 *                              Packet *out_reply_pkt, Packet *out_ack_pkt)
 * Handles:
 *   - MC_PT_ANON_REQ admin password login -> registers ACL admin, builds RESPONSE
 *   - MC_PT_TXT_MSG from ACL admin (e.g. "clock sync", "time ...", "set ...") ->
 *     executes mc_repeater_cli with sender_ts, builds TXT_MSG reply (+ ACK if PLAIN)
 * Returns 1 if handled as admin packet, else 0.
 */
    .global mc_repeater_rx_admin_pkt
    .type mc_repeater_rx_admin_pkt, %function
    .thumb_func
mc_repeater_rx_admin_pkt:
    push    {r4-r11, lr}            /* 36 bytes */
    sub     sp, sp, #380            /* 36+380=416 (8B aligned):
                                     * sp+0..31   secret32
                                     * sp+32..215 plain_buf (184B)
                                     * sp+216..375 reply_buf (160B) */
    cmp     r0, #0
    beq     .Lrap_ret0
    cmp     r1, #0
    beq     .Lrap_ret0
    mov     r4, r0                  /* node */
    mov     r5, r1                  /* pkt */
    mov     r6, r2                  /* out_reply_pkt */
    mov     r7, r3                  /* out_ack_pkt */
    cbz     r6, 1f
    movs    r0, #0
    strh    r0, [r6, #PKT_OFF_PAYLOAD_LEN]
1:  cbz     r7, 2f
    movs    r0, #0
    strh    r0, [r7, #PKT_OFF_PAYLOAD_LEN]
2:
    ldrb    r0, [r5, #PKT_OFF_HEADER]
    lsrs    r0, r0, #MC_PH_TYPE_SHIFT
    ands    r0, r0, #MC_PH_TYPE_MASK
    cmp     r0, #MC_PT_ANON_REQ
    beq     .Lrap_anon
    cmp     r0, #MC_PT_TXT_MSG
    beq     .Lrap_txt
    cmp     r0, #MC_PT_REQ
    beq     .Lrap_req
    cmp     r0, #MC_PT_CONTROL
    beq     .Lrap_ctrl
    b       .Lrap_ret0

/* --- ANON_REQ admin login: [dest_hash(1) | sender_pub(32) | mac(2) | cipher(>=16)] --- */
.Lrap_anon:
    ldrh    r8, [r5, #PKT_OFF_PAYLOAD_LEN]
    cmp     r8, #51                 /* 33 + 2 + 16 */
    blo     .Lrap_ret0
    cmp     r8, #MC_MAX_PACKET_PAYLOAD
    bhi     .Lrap_ret0
    ldrb    r0, [r5, #PKT_OFF_PAYLOAD]
    ldrb    r1, [r4, #NODE_OFF_PUB_KEY]
    cmp     r0, r1
    bne     .Lrap_ret0

    /* Throttle check before attempting password */
    ldr     r12, =mc_pass_throttle_check
    cmp     r12, #0
    beq     1f
    mov     r0, r4
    ldr     r1, [r4, #NODE_OFF_UPTIME_MS]
    movs    r2, #0
    blx     r12
    cmp     r0, #0
    beq     .Lrap_ret0
1:
    add     r0, r4, #NODE_OFF_PRV_KEY
    add     r1, r5, #(PKT_OFF_PAYLOAD + 1) /* sender_pub32 */
    mov     r2, sp                         /* secret32 */
    bl      mc_ed25519_key_exchange
    cmp     r0, #0
    beq     .Lrap_ret0

    mov     r0, sp
    add     r1, sp, #32
    add     r2, r5, #(PKT_OFF_PAYLOAD + 33)
    subs    r3, r8, #33
    bl      mc_mac_then_decrypt
    cmp     r0, #5
    blt     .Lrap_ret0
    mov     r9, r0                  /* dec_len */
    add     r10, sp, #32
    movs    r0, #0
    strb    r0, [r10, r9]           /* NUL-terminate password */

    /* kind = plain[4]: login iff kind == 0 || kind >= ' ' */
    ldrb    r0, [r10, #4]
    cmp     r0, #0
    beq     2f
    cmp     r0, #' '
    blo     .Lrap_ret0
2:
    /* Compare plain+4 with node->admin_pass */
    adds    r1, r10, #4
    add     r2, r4, #NODE_OFF_ADMIN_PASS
    movs    r3, #0
3:  ldrb    r0, [r1, r3]
    ldrb    r12, [r2, r3]
    cmp     r0, r12
    bne     .Lrap_bad_pw
    cbz     r0, .Lrap_login_ok
    adds    r3, r3, #1
    cmp     r3, #16
    blo     3b

.Lrap_bad_pw:
    ldr     r12, =mc_pass_throttle_check
    cmp     r12, #0
    beq     .Lrap_ret0
    mov     r0, r4
    ldr     r1, [r4, #NODE_OFF_UPTIME_MS]
    movs    r2, #1                  /* record failed attempt */
    blx     r12
    b       .Lrap_ret0

.Lrap_login_ok:
    /* sender_ts = u32_le(plain[0..3]) */
    ldrb    r2, [r10, #0]
    ldrb    r0, [r10, #1]; orr r2, r2, r0, lsl #8
    ldrb    r0, [r10, #2]; orr r2, r2, r0, lsl #16
    ldrb    r0, [r10, #3]; orr r2, r2, r0, lsl #24
    /* Upsert admin (perm = 3) with last_ts = 0 so next TXT_MSG >= ts succeeds */
    add     r0, r5, #(PKT_OFF_PAYLOAD + 1)
    movs    r1, #3
    movs    r2, #0
    bl      mc_repeater_acl_upsert

    ldr     r12, =mc_acl_add
    cmp     r12, #0
    beq     4f
    add     r0, r5, #(PKT_OFF_PAYLOAD + 1)
    movs    r1, #3
    blx     r12
4:
    cmp     r6, #0
    beq     .Lrap_ret1
    /* Build 13B login RESPONSE: [rtc_sec(4) | 0(LOGIN_OK) | 0 | 1(admin) | 3(perm) | 0,0,0,0 | 11] */
    add     r11, sp, #216
    ldr     r0, [r4, #NODE_OFF_RTC_SEC]
    strb    r0, [r11, #0]
    lsrs    r1, r0, #8;  strb r1, [r11, #1]
    lsrs    r1, r0, #16; strb r1, [r11, #2]
    lsrs    r1, r0, #24; strb r1, [r11, #3]
    movs    r0, #0;  strb r0, [r11, #4]; strb r0, [r11, #5]
    movs    r0, #1;  strb r0, [r11, #6]
    movs    r0, #3;  strb r0, [r11, #7]
    movs    r0, #0;  strb r0, [r11, #8]; strb r0, [r11, #9]; strb r0, [r11, #10]; strb r0, [r11, #11]
    movs    r0, #11; strb r0, [r11, #12]

    movs    r0, #0
    str     r0, [r6, #0]; str r0, [r6, #4]; str r0, [r6, #8]
    mov     r0, sp                  /* secret32 */
    add     r1, r6, #(PKT_OFF_PAYLOAD + 2)
    mov     r2, r11
    movs    r3, #13
    bl      mc_encrypt_then_mac
    cmp     r0, #0
    beq     .Lrap_ret1
    adds    r0, r0, #2
    strh    r0, [r6, #PKT_OFF_PAYLOAD_LEN]
    movs    r0, #((MC_PT_RESPONSE << 2) | MC_ROUTE_FLOOD)
    strb    r0, [r6, #PKT_OFF_HEADER]
    ldrb    r0, [r5, #(PKT_OFF_PAYLOAD + 1)] /* sender hash */
    strb    r0, [r6, #(PKT_OFF_PAYLOAD + 0)]
    ldrb    r0, [r4, #NODE_OFF_PUB_KEY]
    strb    r0, [r6, #(PKT_OFF_PAYLOAD + 1)]
    b       .Lrap_ret1

/* --- TXT_MSG from ACL admin: [dest_hash(1) | src_hash(1) | mac(2) | cipher(>=16)] --- */
.Lrap_txt:
    ldrh    r8, [r5, #PKT_OFF_PAYLOAD_LEN]
    cmp     r8, #20
    blo     .Lrap_ret0
    cmp     r8, #MC_MAX_PACKET_PAYLOAD
    bhi     .Lrap_ret0
    ldrb    r0, [r5, #(PKT_OFF_PAYLOAD + 0)]
    ldrb    r1, [r4, #NODE_OFF_PUB_KEY]
    cmp     r0, r1
    bne     .Lrap_ret0

    ldrb    r9, [r5, #(PKT_OFF_PAYLOAD + 1)] /* src_hash */
    ldr     r10, =g_rptr_admin_cnt
    ldr     r10, [r10]
    ldr     r11, =g_rptr_admin_acl
    movs    r0, #0
.Lrap_acl_lp:
    cmp     r0, r10
    bhs     .Lrap_ret0
    ldrb    r1, [r11, #32]          /* perm */
    cmp     r1, #3                  /* PERM_ACL_ADMIN = 3 */
    blo     .Lrap_acl_nxt
    ldrb    r1, [r11, #0]
    cmp     r1, r9
    bne     .Lrap_acl_nxt

    push    {r0, r10}
    add     r0, r4, #NODE_OFF_PRV_KEY
    mov     r1, r11                 /* admin pub32 */
    mov     r2, sp
    adds    r2, r2, #8              /* secret32 at old sp+0 */
    bl      mc_ed25519_key_exchange
    mov     r12, r0
    pop     {r0, r10}
    cmp     r12, #0
    beq     .Lrap_acl_nxt

    push    {r0, r10}
    add     r0, sp, #8              /* secret32 */
    add     r1, sp, #(8 + 32)       /* plain_buf */
    add     r2, r5, #(PKT_OFF_PAYLOAD + 2)
    subs    r3, r8, #2
    bl      mc_mac_then_decrypt
    mov     r12, r0
    pop     {r0, r10}
    cmp     r12, #6                 /* 4B ts + 1B flags + >=1B text */
    bge     .Lrap_txt_dec

.Lrap_acl_nxt:
    adds    r11, r11, #40
    adds    r0, r0, #1
    b       .Lrap_acl_lp

.Lrap_txt_dec:
    /* Decrypted admin TXT_MSG of length r12 at sp+32! */
    mov     r8, r12                 /* dec_len */
    add     r9, sp, #32             /* plain_buf */
    ldrb    r0, [r9, #4]
    lsrs    r0, r0, #2              /* flags = txt_type */
    cmp     r0, #MC_TXT_TYPE_CLI_COMMAND /* PLAIN(0), CLI_DATA(1), SIGNED(2), CLI_CMD(3) */
    bhi     .Lrap_ret0
    cmp     r0, #MC_TXT_TYPE_SIGNED_PLAIN
    beq     .Lrap_ret0
    mov     r10, r0                 /* save txt_type */

    /* sender_ts = u32_le(plain[0..3]) */
    ldrb    r2, [r9, #0]
    ldrb    r0, [r9, #1]; orr r2, r2, r0, lsl #8
    ldrb    r0, [r9, #2]; orr r2, r2, r0, lsl #16
    ldrb    r0, [r9, #3]; orr r2, r2, r0, lsl #24
    ldr     r3, [r11, #36]          /* acl.last_ts */
    cmp     r2, r3
    blo     .Lrap_ret1              /* replay -> ignore */
    str     r2, [r11, #36]
    str     r2, [r4, #NODE_OFF_LAST_ADMIN_TS]

    /* Measure C-string length of command at plain[5..dec_len) */
    adds    r1, r9, #5
    subs    r3, r8, #5
    movs    r0, #0
1:  cmp     r0, r3
    bhs     2f
    ldrb    r12, [r1, r0]
    cmp     r12, #0
    beq     2f
    adds    r0, r0, #1
    b       1b
2:  mov     r8, r0                  /* text_len */

    /* If txt_type == MC_TXT_TYPE_PLAIN (0) and out_ack_pkt != NULL: build 4B SHA-256 ACK */
    cmp     r10, #0
    bne     .Lrap_run_cli
    cmp     r7, #0
    beq     .Lrap_run_cli
    sub     sp, sp, #144            /* sp+0..107 sha_ctx, sp+108..139 digest */
    mov     r0, sp
    bl      mc_sha256_init
    mov     r0, sp
    add     r1, sp, #(144 + 32)     /* plain_buf */
    adds    r2, r8, #5              /* 5 + text_len */
    bl      mc_sha256_update
    mov     r0, sp
    mov     r1, r11                 /* admin pub32 */
    movs    r2, #32
    bl      mc_sha256_update
    mov     r0, sp
    add     r1, sp, #108
    bl      mc_sha256_final
    ldr     r2, [sp, #108]
    add     sp, sp, #144

    movs    r0, #0
    str     r0, [r7, #0]; str r0, [r7, #4]; str r0, [r7, #8]
    movs    r0, #((MC_PT_ACK << 2) | MC_ROUTE_FLOOD)
    strb    r0, [r7, #PKT_OFF_HEADER]
    movs    r0, #4
    strh    r0, [r7, #PKT_OFF_PAYLOAD_LEN]
    str     r2, [r7, #PKT_OFF_PAYLOAD]

.Lrap_run_cli:
    /* Set g_rptr_cli_sender_ts = sender_ts, run mc_repeater_cli, then clear it */
    ldrb    r2, [r9, #0]
    ldrb    r0, [r9, #1]; orr r2, r2, r0, lsl #8
    ldrb    r0, [r9, #2]; orr r2, r2, r0, lsl #16
    ldrb    r0, [r9, #3]; orr r2, r2, r0, lsl #24
    mov     r10, r2                 /* save sender_ts */
    ldr     r0, =g_rptr_cli_sender_ts
    str     r2, [r0]

    sub     sp, sp, #8
    movs    r0, #135
    str     r0, [sp, #0]
    mov     r0, r4
    adds    r1, r9, #5
    mov     r2, r8
    add     r3, sp, #(8 + 216 + 5)  /* leave 5B at reply_buf[0..4] for [ts4 | 0x04]! */
    bl      mc_repeater_cli
    add     sp, sp, #8

    ldr     r1, =g_rptr_cli_sender_ts
    movs    r2, #0
    str     r2, [r1]

    cmp     r0, #0
    beq     .Lrap_ret1
    cmp     r6, #0
    beq     .Lrap_ret1
    mov     r8, r0                  /* reply_len */

    /* Build encrypted TXT_MSG CLI reply: [ts4 | (MC_TXT_TYPE_CLI_DATA << 2) | reply_bytes] */
    add     r2, sp, #216
    ldr     r0, [r4, #NODE_OFF_RTC_SEC]
    cmp     r0, r10
    it      eq
    addeq   r0, r0, #1              /* reply ts must differ from sender_ts */
    strb    r0, [r2, #0]
    lsrs    r1, r0, #8;  strb r1, [r2, #1]
    lsrs    r1, r0, #16; strb r1, [r2, #2]
    lsrs    r1, r0, #24; strb r1, [r2, #3]
    movs    r0, #(MC_TXT_TYPE_CLI_DATA << 2)
    strb    r0, [r2, #4]

    movs    r0, #0
    str     r0, [r6, #0]; str r0, [r6, #4]; str r0, [r6, #8]
    mov     r0, sp                  /* secret32 */
    add     r1, r6, #(PKT_OFF_PAYLOAD + 2)
    adds    r3, r8, #5
    bl      mc_encrypt_then_mac
    cmp     r0, #0
    beq     .Lrap_ret1
    adds    r0, r0, #2
    strh    r0, [r6, #PKT_OFF_PAYLOAD_LEN]
    movs    r0, #((MC_PT_TXT_MSG << 2) | MC_ROUTE_FLOOD)
    strb    r0, [r6, #PKT_OFF_HEADER]
    ldrb    r0, [r11, #0]           /* admin hash */
    strb    r0, [r6, #(PKT_OFF_PAYLOAD + 0)]
    ldrb    r0, [r4, #NODE_OFF_PUB_KEY]
    strb    r0, [r6, #(PKT_OFF_PAYLOAD + 1)]

.Lrap_ret1:
    movs    r0, #1
    add     sp, sp, #380
    pop     {r4-r11, pc}

/* --- MC_PT_CONTROL (0x0B): CTL_TYPE_NODE_DISCOVER_REQ (0x80) -> RESP (0x92) --- */
.Lrap_ctrl:
    cmp     r6, #0
    beq     .Lrap_ret0
    ldrh    r8, [r5, #PKT_OFF_PAYLOAD_LEN]
    cmp     r8, #6
    blo     .Lrap_ret0
    add     r9, r5, #PKT_OFF_PAYLOAD
    ldrb    r0, [r9, #0]
    and     r1, r0, #0xF0
    cmp     r1, #CTL_TYPE_NODE_DISCOVER_REQ
    bne     .Lrap_ret0
    ldrb    r1, [r9, #1]            /* filter mask */
    tst     r1, #(1 << MC_ADV_TYPE_REPEATER)
    beq     .Lrap_ret0
    movs    r2, #0
    str     r2, [r6, #0]; str r2, [r6, #4]; str r2, [r6, #8]
    movs    r2, #((MC_PT_CONTROL << 2) | MC_ROUTE_DIRECT)
    strb    r2, [r6, #PKT_OFF_HEADER]
    movs    r2, #0
    strb    r2, [r6, #PKT_OFF_PATH_LEN]
    ands    r0, r0, #1              /* prefix_only */
    ite     ne
    movne   r3, #8
    moveq   r3, #32
    adds    r2, r3, #6
    strh    r2, [r6, #PKT_OFF_PAYLOAD_LEN]
    add     r10, r6, #PKT_OFF_PAYLOAD
    movs    r0, #(CTL_TYPE_NODE_DISCOVER_RESP | MC_ADV_TYPE_REPEATER)
    strb    r0, [r10, #0]
    ldrb    r0, [r5, #PKT_OFF_SNR]
    strb    r0, [r10, #1]
    movs    r1, #2
1:  ldrb    r0, [r9, r1]; strb r0, [r10, r1]; adds r1, r1, #1; cmp r1, #6; blo 1b
    movs    r1, #0
2:  add     r0, r4, #NODE_OFF_PUB_KEY; ldrb r0, [r0, r1]
    adds    r2, r1, #6; strb r0, [r10, r2]
    adds    r1, r1, #1; cmp r1, r3; blo 2b
    b       .Lrap_ret1

/* --- MC_PT_REQ (0x00): GET_STATUS (0x01), GET_TELEMETRY (0x03), MCRS (0x70) --- */
.Lrap_req:
    cmp     r6, #0
    beq     .Lrap_ret0
    ldrh    r8, [r5, #PKT_OFF_PAYLOAD_LEN]
    cmp     r8, #20
    blo     .Lrap_ret0
    cmp     r8, #MC_MAX_PACKET_PAYLOAD
    bhi     .Lrap_ret0
    ldrb    r0, [r5, #(PKT_OFF_PAYLOAD + 0)]
    ldrb    r1, [r4, #NODE_OFF_PUB_KEY]
    cmp     r0, r1
    bne     .Lrap_ret0

    ldrb    r9, [r5, #(PKT_OFF_PAYLOAD + 1)] /* src_hash */
    ldr     r10, =g_rptr_admin_cnt
    ldr     r10, [r10]
    ldr     r0, [r4, #NODE_OFF_NEIGHBOR_COUNT]
    cmp     r0, #NEIGHBOR_MAX; it hi; movhi r0, #NEIGHBOR_MAX
    add     r12, r10, r0
    movs    r0, #0
.Lrap_req_lp:
    cmp     r0, r12
    bhs     .Lrap_ret0
    cmp     r0, r10
    bhs     .Lrap_req_nbr
    ldr     r1, =g_rptr_admin_acl
    movs    r2, #40
    mla     r11, r0, r2, r1
    b       .Lrap_req_chk
.Lrap_req_nbr:
    sub     r1, r0, r10
    movs    r2, #NEIGHBOR_STRIDE
    add     r11, r4, #NODE_OFF_NEIGHBORS
    mla     r11, r1, r2, r11
.Lrap_req_chk:
    ldrb    r1, [r11, #0]
    cmp     r1, r9
    bne     .Lrap_req_nxt
    push    {r0, r10, r12}
    add     r0, r4, #NODE_OFF_PRV_KEY
    mov     r1, r11
    add     r2, sp, #12
    bl      mc_ed25519_key_exchange
    cmp     r0, #0
    beq     1f
    add     r0, sp, #12
    add     r1, sp, #(12 + 32)
    add     r2, r5, #(PKT_OFF_PAYLOAD + 2)
    subs    r3, r8, #2
    bl      mc_mac_then_decrypt
1:  mov     r1, r0
    pop     {r0, r10, r12}
    cmp     r1, #5
    bge     .Lrap_req_dec
.Lrap_req_nxt:
    adds    r0, r0, #1
    b       .Lrap_req_lp

.Lrap_req_dec:
    mov     r8, r1                  /* dec_len */
    add     r9, sp, #32             /* plain_buf: [ts4, req_type, ...] */
    add     r10, sp, #216           /* reply_buf */
    movs    r0, #0
1:  str     r0, [r10, r0]; adds r0, r0, #4; cmp r0, #64; blo 1b
    /* Echo sender_ts[0..4] (or server rtc_sec for GET_STATUS? repeater.rs echoes sender_ts on telem/mcrs & stats!) */
    ldrb    r0, [r9, #0]; strb r0, [r10, #0]
    ldrb    r0, [r9, #1]; strb r0, [r10, #1]
    ldrb    r0, [r9, #2]; strb r0, [r10, #2]
    ldrb    r0, [r9, #3]; strb r0, [r10, #3]

    ldrb    r0, [r9, #4]            /* req_type */
    cmp     r0, #REQ_TYPE_GET_STATUS
    beq     .Lrap_rq_status
    cmp     r0, #REQ_TYPE_GET_TELEMETRY
    beq     .Lrap_rq_telem
    cmp     r0, #MCRS_OPCODE
    beq     .Lrap_rq_mcrs
    b       .Lrap_ret0

.Lrap_rq_status:
    /* 4B tag + 52B RepeaterStats = 56B */
    ldrh    r0, [r4, #NODE_OFF_BATT_MV]; strh r0, [r10, #4]
    movw    r0, #0xFF90;                 strh r0, [r10, #8]   /* noise_floor -112 */
    movw    r0, #0xFFAA;                 strh r0, [r10, #10]  /* last_rssi -86 */
    ldr     r0, [r4, #NODE_OFF_RX_COUNT]; str r0, [r10, #12]
    ldr     r0, [r4, #NODE_OFF_TX_COUNT]; str r0, [r10, #16]
    ldr     r0, [r4, #NODE_OFF_UPTIME_MS]
    movw    r1, #1000; udiv r0, r0, r1;  str r0, [r10, #24]
    ldr     r0, [r4, #NODE_OFF_TX_COUNT]; str r0, [r10, #28]
    ldr     r0, [r4, #NODE_OFF_RX_COUNT]; str r0, [r10, #36]
    ldr     r0, [r4, #NODE_OFF_DUP_COUNT]; strh r0, [r10, #46]
    ldr     r0, [r4, #NODE_OFF_ERR_COUNT]; str r0, [r10, #52]
    movs    r3, #56
    b       .Lrap_rq_send

.Lrap_rq_telem:
    movs    r0, #1;   strb r0, [r10, #4]
    movs    r0, #116; strb r0, [r10, #5]
    ldrh    r0, [r4, #NODE_OFF_BATT_MV]
    adds    r0, r0, #5; movs r1, #10; udiv r0, r0, r1
    lsrs    r1, r0, #8; strb r1, [r10, #6]
    strb    r0, [r10, #7]
    movs    r3, #8
    b       .Lrap_rq_send

.Lrap_rq_mcrs:
    ldr     r12, =mc_mcrs_handle_cmd
    cmp     r12, #0
    beq     .Lrap_ret0
    sub     sp, sp, #8
    movs    r0, #120; str r0, [sp, #0]
    mov     r0, r4
    adds    r1, r9, #4
    subs    r2, r8, #4
    adds    r3, r10, #4
    blx     r12
    add     sp, sp, #8
    cmp     r0, #0
    beq     .Lrap_ret0
    adds    r3, r0, #4

.Lrap_rq_send:
    movs    r0, #0
    str     r0, [r6, #0]; str r0, [r6, #4]; str r0, [r6, #8]
    /* If incoming REQ was flood, return MC_PT_PATH + embedded MC_PT_RESPONSE so path discovery works! */
    ldrb    r0, [r5, #PKT_OFF_HEADER]
    and     r0, r0, #MC_PH_ROUTE_MASK
    cmp     r0, #1
    bhi     .Lrap_rq_direct_resp
    ldrb    r0, [r5, #PKT_OFF_PATH_LEN]
    lsrs    r1, r0, #6
    cmp     r1, #3
    beq     .Lrap_rq_direct_resp
    adds    r1, r1, #1
    and     r2, r0, #MC_PATH_HASH_COUNT_MASK
    mul     r1, r1, r2              /* path_bytes */
    adds    r2, r1, r3
    adds    r2, r2, #2
    cmp     r2, #158
    bhi     .Lrap_rq_direct_resp

    /* Build [path_len, path[0..r1], MC_PT_RESPONSE, reply[0..r3]] in plain_buf (sp+32) */
    add     r9, sp, #32
    strb    r0, [r9, #0]
    movs    r0, #0
1:  cmp     r0, r1; bhs 2f
    add     r2, r5, #PKT_OFF_PATH; ldrb r2, [r2, r0]
    adds    r12, r0, #1; strb r2, [r9, r12]
    adds    r0, r0, #1; b 1b
2:  adds    r12, r1, #1
    movs    r0, #MC_PT_RESPONSE
    strb    r0, [r9, r12]
    adds    r12, r12, #1
    movs    r0, #0
3:  cmp     r0, r3; bhs 4f
    ldrb    r2, [r10, r0]; adds r8, r12, r0; strb r2, [r9, r8]
    adds    r0, r0, #1; b 3b
4:  adds    r3, r12, r3
    mov     r0, sp
    add     r1, r6, #(PKT_OFF_PAYLOAD + 2)
    mov     r2, r9
    bl      mc_encrypt_then_mac
    adds    r0, r0, #2
    strh    r0, [r6, #PKT_OFF_PAYLOAD_LEN]
    movs    r0, #((MC_PT_PATH << 2) | MC_ROUTE_FLOOD)
    strb    r0, [r6, #PKT_OFF_HEADER]
    ldrb    r0, [r11, #0]; strb r0, [r6, #(PKT_OFF_PAYLOAD + 0)]
    ldrb    r0, [r4, #NODE_OFF_PUB_KEY]; strb r0, [r6, #(PKT_OFF_PAYLOAD + 1)]
    b       .Lrap_ret1

.Lrap_rq_direct_resp:
    mov     r0, sp
    add     r1, r6, #(PKT_OFF_PAYLOAD + 2)
    mov     r2, r10
    bl      mc_encrypt_then_mac
    adds    r0, r0, #2
    strh    r0, [r6, #PKT_OFF_PAYLOAD_LEN]
    movs    r0, #((MC_PT_RESPONSE << 2) | MC_ROUTE_FLOOD)
    strb    r0, [r6, #PKT_OFF_HEADER]
    ldrb    r0, [r11, #0]; strb r0, [r6, #(PKT_OFF_PAYLOAD + 0)]
    ldrb    r0, [r4, #NODE_OFF_PUB_KEY]; strb r0, [r6, #(PKT_OFF_PAYLOAD + 1)]
    b       .Lrap_ret1

.Lrap_ret0:
    movs    r0, #0
    add     sp, sp, #380
    pop     {r4-r11, pc}
    .size mc_repeater_rx_admin_pkt, . - mc_repeater_rx_admin_pkt
    .ltorg
