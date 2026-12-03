/* ============================================================================
 * MeshCore Pure Assembly (RV32IMAC) — Repeater Text CLI Engine
 * Implements:
 *   mc_repeater_cli(NodeState *node, const u8 *cmd, u32 cmd_len,
 *                   u8 *resp, u32 resp_cap) -> u32 resp_len
 * Commands:
 *   ver, get name, set name <name>, get radio, set tx <dbm>, get tx,
 *   get freq, clock, stats, neighbors, advert, get prv.key, get public.key,
 *   reboot
 * ============================================================================ */

.include "meshcore_consts.inc"

.equ NODE_FLAG_ADVERT_PENDING,  0x0100
.equ NODE_FLAG_REBOOT_PENDING,  0x0200
.equ NODE_FLAG_RADIO_DIRTY,     0x0400
.equ NODE_FLAG_ADVERT_FLOOD,    0x0800

.section .rodata.repeater_cli, "a", @progbits
.Lstr_ver:          .asciz "v1.18.0-asm"
.Lstr_ok:           .asciz "OK"
.Lstr_ok_advert:    .asciz "OK - Advert sent"
.Lstr_ok_reboot:    .asciz "OK - rebooting"
.Lstr_err_range:    .asciz "Err - out of range"
.Lstr_err_param:    .asciz "Err - bad params"
.Lstr_unknown:      .asciz "Unknown command"
.Lstr_prompt:       .asciz "> "
.Lstr_none:         .asciz "none"
.Lstr_utc:          .asciz " UTC"
.Lstr_stats_rx:     .asciz "rx="
.Lstr_stats_tx:     .asciz " tx="
.Lstr_stats_fwd:    .asciz " fwd="
.Lstr_stats_dup:    .asciz " dup="
.Lstr_stats_err:    .asciz " err="

.Lcmd_ver:          .asciz "ver"
.Lcmd_get_name:     .asciz "get name"
.Lcmd_set_name:     .asciz "set name "
.Lcmd_get_radio:    .asciz "get radio"
.Lcmd_set_tx:       .asciz "set tx "
.Lcmd_get_tx:       .asciz "get tx"
.Lcmd_get_freq:     .asciz "get freq"
.Lcmd_clock:        .asciz "clock"
.Lcmd_stats:        .asciz "stats"
.Lcmd_neighbors:    .asciz "neighbors"
.Lcmd_advert:       .asciz "advert"
.Lcmd_get_prv:      .asciz "get prv.key"
.Lcmd_get_pub:      .asciz "get public.key"
.Lcmd_reboot:       .asciz "reboot"
.Lhex_digits:       .ascii "0123456789ABCDEF"

/* ----------------------------------------------------------------------------
 * Internal helpers using output cursor in (s3=resp, s4=resp_len, s5=resp_cap)
 * ---------------------------------------------------------------------------- */
.section .text.mc_repeater_cli, "ax", @progbits
.balign 4

/* Append single char in a0 to (s3, s4, s5) */
.Lcli_putc:
    bgeu    s4, s5, .Lcli_putc_done
    add     t0, s3, s4
    sb      a0, 0(t0)
    addi    s4, s4, 1
.Lcli_putc_done:
    ret

/* Append NUL-terminated string in a0 to (s3, s4, s5) */
.Lcli_puts:
    mv      t1, a0
.Lcli_puts_loop:
    lbu     t2, 0(t1)
    beqz    t2, .Lcli_puts_done
    bgeu    s4, s5, .Lcli_puts_done
    add     t0, s3, s4
    sb      t2, 0(t0)
    addi    s4, s4, 1
    addi    t1, t1, 1
    j       .Lcli_puts_loop
.Lcli_puts_done:
    ret

/* Append unsigned decimal u32 in a0 */
.Lcli_put_u32:
    addi    sp, sp, -32
    sw      ra, 28(sp)
    mv      t0, a0
    li      t1, 0                       /* digit count */
    li      t2, 10
    bnez    t0, .Lu32_div
    li      t3, '0'
    sb      t3, 0(sp)
    li      t1, 1
    j       .Lu32_emit
