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

/* Phase 2 per-node config fields inside NodeState._pad (996..1015) */
.equ NODE_OFF_SEEN_SIZE,        1002    /* u16 (0 -> default 160; 160..512) */
.equ NODE_OFF_FLOOD_TTL,        1004    /* u8  (0=off, 5..60) */
.equ NODE_OFF_AIRTIME_FACTOR,   1005    /* u8  (0 -> default 1; 1..99) */

.section .bss.repeater_ext, "aw", @nobits
.align 2
.Lcli_owner_info:   .space 64
.globl g_rptr_screen_mode
g_rptr_screen_mode: .space 1
.globl g_rptr_screen_dirty
g_rptr_screen_dirty:.space 1
.align 2
.globl g_rptr_cli_sender_ts
g_rptr_cli_sender_ts: .space 4
.globl g_rptr_ts_tx_pkt
g_rptr_ts_tx_pkt:   .space PKT_STRUCT_SIZE
.globl g_rptr_ts_tx_ready
g_rptr_ts_tx_ready: .space 4
.globl g_rptr_admin_cnt
g_rptr_admin_cnt:   .space 4
.globl g_rptr_admin_acl
g_rptr_admin_acl:   .space (16 * 40)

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
.Lcmd_clock_sync:   .asciz "clock sync"
.Lcmd_time_sync:    .asciz "time sync"
.Lcmd_time_sp:      .asciz "time "
.Lcmd_get_tsync:    .asciz "get time.sync"
.Lcmd_set_tsync:    .asciz "set time.sync "
.Lcmd_get_tstat:    .asciz "get time.status"
.Lcmd_get_scr:      .asciz "get screen"
.Lcmd_set_scr:      .asciz "set screen "
.Lstr_scr_manual:   .asciz "manual"
.Lstr_clk_set_ok:   .asciz "OK - clock set: "
.Lstr_clk_back_err: .asciz "ERR: clock cannot go backwards"
.Lstr_ts_asking:    .asciz "OK - asking gateway"
.Lstr_ts_nogw:      .asciz "Error: no gateway heard yet"
.Lstr_ts_off:       .asciz "off"
.Lstr_ts_listen:    .asciz "listen"
.Lstr_ts_auto:      .asciz "auto"
.Lstr_ts_unk:       .asciz "unknown "
.Lstr_ts_trst:      .asciz "trusted "
.Lstr_ts_appx:      .asciz "approximate "
.Lcmd_stats:        .asciz "stats"
.Lcmd_neighbors:    .asciz "neighbors"
.Lcmd_advert:       .asciz "advert"
.Lcmd_get_prv:      .asciz "get prv.key"
.Lcmd_get_pub:      .asciz "get public.key"
.Lcmd_reboot:       .asciz "reboot"
/* Phase 2 CLI commands & bug fixes (#22, #23, mcrs, fw, seen.size, flood.ttl) */
.Lcmd_mcrs:         .asciz "mcrs"
.Lcmd_fw:           .asciz "fw"
.Lcmd_fw_pfx:       .asciz "fw "
.Lcmd_set_gpass:    .asciz "set guest.password"
.Lcmd_set_gpass_sp: .asciz "set guest.password "
.Lcmd_get_gpass:    .asciz "get guest.password"
.Lcmd_set_oinfo:    .asciz "set owner.info"
.Lcmd_set_oinfo_sp: .asciz "set owner.info "
.Lcmd_get_oinfo:    .asciz "get owner.info"
.Lcmd_set_seen:     .asciz "set seen.size "
.Lcmd_get_seen:     .asciz "get seen.size"
.Lcmd_set_fttl:     .asciz "set flood.ttl "
.Lcmd_get_fttl:     .asciz "get flood.ttl"
.Lcmd_set_af:       .asciz "set af "
.Lcmd_get_af:       .asciz "get af"
.Lstr_mcrs_info:    .asciz "> MCRS v3 (v1.18.0-asm local, xiao-c6/repeater, caps 0x38ea2)"
.Lstr_fw_info:      .asciz "> fw v1.18.0-asm (xiao-c6/repeater)"
.Lstr_ok_seen:      .asciz "OK - seen table size "
.Lstr_ok_fttl_off:  .asciz "OK - flood ttl off"
.Lstr_ok_fttl_pfx:  .asciz "OK - flood ttl "
.Lstr_default:      .asciz "default"
.Lstr_off:          .asciz "off"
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

/* Parse unsigned decimal u32 from (a0=ptr, a1=len) -> a0=val, a1=1(ok)/0(err) */
.Lcli_parse_u32:
    beqz    a1, .Lpu_err
    li      t0, 0                       /* val */
    li      t1, 10
.Lpu_loop:
    beqz    a1, .Lpu_ok
    lbu     t2, 0(a0)
    addi    t2, t2, -'0'
    bgeu    t2, t1, .Lpu_err
    mul     t0, t0, t1
    add     t0, t0, t2
    addi    a0, a0, 1
    addi    a1, a1, -1
    j       .Lpu_loop
.Lpu_ok:
    mv      a0, t0
    li      a1, 1
    ret
.Lpu_err:
    li      a0, 0
    li      a1, 0
    ret

/* Check if (a0=buf, a1=len) equals NUL-terminated cstr a2 -> a0=1/0 */
.Lcli_buf_eq:
    li      t0, 0
.Lbe_loop:
    add     t1, a2, t0
    lbu     t2, 0(t1)
    beqz    t2, .Lbe_end
    bgeu    t0, a1, .Lbe_no
    add     t3, a0, t0
    lbu     t4, 0(t3)
    bne     t4, t2, .Lbe_no
    addi    t0, t0, 1
    j       .Lbe_loop
.Lbe_end:
    beq     t0, a1, .Lbe_yes
.Lbe_no:
    li      a0, 0
    ret
.Lbe_yes:
    li      a0, 1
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
    beqz    a0, .Lchk_mcrs
    lhu     t0, NODE_OFF_FLAGS(s0)
    ori     t0, t0, NODE_FLAG_REBOOT_PENDING
    sh      t0, NODE_OFF_FLAGS(s0)
    la      a0, .Lstr_ok_reboot
    call    .Lcli_puts
    j       .Lcli_ret

    /* 13. "mcrs" — MCRS v3 build identity summary */
.Lchk_mcrs:
    la      a0, .Lcmd_mcrs
    call    .Lcli_eq
    beqz    a0, .Lchk_fw
    la      a0, .Lstr_mcrs_info
    call    .Lcli_puts
    j       .Lcli_ret

    /* 14. "fw" / "fw ..." */
.Lchk_fw:
    la      a0, .Lcmd_fw
    call    .Lcli_eq
    bnez    a0, .Ldo_fw
    la      a0, .Lcmd_fw_pfx
    call    .Lcli_prefix
    beqz    a0, .Lchk_set_gpass
.Ldo_fw:
    la      a0, .Lstr_fw_info
    call    .Lcli_puts
    j       .Lcli_ret

    /* 15. FIX #22: "set guest.password" (empty reset!) & "set guest.password <pw>" */
.Lchk_set_gpass:
    la      a0, .Lcmd_set_gpass
    call    .Lcli_eq
    beqz    a0, .Lchk_set_gpass_sp
    sb      zero, NODE_OFF_GUEST_PASS(s0)
    la      a0, .Lstr_ok
    call    .Lcli_puts
    j       .Lcli_ret

.Lchk_set_gpass_sp:
    la      a0, .Lcmd_set_gpass_sp
    call    .Lcli_prefix
    beqz    a0, .Lchk_get_gpass
    li      t0, 15
    bleu    a2, t0, .Lsgp_len_ok
    mv      a2, t0
.Lsgp_len_ok:
    addi    t1, s0, NODE_OFF_GUEST_PASS
    mv      t2, a1
    mv      t3, a2
.Lsgp_cp:
    beqz    t3, .Lsgp_term
    lbu     t4, 0(t2)
    sb      t4, 0(t1)
    addi    t1, t1, 1
    addi    t2, t2, 1
    addi    t3, t3, -1
    j       .Lsgp_cp
.Lsgp_term:
    sb      zero, 0(t1)
    la      a0, .Lstr_ok
    call    .Lcli_puts
    j       .Lcli_ret

