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

.weak mc_v119_cli_ext
.weak mc_v119_pw_conflict
.weak mc_timeserve_cli
.weak mc_cli_format_mcrs

.equ NODE_FLAG_ADVERT_PENDING,  0x0100
.equ NODE_FLAG_REBOOT_PENDING,  0x0200
.equ NODE_FLAG_RADIO_DIRTY,     0x0400

/* Phase 2 per-node config fields inside NodeState._pad (996..1015) */
.equ NODE_OFF_SEEN_SIZE,        1002    /* u16 (0 -> default 160; 160..512) */
.equ NODE_OFF_FLOOD_TTL,        1004    /* u8  (0=off, 5..60) */

.section .bss.repeater_ext, "aw", @nobits
.align 2
.globl g_rptr_owner_info
g_rptr_owner_info:   .space 64
.globl g_rptr_af
g_rptr_af:           .space 4
.globl g_rptr_af_set
g_rptr_af_set:       .space 4
.globl g_rptr_screen_mode
g_rptr_screen_mode: .space 1
.globl g_rptr_screen_dirty
g_rptr_screen_dirty:.space 1
.globl g_rptr_hash_dirty
g_rptr_hash_dirty:  .space 1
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
.Lstr_ver:          .asciz "ommesh-fw 1-rs"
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
.Lcmd_sscan:        .asciz "sensor scan"
.Lcmd_sensors:      .asciz "sensors"
.Lcmd_slist:        .asciz "sensor list"
.Lcmd_telem:        .asciz "telemetry"
.Lstr_no_i2c:       .asciz "no i2c sensors"
.Lstr_batt_pfx:     .asciz "batt="
.Lstr_mv_sfx:       .asciz "mV"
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
.Lcmd_clkreboot:    .asciz "clkreboot"
/* Phase 2 CLI commands & bug fixes (#22, #23, mcrs, fw, seen.size, flood.ttl) */
.Lcmd_mcrs:         .asciz "mcrs"
.Lcmd_fw:           .asciz "fw"
.Lcmd_fw_pfx:       .asciz "fw "
.Lcmd_set_gpass:    .asciz "set guest.password"
.Lcmd_set_gpass_sp: .asciz "set guest.password "
.Lcmd_get_gpass:    .asciz "get guest.password"
.Lstr_err_gpass_dup:.asciz "Error, must differ from admin and ro passwords"
.Lcmd_set_oinfo:    .asciz "set owner.info"
.Lcmd_set_oinfo_sp: .asciz "set owner.info "
.Lcmd_get_oinfo:    .asciz "get owner.info"
.Lcmd_set_seen:     .asciz "set seen.size "
.Lcmd_get_seen:     .asciz "get seen.size"
.Lcmd_set_fttl:     .asciz "set flood.ttl "
.Lcmd_get_fttl:     .asciz "get flood.ttl"
.Lcmd_get_phm:      .asciz "get path.hash.mode"
.Lcmd_set_phm:      .asciz "set path.hash.mode "
.Lstr_err_phm:      .asciz "Error, must be 0,1, or 2"
.Lcmd_set_af:       .asciz "set af "
.Lcmd_get_af:       .asciz "get af"
.Lcmd_get_dc:       .asciz "get dutycycle"
.Lcmd_set_dc:       .asciz "set dutycycle "
.Lstr_dc_err:       .asciz "ERROR: dutycycle must be 1-100"
.Lstr_mcrs_info:    .asciz "> MCRS v3 (ommesh-fw 1)"
.Lstr_fw_info:      .asciz "> fw ommesh-fw 1 (xiao-c6/repeater)"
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
    /* Optional "XX|" companion radio CLI tag (repeater.rs): strip & echo back */
    addi    sp, sp, -16
    sw      ra, 12(sp)
    beqz    a0, .Lcli_w_inner
    beqz    a1, .Lcli_w_inner
    beqz    a3, .Lcli_w_inner
1:  beqz    a2, .Lcli_w_inner
    lbu     t0, 0(a1)
    li      t1, ' '
    bne     t0, t1, 2f
    addi    a1, a1, 1
    addi    a2, a2, -1
    j       1b
2:  li      t0, 5
    bltu    a2, t0, .Lcli_w_inner
    lbu     t0, 2(a1)
    li      t1, '|'
    bne     t0, t1, .Lcli_w_inner
    li      t0, 3
    bltu    a4, t0, .Lcli_w_inner
    lbu     t0, 0(a1); sb t0, 0(a3)
    lbu     t0, 1(a1); sb t0, 1(a3)
    sb      t1, 2(a3)
    addi    a1, a1, 3
    addi    a2, a2, -3
    addi    a3, a3, 3
    addi    a4, a4, -3
    call    _mc_repeater_cli_inner
    beqz    a0, 3f
    addi    a0, a0, 3