.Lu32_div:
    beqz    t0, .Lu32_emit
    remu    t3, t0, t2
    divu    t0, t0, t2
    addi    t3, t3, '0'
    add     t4, sp, t1
    sb      t3, 0(t4)
    addi    t1, t1, 1
    j       .Lu32_div
.Lu32_emit:
    addi    t1, t1, -1
    add     t4, sp, t1
    lbu     a0, 0(t4)
    call    .Lcli_putc
    bnez    t1, .Lu32_emit
    lw      ra, 28(sp)
    addi    sp, sp, 32
    ret

/* Append 2-digit zero-padded u32 (0..99) in a0 */
.Lcli_put_u2:
    addi    sp, sp, -16
    sw      ra, 12(sp)
    sw      s6, 8(sp)
    li      t0, 10
    divu    t1, a0, t0
    remu    s6, a0, t0
    addi    a0, t1, '0'
    call    .Lcli_putc
    addi    a0, s6, '0'
    call    .Lcli_putc
    lw      ra, 12(sp)
    lw      s6, 8(sp)
    addi    sp, sp, 16
    ret

/* Append signed i32 in a0 */
.Lcli_put_i32:
    addi    sp, sp, -16
    sw      ra, 12(sp)
    sw      s6, 8(sp)
    mv      s6, a0
    bgez    s6, .Li32_pos
    li      a0, '-'
    call    .Lcli_putc
    neg     s6, s6
.Li32_pos:
    mv      a0, s6
    call    .Lcli_put_u32
    lw      ra, 12(sp)
    lw      s6, 8(sp)
    addi    sp, sp, 16
    ret

/* Append fixed-point value with 3 decimal places (val_milli = val * 1000)
 * Trims trailing fractional zeros (e.g. 869618 -> 869.618, 62500 -> 62.5) */
.Lcli_put_fixed3:
    addi    sp, sp, -32
    sw      ra, 28(sp)
    sw      s6, 24(sp)
    li      t0, 1000
    divu    t1, a0, t0                  /* whole */
    remu    s6, a0, t0                  /* frac (0..999) */
    mv      a0, t1
    call    .Lcli_put_u32
    beqz    s6, .Lfix3_done

    li      a0, '.'
    call    .Lcli_putc
    /* Compute 3 digits d0, d1, d2 */
    li      t0, 100
    divu    t1, s6, t0                  /* d0 */
    remu    t2, s6, t0
    li      t0, 10
    divu    t3, t2, t0                  /* d1 */
    remu    t4, t2, t0                  /* d2 */
    sb      t1, 0(sp)
    sb      t3, 1(sp)
    sb      t4, 2(sp)

    /* Determine count = 3, trim trailing zeros */
    li      s6, 3
    bnez    t4, .Lfix3_emit
    li      s6, 2
    bnez    t3, .Lfix3_emit
    li      s6, 1
.Lfix3_emit:
    li      t5, 0
.Lfix3_loop:
    add     t0, sp, t5
    lbu     a0, 0(t0)
    addi    a0, a0, '0'
    sw      t5, 16(sp)
    call    .Lcli_putc
    lw      t5, 16(sp)
    addi    t5, t5, 1
    bltu    t5, s6, .Lfix3_loop

.Lfix3_done:
    lw      ra, 28(sp)
    lw      s6, 24(sp)
    addi    sp, sp, 32
    ret

/* Append uppercase hex for bytes (a0 = ptr, a1 = byte_count) */
.Lcli_put_hex:
    addi    sp, sp, -32
    sw      ra, 28(sp)
    sw      s6, 24(sp)
    sw      s7, 20(sp)
    sw      s8, 16(sp)
    mv      s6, a0
    mv      s7, a1
    la      s8, .Lhex_digits