.Lchk_get_gpass:
    la      a0, .Lcmd_get_gpass
    call    .Lcli_eq
    beqz    a0, .Lchk_set_oinfo
    la      a0, .Lstr_prompt
    call    .Lcli_puts
    addi    a0, s0, NODE_OFF_GUEST_PASS
    call    .Lcli_puts
    j       .Lcli_ret

    /* 16. FIX #22: "set owner.info" (empty reset!) & "set owner.info <info>" */
.Lchk_set_oinfo:
    la      a0, .Lcmd_set_oinfo
    call    .Lcli_eq
    beqz    a0, .Lchk_set_oinfo_sp
    la      t0, .Lcli_owner_info
    sb      zero, 0(t0)
    la      a0, .Lstr_ok
    call    .Lcli_puts
    j       .Lcli_ret

.Lchk_set_oinfo_sp:
    la      a0, .Lcmd_set_oinfo_sp
    call    .Lcli_prefix
    beqz    a0, .Lchk_get_oinfo
    li      t0, 63
    bleu    a2, t0, .Lsoi_len_ok
    mv      a2, t0
.Lsoi_len_ok:
    la      t1, .Lcli_owner_info
    mv      t2, a1
    mv      t3, a2
    li      t5, '|'
    li      t6, '\n'
.Lsoi_cp:
    beqz    t3, .Lsoi_term
    lbu     t4, 0(t2)
    bne     t4, t5, .Lsoi_st
    mv      t4, t6
.Lsoi_st:
    sb      t4, 0(t1)
    addi    t1, t1, 1
    addi    t2, t2, 1
    addi    t3, t3, -1
    j       .Lsoi_cp
.Lsoi_term:
    sb      zero, 0(t1)
    la      a0, .Lstr_ok
    call    .Lcli_puts
    j       .Lcli_ret

.Lchk_get_oinfo:
    la      a0, .Lcmd_get_oinfo
    call    .Lcli_eq
    beqz    a0, .Lchk_set_seen
    la      a0, .Lstr_prompt
    call    .Lcli_puts
    la      a0, .Lcli_owner_info
    call    .Lcli_puts
    j       .Lcli_ret

    /* 17. "set seen.size <160..512|default>" / "get seen.size" */
.Lchk_set_seen:
    la      a0, .Lcmd_set_seen
    call    .Lcli_prefix
    beqz    a0, .Lchk_get_seen
    mv      s6, a1
    mv      s7, a2
    mv      a0, s6
    mv      a1, s7
    la      a2, .Lstr_default
    call    .Lcli_buf_eq
    beqz    a0, .Lss_parse
    li      t0, RPTR_SEEN_MIN
    j       .Lss_store
.Lss_parse:
    mv      a0, s6
    mv      a1, s7
    call    .Lcli_parse_u32
    beqz    a1, .Lcli_bad_param
    mv      t0, a0
    li      t1, RPTR_SEEN_MIN
    bltu    t0, t1, .Lcli_out_range
    li      t1, RPTR_SEEN_MAX
    bgtu    t0, t1, .Lcli_out_range
.Lss_store:
    sh      t0, NODE_OFF_SEEN_SIZE(s0)
    mv      s6, t0
    la      a0, .Lstr_ok_seen
    call    .Lcli_puts
    mv      a0, s6
    call    .Lcli_put_u32
    j       .Lcli_ret

.Lchk_get_seen:
    la      a0, .Lcmd_get_seen
    call    .Lcli_eq
    beqz    a0, .Lchk_set_fttl
    la      a0, .Lstr_prompt
    call    .Lcli_puts
    lhu     a0, NODE_OFF_SEEN_SIZE(s0)
    bnez    a0, .Lgs_emit
    li      a0, RPTR_SEEN_MIN
.Lgs_emit:
    call    .Lcli_put_u32
    j       .Lcli_ret

    /* 18. "set flood.ttl <0|off|5..60>" / "get flood.ttl" */
.Lchk_set_fttl:
    la      a0, .Lcmd_set_fttl
    call    .Lcli_prefix
    beqz    a0, .Lchk_get_fttl
    mv      s6, a1
    mv      s7, a2
    mv      a0, s6
    mv      a1, s7
    la      a2, .Lstr_off
    call    .Lcli_buf_eq
    beqz    a0, .Lsft_parse
    li      t0, 0
    j       .Lsft_store
.Lsft_parse:
    mv      a0, s6
    mv      a1, s7
    call    .Lcli_parse_u32
    beqz    a1, .Lcli_bad_param
    mv      t0, a0
    beqz    t0, .Lsft_store
    li      t1, 5
    bltu    t0, t1, .Lcli_out_range
    li      t1, 60
    bgtu    t0, t1, .Lcli_out_range
.Lsft_store:
    sb      t0, NODE_OFF_FLOOD_TTL(s0)
    beqz    t0, .Lsft_off
    mv      s6, t0
    la      a0, .Lstr_ok_fttl_pfx
    call    .Lcli_puts
    mv      a0, s6
    call    .Lcli_put_u32
    li      a0, 's'
    call    .Lcli_putc
    j       .Lcli_ret
.Lsft_off:
    la      a0, .Lstr_ok_fttl_off
    call    .Lcli_puts
    j       .Lcli_ret

.Lchk_get_fttl:
    la      a0, .Lcmd_get_fttl
    call    .Lcli_eq
    beqz    a0, .Lchk_set_af
    la      a0, .Lstr_prompt
    call    .Lcli_puts
    lbu     a0, NODE_OFF_FLOOD_TTL(s0)
    call    .Lcli_put_u32
    j       .Lcli_ret

    /* 19. FIX #23/#28: "set af <1..99>" / "get af" */
.Lchk_set_af:
    la      a0, .Lcmd_set_af
    call    .Lcli_prefix
    beqz    a0, .Lchk_get_af
    mv      a0, a1
    mv      a1, a2
    call    .Lcli_parse_u32
    beqz    a1, .Lcli_bad_param
    li      t1, 1
    bltu    a0, t1, .Lcli_out_range
    li      t1, 99
    bgtu    a0, t1, .Lcli_out_range
    sb      a0, NODE_OFF_AIRTIME_FACTOR(s0)
    la      a0, .Lstr_ok
    call    .Lcli_puts
    j       .Lcli_ret

.Lchk_get_af:
    la      a0, .Lcmd_get_af
    call    .Lcli_eq
    beqz    a0, .Lchk_clock_sync
    la      a0, .Lstr_prompt
    call    .Lcli_puts
    lbu     a0, NODE_OFF_AIRTIME_FACTOR(s0)
    bnez    a0, .Lgaf_emit
    li      a0, 1
.Lgaf_emit:
    call    .Lcli_put_u32
    j       .Lcli_ret

    /* 20. Clock Sync & Network Time Sync CLI */
.Lchk_clock_sync:
    la      a0, .Lcmd_clock_sync
    call    .Lcli_prefix
    beqz    a0, .Lchk_time_sync
    la      t0, g_rptr_cli_sender_ts; lw t1, 0(t0)
    lw      t2, NODE_OFF_RTC_SEC(s0)
    bleu    t1, t2, .Lclksync_back
    addi    t1, t1, 1
    sw      t1, NODE_OFF_RTC_SEC(s0)
    la      t0, mc_timesync_note_set
    beqz    t0, 1f
    mv      a0, s0; li a1, TIME_CLOCK_APPROX; jalr ra, t0, 0
1:  la      a0, .Lstr_clk_set_ok; call .Lcli_puts
    lw      a0, NODE_OFF_RTC_SEC(s0); call .Lcli_put_u32
    j       .Lcli_ret
.Lclksync_back:
    la      a0, .Lstr_clk_back_err; call .Lcli_puts
    j       .Lcli_ret

.Lchk_time_sync:
    la      a0, .Lcmd_time_sync
    call    .Lcli_eq
    beqz    a0, .Lchk_time_epoch
    la      t0, mc_timesync_build_req
    beqz    t0, .Lts_nogw
    mv      a0, s0; la a1, g_rptr_ts_tx_pkt; jalr ra, t0, 0
    beqz    a0, .Lts_nogw
    la      t0, g_rptr_ts_tx_ready; li t1, 1; sw t1, 0(t0)
    la      a0, .Lstr_ts_asking; call .Lcli_puts
    j       .Lcli_ret
.Lts_nogw:
    la      a0, .Lstr_ts_nogw; call .Lcli_puts
    j       .Lcli_ret

