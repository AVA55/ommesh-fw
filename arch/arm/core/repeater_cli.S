/* ============================================================================
 * MeshCore Pure ARM Thumb-2 — Repeater Text CLI Parser & Command Handler
 * ============================================================================ */
    .syntax unified
    .thumb
    .include "meshcore_consts.inc"

    .weak mc_v119_cli_ext
    .weak mc_mcrs_format_cli
    .weak mc_v119_pw_conflict
    .weak mc_timeserve_cli
    .weak hal_sensors_format_scan
    .weak hal_sensors_format_readings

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
    .global g_rptr_af_set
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
    .global g_rptr_hash_dirty
g_rptr_hash_dirty:  .byte 0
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
    /* Optional "XX|" companion radio CLI tag (repeater.rs): strip & echo back */
    push    {r4-r7, lr}             /* 20 bytes -> resp_cap at [sp, #20] */
    sub     sp, sp, #12             /* +12 = 32B (8B aligned); resp_cap at [sp, #32] */
    mov     r4, r0                  /* node */
    mov     r5, r1                  /* cmd */
    mov     r6, r2                  /* cmd_len */
    mov     r7, r3                  /* resp */
    ldr     r12, [sp, #32]          /* cap */
1:  cmp     r6, #0
    beq     2f
    ldrb    r0, [r5]
    cmp     r0, #' '
    bne     2f
    adds    r5, r5, #1
    subs    r6, r6, #1
    b       1b
2:  cmp     r6, #5
    blo     .Lcli_notag
    ldrb    r0, [r5, #2]
    cmp     r0, #'|'
    bne     .Lcli_notag
    cmp     r12, #3
    blo     .Lcli_notag
    ldrb    r0, [r5, #0]; strb r0, [r7, #0]
    ldrb    r0, [r5, #1]; strb r0, [r7, #1]
    movs    r0, #'|';     strb r0, [r7, #2]
    subs    r12, r12, #3
    str     r12, [sp, #0]
    mov     r0, r4
    adds    r1, r5, #3
    subs    r2, r6, #3
    adds    r3, r7, #3
    bl      _mc_repeater_cli_inner
    cmp     r0, #0
    it      ne
    addne   r0, r0, #3
    add     sp, sp, #12
    pop     {r4-r7, pc}
.Lcli_notag:
    str     r12, [sp, #0]
    mov     r0, r4
    mov     r1, r5
    mov     r2, r6
    mov     r3, r7
    bl      _mc_repeater_cli_inner
    add     sp, sp, #12
    pop     {r4-r7, pc}
    .size mc_repeater_cli, . - mc_repeater_cli

    .type _mc_repeater_cli_inner, %function
    .thumb_func
_mc_repeater_cli_inner:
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
    ldrh    r0, [r4, #NODE_OFF_FLAGS]
    orr     r0, r0, #0x0800         /* persist clock to flash */
    strh    r0, [r4, #NODE_OFF_FLAGS]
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

    /* 12. "reboot" / "clkreboot" */
.Lchk_reboot:
    mov     r0, r5
    mov     r1, r6
    ldr     r2, =.Ls_cmd_reboot
    bl      _cli_eq
    cbz     r0, .Lchk_clkreboot
    /* Set pending reboot flag (bit 9 in node->flags) */
    ldrh    r0, [r4, #NODE_OFF_FLAGS]
    orr     r0, r0, #0x0200
    strh    r0, [r4, #NODE_OFF_FLAGS]
    ldr     r0, =.Ls_rebooting
    bl      _cli_puts
    b       .Lcli_done

.Lchk_clkreboot:
    mov     r0, r5
    mov     r1, r6
    ldr     r2, =.Ls_cmd_clkreboot
    bl      _cli_eq
    cbz     r0, .Lchk_mcrs
    ldr     r0, =1715806200         /* DEFAULT_EPOCH (15 May 2024) */
    str     r0, [r4, #NODE_OFF_RTC_SEC]
    ldr     r12, =mc_timesync_note_set
    cmp     r12, #0
    beq     1f
    mov     r0, r4
    movs    r1, #TIME_CLOCK_UNKNOWN
    blx     r12
1:  ldrh    r0, [r4, #NODE_OFF_FLAGS]
    orr     r0, r0, #0x0A00         /* reboot (0x0200) + persist clock (0x0800) */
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
    ldr     r12, =mc_mcrs_format_cli
    cmp     r12, #0
    beq     1f
    mov     r0, r4
    add     r1, r8, r9
    subs    r2, r10, r9
    blx     r12
    cbz     r0, 1f
    add     r9, r9, r0
    b       .Lcli_done
1:  ldr     r0, =.Ls_mcrs_resp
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
    /* v1.19 (#4014): guest password must differ from admin and ro passwords */
    ldr     r12, =mc_v119_pw_conflict
    cmp     r12, #0
    beq     .Lsg_no_chk
    push    {r1, r2}
    mov     r0, r4
    movs    r3, #1
    blx     r12
    pop     {r1, r2}
    cmp     r0, #0
    beq     .Lsg_no_chk
    ldr     r0, =.Ls_err_gpass_dup
    bl      _cli_puts
    b       .Lcli_done
.Lsg_no_chk:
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
    cbz     r0, .Lchk_get_phm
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

    /* 22b. "get path.hash.mode" / "set path.hash.mode <0|1|2>" */
.Lchk_get_phm:
    mov     r0, r5
    mov     r1, r6
    ldr     r2, =.Ls_cmd_get_phm
    bl      _cli_eq
    cbz     r0, .Lchk_set_phm
    ldr     r0, =.Ls_gt
    bl      _cli_puts
    ldrh    r0, [r4, #NODE_OFF_FLAGS]
    ubfx    r0, r0, #NODE_FLAG_HASH_MODE_SHIFT, #2
    bl      _cli_put_u32
    b       .Lcli_done

.Lchk_set_phm:
    mov     r0, r5
    mov     r1, r6
    ldr     r2, =.Ls_cmd_set_phm
    bl      _cli_starts
    cbz     r0, .Lchk_get_dc
    add     r1, r5, r0
    sub     r2, r6, r0
    mov     r0, r1
    mov     r1, r2
    bl      _cli_parse_i32
    cbz     r1, .Lphm_err
    cmp     r0, #0
    blt     .Lphm_err
    cmp     r0, #2
    bgt     .Lphm_err
    ldrh    r1, [r4, #NODE_OFF_FLAGS]
    bic     r1, r1, #NODE_FLAG_HASH_MODE_MASK
    lsls    r0, r0, #NODE_FLAG_HASH_MODE_SHIFT
    orr     r1, r1, r0
    strh    r1, [r4, #NODE_OFF_FLAGS]
    ldr     r1, =g_rptr_hash_dirty
    movs    r0, #1
    strb    r0, [r1]
    ldr     r0, =.Ls_ok
    bl      _cli_puts
    b       .Lcli_done
.Lphm_err:
    ldr     r0, =.Ls_err_phm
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
    /* Gateway TimeServe CLI ("time beacon", "get/set time.{serve,beacon,server}") */
    ldr     r12, =mc_timeserve_cli
    cmp     r12, #0
    beq     1f
    sub     sp, sp, #8
    str     r10, [sp, #0]
    mov     r0, r4
    mov     r1, r5
    mov     r2, r6
    mov     r3, r8
    blx     r12
    add     sp, sp, #8
    cmp     r0, #0
    beq     1f
    mov     r9, r0
    b       .Lcli_done
1:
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
    ldrh    r0, [r4, #NODE_OFF_FLAGS]
    orr     r0, r0, #0x0800         /* persist clock to flash */
    strh    r0, [r4, #NODE_OFF_FLAGS]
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
    cbz     r0, .Lchk_sensor_scan
    add     r1, r5, r0
    sub     r2, r6, r0
    cmp     r2, #0
    beq     .Lcli_unknown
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

    /* 25. "sensor scan" */
.Lchk_sensor_scan:
    mov     r0, r5; mov r1, r6; ldr r2, =.Ls_cmd_sscan; bl _cli_eq
    cbz     r0, .Lchk_sensors
    ldr     r0, =.Ls_gt; bl _cli_puts
    ldr     r12, =hal_sensors_format_scan
    cmp     r12, #0
    beq     1f
    add     r0, r8, r9
    subs    r1, r10, r9
    blx     r12
    cbz     r0, 1f
    add     r9, r9, r0
    b       .Lcli_done
1:  ldr     r0, =.Ls_no_i2c; bl _cli_puts
    b       .Lcli_done

    /* 26. "sensors" / "sensor list" / "telemetry" */
.Lchk_sensors:
    mov     r0, r5; mov r1, r6; ldr r2, =.Ls_cmd_sensors; bl _cli_eq; cbnz r0, 1f
    mov     r0, r5; mov r1, r6; ldr r2, =.Ls_cmd_slist;   bl _cli_eq; cbnz r0, 1f
    mov     r0, r5; mov r1, r6; ldr r2, =.Ls_cmd_telem;   bl _cli_eq; cmp  r0, #0; beq .Lcli_unknown
1:  ldr     r0, =.Ls_gt; bl _cli_puts
    ldr     r12, =hal_sensors_format_readings
    cmp     r12, #0
    beq     2f
    mov     r0, r4
    add     r1, r8, r9
    subs    r2, r10, r9
    blx     r12
    cbz     r0, 2f
    add     r9, r9, r0
    b       .Lcli_done
2:  ldr     r0, =.Ls_batt_pfx; bl _cli_puts
    ldrh    r0, [r4, #NODE_OFF_BATT_MV]; bl _cli_put_u32
    ldr     r0, =.Ls_mv_sfx; bl _cli_puts
    b       .Lcli_done

.Lcli_unknown:
    ldr     r12, =mc_v119_cli_ext
    cmp     r12, #0
    beq     1f
    sub     sp, sp, #8
    str     r10, [sp, #0]
    mov     r0, r4
    mov     r1, r5
    mov     r2, r6
    mov     r3, r8
    blx     r12
    add     sp, sp, #8
    cmp     r0, #0
    beq     1f
    mov     r9, r0
    b       .Lcli_done
1:  ldr     r0, =.Ls_unknown
    bl      _cli_puts

.Lcli_done:
    mov     r0, r9
    pop     {r4-r10, pc}
    .size _mc_repeater_cli_inner, . - _mc_repeater_cli_inner

    .section .rodata
.Ls_cmd_ver:        .asciz "ver"
.Ls_ver_resp:       .asciz "ommesh-fw 1-rs"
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
.Ls_cmd_sscan:      .asciz "sensor scan"
.Ls_cmd_sensors:    .asciz "sensors"
.Ls_cmd_slist:      .asciz "sensor list"
.Ls_cmd_telem:      .asciz "telemetry"
.Ls_no_i2c:         .asciz "no i2c sensors"
.Ls_batt_pfx:       .asciz "batt="
.Ls_mv_sfx:         .asciz "mV"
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
.Ls_cmd_clkreboot:  .asciz "clkreboot"
.Ls_cmd_mcrs:       .asciz "mcrs"
.Ls_mcrs_resp:      .asciz "> MCRS v3 (ommesh-fw 1 local, promicro/repeater, caps 0x3ffff)"
.Ls_cmd_fw:         .asciz "fw"
.Ls_fw_resp:        .asciz "> ommesh-fw 1 (no pending update)"
.Ls_cmd_get_guest:  .asciz "get guest.password"
.Ls_cmd_set_guest_bare: .asciz "set guest.password"
.Ls_cmd_set_guest:  .asciz "set guest.password "
.Ls_err_gpass_dup:  .asciz "Error, must differ from admin and ro passwords"
.Ls_cmd_get_owner:  .asciz "get owner.info"
.Ls_cmd_set_owner_bare: .asciz "set owner.info"
.Ls_cmd_set_owner:  .asciz "set owner.info "
.Ls_cmd_get_seen:   .asciz "get seen.size"
.Ls_cmd_set_seen:   .asciz "set seen.size "
.Ls_seen_ok:        .asciz "OK - seen table size "
.Ls_seen_err:       .asciz "Error: range is 160-512"
.Ls_cmd_get_fttl:   .asciz "get flood.ttl"
.Ls_cmd_set_fttl:   .asciz "set flood.ttl "
.Ls_cmd_get_phm:    .asciz "get path.hash.mode"
.Ls_cmd_set_phm:    .asciz "set path.hash.mode "
.Ls_err_phm:        .asciz "Error, must be 0,1, or 2"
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


    .weak mc_timesync_note_set
    .weak mc_timesync_build_req
    .weak mc_timesync_get_mode
    .weak mc_timesync_set_mode
    .weak mc_timesync_get_clock_state
    .weak mc_timesync_set_key