.Lhex_loop:
    beqz    s7, .Lhex_done
    lbu     t0, 0(s6)
    srli    t1, t0, 4
    add     t1, s8, t1
    lbu     a0, 0(t1)
    call    .Lcli_putc
    lbu     t0, 0(s6)
    andi    t1, t0, 0x0F
    add     t1, s8, t1
    lbu     a0, 0(t1)
    call    .Lcli_putc
    addi    s6, s6, 1
    addi    s7, s7, -1
    j       .Lhex_loop
.Lhex_done:
    lw      ra, 28(sp)
    lw      s6, 24(sp)
    lw      s7, 20(sp)
    lw      s8, 16(sp)
    addi    sp, sp, 32
    ret

/* Exact match: (s1=cmd, s2=cmd_len) == NUL-terminated string a0 -> a0 = 1/0 */
.Lcli_eq:
    mv      t0, s1
    mv      t1, a0
    li      t2, 0
.Leq_loop:
    lbu     t3, 0(t1)
    beqz    t3, .Leq_end
    bgeu    t2, s2, .Leq_no
    lbu     t4, 0(t0)
    bne     t4, t3, .Leq_no
    addi    t0, t0, 1
    addi    t1, t1, 1
    addi    t2, t2, 1
    j       .Leq_loop
.Leq_end:
    beq     t2, s2, .Leq_yes
.Leq_no:
    li      a0, 0
    ret
.Leq_yes:
    li      a0, 1
    ret

/* Prefix match: (s1=cmd, s2=cmd_len) starts with NUL-terminated string a0.
 * Returns a0 = 1 (match) or 0; on match, a1 = arg_ptr, a2 = arg_len. */
.Lcli_prefix:
    mv      t0, s1
    mv      t1, a0
    li      t2, 0
.Lpfx_loop:
    lbu     t3, 0(t1)
    beqz    t3, .Lpfx_yes
    bgeu    t2, s2, .Lpfx_no
    lbu     t4, 0(t0)
    bne     t4, t3, .Lpfx_no
    addi    t0, t0, 1
    addi    t1, t1, 1
    addi    t2, t2, 1
    j       .Lpfx_loop
.Lpfx_yes:
    li      a0, 1
    mv      a1, t0
    sub     a2, s2, t2
    ret
.Lpfx_no:
    li      a0, 0
    ret

/* ----------------------------------------------------------------------------
 * u32 mc_repeater_cli(NodeState *node, const u8 *cmd, u32 cmd_len,
 *                     u8 *resp, u32 resp_cap)
 *   a0 = node, a1 = cmd, a2 = cmd_len, a3 = resp, a4 = resp_cap
 * ---------------------------------------------------------------------------- */
.globl mc_repeater_cli
.type mc_repeater_cli, @function
mc_repeater_cli:
    addi    sp, sp, -48
    sw      ra, 44(sp)
    sw      s0, 40(sp)
    sw      s1, 36(sp)
    sw      s2, 32(sp)
    sw      s3, 28(sp)
    sw      s4, 24(sp)
    sw      s5, 20(sp)
    sw      s6, 16(sp)
    sw      s7, 12(sp)

    mv      s0, a0                      /* s0 = node */
    mv      s1, a1                      /* s1 = cmd */
    mv      s2, a2                      /* s2 = cmd_len */
    mv      s3, a3                      /* s3 = resp */
    li      s4, 0                       /* s4 = resp_len */
    mv      s5, a4                      /* s5 = resp_cap */

    beqz    s0, .Lcli_ret
    beqz    s1, .Lcli_ret
    beqz    s3, .Lcli_ret

    /* Trim leading spaces/tabs */
.Ltrim_lead:
    beqz    s2, .Ltrim_done
    lbu     t0, 0(s1)
    li      t1, ' '
    beq     t0, t1, .Ltrim_lead_adv
    li      t1, '\t'
    bne     t0, t1, .Ltrim_trail