.Lchk_time_epoch:
    la      a0, .Lcmd_time_sp
    call    .Lcli_prefix
    beqz    a0, .Lchk_get_tsync
    mv      a0, a1; mv a1, a2; call .Lcli_parse_u32
    beqz    a1, .Lclksync_back
    mv      s6, a0
    lw      t0, NODE_OFF_RTC_SEC(s0)
    bgtu    s6, t0, 1f
    la      t0, g_rptr_cli_sender_ts; lw t0, 0(t0); bnez t0, .Lclksync_back
    li      t0, 1715806200; bleu s6, t0, .Lclksync_back
1:  sw      s6, NODE_OFF_RTC_SEC(s0)
    la      t0, mc_timesync_note_set
    beqz    t0, 2f
    mv      a0, s0; li a1, TIME_CLOCK_APPROX; jalr ra, t0, 0
2:  la      a0, .Lstr_clk_set_ok; call .Lcli_puts
    mv      a0, s6; call .Lcli_put_u32
    j       .Lcli_ret

.Lchk_get_tsync:
    la      a0, .Lcmd_get_tsync
    call    .Lcli_eq
    beqz    a0, .Lchk_set_tsync
    la      a0, .Lstr_prompt; call .Lcli_puts
    li      a0, TIME_MODE_LISTEN
    la      t0, mc_timesync_get_mode; beqz t0, 1f; jalr ra, t0, 0
1:  beqz    a0, 2f
    li      t0, TIME_MODE_AUTO; beq a0, t0, 3f
    la      a0, .Lstr_ts_listen; call .Lcli_puts; j .Lcli_ret
2:  la      a0, .Lstr_ts_off;    call .Lcli_puts; j .Lcli_ret
3:  la      a0, .Lstr_ts_auto;   call .Lcli_puts; j .Lcli_ret

.Lchk_set_tsync:
    la      a0, .Lcmd_set_tsync
    call    .Lcli_prefix
    beqz    a0, .Lchk_get_tstat
    lbu     t0, 0(a1)
    li      a0, TIME_MODE_LISTEN
    li      t1, '0'; bne t0, t1, 1f; li a0, TIME_MODE_OFF;  j 4f
1:  li      t1, '2'; bne t0, t1, 2f; li a0, TIME_MODE_AUTO; j 4f
2:  li      t1, 'a'; bne t0, t1, 3f; li a0, TIME_MODE_AUTO; j 4f
3:  li      t1, 'o'; bne t0, t1, 4f
    li      t1, 3; bne a2, t1, 4f
    lbu     t0, 1(a1); li t1, 'f'; bne t0, t1, 4f; li a0, TIME_MODE_OFF
4:  la      t0, mc_timesync_set_mode; beqz t0, 5f; jalr ra, t0, 0
5:  la      a0, .Lstr_ok; call .Lcli_puts
    j       .Lcli_ret

.Lchk_get_tstat:
    la      a0, .Lcmd_get_tstat
    call    .Lcli_eq
    beqz    a0, .Lchk_get_scr
    la      a0, .Lstr_prompt; call .Lcli_puts
    li      a0, TIME_CLOCK_UNKNOWN
    la      t0, mc_timesync_get_clock_state; beqz t0, 1f; jalr ra, t0, 0
1:  li      t0, TIME_CLOCK_TRUSTED; beq a0, t0, 2f
    li      t0, TIME_CLOCK_APPROX;  beq a0, t0, 3f
    la      a0, .Lstr_ts_unk;  call .Lcli_puts; j 4f
2:  la      a0, .Lstr_ts_trst; call .Lcli_puts; j 4f
3:  la      a0, .Lstr_ts_appx; call .Lcli_puts
4:  lw      a0, NODE_OFF_RTC_SEC(s0); call .Lcli_put_u32
    j       .Lcli_ret

.Lchk_get_scr:
    la      a0, .Lcmd_get_scr
    call    .Lcli_eq
    beqz    a0, .Lchk_set_scr
    la      a0, .Lstr_prompt; call .Lcli_puts
    la      t0, g_rptr_screen_mode; lbu t0, 0(t0)
    la      a0, .Lstr_ts_auto
    beqz    t0, 1f
    li      t1, 1; la a0, .Lstr_scr_manual; beq t0, t1, 1f
    la      a0, .Lstr_ts_off
1:  call    .Lcli_puts
    j       .Lcli_ret

.Lchk_set_scr:
    la      a0, .Lcmd_set_scr
    call    .Lcli_prefix
    beqz    a0, .Lcli_unknown
    beqz    a2, .Lcli_unknown
    lbu     t0, 0(a1)
    li      t2, 0
    li      t1, 'a'; beq t0, t1, 2f
    li      t1, '1'; beq t0, t1, 2f
    li      t1, 'm'; bne t0, t1, 3f; li t2, 1; j 2f
3:  li      t1, '0'; bne t0, t1, 4f; li t2, 2; j 2f
4:  li      t1, 'o'; bne t0, t1, .Lcli_unknown
    li      t1, 2; bltu a2, t1, .Lcli_unknown
    lbu     t0, 1(a1)
    li      t1, 'n'; beq t0, t1, 2f
    li      t1, 'f'; bne t0, t1, .Lcli_unknown
    li      t2, 2
2:  la      t0, g_rptr_screen_mode;  sb t2, 0(t0)
    la      t0, g_rptr_screen_dirty; li t1, 1; sb t1, 0(t0)
    la      a0, .Lstr_ok; call .Lcli_puts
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

/* ============================================================================
 * Read-Only MCRS Repeater Blob Loader (ESP32-C6 meshcore partition)
 * u32 mc_repeater_load_mcrs_flash(NodeState *node, const FlashOps *fl,
 *                                 u32 data_base, u8 *scratch_4k) -> got_id
 * ============================================================================ */
.weak mc_storage_load_pair_safe
.weak mc_timesync_note_set
.weak mc_timesync_build_req
.weak mc_timesync_get_mode
.weak mc_timesync_set_mode
.weak mc_timesync_get_clock_state
.weak mc_timesync_set_key

.section .rodata.rptr_mcrs, "a", @progbits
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

.section .bss.rptr_ota_pol, "aw", @nobits
.balign 4
.globl g_rptr_ota_policy
g_rptr_ota_policy:  .space 24
.globl g_rptr_ota_roots
g_rptr_ota_roots:   .space 128
.globl g_rptr_ota_owners
g_rptr_ota_owners:  .space 128

.section .text.mc_repeater_load_mcrs_flash, "ax", @progbits
.balign 4
.globl mc_repeater_load_mcrs_flash
.type mc_repeater_load_mcrs_flash, @function
mc_repeater_load_mcrs_flash:
    addi    sp, sp, -48
    sw      ra, 44(sp)
    sw      s0, 40(sp)
    sw      s1, 36(sp)
    sw      s2, 32(sp)
    sw      s3, 28(sp)
    sw      s4, 24(sp)
    sw      s5, 20(sp)
    sw      s6, 16(sp)

    mv      s0, a0                  /* node */
    mv      s1, a1                  /* fl */
    mv      s2, a2                  /* data_base */
    mv      s3, a3                  /* scratch_4k */
    li      s4, 0                   /* got_id = 0 */

    la      t0, g_rptr_ota_policy
    la      t1, g_rptr_ota_roots;   sw t1, 0(t0)
    sw      zero, 4(t0)
    la      t1, g_rptr_ota_owners;  sw t1, 8(t0)
    sw      zero, 12(t0)
    li      t1, MCRS_BOARD_XIAO_C6; sb t1, 16(t0)
    li      t1, MCRS_ROLE_REPEATER; sb t1, 17(t0)
    sh      zero, 18(t0)
    sw      zero, 20(t0)

    la      t0, mc_storage_load_pair_safe
    beqz    t0, .Lrvr_done

    /* 1. Blob::Identity (base + 0x0000 / +0x1000) */
    mv      a0, s1
    mv      a1, s2
    li      t0, 0x1000
    add     a2, s2, t0
    mv      a3, s3
    li      a4, 128
    call    mc_storage_load_pair_safe
    li      t0, 96
    bne     a0, t0, .Lrvr_clk
    li      t0, 0
1:  add     t1, s3, t0; lbu t2, 0(t1); add t3, s0, t0; sb t2, 0(t3)
    addi    t0, t0, 1; li t4, 64; bltu t0, t4, 1b
    li      t0, 0
2:  addi    t1, t0, 64; add t1, s3, t1; lbu t2, 0(t1)
    addi    t3, s0, NODE_OFF_PUB_KEY; add t3, t3, t0; sb t2, 0(t3)
    addi    t0, t0, 1; li t4, 32; bltu t0, t4, 2b
    li      s4, 1