3:  lw      ra, 12(sp)
    addi    sp, sp, 16
    ret
.Lcli_w_inner:
    call    _mc_repeater_cli_inner
    lw      ra, 12(sp)
    addi    sp, sp, 16
    ret
.size mc_repeater_cli, .-mc_repeater_cli

.type _mc_repeater_cli_inner, @function
_mc_repeater_cli_inner:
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

    /* 4. "get radio" -> "> <freq_mhz>.<3dig>,<bw_khz>.<1dig>,<sf>,<cr>" */
.Lchk_get_radio:
    la      a0, .Lcmd_get_radio
    call    .Lcli_eq
    beqz    a0, .Lchk_set_tx
    la      a0, .Lstr_prompt
    call    .Lcli_puts
    /* freq_mhz . 3dig */
    lw      s6, (NODE_OFF_RADIO + RCFG_OFF_FREQ_HZ)(s0)
    li      t0, 1000000
    divu    a0, s6, t0
    remu    s6, s6, t0
    call    .Lcli_put_u32
    li      a0, '.'
    call    .Lcli_putc
    li      t0, 1000
    divu    s6, s6, t0
    li      t0, 100
    divu    a0, s6, t0
    remu    s6, s6, t0
    addi    a0, a0, '0'
    call    .Lcli_putc
    li      t0, 10
    divu    a0, s6, t0
    remu    s6, s6, t0
    addi    a0, a0, '0'
    call    .Lcli_putc
    addi    a0, s6, '0'
    call    .Lcli_putc
    li      a0, ','
    call    .Lcli_putc
    /* bw_khz . 1dig */
    lw      s6, (NODE_OFF_RADIO + RCFG_OFF_BW_HZ)(s0)
    li      t0, 1000
    divu    a0, s6, t0
    remu    s6, s6, t0
    call    .Lcli_put_u32
    li      a0, '.'
    call    .Lcli_putc
    li      t0, 100
    divu    a0, s6, t0
    addi    a0, a0, '0'
    call    .Lcli_putc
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

    /* 6. "get freq" -> "> <freq_mhz>.<3dig>" */
.Lchk_get_freq:
    la      a0, .Lcmd_get_freq
    call    .Lcli_eq
    beqz    a0, .Lchk_clock
    la      a0, .Lstr_prompt
    call    .Lcli_puts
    lw      s6, (NODE_OFF_RADIO + RCFG_OFF_FREQ_HZ)(s0)
    li      t0, 1000000
    divu    a0, s6, t0
    remu    s6, s6, t0
    call    .Lcli_put_u32
    li      a0, '.'
    call    .Lcli_putc
    li      t0, 1000
    divu    s6, s6, t0
    li      t0, 100
    divu    a0, s6, t0
    remu    s6, s6, t0
    addi    a0, a0, '0'
    call    .Lcli_putc
    li      t0, 10
    divu    a0, s6, t0
    remu    s6, s6, t0
    addi    a0, a0, '0'
    call    .Lcli_putc
    addi    a0, s6, '0'
    call    .Lcli_putc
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

    /* 12. "reboot" / "clkreboot" */
.Lchk_reboot:
    la      a0, .Lcmd_reboot
    call    .Lcli_eq
    beqz    a0, .Lchk_clkreboot
    lhu     t0, NODE_OFF_FLAGS(s0)
    ori     t0, t0, NODE_FLAG_REBOOT_PENDING
    sh      t0, NODE_OFF_FLAGS(s0)
    la      a0, .Lstr_ok_reboot
    call    .Lcli_puts
    j       .Lcli_ret

.Lchk_clkreboot:
    la      a0, .Lcmd_clkreboot
    call    .Lcli_eq
    beqz    a0, .Lchk_mcrs
    li      t0, 1715806200
    sw      t0, NODE_OFF_RTC_SEC(s0)
    la      t0, mc_timesync_note_set
    beqz    t0, 1f
    mv      a0, s0
    li      a1, TIME_CLOCK_UNKNOWN
    jalr    ra, t0, 0
1:  lhu     t0, NODE_OFF_FLAGS(s0)
    li      t1, 0x0A00
    or      t0, t0, t1
    sh      t0, NODE_OFF_FLAGS(s0)
    la      a0, .Lstr_ok_reboot
    call    .Lcli_puts
    j       .Lcli_ret

    /* 13. "mcrs" — MCRS v3 build identity summary */