.Ltrim_lead_adv:
    addi    s1, s1, 1
    addi    s2, s2, -1
    j       .Ltrim_lead

    /* Trim trailing CR/LF/space/tab/NUL */
.Ltrim_trail:
    beqz    s2, .Ltrim_done
    add     t0, s1, s2
    lbu     t1, -1(t0)
    beqz    t1, .Ltrim_trail_dec
    li      t2, '\r'
    beq     t1, t2, .Ltrim_trail_dec
    li      t2, '\n'
    beq     t1, t2, .Ltrim_trail_dec
    li      t2, ' '
    beq     t1, t2, .Ltrim_trail_dec
    li      t2, '\t'
    bne     t1, t2, .Ltrim_done
.Ltrim_trail_dec:
    addi    s2, s2, -1
    j       .Ltrim_trail

.Ltrim_done:
    beqz    s2, .Lcli_ret

    /* 1. "ver" */
    la      a0, .Lcmd_ver
    call    .Lcli_eq
    beqz    a0, .Lchk_get_name
    la      a0, .Lstr_ver
    call    .Lcli_puts
    j       .Lcli_ret

    /* 2. "get name" */
.Lchk_get_name:
    la      a0, .Lcmd_get_name
    call    .Lcli_eq
    beqz    a0, .Lchk_set_name
    la      a0, .Lstr_prompt
    call    .Lcli_puts
    addi    a0, s0, NODE_OFF_NAME
    call    .Lcli_puts
    j       .Lcli_ret

    /* 3. "set name <name>" */
.Lchk_set_name:
    la      a0, .Lcmd_set_name
    call    .Lcli_prefix
    beqz    a0, .Lchk_get_radio
    beqz    a2, .Lcli_bad_param
    /* Copy up to 31 bytes into node->node_name, NUL-terminated */
    li      t0, 31
    bleu    a2, t0, .Lsn_len_ok
    mv      a2, t0
.Lsn_len_ok:
    addi    t1, s0, NODE_OFF_NAME
    mv      t2, a1
    mv      t3, a2
.Lsn_copy:
    beqz    t3, .Lsn_term
    lbu     t4, 0(t2)
    sb      t4, 0(t1)
    addi    t1, t1, 1
    addi    t2, t2, 1
    addi    t3, t3, -1
    j       .Lsn_copy
.Lsn_term:
    sb      zero, 0(t1)
    la      a0, .Lstr_ok
    call    .Lcli_puts
    j       .Lcli_ret

    /* 4. "get radio" -> "> <freq_mhz>,<bw_khz>,<sf>,<cr>" */
.Lchk_get_radio:
    la      a0, .Lcmd_get_radio
    call    .Lcli_eq
    beqz    a0, .Lchk_set_tx
    la      a0, .Lstr_prompt
    call    .Lcli_puts
    /* freq_khz = freq_hz / 1000 -> print fixed3 (= MHz) */
    lw      a0, (NODE_OFF_RADIO + RCFG_OFF_FREQ_HZ)(s0)
    li      t0, 1000
    divu    a0, a0, t0
    call    .Lcli_put_fixed3
    li      a0, ','
    call    .Lcli_putc
    /* bw_hz -> print fixed3 (= kHz) */
    lw      a0, (NODE_OFF_RADIO + RCFG_OFF_BW_HZ)(s0)
    call    .Lcli_put_fixed3
    li      a0, ','
    call    .Lcli_putc
    lbu     a0, (NODE_OFF_RADIO + RCFG_OFF_SF)(s0)
    call    .Lcli_put_u32
    li      a0, ','
    call    .Lcli_putc
    lbu     a0, (NODE_OFF_RADIO + RCFG_OFF_CR)(s0)
    call    .Lcli_put_u32
    j       .Lcli_ret

    /* 5. "set tx <dbm>" */