.Lrvr_clk:
    /* 2. Blob::Clock (base + 0x6000 / +0x7000) + journal scan */
    mv      a0, s1
    li      t0, 0x6000; add a1, s2, t0
    li      t0, 0x7000; add a2, s2, t0
    mv      a3, s3
    li      a4, 32
    call    mc_storage_load_pair_safe
    li      t0, 4
    blt     a0, t0, .Lrvr_prefs
    mv      s5, a0
    lbu     t0, 0(s3); lbu t1, 1(s3); slli t1, t1, 8; or t0, t0, t1
    lbu     t1, 2(s3); slli t1, t1, 16; or t0, t0, t1
    lbu     t1, 3(s3); slli t1, t1, 24; or s6, t0, t1

    li      t0, 8
    bne     s5, t0, .Lrvr_clk_set
    li      t0, 0x6000; add s5, s2, t0
    lw      a0, 12(s1); mv a1, s5; mv a2, s3; li a3, 24
    lw      t2, 0(s1); jalr ra, t2, 0
    lw      t0, 0(s3); li t1, 0x5352434D; li t6, 0
    bne     t0, t1, 1f; lw t6, 4(s3)
1:  sw      t6, 8(sp)
    lw      a0, 12(s1); li t0, 0x7000; add a1, s2, t0; mv a2, s3; li a3, 24
    lw      t2, 0(s1); jalr ra, t2, 0
    lw      t0, 0(s3); li t1, 0x5352434D; bne t0, t1, .Lrvr_clk_rd
    lw      t3, 4(s3); lw t6, 8(sp); beqz t6, 2f
    sub     t4, t3, t6; blez t4, .Lrvr_clk_rd
2:  li      t0, 0x7000; add s5, s2, t0

.Lrvr_clk_rd:
    lw      a0, 12(s1); mv a1, s5; mv a2, s3; li a3, 4096
    lw      t2, 0(s1); jalr ra, t2, 0
    bnez    a0, .Lrvr_clk_set
    li      t0, 24
    li      t5, 4096
.Lrvr_cj:
    bgeu    t0, t5, .Lrvr_clk_set
    add     t1, s3, t0
    lw      t2, 0(t1)
    lw      t3, 4(t1)
    li      t4, -1
    bne     t2, t4, 1f
    beq     t3, t4, .Lrvr_clk_set
1:  not     t4, t2
    bne     t3, t4, 2f
    mv      s6, t2
2:  addi    t0, t0, 8
    j       .Lrvr_cj

.Lrvr_clk_set:
    addi    s6, s6, 1
    lw      t0, NODE_OFF_RTC_SEC(s0)
    bleu    s6, t0, .Lrvr_prefs
    sw      s6, NODE_OFF_RTC_SEC(s0)

.Lrvr_prefs:
    mv      a0, s1
    li      t0, 0x2000; add a1, s2, t0
    li      t0, 0x3000; add a2, s2, t0
    mv      a3, s3
    li      a4, 3072
    call    mc_storage_load_pair_safe
    blez    a0, .Lrvr_acl
    add     t0, s3, a0
    sb      zero, 0(t0)
    mv      s5, s3                  /* line cursor */

.Lrvr_line:
    lbu     t0, 0(s5)
    beqz    t0, .Lrvr_acl
    li      t1, '\r'; beq t0, t1, .Lrvr_sk1
    li      t1, '\n'; beq t0, t1, .Lrvr_sk1

    mv      t2, s5
1:  lbu     t0, 0(t2)
    beqz    t0, 2f
    li      t1, '\r'; beq t0, t1, 2f
    li      t1, '\n'; beq t0, t1, 2f
    addi    t2, t2, 1
    j       1b
2:  mv      s6, t2
    beqz    t0, 3f
    sb      zero, 0(t2)
    addi    s6, t2, 1
3:
    la      a1, .Lrpk_name;      call .Lrvr_pfx; bnez a0, .Lrvr_k_name
    la      a1, .Lrpk_pass;      call .Lrvr_pfx; bnez a0, .Lrvr_k_pass
    la      a1, .Lrpk_gpass;     call .Lrvr_pfx; bnez a0, .Lrvr_k_gpass
    la      a1, .Lrpk_owner;     call .Lrvr_pfx; bnez a0, .Lrvr_k_owner
    la      a1, .Lrpk_freq;      call .Lrvr_pfx; bnez a0, .Lrvr_k_freq
    la      a1, .Lrpk_bw;        call .Lrvr_pfx; bnez a0, .Lrvr_k_bw
    la      a1, .Lrpk_sf;        call .Lrvr_pfx; bnez a0, .Lrvr_k_sf
    la      a1, .Lrpk_cr;        call .Lrvr_pfx; bnez a0, .Lrvr_k_cr
    la      a1, .Lrpk_tx;        call .Lrvr_pfx; bnez a0, .Lrvr_k_tx
    la      a1, .Lrpk_rxgain;    call .Lrvr_pfx; bnez a0, .Lrvr_k_rxgain
    la      a1, .Lrpk_disfwd;    call .Lrvr_pfx; bnez a0, .Lrvr_k_disfwd
    la      a1, .Lrpk_af;        call .Lrvr_pfx; bnez a0, .Lrvr_k_af
    la      a1, .Lrpk_seen;      call .Lrvr_pfx; bnez a0, .Lrvr_k_seen
    la      a1, .Lrpk_fttl;      call .Lrvr_pfx; bnez a0, .Lrvr_k_fttl
    la      a1, .Lrpk_ota_root;  call .Lrvr_pfx; bnez a0, .Lrvr_k_root
    la      a1, .Lrpk_ota_owner; call .Lrvr_pfx; bnez a0, .Lrvr_k_otaown
    j       .Lrvr_next

.Lrvr_k_name:
    lbu     t0, 0(a0); beqz t0, .Lrvr_next
    addi    a1, s0, NODE_OFF_NAME; li a2, 31; call .Lrvr_cstr; j .Lrvr_next
.Lrvr_k_pass:
    lbu     t0, 0(a0); beqz t0, .Lrvr_next
    addi    a1, s0, NODE_OFF_ADMIN_PASS; li a2, 15; call .Lrvr_cstr; j .Lrvr_next
.Lrvr_k_gpass:
    addi    a1, s0, NODE_OFF_GUEST_PASS; li a2, 15; call .Lrvr_cstr; j .Lrvr_next
.Lrvr_k_owner:
    la      a1, .Lcli_owner_info; li a2, 63; call .Lrvr_cstr; j .Lrvr_next
.Lrvr_k_freq:
    li      a1, 1000000; call .Lrvr_scaled
    li      t0, 150000000; bltu a0, t0, .Lrvr_next
    li      t0, 0x9502F900; bgtu a0, t0, .Lrvr_next
    sw      a0, (NODE_OFF_RADIO + RCFG_OFF_FREQ_HZ)(s0); j .Lrvr_next
.Lrvr_k_bw:
    li      a1, 1000; call .Lrvr_scaled
    li      t0, 7000; bltu a0, t0, .Lrvr_next
    li      t0, 500000; bgtu a0, t0, .Lrvr_next
    sw      a0, (NODE_OFF_RADIO + RCFG_OFF_BW_HZ)(s0); j .Lrvr_next
.Lrvr_k_sf:
    li      a1, 1; call .Lrvr_scaled
    li      t0, 5; bltu a0, t0, .Lrvr_next
    li      t0, 12; bgtu a0, t0, .Lrvr_next
    sb      a0, (NODE_OFF_RADIO + RCFG_OFF_SF)(s0)
    li      t0, 8; li t1, 32; bleu a0, t0, 1f; li t1, 16
1:  sh      t1, (NODE_OFF_RADIO + RCFG_OFF_PREAMBLE)(s0); j .Lrvr_next
.Lrvr_k_cr:
    li      a1, 1; call .Lrvr_scaled
    li      t0, 5; bltu a0, t0, .Lrvr_next
    li      t0, 8; bgtu a0, t0, .Lrvr_next
    sb      a0, (NODE_OFF_RADIO + RCFG_OFF_CR)(s0); j .Lrvr_next
.Lrvr_k_tx:
    call    .Lrvr_i32
    li      t0, -9; blt a0, t0, .Lrvr_next
    li      t0, 22; bgt a0, t0, .Lrvr_next
    sb      a0, (NODE_OFF_RADIO + RCFG_OFF_TX_POWER)(s0); j .Lrvr_next
