/* ============================================================================
 * MeshCore Pure ARM Thumb-2 — Repeater Text CLI Parser & Command Handler
 * ============================================================================ */
    .syntax unified
    .thumb
    .include "meshcore_consts.inc"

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

    /* 7. "clock" */
.Lchk_clock:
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
    cbz     r0, .Lcli_unknown
    /* Set pending reboot flag (bit 9 in node->flags) */
    ldrh    r0, [r4, #NODE_OFF_FLAGS]
    orr     r0, r0, #0x0200
    strh    r0, [r4, #NODE_OFF_FLAGS]
    ldr     r0, =.Ls_rebooting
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
.Ls_cmd_stats:      .asciz "stats"
.Ls_cmd_neighbors:  .asciz "neighbors"
.Ls_cmd_advert:     .asciz "advert"
.Ls_cmd_get_prv:    .asciz "get prv.key"
.Ls_cmd_get_pub:    .asciz "get public.key"
.Ls_cmd_reboot:     .asciz "reboot"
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