.Lchk_set_tx:
    la      a0, .Lcmd_set_tx
    call    .Lcli_prefix
    beqz    a0, .Lchk_get_tx
    beqz    a2, .Lcli_bad_param
    /* Parse signed decimal integer */
    li      t0, 0                       /* neg = 0 */
    lbu     t1, 0(a1)
    li      t2, '-'
    bne     t1, t2, .Lstx_plus
    li      t0, 1
    addi    a1, a1, 1
    addi    a2, a2, -1
    j       .Lstx_digits
.Lstx_plus:
    li      t2, '+'
    bne     t1, t2, .Lstx_digits
    addi    a1, a1, 1
    addi    a2, a2, -1
.Lstx_digits:
    beqz    a2, .Lcli_bad_param
    li      t3, 0                       /* val */
    li      t4, 0                       /* saw_digit */
    li      t5, 10
.Lstx_loop:
    beqz    a2, .Lstx_end
    lbu     t1, 0(a1)
    addi    t6, t1, -'0'
    bgeu    t6, t5, .Lcli_bad_param
    mul     t3, t3, t5
    add     t3, t3, t6
    li      t4, 1
    addi    a1, a1, 1
    addi    a2, a2, -1
    j       .Lstx_loop
.Lstx_end:
    beqz    t4, .Lcli_bad_param
    beqz    t0, .Lstx_chk
    neg     t3, t3
.Lstx_chk:
    li      t0, -9
    blt     t3, t0, .Lcli_out_range
    li      t0, 22
    bgt     t3, t0, .Lcli_out_range
    sb      t3, (NODE_OFF_RADIO + RCFG_OFF_TX_POWER)(s0)
    /* Mark radio config dirty */
    lhu     t0, NODE_OFF_FLAGS(s0)
    ori     t0, t0, NODE_FLAG_RADIO_DIRTY
    sh      t0, NODE_OFF_FLAGS(s0)
    la      a0, .Lstr_ok
    call    .Lcli_puts
    j       .Lcli_ret

    /* 5b. "get tx" */
.Lchk_get_tx:
    la      a0, .Lcmd_get_tx
    call    .Lcli_eq
    beqz    a0, .Lchk_get_freq
    la      a0, .Lstr_prompt
    call    .Lcli_puts
    lb      a0, (NODE_OFF_RADIO + RCFG_OFF_TX_POWER)(s0)
    call    .Lcli_put_i32
    j       .Lcli_ret

    /* 6. "get freq" */
.Lchk_get_freq:
    la      a0, .Lcmd_get_freq
    call    .Lcli_eq
    beqz    a0, .Lchk_clock
    la      a0, .Lstr_prompt
    call    .Lcli_puts
    lw      a0, (NODE_OFF_RADIO + RCFG_OFF_FREQ_HZ)(s0)
    li      t0, 1000
    divu    a0, a0, t0
    call    .Lcli_put_fixed3
    j       .Lcli_ret

    /* 7. "clock" -> "HH:MM - D/M/YYYY UTC" */