.Lrvr_k_rxgain:
    li      a1, 1; call .Lrvr_scaled
    lbu     t0, (NODE_OFF_RADIO + RCFG_OFF_FLAGS)(s0)
    andi    t0, t0, ~1
    beqz    a0, 1f; ori t0, t0, 1
1:  sb      t0, (NODE_OFF_RADIO + RCFG_OFF_FLAGS)(s0); j .Lrvr_next
.Lrvr_k_disfwd:
    li      a1, 1; call .Lrvr_scaled
    lhu     t0, NODE_OFF_FLAGS(s0)
    andi    t0, t0, ~1
    bnez    a0, 1f; ori t0, t0, 1
1:  sh      t0, NODE_OFF_FLAGS(s0); j .Lrvr_next
.Lrvr_k_af:
    li      a1, 1; call .Lrvr_scaled
    li      t0, 99; bgtu a0, t0, .Lrvr_next
    sb      a0, NODE_OFF_AIRTIME_FACTOR(s0); j .Lrvr_next
.Lrvr_k_seen:
    li      a1, 1; call .Lrvr_scaled
    li      t0, RPTR_SEEN_MIN; bltu a0, t0, .Lrvr_next
    li      t0, RPTR_SEEN_MAX; bgtu a0, t0, .Lrvr_next
    sh      a0, NODE_OFF_SEEN_SIZE(s0); j .Lrvr_next
.Lrvr_k_fttl:
    li      a1, 1; call .Lrvr_scaled
    li      t0, 60; bgtu a0, t0, .Lrvr_next
    sb      a0, NODE_OFF_FLOOD_TTL(s0); j .Lrvr_next
.Lrvr_k_root:
    la      a1, g_rptr_ota_roots; call .Lrvr_fps
    la      t0, g_rptr_ota_policy; sw a0, 4(t0); j .Lrvr_next
.Lrvr_k_otaown:
    la      a1, g_rptr_ota_owners; call .Lrvr_fps
    la      t0, g_rptr_ota_policy; sw a0, 12(t0)

.Lrvr_next:
    mv      s5, s6
    j       .Lrvr_line
.Lrvr_sk1:
    addi    s5, s5, 1
    j       .Lrvr_line

.Lrvr_acl:
    /* 4. Blob::Acl (base + 0x4000 / +0x5000): 136B records -> NODE_OFF_NEIGHBORS (perm @ +39) */
    mv      a0, s1
    li      t0, 0x4000; add a1, s2, t0
    li      t0, 0x5000; add a2, s2, t0
    mv      a3, s3
    li      a4, 3584
    call    mc_storage_load_pair_safe
    li      t0, 136
    blt     a0, t0, .Lrvr_done
    mv      s5, a0
    li      s6, 0                   /* byte off */
    li      t5, 0                   /* nbr count */
    addi    t6, s0, NODE_OFF_NEIGHBORS
.Lrvr_acl_lp:
    addi    t0, s6, 136
    bgtu    t0, s5, .Lrvr_acl_set
    li      t0, NEIGHBOR_MAX
    bgeu    t5, t0, .Lrvr_acl_set
    add     t1, s3, s6
    lbu     t2, 32(t1)
    beqz    t2, 3f
    li      t3, 0
1:  add     t4, t6, t3; sb zero, 0(t4); addi t3, t3, 1; li a2, NEIGHBOR_STRIDE; bltu t3, a2, 1b
    li      t3, 0
2:  add     a2, t1, t3; lbu a2, 0(a2); add t4, t6, t3; sb a2, 0(t4)
    addi    t3, t3, 1; li a3, 32; bltu t3, a3, 2b
    sb      t2, 39(t6)
    addi    sp, sp, -16
    sw      t5, 0(sp)
    sw      t6, 4(sp)
    mv      a0, t6
    mv      a1, t2
    li      a2, 0
    call    mc_repeater_acl_upsert
    lw      t5, 0(sp)
    lw      t6, 4(sp)
    addi    sp, sp, 16
    addi    t6, t6, NEIGHBOR_STRIDE
    addi    t5, t5, 1
3:  addi    s6, s6, 136
    j       .Lrvr_acl_lp
.Lrvr_acl_set:
    sw      t5, NODE_OFF_NEIGHBOR_COUNT(s0)

.Lrvr_done:
    mv      a0, s4
    lw      s6, 16(sp)
    lw      s5, 20(sp)
    lw      s4, 24(sp)
    lw      s3, 28(sp)
    lw      s2, 32(sp)
    lw      s1, 36(sp)
    lw      s0, 40(sp)
    lw      ra, 44(sp)
    addi    sp, sp, 48
    ret

.Lrvr_pfx:
    mv      a0, s5
1:  lbu     t0, 0(a1); beqz t0, 2f
    lbu     t1, 0(a0); bne t0, t1, 3f
    addi    a1, a1, 1; addi a0, a0, 1; j 1b
2:  ret
3:  li      a0, 0; ret

.Lrvr_cstr:
    li      t0, 0
1:  bgeu    t0, a2, 2f
    add     t1, a0, t0; lbu t1, 0(t1); beqz t1, 2f
    add     t2, a1, t0; sb t1, 0(t2); addi t0, t0, 1; j 1b
2:  add     t2, a1, t0; sb zero, 0(t2); ret

.Lrvr_scaled:
    mv      t0, a0; mv t1, a1; li a0, 0; li t2, 10
1:  lbu     t3, 0(t0); addi t4, t3, -'0'; bgeu t4, t2, 2f
    mul     a0, a0, t2; add a0, a0, t4; addi t0, t0, 1; j 1b
2:  mul     a0, a0, t1; li t4, '.'; bne t3, t4, 4f; addi t0, t0, 1
3:  divu    t1, t1, t2; beqz t1, 4f
    lbu     t3, 0(t0); addi t0, t0, 1; addi t4, t3, -'0'; bgeu t4, t2, 4f
    mul     t4, t4, t1; add a0, a0, t4; j 3b
4:  ret

.Lrvr_i32:
    mv      t0, a0; li a0, 0; li t1, 0; li t2, 10
    lbu     t3, 0(t0); li t4, '-'; bne t3, t4, 1f; li t1, 1; addi t0, t0, 1
1:  lbu     t3, 0(t0); addi t0, t0, 1; addi t4, t3, -'0'; bgeu t4, t2, 2f
    mul     a0, a0, t2; add a0, a0, t4; j 1b
2:  beqz    t1, 3f; neg a0, a0
3:  ret

.Lrvr_fps:
    addi    sp, sp, -16; sw ra, 12(sp)
    mv      t0, a0; mv t1, a1; li t2, 0
1:  li      t3, 4; bgeu t2, t3, 5f; li t3, 0
2:  li      t4, 32; bgeu t3, t4, 4f
    lbu     a0, 0(t0); call .Lrvr_nib; bltz a0, 5f; slli t5, a0, 4
    lbu     a0, 1(t0); call .Lrvr_nib; bltz a0, 5f; or t5, t5, a0
    add     t4, t1, t3; sb t5, 0(t4); addi t0, t0, 2; addi t3, t3, 1; j 2b
4:  addi    t1, t1, 32; addi t2, t2, 1
    lbu     t4, 0(t0); li t5, ','; bne t4, t5, 5f; addi t0, t0, 1; j 1b
5:  mv      a0, t2; lw ra, 12(sp); addi sp, sp, 16; ret

.Lrvr_nib:
    addi    t4, a0, -'0'; li t6, 10; bltu t4, t6, 1f
    ori     a0, a0, 0x20; addi t4, a0, -'a'; li t6, 6; bgeu t4, t6, 2f; addi t4, t4, 10
1:  mv      a0, t4; ret
2:  li      a0, -1; ret
.size mc_repeater_load_mcrs_flash, .-mc_repeater_load_mcrs_flash

/* ============================================================================
 * Over-the-Air Admin Login, CLI, Status/Telemetry/MCRS REQ & Node Discover
 * ============================================================================ */
.weak mc_pass_throttle_check
.weak mc_mcrs_handle_cmd

.section .text.mc_repeater_admin_air, "ax", @progbits
.balign 4
.globl mc_repeater_acl_upsert
.type mc_repeater_acl_upsert, @function
mc_repeater_acl_upsert:
    beqz    a0, .Lrau_done
    la      t0, g_rptr_admin_cnt
    lw      t1, 0(t0)
    la      t2, g_rptr_admin_acl
    li      t3, 0