.Lchk_mcrs:
    la      a0, .Lcmd_mcrs
    call    .Lcli_eq
    beqz    a0, .Lchk_fw
    la      t0, mc_cli_format_mcrs
    beqz    t0, 1f
    mv      a0, s0
    mv      a1, s3
    mv      a2, s5
    jalr    ra, t0, 0
    mv      s4, a0
    j       .Lcli_ret
1:  la      a0, .Lstr_mcrs_info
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
    /* v1.19 (#4014): guest password must differ from admin and ro passwords */
    la      t0, mc_v119_pw_conflict
    beqz    t0, .Lsgp_no_chk
    mv      s6, a1
    mv      s7, a2
    mv      a0, s0
    mv      a1, s6
    mv      a2, s7
    li      a3, 1
    jalr    ra, t0, 0
    beqz    a0, .Lsgp_rest
    la      a0, .Lstr_err_gpass_dup
    call    .Lcli_puts
    j       .Lcli_ret
.Lsgp_rest:
    mv      a1, s6
    mv      a2, s7
.Lsgp_no_chk:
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
    la      t0, g_rptr_owner_info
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
    la      t1, g_rptr_owner_info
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
    la      a0, g_rptr_owner_info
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
    beqz    a0, .Lchk_get_phm
    la      a0, .Lstr_prompt
    call    .Lcli_puts
    lbu     a0, NODE_OFF_FLOOD_TTL(s0)
    call    .Lcli_put_u32
    j       .Lcli_ret

    /* 18b. "get path.hash.mode" / "set path.hash.mode <0|1|2>" */
.Lchk_get_phm:
    la      a0, .Lcmd_get_phm
    call    .Lcli_eq
    beqz    a0, .Lchk_set_phm
    la      a0, .Lstr_prompt
    call    .Lcli_puts
    lhu     a0, NODE_OFF_FLAGS(s0)
    srli    a0, a0, NODE_FLAG_HASH_MODE_SHIFT
    andi    a0, a0, 3
    call    .Lcli_put_u32
    j       .Lcli_ret

.Lchk_set_phm:
    la      a0, .Lcmd_set_phm
    call    .Lcli_prefix
    beqz    a0, .Lchk_set_af
    mv      a0, a1
    mv      a1, a2
    call    .Lcli_parse_u32
    beqz    a1, .Lphm_err
    li      t1, 2
    bgtu    a0, t1, .Lphm_err
    lhu     t0, NODE_OFF_FLAGS(s0)
    andi    t0, t0, ~NODE_FLAG_HASH_MODE_MASK
    slli    a0, a0, NODE_FLAG_HASH_MODE_SHIFT
    or      t0, t0, a0
    sh      t0, NODE_OFF_FLAGS(s0)
    la      t0, g_rptr_hash_dirty
    li      t1, 1
    sb      t1, 0(t0)
    la      a0, .Lstr_ok
    call    .Lcli_puts
    j       .Lcli_ret
.Lphm_err:
    la      a0, .Lstr_err_phm
    call    .Lcli_puts
    j       .Lcli_ret

    /* 19. FIX #23/#28: "set af <0..99>" / "get af" & "get/set dutycycle" */
.Lchk_set_af:
    la      a0, .Lcmd_set_af
    call    .Lcli_prefix
    beqz    a0, .Lchk_get_af
    mv      a0, a1
    mv      a1, a2
    call    .Lcli_parse_u32
    beqz    a1, .Lcli_bad_param
    li      t1, 99
    bgtu    a0, t1, .Lcli_out_range
    la      t0, g_rptr_af
    sw      a0, 0(t0)
    la      t0, g_rptr_af_set
    li      t1, 1
    sw      t1, 0(t0)
    la      a0, .Lstr_ok
    call    .Lcli_puts
    j       .Lcli_ret

.Lchk_get_af:
    la      a0, .Lcmd_get_af
    call    .Lcli_eq
    beqz    a0, .Lchk_get_dc
    la      a0, .Lstr_prompt
    call    .Lcli_puts
    la      t0, g_rptr_af_set
    lw      t1, 0(t0)
    li      a0, 1
    beqz    t1, .Lgaf_emit
    la      t0, g_rptr_af
    lw      a0, 0(t0)
.Lgaf_emit:
    call    .Lcli_put_u32
    j       .Lcli_ret

.Lchk_get_dc:
    la      a0, .Lcmd_get_dc
    call    .Lcli_eq
    beqz    a0, .Lchk_set_dc
    la      a0, .Lstr_prompt
    call    .Lcli_puts
    la      t0, g_rptr_af_set
    lw      t1, 0(t0)
    li      t2, 1
    beqz    t1, .Lgdc_calc
    la      t0, g_rptr_af
    lw      t2, 0(t0)