.Lchk_clock:
    la      a0, .Lcmd_clock
    call    .Lcli_eq
    beqz    a0, .Lchk_stats
    lw      t0, NODE_OFF_RTC_SEC(s0)
    li      t1, 86400
    divu    s6, t0, t1                  /* s6 = days since 1970-01-01 */
    remu    t2, t0, t1                  /* sec_of_day */
    li      t1, 3600
    divu    a0, t2, t1                  /* hour */
    remu    t2, t2, t1
    li      t1, 60
    divu    s7, t2, t1                  /* minute */

    call    .Lcli_put_u2                /* HH */
    li      a0, ':'
    call    .Lcli_putc
    mv      a0, s7
    call    .Lcli_put_u2                /* MM */
    li      a0, ' '
    call    .Lcli_putc
    li      a0, '-'
    call    .Lcli_putc
    li      a0, ' '
    call    .Lcli_putc

    /* Hinnant civil-from-days algorithm:
     *   z = days + 719468
     *   era = z / 146097; doe = z % 146097
     *   yoe = (doe - doe/1460 + doe/36524 - doe/146096) / 365
     *   y = yoe + era*400
     *   doy = doe - (365*yoe + yoe/4 - yoe/100)
     *   mp = (5*doy + 2) / 153
     *   d = doy - (153*mp + 2) / 5 + 1
     *   m = mp + (mp < 10 ? 3 : -9)
     *   if m <= 2: y++
     */
    li      t0, 719468
    add     t0, s6, t0                  /* z */
    li      t1, 146097
    divu    t2, t0, t1                  /* era */
    remu    t3, t0, t1                  /* doe */
    li      t4, 1460
    divu    t4, t3, t4                  /* doe/1460 */
    li      t5, 36524
    divu    t5, t3, t5                  /* doe/36524 */
    li      t6, 146096
    divu    t6, t3, t6                  /* doe/146096 */
    sub     t0, t3, t4
    add     t0, t0, t5
    sub     t0, t0, t6
    li      t1, 365
    divu    t0, t0, t1                  /* yoe */
    li      t1, 400
    mul     t2, t2, t1
    add     s6, t0, t2                  /* s6 = year */

    li      t1, 365
    mul     t4, t0, t1
    srli    t5, t0, 2                   /* yoe/4 */
    li      t1, 100
    divu    t6, t0, t1                  /* yoe/100 */
    add     t4, t4, t5
    sub     t4, t4, t6
    sub     t3, t3, t4                  /* doy */

    li      t1, 5
    mul     t4, t3, t1
    addi    t4, t4, 2
    li      t1, 153
    divu    t5, t4, t1                  /* mp */

    mul     t4, t5, t1
    addi    t4, t4, 2
    li      t1, 5
    divu    t4, t4, t1
    sub     a0, t3, t4
    addi    a0, a0, 1                   /* d */

    li      t1, 10
    bltu    t5, t1, .Lclk_m_lt10
    addi    s7, t5, -9
    j       .Lclk_m_done
.Lclk_m_lt10:
    addi    s7, t5, 3
.Lclk_m_done:
    li      t1, 2
    bgtu    s7, t1, .Lclk_y_ok
    addi    s6, s6, 1
.Lclk_y_ok:
    /* Emit D/M/YYYY UTC */
    call    .Lcli_put_u32
    li      a0, '/'
    call    .Lcli_putc
    mv      a0, s7
    call    .Lcli_put_u32
    li      a0, '/'
    call    .Lcli_putc
    mv      a0, s6
    call    .Lcli_put_u32
    la      a0, .Lstr_utc
    call    .Lcli_puts
    j       .Lcli_ret

    /* 8. "stats" */
.Lchk_stats:
    la      a0, .Lcmd_stats
    call    .Lcli_eq
    beqz    a0, .Lchk_neighbors
    la      a0, .Lstr_stats_rx
    call    .Lcli_puts
    lw      a0, NODE_OFF_RX_COUNT(s0)
    call    .Lcli_put_u32
    la      a0, .Lstr_stats_tx
    call    .Lcli_puts
    lw      a0, NODE_OFF_TX_COUNT(s0)
    call    .Lcli_put_u32
    la      a0, .Lstr_stats_fwd
    call    .Lcli_puts
    lw      a0, NODE_OFF_FWD_COUNT(s0)
    call    .Lcli_put_u32
    la      a0, .Lstr_stats_dup
    call    .Lcli_puts
    lw      a0, NODE_OFF_DUP_COUNT(s0)
    call    .Lcli_put_u32
    la      a0, .Lstr_stats_err
    call    .Lcli_puts
    lw      a0, NODE_OFF_ERR_COUNT(s0)
    call    .Lcli_put_u32
    j       .Lcli_ret

    /* 9. "neighbors" */
.Lchk_neighbors:
    la      a0, .Lcmd_neighbors
    call    .Lcli_eq
    beqz    a0, .Lchk_advert
    lw      s6, NODE_OFF_NEIGHBOR_COUNT(s0)
    li      t0, NEIGHBOR_MAX
    bleu    s6, t0, .Lnbr_cli_ok
    mv      s6, t0