.Lrau_find:
    bgeu    t3, t1, .Lrau_add
    li      t4, 0
1:  add     t5, t2, t4; lbu t5, 0(t5)
    add     t6, a0, t4; lbu t6, 0(t6)
    bne     t5, t6, .Lrau_next
    addi    t4, t4, 1
    li      t5, 32
    bltu    t4, t5, 1b
    j       .Lrau_write
.Lrau_next:
    addi    t2, t2, 40
    addi    t3, t3, 1
    j       .Lrau_find
.Lrau_add:
    li      t4, 16
    bgeu    t1, t4, .Lrau_slot0
    addi    t3, t1, 1
    sw      t3, 0(t0)
    j       .Lrau_cp
.Lrau_slot0:
    la      t2, g_rptr_admin_acl
.Lrau_cp:
    li      t4, 0
2:  add     t5, a0, t4; lbu t5, 0(t5)
    add     t6, t2, t4; sb  t5, 0(t6)
    addi    t4, t4, 1
    li      t5, 32
    bltu    t4, t5, 2b
.Lrau_write:
    sb      a1, 32(t2)
    sw      a2, 36(t2)
.Lrau_done:
    ret
.size mc_repeater_acl_upsert, .-mc_repeater_acl_upsert

/* u32 mc_repeater_rx_admin_pkt(NodeState *node, const Packet *pkt,
 *                              Packet *out_reply_pkt, Packet *out_ack_pkt) */
.balign 4
.globl mc_repeater_rx_admin_pkt
.type mc_repeater_rx_admin_pkt, @function
mc_repeater_rx_admin_pkt:
    /* Frame: 432B (16B aligned):
     *   sp+0..31    secret32
     *   sp+32..215  plain_buf (184B)
     *   sp+216..375 reply_buf (160B)
     *   sp+376..431 saved ra, s0..s7 */
    addi    sp, sp, -432
    sw      ra, 428(sp)
    sw      s0, 424(sp)
    sw      s1, 420(sp)
    sw      s2, 416(sp)
    sw      s3, 412(sp)
    sw      s4, 408(sp)
    sw      s5, 404(sp)
    sw      s6, 400(sp)
    sw      s7, 396(sp)

    beqz    a0, .Lrap_ret0
    beqz    a1, .Lrap_ret0
    mv      s0, a0                      /* node */
    mv      s1, a1                      /* pkt */
    mv      s2, a2                      /* out_reply_pkt */
    mv      s3, a3                      /* out_ack_pkt */
    beqz    s2, 1f
    sh      zero, PKT_OFF_PAYLOAD_LEN(s2)
1:  beqz    s3, 2f
    sh      zero, PKT_OFF_PAYLOAD_LEN(s3)
2:
    lbu     t0, PKT_OFF_HEADER(s1)
    srli    t0, t0, MC_PH_TYPE_SHIFT
    andi    t0, t0, MC_PH_TYPE_MASK
    li      t1, MC_PT_ANON_REQ; beq t0, t1, .Lrap_anon
    li      t1, MC_PT_TXT_MSG;  beq t0, t1, .Lrap_txt
    li      t1, MC_PT_REQ;      beq t0, t1, .Lrap_req
    li      t1, MC_PT_CONTROL;  beq t0, t1, .Lrap_ctrl
    j       .Lrap_ret0

/* --- ANON_REQ admin login --- */
.Lrap_anon:
    lhu     s4, PKT_OFF_PAYLOAD_LEN(s1)
    li      t0, 51; bltu s4, t0, .Lrap_ret0
    li      t0, MC_MAX_PACKET_PAYLOAD; bgtu s4, t0, .Lrap_ret0
    lbu     t0, PKT_OFF_PAYLOAD(s1)
    lbu     t1, NODE_OFF_PUB_KEY(s0)
    bne     t0, t1, .Lrap_ret0

    la      t0, mc_pass_throttle_check
    beqz    t0, 1f
    mv      a0, s0
    lw      a1, NODE_OFF_UPTIME_MS(s0)
    li      a2, 0
    jalr    ra, t0, 0
    beqz    a0, .Lrap_ret0
1:
    addi    a0, s0, NODE_OFF_PRV_KEY
    addi    a1, s1, (PKT_OFF_PAYLOAD + 1)
    mv      a2, sp
    call    mc_ed25519_key_exchange
    beqz    a0, .Lrap_ret0

    mv      a0, sp
    addi    a1, sp, 32
    addi    a2, s1, (PKT_OFF_PAYLOAD + 33)
    addi    a3, s4, -33
    call    mc_mac_then_decrypt
    li      t0, 5
    blt     a0, t0, .Lrap_ret0
    addi    s5, sp, 32
    add     t0, s5, a0
    sb      zero, 0(t0)

    lbu     t0, 4(s5)
    beqz    t0, 2f
    li      t1, ' '
    bltu    t0, t1, .Lrap_ret0
2:
    addi    t1, s5, 4
    addi    t2, s0, NODE_OFF_ADMIN_PASS
    li      t3, 0
3:  add     t4, t1, t3; lbu t4, 0(t4)
    add     t5, t2, t3; lbu t5, 0(t5)
    bne     t4, t5, .Lrap_bad_pw
    beqz    t4, .Lrap_login_ok
    addi    t3, t3, 1
    li      t6, 16
    bltu    t3, t6, 3b

.Lrap_bad_pw:
    la      t0, mc_pass_throttle_check
    beqz    t0, .Lrap_ret0
    mv      a0, s0
    lw      a1, NODE_OFF_UPTIME_MS(s0)
    li      a2, 1
    jalr    ra, t0, 0
    j       .Lrap_ret0

.Lrap_login_ok:
    addi    a0, s1, (PKT_OFF_PAYLOAD + 1)
    li      a1, 3
    li      a2, 0
    call    mc_repeater_acl_upsert

    beqz    s2, .Lrap_ret1
    addi    s6, sp, 216
    lw      t0, NODE_OFF_RTC_SEC(s0)
    sb      t0, 0(s6)
    srli    t1, t0, 8;  sb t1, 1(s6)
    srli    t1, t0, 16; sb t1, 2(s6)
    srli    t1, t0, 24; sb t1, 3(s6)
    sb      zero, 4(s6); sb zero, 5(s6)
    li      t0, 1;  sb t0, 6(s6)
    li      t0, 3;  sb t0, 7(s6)
    sb      zero, 8(s6); sb zero, 9(s6); sb zero, 10(s6); sb zero, 11(s6)
    li      t0, 11; sb t0, 12(s6)

    sw      zero, 0(s2); sw zero, 4(s2); sw zero, 8(s2)
    mv      a0, sp
    addi    a1, s2, (PKT_OFF_PAYLOAD + 2)
    mv      a2, s6
    li      a3, 13
    call    mc_encrypt_then_mac
    beqz    a0, .Lrap_ret1
    addi    a0, a0, 2
    sh      a0, PKT_OFF_PAYLOAD_LEN(s2)
    li      t0, ((MC_PT_RESPONSE << 2) | MC_ROUTE_FLOOD)
    sb      t0, PKT_OFF_HEADER(s2)
    lbu     t0, (PKT_OFF_PAYLOAD + 1)(s1)
    sb      t0, (PKT_OFF_PAYLOAD + 0)(s2)
    lbu     t0, NODE_OFF_PUB_KEY(s0)
    sb      t0, (PKT_OFF_PAYLOAD + 1)(s2)
    j       .Lrap_ret1

/* --- TXT_MSG from ACL admin --- */
.Lrap_txt:
    lhu     s4, PKT_OFF_PAYLOAD_LEN(s1)
    li      t0, 20; bltu s4, t0, .Lrap_ret0
    li      t0, MC_MAX_PACKET_PAYLOAD; bgtu s4, t0, .Lrap_ret0
    lbu     t0, (PKT_OFF_PAYLOAD + 0)(s1)
    lbu     t1, NODE_OFF_PUB_KEY(s0)
    bne     t0, t1, .Lrap_ret0

    lbu     s5, (PKT_OFF_PAYLOAD + 1)(s1) /* src_hash */
    la      t0, g_rptr_admin_cnt
    lw      s6, 0(t0)
    la      s7, g_rptr_admin_acl
    li      t0, 0