.Lgdc_calc:
    addi    t2, t2, 1
    li      t3, 100
    divu    a0, t3, t2
    call    .Lcli_put_u32
    li      a0, '%'
    call    .Lcli_putc
    j       .Lcli_ret

.Lchk_set_dc:
    la      a0, .Lcmd_set_dc
    call    .Lcli_prefix
    beqz    a0, .Lchk_clock_sync
    mv      a0, a1
    mv      a1, a2
    call    .Lcli_parse_u32
    beqz    a1, .Ldc_err
    beqz    a0, .Ldc_err
    li      t1, 100
    bgtu    a0, t1, .Ldc_err
    divu    t2, t1, a0
    addi    t2, t2, -1
    la      t0, g_rptr_af
    sw      t2, 0(t0)
    la      t0, g_rptr_af_set
    li      t1, 1
    sw      t1, 0(t0)
    la      a0, .Lstr_ok
    call    .Lcli_puts
    j       .Lcli_ret
.Ldc_err:
    la      a0, .Lstr_dc_err
    call    .Lcli_puts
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
    /* Gateway TimeServe CLI ("time beacon", "get/set time.{serve,beacon,server}") */
    la      t0, mc_timeserve_cli
    beqz    t0, 1f
    mv      a0, s0
    mv      a1, s1
    mv      a2, s2
    mv      a3, s3
    mv      a4, s5
    jalr    ra, t0, 0
    beqz    a0, 1f
    mv      s4, a0
    j       .Lcli_ret
1:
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
    beqz    a0, .Lchk_sscan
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

.Lchk_sscan:
    la      a0, .Lcmd_sscan; call .Lcli_eq
    beqz    a0, .Lchk_sensors
    la      a0, .Lstr_prompt; call .Lcli_puts
    la      t0, hal_sensors_format_scan; beqz t0, 1f
    add     a0, s3, s4; sub a1, s5, s4; jalr ra, t0, 0
    beqz    a0, 1f; add s4, s4, a0; j .Lcli_ret
1:  la      a0, .Lstr_no_i2c; call .Lcli_puts; j .Lcli_ret

.Lchk_sensors:
    la      a0, .Lcmd_sensors; call .Lcli_eq; bnez a0, 1f
    la      a0, .Lcmd_slist;   call .Lcli_eq; bnez a0, 1f
    la      a0, .Lcmd_telem;   call .Lcli_eq; beqz a0, .Lcli_unknown
1:  la      a0, .Lstr_prompt; call .Lcli_puts
    la      t0, hal_sensors_format_readings; beqz t0, 2f
    mv      a0, s0; add a1, s3, s4; sub a2, s5, s4; jalr ra, t0, 0
    beqz    a0, 2f; add s4, s4, a0; j .Lcli_ret
2:  la      a0, .Lstr_batt_pfx; call .Lcli_puts
    lhu     a0, NODE_OFF_BATT_MV(s0); call .Lcli_put_u32
    la      a0, .Lstr_mv_sfx; call .Lcli_puts; j .Lcli_ret

.Lcli_out_range:
    la      a0, .Lstr_err_range
    call    .Lcli_puts
    j       .Lcli_ret

.Lcli_bad_param:
    la      a0, .Lstr_err_param
    call    .Lcli_puts
    j       .Lcli_ret

.Lcli_unknown:
    la      t0, mc_v119_cli_ext
    beqz    t0, 1f
    mv      a0, s0
    mv      a1, s1
    mv      a2, s2
    mv      a3, s3
    mv      a4, s5
    jalr    ra, t0, 0
    beqz    a0, 1f
    mv      s4, a0
    j       .Lcli_ret
1:  la      a0, .Lstr_unknown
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
.size _mc_repeater_cli_inner, .-_mc_repeater_cli_inner

/* ============================================================================
 * Read-Only MCRS Repeater Blob Loader (ESP32-C6 meshcore partition)
 * u32 mc_repeater_load_mcrs_flash(NodeState *node, const FlashOps *fl,
 *                                 u32 data_base, u8 *scratch_4k) -> got_id
 * ============================================================================ */

.weak mc_timesync_note_set
.weak mc_timesync_build_req
.weak mc_timesync_get_mode
.weak mc_timesync_set_mode
.weak mc_timesync_get_clock_state
.weak mc_timesync_set_key
.weak hal_sensors_format_scan
.weak hal_sensors_format_readings