.Lnbr_cli_ok:
    bnez    s6, .Lnbr_cli_list
    la      a0, .Lstr_none
    call    .Lcli_puts
    j       .Lcli_ret
.Lnbr_cli_list:
    addi    s7, s0, NODE_OFF_NEIGHBORS
.Lnbr_cli_loop:
    mv      a0, s7
    li      a1, 4                       /* 8 hex chars prefix */
    call    .Lcli_put_hex
    li      a0, ':'
    call    .Lcli_putc
    lb      a0, 36(s7)                  /* snr_x4 */
    call    .Lcli_put_i32
    li      a0, ':'
    call    .Lcli_putc
    lbu     a0, 38(s7)                  /* hops */
    call    .Lcli_put_u32
    addi    s7, s7, NEIGHBOR_STRIDE
    addi    s6, s6, -1
    beqz    s6, .Lcli_ret
    li      a0, '\n'
    call    .Lcli_putc
    j       .Lnbr_cli_loop

    /* 10. "advert" */
.Lchk_advert:
    la      a0, .Lcmd_advert
    call    .Lcli_eq
    beqz    a0, .Lchk_get_prv
    lhu     t0, NODE_OFF_FLAGS(s0)
    li      t1, (NODE_FLAG_ADVERT_PENDING | NODE_FLAG_ADVERT_FLOOD)
    or      t0, t0, t1
    sh      t0, NODE_OFF_FLAGS(s0)
    la      a0, .Lstr_ok_advert
    call    .Lcli_puts
    j       .Lcli_ret

    /* 11. "get prv.key" */
.Lchk_get_prv:
    la      a0, .Lcmd_get_prv
    call    .Lcli_eq
    beqz    a0, .Lchk_get_pub
    la      a0, .Lstr_prompt
    call    .Lcli_puts
    addi    a0, s0, NODE_OFF_PRV_KEY
    li      a1, MC_PRV_KEY_SIZE
    call    .Lcli_put_hex
    j       .Lcli_ret

    /* 11b. "get public.key" */
.Lchk_get_pub:
    la      a0, .Lcmd_get_pub
    call    .Lcli_eq
    beqz    a0, .Lchk_reboot
    la      a0, .Lstr_prompt
    call    .Lcli_puts
    addi    a0, s0, NODE_OFF_PUB_KEY
    li      a1, MC_PUB_KEY_SIZE
    call    .Lcli_put_hex
    j       .Lcli_ret

    /* 12. "reboot" */
.Lchk_reboot:
    la      a0, .Lcmd_reboot
    call    .Lcli_eq
    beqz    a0, .Lcli_unknown
    lhu     t0, NODE_OFF_FLAGS(s0)
    ori     t0, t0, NODE_FLAG_REBOOT_PENDING
    sh      t0, NODE_OFF_FLAGS(s0)
    la      a0, .Lstr_ok_reboot
    call    .Lcli_puts
    j       .Lcli_ret

.Lcli_out_range:
    la      a0, .Lstr_err_range
    call    .Lcli_puts
    j       .Lcli_ret

.Lcli_bad_param:
    la      a0, .Lstr_err_param
    call    .Lcli_puts
    j       .Lcli_ret

.Lcli_unknown:
    la      a0, .Lstr_unknown
    call    .Lcli_puts

.Lcli_ret:
    mv      a0, s4
    lw      ra, 44(sp)
    lw      s0, 40(sp)
    lw      s1, 36(sp)
    lw      s2, 32(sp)
    lw      s3, 28(sp)
    lw      s4, 24(sp)
    lw      s5, 20(sp)
    lw      s6, 16(sp)
    lw      s7, 12(sp)
    addi    sp, sp, 48
    ret
.size mc_repeater_cli, .-mc_repeater_cli