.Lrap_acl_lp:
    bgeu    t0, s6, .Lrap_ret0
    lbu     t1, 32(s7)
    li      t2, 3
    bltu    t1, t2, .Lrap_acl_nxt
    lbu     t1, 0(s7)
    bne     t1, s5, .Lrap_acl_nxt

    sw      t0, 388(sp)
    addi    a0, s0, NODE_OFF_PRV_KEY
    mv      a1, s7
    mv      a2, sp
    call    mc_ed25519_key_exchange
    beqz    a0, .Lrap_acl_nxt_r

    mv      a0, sp
    addi    a1, sp, 32
    addi    a2, s1, (PKT_OFF_PAYLOAD + 2)
    addi    a3, s4, -2
    call    mc_mac_then_decrypt
    lw      t0, 388(sp)
    li      t1, 6
    bge     a0, t1, .Lrap_txt_dec
    j       .Lrap_acl_nxt
.Lrap_acl_nxt_r:
    lw      t0, 388(sp)
.Lrap_acl_nxt:
    addi    s7, s7, 40
    addi    t0, t0, 1
    j       .Lrap_acl_lp

.Lrap_txt_dec:
    mv      s4, a0                      /* dec_len */
    addi    s5, sp, 32                  /* plain_buf */
    lbu     t0, 4(s5)
    srli    t0, t0, 2
    li      t1, MC_TXT_TYPE_CLI_COMMAND
    bgtu    t0, t1, .Lrap_ret0
    li      t1, MC_TXT_TYPE_SIGNED_PLAIN
    beq     t0, t1, .Lrap_ret0
    mv      s6, t0                      /* txt_type */

    lbu     t2, 0(s5)
    lbu     t1, 1(s5); slli t1, t1, 8;  or t2, t2, t1
    lbu     t1, 2(s5); slli t1, t1, 16; or t2, t2, t1
    lbu     t1, 3(s5); slli t1, t1, 24; or t2, t2, t1
    lw      t3, 36(s7)
    bltu    t2, t3, .Lrap_ret1
    sw      t2, 36(s7)
    sw      t2, NODE_OFF_LAST_ADMIN_TS(s0)
    sw      t2, 388(sp)                 /* save sender_ts */

    addi    t1, s5, 5
    addi    t3, s4, -5
    li      t0, 0
1:  bgeu    t0, t3, 2f
    add     t4, t1, t0; lbu t4, 0(t4)
    beqz    t4, 2f
    addi    t0, t0, 1
    j       1b
2:  mv      s4, t0                      /* text_len */

    bnez    s6, .Lrap_run_cli
    beqz    s3, .Lrap_run_cli
    addi    sp, sp, -144
    mv      a0, sp; call mc_sha256_init
    mv      a0, sp; addi a1, sp, (144 + 32); addi a2, s4, 5; call mc_sha256_update
    mv      a0, sp; mv a1, s7; li a2, 32; call mc_sha256_update
    mv      a0, sp; addi a1, sp, 108; call mc_sha256_final
    sw      zero, 0(s3); sw zero, 4(s3); sw zero, 8(s3)
    li      t0, ((MC_PT_ACK << 2) | MC_ROUTE_FLOOD)
    sb      t0, PKT_OFF_HEADER(s3)
    li      t0, 4
    sh      t0, PKT_OFF_PAYLOAD_LEN(s3)
    lbu     t0, 108(sp); sb t0, (PKT_OFF_PAYLOAD + 0)(s3)
    lbu     t0, 109(sp); sb t0, (PKT_OFF_PAYLOAD + 1)(s3)
    lbu     t0, 110(sp); sb t0, (PKT_OFF_PAYLOAD + 2)(s3)
    lbu     t0, 111(sp); sb t0, (PKT_OFF_PAYLOAD + 3)(s3)
    addi    sp, sp, 144

.Lrap_run_cli:
    lw      t2, 388(sp)
    la      t0, g_rptr_cli_sender_ts
    sw      t2, 0(t0)

    mv      a0, s0
    addi    a1, s5, 5
    mv      a2, s4
    addi    a3, sp, (216 + 5)
    li      a4, 135
    call    mc_repeater_cli

    la      t0, g_rptr_cli_sender_ts
    sw      zero, 0(t0)

    beqz    a0, .Lrap_ret1
    beqz    s2, .Lrap_ret1
    mv      s4, a0                      /* reply_len */

    addi    t2, sp, 216
    lw      t0, NODE_OFF_RTC_SEC(s0)
    lw      t1, 388(sp)
    bne     t0, t1, 1f
    addi    t0, t0, 1
1:  sb      t0, 0(t2)
    srli    t1, t0, 8;  sb t1, 1(t2)
    srli    t1, t0, 16; sb t1, 2(t2)
    srli    t1, t0, 24; sb t1, 3(t2)
    li      t0, (MC_TXT_TYPE_CLI_DATA << 2)
    sb      t0, 4(t2)

    sw      zero, 0(s2); sw zero, 4(s2); sw zero, 8(s2)
    mv      a0, sp
    addi    a1, s2, (PKT_OFF_PAYLOAD + 2)
    mv      a2, t2
    addi    a3, s4, 5
    call    mc_encrypt_then_mac
    beqz    a0, .Lrap_ret1
    addi    a0, a0, 2
    sh      a0, PKT_OFF_PAYLOAD_LEN(s2)
    li      t0, ((MC_PT_TXT_MSG << 2) | MC_ROUTE_FLOOD)
    sb      t0, PKT_OFF_HEADER(s2)
    lbu     t0, 0(s7)
    sb      t0, (PKT_OFF_PAYLOAD + 0)(s2)
    lbu     t0, NODE_OFF_PUB_KEY(s0)
    sb      t0, (PKT_OFF_PAYLOAD + 1)(s2)
    j       .Lrap_ret1

/* --- MC_PT_CONTROL (0x0B): CTL_TYPE_NODE_DISCOVER_REQ (0x80) -> RESP (0x92) --- */
.Lrap_ctrl:
    beqz    s2, .Lrap_ret0
    lhu     s4, PKT_OFF_PAYLOAD_LEN(s1)
    li      t0, 6; bltu s4, t0, .Lrap_ret0
    addi    s5, s1, PKT_OFF_PAYLOAD
    lbu     t0, 0(s5)
    andi    t1, t0, 0xF0
    li      t2, CTL_TYPE_NODE_DISCOVER_REQ
    bne     t1, t2, .Lrap_ret0
    lbu     t1, 1(s5)
    andi    t1, t1, (1 << MC_ADV_TYPE_REPEATER)
    beqz    t1, .Lrap_ret0

    sw      zero, 0(s2); sw zero, 4(s2); sw zero, 8(s2)
    li      t1, ((MC_PT_CONTROL << 2) | MC_ROUTE_DIRECT)
    sb      t1, PKT_OFF_HEADER(s2)
    sb      zero, PKT_OFF_PATH_LEN(s2)
    andi    t0, t0, 1
    li      t3, 32
    beqz    t0, 1f
    li      t3, 8
1:  addi    t2, t3, 6
    sh      t2, PKT_OFF_PAYLOAD_LEN(s2)
    addi    s6, s2, PKT_OFF_PAYLOAD
    li      t0, (CTL_TYPE_NODE_DISCOVER_RESP | MC_ADV_TYPE_REPEATER)
    sb      t0, 0(s6)
    lbu     t0, PKT_OFF_SNR(s1)
    sb      t0, 1(s6)
    li      t1, 2
2:  add     t2, s5, t1; lbu t2, 0(t2); add t4, s6, t1; sb t2, 0(t4)
    addi    t1, t1, 1; li t2, 6; bltu t1, t2, 2b
    li      t1, 0
3:  addi    t2, s0, NODE_OFF_PUB_KEY; add t2, t2, t1; lbu t2, 0(t2)
    addi    t4, s6, 6; add t4, t4, t1; sb t2, 0(t4)
    addi    t1, t1, 1; bltu t1, t3, 3b
    j       .Lrap_ret1

/* --- MC_PT_REQ (0x00): GET_STATUS (0x01), GET_TELEMETRY (0x03), MCRS (0x70) --- */
.Lrap_req:
    beqz    s2, .Lrap_ret0
    lhu     s4, PKT_OFF_PAYLOAD_LEN(s1)
    li      t0, 20; bltu s4, t0, .Lrap_ret0
    li      t0, MC_MAX_PACKET_PAYLOAD; bgtu s4, t0, .Lrap_ret0
    lbu     t0, (PKT_OFF_PAYLOAD + 0)(s1)
    lbu     t1, NODE_OFF_PUB_KEY(s0)
    bne     t0, t1, .Lrap_ret0

    lbu     s5, (PKT_OFF_PAYLOAD + 1)(s1)
    la      t0, g_rptr_admin_cnt; lw s6, 0(t0)
    lw      t1, NODE_OFF_NEIGHBOR_COUNT(s0)
    li      t2, NEIGHBOR_MAX; bleu t1, t2, 1f; mv t1, t2
1:  add     t2, s6, t1
    sw      t2, 384(sp)                 /* total candidates */
    li      t0, 0
.Lrap_req_lp:
    lw      t2, 384(sp)
    bgeu    t0, t2, .Lrap_ret0
    bgeu    t0, s6, .Lrap_req_nbr
    la      t1, g_rptr_admin_acl
    li      t3, 40
    mul     t3, t0, t3
    add     s7, t1, t3
    j       .Lrap_req_chk
.Lrap_req_nbr:
    sub     t1, t0, s6
    li      t3, NEIGHBOR_STRIDE
    mul     t3, t1, t3
    addi    s7, s0, NODE_OFF_NEIGHBORS
    add     s7, s7, t3
.Lrap_req_chk:
    lbu     t1, 0(s7)
    bne     t1, s5, .Lrap_req_nxt
    sw      t0, 388(sp)
    addi    a0, s0, NODE_OFF_PRV_KEY
    mv      a1, s7
    mv      a2, sp
    call    mc_ed25519_key_exchange
    beqz    a0, .Lrap_req_nxt_r
    mv      a0, sp
    addi    a1, sp, 32
    addi    a2, s1, (PKT_OFF_PAYLOAD + 2)
    addi    a3, s4, -2
    call    mc_mac_then_decrypt
    lw      t0, 388(sp)
    li      t1, 5
    bge     a0, t1, .Lrap_req_dec
    j       .Lrap_req_nxt
.Lrap_req_nxt_r:
    lw      t0, 388(sp)
.Lrap_req_nxt:
    addi    t0, t0, 1
    j       .Lrap_req_lp

.Lrap_req_dec:
    mv      s4, a0
    addi    s5, sp, 32                  /* plain_buf */
    addi    s6, sp, 216                 /* reply_buf */
    li      t0, 0
1:  add     t1, s6, t0; sw zero, 0(t1); addi t0, t0, 4; li t2, 64; bltu t0, t2, 1b
    lbu     t0, 0(s5); sb t0, 0(s6)
    lbu     t0, 1(s5); sb t0, 1(s6)
    lbu     t0, 2(s5); sb t0, 2(s6)
    lbu     t0, 3(s5); sb t0, 3(s6)

    lbu     t0, 4(s5)
    li      t1, REQ_TYPE_GET_STATUS;    beq t0, t1, .Lrap_rq_status
    li      t1, REQ_TYPE_GET_TELEMETRY; beq t0, t1, .Lrap_rq_telem
    li      t1, MCRS_OPCODE;            beq t0, t1, .Lrap_rq_mcrs
    j       .Lrap_ret0

.Lrap_rq_status:
    lhu     t0, NODE_OFF_BATT_MV(s0); sh t0, 4(s6)
    li      t0, 0xFF90;               sh t0, 8(s6)
    li      t0, 0xFFAA;               sh t0, 10(s6)
    lw      t0, NODE_OFF_RX_COUNT(s0); sw t0, 12(s6)
    lw      t0, NODE_OFF_TX_COUNT(s0); sw t0, 16(s6)
    lw      t0, NODE_OFF_UPTIME_MS(s0); li t1, 1000; divu t0, t0, t1; sw t0, 24(s6)
    lw      t0, NODE_OFF_TX_COUNT(s0); sw t0, 28(s6)
    lw      t0, NODE_OFF_RX_COUNT(s0); sw t0, 36(s6)
    lw      t0, NODE_OFF_DUP_COUNT(s0); sh t0, 46(s6)
    lw      t0, NODE_OFF_ERR_COUNT(s0); sw t0, 52(s6)
    li      a3, 56
    j       .Lrap_rq_send

.Lrap_rq_telem:
    li      t0, 1;   sb t0, 4(s6)
    li      t0, 116; sb t0, 5(s6)
    lhu     t0, NODE_OFF_BATT_MV(s0); addi t0, t0, 5; li t1, 10; divu t0, t0, t1
    srli    t1, t0, 8; sb t1, 6(s6); sb t0, 7(s6)
    li      a3, 8
    j       .Lrap_rq_send

.Lrap_rq_mcrs:
    la      t0, mc_mcrs_handle_cmd; beqz t0, .Lrap_ret0
    mv      a0, s0
    addi    a1, s5, 4
    addi    a2, s4, -4
    addi    a3, s6, 4
    li      a4, 120
    jalr    ra, t0, 0
    beqz    a0, .Lrap_ret0
    addi    a3, a0, 4

.Lrap_rq_send:
    sw      zero, 0(s2); sw zero, 4(s2); sw zero, 8(s2)
    lbu     t0, PKT_OFF_HEADER(s1); andi t0, t0, MC_PH_ROUTE_MASK
    li      t1, 1; bgtu t0, t1, .Lrap_rq_direct
    lbu     t0, PKT_OFF_PATH_LEN(s1)
    srli    t1, t0, 6; li t2, 3; beq t1, t2, .Lrap_rq_direct
    addi    t1, t1, 1
    andi    t2, t0, MC_PATH_HASH_COUNT_MASK
    mul     t1, t1, t2                  /* path_bytes */
    add     t2, t1, a3; addi t2, t2, 2
    li      t4, 158; bgtu t2, t4, .Lrap_rq_direct

    addi    s5, sp, 32
    sb      t0, 0(s5)
    li      t0, 0
1:  bgeu    t0, t1, 2f
    addi    t2, s1, PKT_OFF_PATH; add t2, t2, t0; lbu t2, 0(t2)
    addi    t4, s5, 1; add t4, t4, t0; sb t2, 0(t4)
    addi    t0, t0, 1; j 1b
2:  addi    t4, t1, 1
    li      t0, MC_PT_RESPONSE; add t2, s5, t4; sb t0, 0(t2)
    addi    t4, t4, 1
    li      t0, 0
3:  bgeu    t0, a3, 4f
    add     t2, s6, t0; lbu t2, 0(t2)
    add     t5, s5, t4; add t5, t5, t0; sb t2, 0(t5)
    addi    t0, t0, 1; j 3b
4:  add     a3, t4, a3
    mv      a0, sp
    addi    a1, s2, (PKT_OFF_PAYLOAD + 2)
    mv      a2, s5
    call    mc_encrypt_then_mac
    addi    a0, a0, 2
    sh      a0, PKT_OFF_PAYLOAD_LEN(s2)
    li      t0, ((MC_PT_PATH << 2) | MC_ROUTE_FLOOD)
    sb      t0, PKT_OFF_HEADER(s2)
    lbu     t0, 0(s7); sb t0, (PKT_OFF_PAYLOAD + 0)(s2)
    lbu     t0, NODE_OFF_PUB_KEY(s0); sb t0, (PKT_OFF_PAYLOAD + 1)(s2)
    j       .Lrap_ret1

.Lrap_rq_direct:
    mv      a0, sp
    addi    a1, s2, (PKT_OFF_PAYLOAD + 2)
    mv      a2, s6
    call    mc_encrypt_then_mac
    addi    a0, a0, 2
    sh      a0, PKT_OFF_PAYLOAD_LEN(s2)
    li      t0, ((MC_PT_RESPONSE << 2) | MC_ROUTE_FLOOD)
    sb      t0, PKT_OFF_HEADER(s2)
    lbu     t0, 0(s7); sb t0, (PKT_OFF_PAYLOAD + 0)(s2)
    lbu     t0, NODE_OFF_PUB_KEY(s0); sb t0, (PKT_OFF_PAYLOAD + 1)(s2)

.Lrap_ret1:
    li      a0, 1
    j       .Lrap_ret
.Lrap_ret0:
    li      a0, 0
.Lrap_ret:
    lw      s7, 396(sp)
    lw      s6, 400(sp)
    lw      s5, 404(sp)
    lw      s4, 408(sp)
    lw      s3, 412(sp)
    lw      s2, 416(sp)
    lw      s1, 420(sp)
    lw      s0, 424(sp)
    lw      ra, 428(sp)
    addi    sp, sp, 432
    ret
.size mc_repeater_rx_admin_pkt, .-mc_repeater_rx_admin_pkt
