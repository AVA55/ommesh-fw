/* ============================================================================
 * MeshCore Pure Xtensa LX7 Assembly — Repeater Text CLI Handler
 * Windowed ABI, dc232b + ESP32-S3 compatible (uses xt_udiv32, zero quou/remu).
 * ============================================================================ */

#undef BOARD_HELTEC_V4
#undef BOARD_HELTEC_V3
#undef BOARD_HELTEC_PAPER
#undef BOARD_T3S3
#include "meshcore_consts.inc"

    .bss
    .align 4
    .global g_owner_info
    .global g_rptr_seen_size
    .global g_rptr_flood_ttl
    .global g_rptr_af
g_owner_info:       .space 128
g_rptr_seen_size:   .space 4
g_rptr_flood_ttl:   .space 4
g_rptr_af:          .space 4
    .global g_rptr_cli_sender_ts
    .global g_rptr_ts_tx_pkt
    .global g_rptr_ts_tx_ready
g_rptr_cli_sender_ts: .space 4
g_rptr_ts_tx_pkt:   .space PKT_STRUCT_SIZE
g_rptr_ts_tx_ready: .space 4
    .global g_rptr_admin_cnt
    .global g_rptr_admin_acl
    .global g_rptr_screen_mode
    .global g_rptr_screen_dirty
g_rptr_admin_cnt:   .space 4
g_rptr_admin_acl:   .space (16 * 40)
g_rptr_screen_mode: .space 1
g_rptr_screen_dirty:.space 1
    .align 4

    .section .rodata
    .align 4
.Lstr_ver:          .asciz "ver"
.Lstr_ver_resp:     .asciz "v1.18.0-asm"
.Lstr_get_name:     .asciz "get name"
.Lstr_set_name:     .asciz "set name "
.Lstr_get_radio:    .asciz "get radio"
.Lstr_set_tx:       .asciz "set tx "
.Lstr_get_freq:     .asciz "get freq"
.Lstr_clock:        .asciz "clock"
.Lstr_clock_sync:   .asciz "clock sync"
.Lstr_time_sync:    .asciz "time sync"
.Lstr_time_sp:      .asciz "time "
.Lstr_get_tsync:    .asciz "get time.sync"
.Lstr_set_tsync:    .asciz "set time.sync "
.Lstr_get_tstat:    .asciz "get time.status"
.Lstr_get_scr:      .asciz "get screen"
.Lstr_set_scr:      .asciz "set screen "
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
.Lstr_stats:        .asciz "stats"
.Lstr_neighbors:    .asciz "neighbors"
.Lstr_advert:       .asciz "advert"
.Lstr_get_prv:      .asciz "get prv.key"
.Lstr_reboot:       .asciz "reboot"
.Lstr_mcrs:         .asciz "mcrs"
.Lstr_fw:           .asciz "fw"
.Lstr_set_gpass_eq: .asciz "set guest.password"
.Lstr_set_gpass_pf: .asciz "set guest.password "
.Lstr_get_gpass:    .asciz "get guest.password"
.Lstr_set_owner_eq: .asciz "set owner.info"
.Lstr_set_owner_pf: .asciz "set owner.info "
.Lstr_get_owner:    .asciz "get owner.info"
.Lstr_set_seen:     .asciz "set seen.size "
.Lstr_get_seen:     .asciz "get seen.size"
.Lstr_set_fttl:     .asciz "set flood.ttl "
.Lstr_get_fttl:     .asciz "get flood.ttl"
.Lstr_set_af:       .asciz "set af "
.Lstr_get_af:       .asciz "get af"

.Lstr_mcrs_resp:    .asciz "> MCRS v3 (v1.18.0-asm local, esp32s3/repeater, caps 0x3ffff)"
.Lstr_fw_resp:      .asciz "> v1.18.0-asm (trial: none)"
.Lstr_err_seen:     .asciz "Error: range is 160-512"

.Lstr_gt_sp:        .asciz "> "
.Lstr_ok:           .asciz "OK"
.Lstr_err_arg:      .asciz "Error: invalid arg"
.Lstr_err_tx:       .asciz "Error: tx out of range (-9..22)"
.Lstr_adv_ok:       .asciz "OK - Advert sent"
.Lstr_reb_ok:       .asciz "OK - rebooting"
.Lstr_unknown:      .asciz "Unknown command"
.Lstr_none:         .asciz "(none)"
.Lstr_st_rx:        .asciz "rx="
.Lstr_st_tx:        .asciz " tx="
.Lstr_st_fwd:       .asciz " fwd="
.Lstr_st_dup:       .asciz " dup="
.Lstr_st_err:       .asciz " err="
.Lstr_snr_eq:       .asciz " snr="
.Lstr_get_pub:      .asciz "get public.key"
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
.Lhex_chars:        .ascii "0123456789abcdef"

    .text

/* ----------------------------------------------------------------------------
 * Helper: u32 cli_append_cstr(u8 *resp, u32 cap, u32 pos, const char *s)
 *   a2=resp, a3=cap, a4=pos, a5=s -> returns new pos in a2
 * ---------------------------------------------------------------------------- */
    .align 4
    .type cli_append_cstr, @function
cli_append_cstr:
    entry   sp, 16
.Lacs_loop:
    l8ui    a8, a5, 0
    beqz    a8, .Lacs_done
    bgeu    a4, a3, .Lacs_done
    add     a9, a2, a4
    s8i     a8, a9, 0
    addi    a4, a4, 1
    addi    a5, a5, 1
    j       .Lacs_loop
.Lacs_done:
    mov     a2, a4
    retw.n
    .size cli_append_cstr, .-cli_append_cstr


/* ----------------------------------------------------------------------------
 * Helper: u32 cli_append_byte(u8 *resp, u32 cap, u32 pos, u8 ch)
 *   a2=resp, a3=cap, a4=pos, a5=ch -> returns new pos in a2
 * ---------------------------------------------------------------------------- */
    .align 4
    .type cli_append_byte, @function
cli_append_byte:
    entry   sp, 16
    bgeu    a4, a3, .Lab_full
    add     a8, a2, a4
    s8i     a5, a8, 0
    addi    a4, a4, 1
.Lab_full:
    mov     a2, a4
    retw.n
    .size cli_append_byte, .-cli_append_byte


/* ----------------------------------------------------------------------------
 * Helper: u32 cli_append_u32(u8 *resp, u32 cap, u32 pos, u32 val)
 *   a2=resp, a3=cap, a4=pos, a5=val -> returns new pos in a2
 *   Stack frame: [0..15] tmp digits, [16..47] save area (32B)
 * ---------------------------------------------------------------------------- */
    .align 4
    .type cli_append_u32, @function
cli_append_u32:
    entry   sp, 48

    movi    a6, 0                   /* digit count */
    bnez    a5, .Lau_loop
    movi    a8, '0'
    s8i     a8, sp, 0
    movi    a6, 1
    j       .Lau_emit

.Lau_loop:
    beqz    a5, .Lau_emit
    mov     a10, a5
    movi    a11, 10
    call8   xt_udiv32               /* a10 = val/10, a11 = val%10 */
    mov     a5, a10
    addi    a11, a11, '0'
    add     a8, sp, a6
    s8i     a11, a8, 0
    addi    a6, a6, 1
    j       .Lau_loop

.Lau_emit:
    beqz    a6, .Lau_done
    addi    a6, a6, -1
    bgeu    a4, a3, .Lau_done
    add     a8, sp, a6
    l8ui    a9, a8, 0
    add     a10, a2, a4
    s8i     a9, a10, 0
    addi    a4, a4, 1
    j       .Lau_emit

.Lau_done:
    mov     a2, a4
    retw.n
    .size cli_append_u32, .-cli_append_u32


/* ----------------------------------------------------------------------------
 * Helper: u32 cli_append_u32_pad3(u8 *resp, u32 cap, u32 pos, u32 val)
 *   Appends exactly 3 decimal digits (000..999).
 * ---------------------------------------------------------------------------- */
    .align 4
    .type cli_append_u32_pad3, @function
cli_append_u32_pad3:
    entry   sp, 32

    mov     a10, a5
    movi    a11, 100
    call8   xt_udiv32               /* a10 = hundreds, a11 = rem */
    mov     a6, a11
    addi    a13, a10, '0'
    mov     a10, a2
    mov     a11, a3
    mov     a12, a4
    call8   cli_append_byte
    mov     a4, a10

    mov     a10, a6
    movi    a11, 10
    call8   xt_udiv32               /* a10 = tens, a11 = ones */
    mov     a6, a11
    addi    a13, a10, '0'
    mov     a10, a2
    mov     a11, a3
    mov     a12, a4
    call8   cli_append_byte
    mov     a4, a10

    addi    a13, a6, '0'
    mov     a10, a2
    mov     a11, a3
    mov     a12, a4
    call8   cli_append_byte
    mov     a2, a10
    retw.n
    .size cli_append_u32_pad3, .-cli_append_u32_pad3


/* ----------------------------------------------------------------------------
 * Helper: u32 cli_append_i32(u8 *resp, u32 cap, u32 pos, i32 val)
 * ---------------------------------------------------------------------------- */
    .align 4
    .type cli_append_i32, @function
cli_append_i32:
    entry   sp, 32
    bgez    a5, .Lai_pos
    mov     a10, a2
    mov     a11, a3
    mov     a12, a4
    movi    a13, '-'
    call8   cli_append_byte
    mov     a4, a10
    neg     a5, a5
.Lai_pos:
    mov     a10, a2
    mov     a11, a3
    mov     a12, a4
    mov     a13, a5
    call8   cli_append_u32
    mov     a2, a10
    retw.n
    .size cli_append_i32, .-cli_append_i32


/* ----------------------------------------------------------------------------
 * Helper: u32 cli_append_hex(u8 *resp, u32 cap, u32 pos, const u8 *src, u32 len)
 *   a2=resp, a3=cap, a4=pos, a5=src, a6=len -> returns new pos in a2
 * ---------------------------------------------------------------------------- */
    .align 4
    .type cli_append_hex, @function
cli_append_hex:
    entry   sp, 16
    movi    a7, .Lhex_chars
.Lah_loop:
    beqz    a6, .Lah_done
    l8ui    a8, a5, 0
    extui   a9, a8, 4, 4
    add     a9, a7, a9
    l8ui    a10, a9, 0
    bgeu    a4, a3, .Lah_done
    add     a11, a2, a4
    s8i     a10, a11, 0
    addi    a4, a4, 1

    extui   a9, a8, 0, 4
    add     a9, a7, a9
    l8ui    a10, a9, 0
    bgeu    a4, a3, .Lah_done
    add     a11, a2, a4
    s8i     a10, a11, 0
    addi    a4, a4, 1

    addi    a5, a5, 1
    addi    a6, a6, -1
    j       .Lah_loop
.Lah_done:
    mov     a2, a4
    retw.n
    .size cli_append_hex, .-cli_append_hex


/* ----------------------------------------------------------------------------
 * Helper: u32 cli_eq(const u8 *cmd, u32 len, const char *lit)
 *   Returns 1 if (cmd, len) == lit, else 0.
 * ---------------------------------------------------------------------------- */
    .align 4
    .type cli_eq, @function
cli_eq:
    entry   sp, 16
    movi    a5, 0
.Leq_loop:
    add     a8, a4, a5
    l8ui    a9, a8, 0
    beqz    a9, .Leq_end
    bgeu    a5, a3, .Leq_no
    add     a10, a2, a5
    l8ui    a11, a10, 0
    bne     a9, a11, .Leq_no
    addi    a5, a5, 1
    j       .Leq_loop
.Leq_end:
    bne     a5, a3, .Leq_no
    movi    a2, 1
    retw.n
.Leq_no:
    movi    a2, 0
    retw.n
    .size cli_eq, .-cli_eq


/* ----------------------------------------------------------------------------
 * Helper: u32 cli_prefix(const u8 *cmd, u32 len, const char *lit)
 *   Returns strlen(lit) if (cmd, len) starts with lit, else 0.
 * ---------------------------------------------------------------------------- */
    .align 4
    .type cli_prefix, @function
cli_prefix:
    entry   sp, 16
    movi    a5, 0
.Lpf_loop:
    add     a8, a4, a5
    l8ui    a9, a8, 0
    beqz    a9, .Lpf_yes
    bgeu    a5, a3, .Lpf_no
    add     a10, a2, a5
    l8ui    a11, a10, 0
    bne     a9, a11, .Lpf_no
    addi    a5, a5, 1
    j       .Lpf_loop
.Lpf_yes:
    mov     a2, a5
    retw.n
.Lpf_no:
    movi    a2, 0
    retw.n
    .size cli_prefix, .-cli_prefix


/* ----------------------------------------------------------------------------
 * Helper: (i32 val, u32 ok) cli_parse_i32(const u8 *s, u32 len)
 *   Returns a2 = signed value, a3 = 1 if valid else 0.
 * ---------------------------------------------------------------------------- */
    .align 4
    .type cli_parse_i32, @function
cli_parse_i32:
    entry   sp, 16
    beqz    a3, .Lpi_bad
    movi    a4, 0                   /* neg = 0 */
    movi    a5, 0                   /* val = 0 */
    movi    a6, 0                   /* digits = 0 */

    l8ui    a8, a2, 0
    movi    a9, '-'
    bne     a8, a9, .Lpi_loop
    movi    a4, 1
    addi    a2, a2, 1
    addi    a3, a3, -1

.Lpi_loop:
    beqz    a3, .Lpi_done
    l8ui    a8, a2, 0
    movi    a9, '0'
    bltu    a8, a9, .Lpi_bad
    movi    a9, '9'
    bltu    a9, a8, .Lpi_bad
    addi    a8, a8, -'0'
    movi    a9, 10
    mull    a5, a5, a9
    add     a5, a5, a8
    addi    a6, a6, 1
    addi    a2, a2, 1
    addi    a3, a3, -1
    j       .Lpi_loop

.Lpi_done:
    beqz    a6, .Lpi_bad
    beqz    a4, .Lpi_ok
    neg     a5, a5
.Lpi_ok:
    mov     a2, a5
    movi    a3, 1
    retw.n
.Lpi_bad:
    movi    a2, 0
    movi    a3, 0
    retw.n
    .size cli_parse_i32, .-cli_parse_i32


/* ----------------------------------------------------------------------------
 * u32 mc_repeater_cli(NodeState *node, const u8 *cmd, u32 cmd_len,
 *                     u8 *resp, u32 resp_cap)
 *   a2 = node, a3 = cmd, a4 = cmd_len, a5 = resp, a6 = resp_cap
 *   Returns response byte length.
 *   Stack frame (48 bytes): [0..15] locals, [16..47] save area (32B).
 * ---------------------------------------------------------------------------- */
    .align 4
    .global mc_repeater_cli
    .type mc_repeater_cli, @function
mc_repeater_cli:
    entry   sp, 48

    /* Trim trailing \r, \n, space, tab */
.Lcli_rtrim:
    beqz    a4, .Lcli_ltrim
    addi    a8, a4, -1
    add     a9, a3, a8
    l8ui    a10, a9, 0
    movi    a11, ' '
    beq     a10, a11, .Lcli_rtrim_pop
    movi    a11, '\r'
    beq     a10, a11, .Lcli_rtrim_pop
    movi    a11, '\n'
    beq     a10, a11, .Lcli_rtrim_pop
    movi    a11, '\t'
    bne     a10, a11, .Lcli_ltrim
.Lcli_rtrim_pop:
    mov     a4, a8
    j       .Lcli_rtrim

    /* Trim leading space/tab */
.Lcli_ltrim:
    beqz    a4, .Lcli_unknown
    l8ui    a10, a3, 0
    movi    a11, ' '
    beq     a10, a11, .Lcli_ltrim_pop
    movi    a11, '\t'
    bne     a10, a11, .Lcli_dispatch
.Lcli_ltrim_pop:
    addi    a3, a3, 1
    addi    a4, a4, -1
    j       .Lcli_ltrim

.Lcli_dispatch:
    /* 1. "ver" */
    mov     a10, a3
    mov     a11, a4
    movi    a12, .Lstr_ver
    call8   cli_eq
    beqz    a10, .Lcli_chk_get_name
    mov     a10, a5
    mov     a11, a6
    movi    a12, 0
    movi    a13, .Lstr_ver_resp
    call8   cli_append_cstr
    mov     a2, a10
    retw.n

.Lcli_chk_get_name:
    /* 2. "get name" */
    mov     a10, a3
    mov     a11, a4
    movi    a12, .Lstr_get_name
    call8   cli_eq
    beqz    a10, .Lcli_chk_set_name
    mov     a10, a5
    mov     a11, a6
    movi    a12, 0
    movi    a13, .Lstr_gt_sp
    call8   cli_append_cstr
    mov     a12, a10
    mov     a10, a5
    mov     a11, a6
    addi    a13, a2, NODE_OFF_NAME
    call8   cli_append_cstr
    mov     a2, a10
    retw.n

.Lcli_chk_set_name:
    /* 3. "set name <name>" */
    mov     a10, a3
    mov     a11, a4
    movi    a12, .Lstr_set_name
    call8   cli_prefix
    beqz    a10, .Lcli_chk_get_radio
    add     a8, a3, a10             /* name ptr */
    sub     a9, a4, a10             /* name len */
    beqz    a9, .Lcli_err_arg
    movi    a11, 31
    bgeu    a11, a9, .Lcli_sname_ok
    mov     a9, a11
.Lcli_sname_ok:
    addi    a12, a2, NODE_OFF_NAME
    mov     a13, a9
.Lcli_sname_cp:
    l8ui    a14, a8, 0
    s8i     a14, a12, 0
    addi    a8, a8, 1
    addi    a12, a12, 1
    addi    a13, a13, -1
    bnez    a13, .Lcli_sname_cp
    movi    a14, 0
    s8i     a14, a12, 0             /* NUL terminate */
    j       .Lcli_ret_ok

.Lcli_chk_get_radio:
    /* 4. "get radio" -> "> <freq_mhz>.<khz>,<bw_khz>.<hz>,<sf>,<cr>" */
    mov     a10, a3
    mov     a11, a4
    movi    a12, .Lstr_get_radio
    call8   cli_eq
    beqz    a10, .Lcli_chk_set_tx

    mov     a10, a5
    mov     a11, a6
    movi    a12, 0
    movi    a13, .Lstr_gt_sp
    call8   cli_append_cstr
    mov     a7, a10                 /* pos in a7 */

    /* freq_khz = freq_hz / 1000 */
    l32i    a10, a2, NODE_OFF_RADIO + RCFG_OFF_FREQ_HZ
    movi    a11, 1000
    call8   xt_udiv32               /* a10 = freq_khz */
    movi    a11, 1000
    call8   xt_udiv32               /* a10 = MHz, a11 = kHz rem (0..999) */
    s32i    a11, sp, 0              /* save kHz rem */
    mov     a13, a10
    mov     a10, a5
    mov     a11, a6
    mov     a12, a7
    call8   cli_append_u32
    mov     a12, a10
    mov     a10, a5
    mov     a11, a6
    movi    a13, '.'
    call8   cli_append_byte
    mov     a12, a10
    mov     a10, a5
    mov     a11, a6
    l32i    a13, sp, 0
    call8   cli_append_u32_pad3
    mov     a12, a10
    mov     a10, a5
    mov     a11, a6
    movi    a13, ','
    call8   cli_append_byte
    mov     a7, a10

    /* bw_hz -> bw_khz . rem3 */
    l32i    a10, a2, NODE_OFF_RADIO + RCFG_OFF_BW_HZ
    movi    a11, 1000
    call8   xt_udiv32               /* a10 = bw_khz, a11 = bw_rem_hz */
    s32i    a11, sp, 0
    mov     a13, a10
    mov     a10, a5
    mov     a11, a6
    mov     a12, a7
    call8   cli_append_u32
    mov     a12, a10
    mov     a10, a5
    mov     a11, a6
    movi    a13, '.'
    call8   cli_append_byte
    mov     a12, a10
    mov     a10, a5
    mov     a11, a6
    l32i    a13, sp, 0
    call8   cli_append_u32_pad3
    mov     a12, a10
    mov     a10, a5
    mov     a11, a6
    movi    a13, ','
    call8   cli_append_byte
    mov     a7, a10

    /* sf */
    mov     a10, a5
    mov     a11, a6
    mov     a12, a7
    l8ui    a13, a2, NODE_OFF_RADIO + RCFG_OFF_SF
    call8   cli_append_u32
    mov     a12, a10
    mov     a10, a5
    mov     a11, a6
    movi    a13, ','
    call8   cli_append_byte
    mov     a12, a10

    /* cr */
    mov     a10, a5
    mov     a11, a6
    l8ui    a13, a2, NODE_OFF_RADIO + RCFG_OFF_CR
    call8   cli_append_u32
    mov     a2, a10
    retw.n

.Lcli_chk_set_tx:
    /* 5. "set tx <dbm>" */
    mov     a10, a3
    mov     a11, a4
    movi    a12, .Lstr_set_tx
    call8   cli_prefix
    beqz    a10, .Lcli_chk_get_freq
    add     a12, a3, a10
    sub     a13, a4, a10
    mov     a10, a12
    mov     a11, a13
    call8   cli_parse_i32           /* a10 = val, a11 = ok */
    beqz    a11, .Lcli_err_tx
    movi    a8, -9
    blt     a10, a8, .Lcli_err_tx
    movi    a8, 22
    blt     a8, a10, .Lcli_err_tx
    s8i     a10, a2, NODE_OFF_RADIO + RCFG_OFF_TX_POWER
    j       .Lcli_ret_ok

.Lcli_err_tx:
    mov     a10, a5
    mov     a11, a6
    movi    a12, 0
    movi    a13, .Lstr_err_tx
    call8   cli_append_cstr
    mov     a2, a10
    retw.n

.Lcli_chk_get_freq:
    /* 6. "get freq" -> "> <MHz>.<kHz3>" */
    mov     a10, a3
    mov     a11, a4
    movi    a12, .Lstr_get_freq
    call8   cli_eq
    beqz    a10, .Lcli_chk_clock

    mov     a10, a5
    mov     a11, a6
    movi    a12, 0
    movi    a13, .Lstr_gt_sp
    call8   cli_append_cstr
    mov     a7, a10

    l32i    a10, a2, NODE_OFF_RADIO + RCFG_OFF_FREQ_HZ
    movi    a11, 1000
    call8   xt_udiv32
    movi    a11, 1000
    call8   xt_udiv32               /* a10 = MHz, a11 = kHz */
    s32i    a11, sp, 0
    mov     a13, a10
    mov     a10, a5
    mov     a11, a6
    mov     a12, a7
    call8   cli_append_u32
    mov     a12, a10
    mov     a10, a5
    mov     a11, a6
    movi    a13, '.'
    call8   cli_append_byte
    mov     a12, a10
    mov     a10, a5
    mov     a11, a6
    l32i    a13, sp, 0
    call8   cli_append_u32_pad3
    mov     a2, a10
    retw.n

.Lcli_chk_clock:
    /* 7. "clock" -> "> <rtc_sec>" */
    mov     a10, a3
    mov     a11, a4
    movi    a12, .Lstr_clock
    call8   cli_eq
    beqz    a10, .Lcli_chk_stats

    mov     a10, a5
    mov     a11, a6
    movi    a12, 0
    movi    a13, .Lstr_gt_sp
    call8   cli_append_cstr
    mov     a12, a10
    mov     a10, a5
    mov     a11, a6
    l32i    a13, a2, NODE_OFF_RTC_SEC
    call8   cli_append_u32
    mov     a2, a10
    retw.n

.Lcli_chk_stats:
    /* 8. "stats" -> "rx=N tx=N fwd=N dup=N err=N" */
    mov     a10, a3
    mov     a11, a4
    movi    a12, .Lstr_stats
    call8   cli_eq
    beqz    a10, .Lcli_chk_neighbors

    mov     a10, a5
    mov     a11, a6
    movi    a12, 0
    movi    a13, .Lstr_st_rx
    call8   cli_append_cstr
    mov     a12, a10
    mov     a10, a5
    mov     a11, a6
    l32i    a13, a2, NODE_OFF_RX_COUNT
    call8   cli_append_u32
    mov     a12, a10

    mov     a10, a5
    mov     a11, a6
    movi    a13, .Lstr_st_tx
    call8   cli_append_cstr
    mov     a12, a10
    mov     a10, a5
    mov     a11, a6
    l32i    a13, a2, NODE_OFF_TX_COUNT
    call8   cli_append_u32
    mov     a12, a10

    mov     a10, a5
    mov     a11, a6
    movi    a13, .Lstr_st_fwd
    call8   cli_append_cstr
    mov     a12, a10
    mov     a10, a5
    mov     a11, a6
    l32i    a13, a2, NODE_OFF_FWD_COUNT
    call8   cli_append_u32
    mov     a12, a10

    mov     a10, a5
    mov     a11, a6
    movi    a13, .Lstr_st_dup
    call8   cli_append_cstr
    mov     a12, a10
    mov     a10, a5
    mov     a11, a6
    l32i    a13, a2, NODE_OFF_DUP_COUNT
    call8   cli_append_u32
    mov     a12, a10

    mov     a10, a5
    mov     a11, a6
    movi    a13, .Lstr_st_err
    call8   cli_append_cstr
    mov     a12, a10
    mov     a10, a5
    mov     a11, a6
    l32i    a13, a2, NODE_OFF_ERR_COUNT
    call8   cli_append_u32
    mov     a2, a10
    retw.n

.Lcli_chk_neighbors:
    /* 9. "neighbors" */
    mov     a10, a3
    mov     a11, a4
    movi    a12, .Lstr_neighbors
    call8   cli_eq
    beqz    a10, .Lcli_chk_advert

    l32i    a8, a2, NODE_OFF_NEIGHBOR_COUNT
    bnez    a8, .Lcli_nbr_list
    mov     a10, a5
    mov     a11, a6
    movi    a12, 0
    movi    a13, .Lstr_none
    call8   cli_append_cstr
    mov     a2, a10
    retw.n

.Lcli_nbr_list:
    movi    a9, NEIGHBOR_MAX
    bgeu    a9, a8, .Lcli_nbr_ok
    mov     a8, a9
.Lcli_nbr_ok:
    s32i    a8, sp, 0               /* total neighbors */
    movi    a8, 0
    s32i    a8, sp, 4               /* idx = 0 */
    movi    a8, NODE_OFF_NEIGHBORS
    add     a8, a2, a8
    s32i    a8, sp, 8               /* slot ptr */
    movi    a7, 0                   /* pos = 0 */

.Lcli_nbr_loop:
    l32i    a8, sp, 4
    l32i    a9, sp, 0
    bgeu    a8, a9, .Lcli_nbr_done
    beqz    a8, .Lcli_nbr_item
    mov     a10, a5
    mov     a11, a6
    mov     a12, a7
    movi    a13, '\n'
    call8   cli_append_byte
    mov     a7, a10

.Lcli_nbr_item:
    /* 4-byte (8 hex char) pubkey prefix + " snr=" + snr */
    mov     a10, a5
    mov     a11, a6
    mov     a12, a7
    l32i    a13, sp, 8
    movi    a14, 4
    call8   cli_append_hex
    mov     a12, a10
    mov     a10, a5
    mov     a11, a6
    movi    a13, .Lstr_snr_eq
    call8   cli_append_cstr
    mov     a12, a10
    l32i    a8, sp, 8
    l8ui    a13, a8, 36
    slli    a13, a13, 24
    srai    a13, a13, 24            /* sign-extend i8 snr */
    mov     a10, a5
    mov     a11, a6
    call8   cli_append_i32
    mov     a7, a10

    l32i    a8, sp, 4
    addi    a8, a8, 1
    s32i    a8, sp, 4
    l32i    a8, sp, 8
    addi    a8, a8, NEIGHBOR_STRIDE
    s32i    a8, sp, 8
    j       .Lcli_nbr_loop

.Lcli_nbr_done:
    mov     a2, a7
    retw.n

.Lcli_chk_advert:
    /* 10. "advert" */
    mov     a10, a3
    mov     a11, a4
    movi    a12, .Lstr_advert
    call8   cli_eq
    beqz    a10, .Lcli_chk_prv
    mov     a10, a5
    mov     a11, a6
    movi    a12, 0
    movi    a13, .Lstr_adv_ok
    call8   cli_append_cstr
    mov     a2, a10
    retw.n

.Lcli_chk_prv:
    /* 11. "get prv.key" -> "> <128 hex chars>" */
    mov     a10, a3
    mov     a11, a4
    movi    a12, .Lstr_get_prv
    call8   cli_eq
    beqz    a10, .Lcli_chk_pub
    mov     a10, a5
    mov     a11, a6
    movi    a12, 0
    movi    a13, .Lstr_gt_sp
    call8   cli_append_cstr
    mov     a12, a10
    mov     a10, a5
    mov     a11, a6
    addi    a13, a2, NODE_OFF_PRV_KEY
    movi    a14, MC_PRV_KEY_SIZE
    call8   cli_append_hex
    mov     a2, a10
    retw.n

.Lcli_chk_pub:
    /* 11b. "get public.key" -> "> <64 hex chars>" */
    mov     a10, a3
    mov     a11, a4
    movi    a12, .Lstr_get_pub
    call8   cli_eq
    beqz    a10, .Lcli_chk_reboot
    mov     a10, a5
    mov     a11, a6
    movi    a12, 0
    movi    a13, .Lstr_gt_sp
    call8   cli_append_cstr
    mov     a12, a10
    mov     a10, a5
    mov     a11, a6
    addi    a13, a2, NODE_OFF_PUB_KEY
    movi    a14, MC_PUB_KEY_SIZE
    call8   cli_append_hex
    mov     a2, a10
    retw.n

.Lcli_chk_reboot:
    /* 12. "reboot" */
    mov     a10, a3
    mov     a11, a4
    movi    a12, .Lstr_reboot
    call8   cli_eq
    beqz    a10, .Lcli_chk_mcrs
    mov     a10, a5
    mov     a11, a6
    movi    a12, 0
    movi    a13, .Lstr_reb_ok
    call8   cli_append_cstr
    mov     a2, a10
    retw.n

.Lcli_chk_mcrs:
    /* 13. "mcrs" */
    mov     a10, a3
    mov     a11, a4
    movi    a12, .Lstr_mcrs
    call8   cli_eq
    beqz    a10, .Lcli_chk_fw
    mov     a10, a5
    mov     a11, a6
    movi    a12, 0
    movi    a13, .Lstr_mcrs_resp
    call8   cli_append_cstr
    mov     a2, a10
    retw.n

.Lcli_chk_fw:
    /* 14. "fw" */
    mov     a10, a3
    mov     a11, a4
    movi    a12, .Lstr_fw
    call8   cli_eq
    beqz    a10, .Lcli_chk_set_gpass_eq
    mov     a10, a5
    mov     a11, a6
    movi    a12, 0
    movi    a13, .Lstr_fw_resp
    call8   cli_append_cstr
    mov     a2, a10
    retw.n

.Lcli_chk_set_gpass_eq:
    /* 15. FIX #22: "set guest.password" (empty reset without trailing space!) */
    mov     a10, a3
    mov     a11, a4
    movi    a12, .Lstr_set_gpass_eq
    call8   cli_eq
    beqz    a10, .Lcli_chk_set_gpass_pf
    movi    a8, 0
    movi    a9, NODE_OFF_GUEST_PASS
    add     a9, a2, a9
    s8i     a8, a9, 0
    j       .Lcli_ret_ok

.Lcli_chk_set_gpass_pf:
    /* 16. "set guest.password <val>" */
    mov     a10, a3
    mov     a11, a4
    movi    a12, .Lstr_set_gpass_pf
    call8   cli_prefix
    beqz    a10, .Lcli_chk_get_gpass
    add     a8, a3, a10             /* val ptr */
    sub     a9, a4, a10             /* val len */
    movi    a11, 15
    bgeu    a11, a9, .Lcli_sgp_ok
    mov     a9, a11
.Lcli_sgp_ok:
    movi    a12, NODE_OFF_GUEST_PASS
    add     a12, a2, a12
    mov     a13, a9
    beqz    a13, .Lcli_sgp_nul
.Lcli_sgp_cp:
    l8ui    a14, a8, 0
    s8i     a14, a12, 0
    addi    a8, a8, 1
    addi    a12, a12, 1
    addi    a13, a13, -1
    bnez    a13, .Lcli_sgp_cp
.Lcli_sgp_nul:
    movi    a14, 0
    s8i     a14, a12, 0
    j       .Lcli_ret_ok

.Lcli_chk_get_gpass:
    /* 17. "get guest.password" */
    mov     a10, a3
    mov     a11, a4
    movi    a12, .Lstr_get_gpass
    call8   cli_eq
    beqz    a10, .Lcli_chk_set_owner_eq
    mov     a10, a5
    mov     a11, a6
    movi    a12, 0
    movi    a13, .Lstr_gt_sp
    call8   cli_append_cstr
    mov     a12, a10
    mov     a10, a5
    mov     a11, a6
    movi    a13, NODE_OFF_GUEST_PASS
    add     a13, a2, a13
    call8   cli_append_cstr
    mov     a2, a10
    retw.n

.Lcli_chk_set_owner_eq:
    /* 18. FIX #22: "set owner.info" (empty reset without trailing space!) */
    mov     a10, a3
    mov     a11, a4
    movi    a12, .Lstr_set_owner_eq
    call8   cli_eq
    beqz    a10, .Lcli_chk_set_owner_pf
    movi    a8, g_owner_info
    movi    a9, 0
    s8i     a9, a8, 0
    j       .Lcli_ret_ok

.Lcli_chk_set_owner_pf:
    /* 19. "set owner.info <val>" (maps '|' -> '\n') */
    mov     a10, a3
    mov     a11, a4
    movi    a12, .Lstr_set_owner_pf
    call8   cli_prefix
    beqz    a10, .Lcli_chk_get_owner
    add     a8, a3, a10
    sub     a9, a4, a10
    movi    a11, 127
    bgeu    a11, a9, .Lcli_sow_ok
    mov     a9, a11
.Lcli_sow_ok:
    movi    a12, g_owner_info
    mov     a13, a9
    beqz    a13, .Lcli_sow_nul
.Lcli_sow_cp:
    l8ui    a14, a8, 0
    movi    a15, '|'
    bne     a14, a15, .Lcli_sow_st
    movi    a14, '\n'
.Lcli_sow_st:
    s8i     a14, a12, 0
    addi    a8, a8, 1
    addi    a12, a12, 1
    addi    a13, a13, -1
    bnez    a13, .Lcli_sow_cp
.Lcli_sow_nul:
    movi    a14, 0
    s8i     a14, a12, 0
    j       .Lcli_ret_ok

.Lcli_chk_get_owner:
    /* 20. "get owner.info" */
    mov     a10, a3
    mov     a11, a4
    movi    a12, .Lstr_get_owner
    call8   cli_eq
    beqz    a10, .Lcli_chk_set_seen
    mov     a10, a5
    mov     a11, a6
    movi    a12, 0
    movi    a13, .Lstr_gt_sp
    call8   cli_append_cstr
    mov     a12, a10
    mov     a10, a5
    mov     a11, a6
    movi    a13, g_owner_info
    call8   cli_append_cstr
    mov     a2, a10
    retw.n

.Lcli_chk_set_seen:
    /* 21. "set seen.size <160..512>" */
    mov     a10, a3
    mov     a11, a4
    movi    a12, .Lstr_set_seen
    call8   cli_prefix
    beqz    a10, .Lcli_chk_get_seen
    add     a12, a3, a10
    sub     a13, a4, a10
    mov     a10, a12
    mov     a11, a13
    call8   cli_parse_i32           /* a10=val, a11=ok */
    beqz    a11, .Lcli_err_seen
    movi    a8, RPTR_SEEN_MIN       /* 160 */
    blt     a10, a8, .Lcli_err_seen
    movi    a8, RPTR_SEEN_MAX       /* 512 */
    blt     a8, a10, .Lcli_err_seen
    movi    a8, g_rptr_seen_size
    s32i    a10, a8, 0
    j       .Lcli_ret_ok

.Lcli_err_seen:
    mov     a10, a5
    mov     a11, a6
    movi    a12, 0
    movi    a13, .Lstr_err_seen
    call8   cli_append_cstr
    mov     a2, a10
    retw.n

.Lcli_chk_get_seen:
    /* 22. "get seen.size" */
    mov     a10, a3
    mov     a11, a4
    movi    a12, .Lstr_get_seen
    call8   cli_eq
    beqz    a10, .Lcli_chk_set_fttl
    mov     a10, a5
    mov     a11, a6
    movi    a12, 0
    movi    a13, .Lstr_gt_sp
    call8   cli_append_cstr
    mov     a12, a10
    movi    a8, g_rptr_seen_size
    l32i    a13, a8, 0
    bnez    a13, .Lcli_gseen_ok
    movi    a13, RPTR_SEEN_MIN
.Lcli_gseen_ok:
    mov     a10, a5
    mov     a11, a6
    call8   cli_append_u32
    mov     a2, a10
    retw.n

.Lcli_chk_set_fttl:
    /* 23. "set flood.ttl <0..255>" */
    mov     a10, a3
    mov     a11, a4
    movi    a12, .Lstr_set_fttl
    call8   cli_prefix
    beqz    a10, .Lcli_chk_get_fttl
    add     a12, a3, a10
    sub     a13, a4, a10
    mov     a10, a12
    mov     a11, a13
    call8   cli_parse_i32
    beqz    a11, .Lcli_err_arg
    bltz    a10, .Lcli_err_arg
    movi    a8, 255
    blt     a8, a10, .Lcli_err_arg
    movi    a8, g_rptr_flood_ttl
    s32i    a10, a8, 0
    j       .Lcli_ret_ok

.Lcli_chk_get_fttl:
    /* 24. "get flood.ttl" */
    mov     a10, a3
    mov     a11, a4
    movi    a12, .Lstr_get_fttl
    call8   cli_eq
    beqz    a10, .Lcli_chk_set_af
    mov     a10, a5
    mov     a11, a6
    movi    a12, 0
    movi    a13, .Lstr_gt_sp
    call8   cli_append_cstr
    mov     a12, a10
    movi    a8, g_rptr_flood_ttl
    l32i    a13, a8, 0
    mov     a10, a5
    mov     a11, a6
    call8   cli_append_u32
    mov     a2, a10
    retw.n

.Lcli_chk_set_af:
    /* 25. FIX #23/#28: "set af <1..99>" */
    mov     a10, a3
    mov     a11, a4
    movi    a12, .Lstr_set_af
    call8   cli_prefix
    beqz    a10, .Lcli_chk_get_af
    add     a12, a3, a10
    sub     a13, a4, a10
    mov     a10, a12
    mov     a11, a13
    call8   cli_parse_i32
    beqz    a11, .Lcli_err_arg
    movi    a8, 1
    blt     a10, a8, .Lcli_err_arg
    movi    a8, 99
    blt     a8, a10, .Lcli_err_arg
    movi    a8, g_rptr_af
    s32i    a10, a8, 0
    j       .Lcli_ret_ok

.Lcli_chk_get_af:
    /* 26. "get af" */
    mov     a10, a3
    mov     a11, a4
    movi    a12, .Lstr_get_af
    call8   cli_eq
    beqz    a10, .Lcli_chk_clock_sync
    mov     a10, a5
    mov     a11, a6
    movi    a12, 0
    movi    a13, .Lstr_gt_sp
    call8   cli_append_cstr
    mov     a12, a10
    movi    a8, g_rptr_af
    l32i    a13, a8, 0
    bnez    a13, .Lcli_gaf_ok
    movi    a13, 1
.Lcli_gaf_ok:
    mov     a10, a5
    mov     a11, a6
    call8   cli_append_u32
    mov     a2, a10
    retw.n

.Lcli_chk_clock_sync:
    /* 27. "clock sync", "time sync", "time <epoch>", "get/set time.sync", "get time.status" */
    mov     a10, a3; mov a11, a4; movi a12, .Lstr_clock_sync
    call8   cli_prefix
    beqz    a10, .Lcli_chk_tsync
    movi    a8, g_rptr_cli_sender_ts; l32i a9, a8, 0
    l32i    a8, a2, NODE_OFF_RTC_SEC
    bgeu    a8, a9, .Lcli_clk_back
    addi    a9, a9, 1
    s32i    a9, a2, NODE_OFF_RTC_SEC
    movi    a8, mc_timesync_note_set
    beqz    a8, 1f
    mov     a10, a2; movi a11, TIME_CLOCK_APPROX; callx8 a8
1:  mov     a10, a5; mov a11, a6; movi a12, 0; movi a13, .Lstr_clk_set_ok; call8 cli_append_cstr
    mov     a12, a10; mov a10, a5; mov a11, a6; l32i a13, a2, NODE_OFF_RTC_SEC; call8 cli_append_u32
    mov     a2, a10; retw.n
.Lcli_clk_back:
    mov     a10, a5; mov a11, a6; movi a12, 0; movi a13, .Lstr_clk_back_err; call8 cli_append_cstr
    mov     a2, a10; retw.n

.Lcli_chk_tsync:
    mov     a10, a3; mov a11, a4; movi a12, .Lstr_time_sync
    call8   cli_eq
    beqz    a10, .Lcli_chk_time_ep
    movi    a8, mc_timesync_build_req
    beqz    a8, .Lcli_ts_nogw
    mov     a10, a2; movi a11, g_rptr_ts_tx_pkt; callx8 a8
    beqz    a10, .Lcli_ts_nogw
    movi    a8, g_rptr_ts_tx_ready; movi a9, 1; s32i a9, a8, 0
    mov     a10, a5; mov a11, a6; movi a12, 0; movi a13, .Lstr_ts_asking; call8 cli_append_cstr
    mov     a2, a10; retw.n
.Lcli_ts_nogw:
    mov     a10, a5; mov a11, a6; movi a12, 0; movi a13, .Lstr_ts_nogw; call8 cli_append_cstr
    mov     a2, a10; retw.n

.Lcli_chk_time_ep:
    mov     a10, a3; mov a11, a4; movi a12, .Lstr_time_sp
    call8   cli_prefix
    beqz    a10, .Lcli_chk_gts
    add     a12, a3, a10; sub a13, a4, a10
    mov     a10, a12; mov a11, a13; call8 cli_parse_i32
    beqz    a11, .Lcli_clk_back
    mov     a7, a10
    l32i    a8, a2, NODE_OFF_RTC_SEC
    bltu    a8, a7, 1f
    movi    a8, g_rptr_cli_sender_ts; l32i a8, a8, 0; bnez a8, .Lcli_clk_back
    movi    a8, 1715806200; bgeu a8, a7, .Lcli_clk_back
1:  s32i    a7, a2, NODE_OFF_RTC_SEC
    movi    a8, mc_timesync_note_set
    beqz    a8, 2f
    mov     a10, a2; movi a11, TIME_CLOCK_APPROX; callx8 a8
2:  mov     a10, a5; mov a11, a6; movi a12, 0; movi a13, .Lstr_clk_set_ok; call8 cli_append_cstr
    mov     a12, a10; mov a10, a5; mov a11, a6; mov a13, a7; call8 cli_append_u32
    mov     a2, a10; retw.n

.Lcli_chk_gts:
    mov     a10, a3; mov a11, a4; movi a12, .Lstr_get_tsync
    call8   cli_eq
    beqz    a10, .Lcli_chk_sts
    mov     a10, a5; mov a11, a6; movi a12, 0; movi a13, .Lstr_gt_sp; call8 cli_append_cstr
    mov     a7, a10
    movi    a10, TIME_MODE_LISTEN
    movi    a8, mc_timesync_get_mode; beqz a8, 1f; callx8 a8
1:  movi    a13, .Lstr_ts_listen
    beqz    a10, 2f
    bnei    a10, TIME_MODE_AUTO, 3f
    movi    a13, .Lstr_ts_auto; j 3f
2:  movi    a13, .Lstr_ts_off
3:  mov     a10, a5; mov a11, a6; mov a12, a7; call8 cli_append_cstr
    mov     a2, a10; retw.n

.Lcli_chk_sts:
    mov     a10, a3; mov a11, a4; movi a12, .Lstr_set_tsync
    call8   cli_prefix
    beqz    a10, .Lcli_chk_gtst
    add     a8, a3, a10; sub a9, a4, a10
    l8ui    a11, a8, 0
    movi    a10, TIME_MODE_LISTEN
    movi    a12, '0'; bne a11, a12, 1f; movi a10, TIME_MODE_OFF;  j 4f
1:  movi    a12, '2'; bne a11, a12, 2f; movi a10, TIME_MODE_AUTO; j 4f
2:  movi    a12, 'a'; bne a11, a12, 3f; movi a10, TIME_MODE_AUTO; j 4f
3:  movi    a12, 'o'; bne a11, a12, 4f; bnei a9, 3, 4f
    l8ui    a11, a8, 1; movi a12, 'f'; bne a11, a12, 4f; movi a10, TIME_MODE_OFF
4:  movi    a8, mc_timesync_set_mode; beqz a8, .Lcli_ret_ok; callx8 a8
    j       .Lcli_ret_ok

.Lcli_chk_gtst:
    mov     a10, a3; mov a11, a4; movi a12, .Lstr_get_tstat
    call8   cli_eq
    beqz    a10, .Lcli_chk_gscr
    mov     a10, a5; mov a11, a6; movi a12, 0; movi a13, .Lstr_gt_sp; call8 cli_append_cstr
    mov     a7, a10
    movi    a10, TIME_CLOCK_UNKNOWN
    movi    a8, mc_timesync_get_clock_state; beqz a8, 1f; callx8 a8
1:  movi    a13, .Lstr_ts_unk
    bnei    a10, TIME_CLOCK_TRUSTED, 2f; movi a13, .Lstr_ts_trst; j 3f
2:  bnei    a10, TIME_CLOCK_APPROX,  3f; movi a13, .Lstr_ts_appx
3:  mov     a10, a5; mov a11, a6; mov a12, a7; call8 cli_append_cstr
    mov     a12, a10; mov a10, a5; mov a11, a6; l32i a13, a2, NODE_OFF_RTC_SEC; call8 cli_append_u32
    mov     a2, a10; retw.n

.Lcli_chk_gscr:
    mov     a10, a3; mov a11, a4; movi a12, .Lstr_get_scr
    call8   cli_eq
    beqz    a10, .Lcli_chk_sscr
    mov     a10, a5; mov a11, a6; movi a12, 0; movi a13, .Lstr_gt_sp; call8 cli_append_cstr
    mov     a7, a10
    movi    a8, g_rptr_screen_mode; l8ui a8, a8, 0
    movi    a13, .Lstr_ts_auto
    beqi    a8, 0, 1f
    movi    a13, .Lstr_scr_manual
    beqi    a8, 1, 1f
    movi    a13, .Lstr_ts_off
1:  mov     a10, a5; mov a11, a6; mov a12, a7; call8 cli_append_cstr
    mov     a2, a10; retw.n

.Lcli_chk_sscr:
    mov     a10, a3; mov a11, a4; movi a12, .Lstr_set_scr
    call8   cli_prefix
    beqz    a10, .Lcli_unknown
    add     a8, a3, a10; sub a9, a4, a10
    beqz    a9, .Lcli_unknown
    l8ui    a11, a8, 0
    movi    a10, 0
    movi    a12, 'a'; beq a11, a12, 2f
    movi    a12, '1'; beq a11, a12, 2f
    movi    a12, 'm'; bne a11, a12, 3f; movi a10, 1; j 2f
3:  movi    a12, '0'; bne a11, a12, 4f; movi a10, 2; j 2f
4:  movi    a12, 'o'; bne a11, a12, .Lcli_unknown
    movi    a12, 2; bltu a9, a12, .Lcli_unknown
    l8ui    a11, a8, 1
    movi    a12, 'n'; beq a11, a12, 2f
    movi    a12, 'f'; bne a11, a12, .Lcli_unknown
    movi    a10, 2
2:  movi    a8, g_rptr_screen_mode;  s8i a10, a8, 0
    movi    a8, g_rptr_screen_dirty; movi a9, 1; s8i a9, a8, 0
    j       .Lcli_ret_ok

.Lcli_ret_ok:
    mov     a10, a5
    mov     a11, a6
    movi    a12, 0
    movi    a13, .Lstr_ok
    call8   cli_append_cstr
    mov     a2, a10
    retw.n

.Lcli_err_arg:
    mov     a10, a5
    mov     a11, a6
    movi    a12, 0
    movi    a13, .Lstr_err_arg
    call8   cli_append_cstr
    mov     a2, a10
    retw.n

.Lcli_unknown:
    mov     a10, a5
    mov     a11, a6
    movi    a12, 0
    movi    a13, .Lstr_unknown
    call8   cli_append_cstr
    mov     a2, a10
    retw.n
    .size mc_repeater_cli, .-mc_repeater_cli

/* ============================================================================
 * Read-Only MCRS Repeater Blob Loader (ESP32-S3 meshcore partition)
 * u32 mc_repeater_load_mcrs_flash(NodeState *node=a2, const FlashOps *fl=a3,
 *                                 u32 data_base=a4, u8 *scratch_4k=a5) -> got_id
 * ZERO muluh / mulsh / quou / remu instructions!
 * ============================================================================ */
    .weak mc_storage_load_pair_safe
    .weak mc_mcrs_acl_clear
    .weak mc_mcrs_acl_add
    .weak mc_timesync_note_set
    .weak mc_timesync_build_req
    .weak mc_timesync_get_mode
    .weak mc_timesync_set_mode
    .weak mc_timesync_get_clock_state
    .weak mc_timesync_set_key

    .bss
    .align 4
    .global g_rptr_ota_policy
    .global g_rptr_ota_roots
    .global g_rptr_ota_owners
g_rptr_ota_policy:  .space 24
g_rptr_ota_roots:   .space 128
g_rptr_ota_owners:  .space 128

    .text
    .align 4
    .type rpk_match_pfx, @function
rpk_match_pfx:
    /* a2=line, a3=pfx -> a2=val_ptr or 0 */
    entry   sp, 16
1:  l8ui    a8, a3, 0
    beqz    a8, 2f
    l8ui    a9, a2, 0
    bne     a8, a9, 3f
    addi    a3, a3, 1
    addi    a2, a2, 1
    j       1b
2:  retw.n
3:  movi    a2, 0
    retw.n
    .size rpk_match_pfx, .-rpk_match_pfx

    .align 4
    .type rpk_copy_cstr, @function
rpk_copy_cstr:
    /* a2=src, a3=dst, a4=max_chars */
    entry   sp, 16
    movi    a8, 0
1:  bgeu    a8, a4, 2f
    add     a9, a2, a8; l8ui a9, a9, 0; beqz a9, 2f
    add     a10, a3, a8; s8i a9, a10, 0
    addi    a8, a8, 1; j 1b
2:  add     a10, a3, a8; movi a9, 0; s8i a9, a10, 0
    retw.n
    .size rpk_copy_cstr, .-rpk_copy_cstr

    .align 4
    .type rpk_parse_scaled, @function
rpk_parse_scaled:
    /* a2=str, a3=scale -> a2=val */
    entry   sp, 32
    mov     a4, a2                  /* str */
    mov     a5, a3                  /* scale */
    movi    a6, 0                   /* int_part */
    movi    a7, 10
1:  l8ui    a8, a4, 0
    addi    a9, a8, -'0'
    bgeu    a9, a7, 2f
    mull    a6, a6, a7
    add     a6, a6, a9
    addi    a4, a4, 1
    j       1b
2:  mull    a6, a6, a5
    movi    a9, '.'
    bne     a8, a9, 4f
    addi    a4, a4, 1
3:  mov     a10, a5
    movi    a11, 10
    call8   xt_udiv32
    mov     a5, a10
    beqz    a5, 4f
    l8ui    a8, a4, 0
    addi    a4, a4, 1
    addi    a9, a8, -'0'
    bgeu    a9, a7, 4f
    mull    a9, a9, a5
    add     a6, a6, a9
    j       3b
4:  mov     a2, a6
    retw.n
    .size rpk_parse_scaled, .-rpk_parse_scaled

    .align 4
    .type rpk_parse_i32, @function
rpk_parse_i32:
    entry   sp, 16
    mov     a3, a2
    movi    a2, 0
    movi    a4, 0
    movi    a5, 10
    l8ui    a8, a3, 0
    movi    a9, '-'
    bne     a8, a9, 1f
    movi    a4, 1
    addi    a3, a3, 1
1:  l8ui    a8, a3, 0
    addi    a3, a3, 1
    addi    a9, a8, -'0'
    bgeu    a9, a5, 2f
    mull    a2, a2, a5
    add     a2, a2, a9
    j       1b
2:  beqz    a4, 3f
    neg     a2, a2
3:  retw.n
    .size rpk_parse_i32, .-rpk_parse_i32

    .align 4
    .type rpk_hex_nib, @function
rpk_hex_nib:
    entry   sp, 16
    addi    a8, a2, -'0'
    movi    a9, 10
    bltu    a8, a9, 1f
    movi    a9, 0x20
    or      a2, a2, a9
    addi    a8, a2, -'a'
    movi    a9, 6
    bgeu    a8, a9, 2f
    addi    a8, a8, 10
1:  mov     a2, a8
    retw.n
2:  movi    a2, -1
    retw.n
    .size rpk_hex_nib, .-rpk_hex_nib

    .align 4
    .type rpk_parse_fps, @function
rpk_parse_fps:
    /* a2=str, a3=dst -> a2=count */
    entry   sp, 32
    mov     a4, a2
    mov     a5, a3
    movi    a6, 0
1:  bgeui   a6, 4, 5f
    movi    a7, 0
2:  bgeui   a7, 32, 4f
    l8ui    a10, a4, 0
    call8   rpk_hex_nib
    bltz    a10, 5f
    slli    a8, a10, 4
    s32i    a8, sp, 0
    l8ui    a10, a4, 1
    call8   rpk_hex_nib
    bltz    a10, 5f
    l32i    a8, sp, 0
    or      a8, a8, a10
    add     a9, a5, a7
    s8i     a8, a9, 0
    addi    a4, a4, 2
    addi    a7, a7, 1
    j       2b
4:  addi    a5, a5, 32
    addi    a6, a6, 1
    l8ui    a8, a4, 0
    movi    a9, ','
    bne     a8, a9, 5f
    addi    a4, a4, 1
    j       1b
5:  mov     a2, a6
    retw.n
    .size rpk_parse_fps, .-rpk_parse_fps

    .align 4
    .global mc_repeater_load_mcrs_flash
    .type mc_repeater_load_mcrs_flash, @function
mc_repeater_load_mcrs_flash:
    entry   sp, 64
    /* a2=node, a3=fl, a4=data_base, a5=scratch_4k; sp+0: got_id, sp+4: cur, sp+8: next */
    movi    a8, 0
    s32i    a8, sp, 0

    movi    a8, g_rptr_ota_policy
    movi    a9, g_rptr_ota_roots;  s32i a9, a8, 0
    movi    a9, 0;                 s32i a9, a8, 4
    movi    a9, g_rptr_ota_owners; s32i a9, a8, 8
    movi    a9, 0;                 s32i a9, a8, 12
    s32i    a9, a8, 16
    movi    a9, MCRS_ROLE_REPEATER; s8i a9, a8, 17
    movi    a9, 0;                 s32i a9, a8, 20

    movi    a8, mc_storage_load_pair_safe
    beqz    a8, .Lxrm_done

    /* 1. Blob::Identity (base + 0x0000 / +0x1000) */
    mov     a10, a3
    mov     a11, a4
    movi    a9, 0x1000
    add     a12, a4, a9
    mov     a13, a5
    movi    a14, 128
    callx8  a8
    movi    a9, 96
    bne     a10, a9, .Lxrm_clk

    movi    a8, 0
1:  add     a9, a5, a8; l8ui a10, a9, 0; add a11, a2, a8; s8i a10, a11, 0
    addi    a8, a8, 1; movi a12, 64; bltu a8, a12, 1b
    movi    a8, 0
2:  addi    a9, a8, 64; add a9, a5, a9; l8ui a10, a9, 0
    addi    a11, a2, NODE_OFF_PUB_KEY; add a11, a11, a8; s8i a10, a11, 0
    addi    a8, a8, 1; movi a12, 32; bltu a8, a12, 2b
    movi    a8, 1
    s32i    a8, sp, 0

.Lxrm_clk:
    /* 2. Blob::Clock (base + 0x6000 / +0x7000) + journal */
    mov     a10, a3
    movi    a9, 0x6000; add a11, a4, a9
    movi    a9, 0x7000; add a12, a4, a9
    mov     a13, a5
    movi    a14, 32
    movi    a8, mc_storage_load_pair_safe
    callx8  a8
    movi    a9, 4
    blt     a10, a9, .Lxrm_prefs
    mov     a7, a10                 /* len */
    l8ui    a6, a5, 0
    l8ui    a8, a5, 1; slli a8, a8, 8; or a6, a6, a8
    l8ui    a8, a5, 2; slli a8, a8, 16; or a6, a6, a8
    l8ui    a8, a5, 3; slli a8, a8, 24; or a6, a6, a8

    bnei    a7, 8, .Lxrm_clk_set
    movi    a9, 0x6000; add a7, a4, a9
    l32i    a10, a3, 12; mov a11, a7; mov a12, a5; movi a13, 24
    l32i    a8, a3, 0; callx8 a8
    l32i    a8, a5, 0; movi a9, 0x5352434D; movi a14, 0
    bne     a8, a9, 1f; l32i a14, a5, 4
1:  s32i    a14, sp, 12
    l32i    a10, a3, 12; movi a9, 0x7000; add a11, a4, a9; mov a12, a5; movi a13, 24
    l32i    a8, a3, 0; callx8 a8
    l32i    a8, a5, 0; movi a9, 0x5352434D; bne a8, a9, .Lxrm_clk_rd
    l32i    a11, a5, 4; l32i a14, sp, 12; beqz a14, 2f
    sub     a12, a11, a14; bltz a12, .Lxrm_clk_rd; beqz a12, .Lxrm_clk_rd
2:  movi    a9, 0x7000; add a7, a4, a9

.Lxrm_clk_rd:
    l32i    a10, a3, 12; mov a11, a7; mov a12, a5; movi a13, 4096
    l32i    a8, a3, 0; callx8 a8
    beqz    a10, .Lxrm_clk_set      /* Xtensa FlashOps returns 1=ok, 0=err! */
    movi    a8, 24
    movi    a9, 4096
.Lxrm_cj:
    bgeu    a8, a9, .Lxrm_clk_set
    add     a10, a5, a8
    l32i    a11, a10, 0
    l32i    a12, a10, 4
    movi    a13, -1
    bne     a11, a13, 1f
    beq     a12, a13, .Lxrm_clk_set
1:  xor     a14, a11, a13
    bne     a12, a14, 2f
    mov     a6, a11
2:  addi    a8, a8, 8
    j       .Lxrm_cj

.Lxrm_clk_set:
    addi    a6, a6, 1
    l32i    a8, a2, NODE_OFF_RTC_SEC
    bgeu    a8, a6, .Lxrm_prefs
    s32i    a6, a2, NODE_OFF_RTC_SEC

.Lxrm_prefs:
    mov     a10, a3
    movi    a9, 0x2000; add a11, a4, a9
    movi    a9, 0x3000; add a12, a4, a9
    mov     a13, a5
    movi    a14, 3072
    movi    a8, mc_storage_load_pair_safe
    callx8  a8
    blti    a10, 1, .Lxrm_acl
    add     a8, a5, a10
    movi    a9, 0; s8i a9, a8, 0
    s32i    a5, sp, 4

.Lxrm_line:
    l32i    a6, sp, 4
    l8ui    a8, a6, 0
    beqz    a8, .Lxrm_acl
    movi    a9, '\r'; beq a8, a9, .Lxrm_sk1
    movi    a9, '\n'; beq a8, a9, .Lxrm_sk1

    mov     a7, a6
1:  l8ui    a8, a7, 0
    beqz    a8, 2f
    movi    a9, '\r'; beq a8, a9, 2f
    movi    a9, '\n'; beq a8, a9, 2f
    addi    a7, a7, 1
    j       1b
2:  mov     a9, a7
    beqz    a8, 3f
    movi    a10, 0; s8i a10, a7, 0
    addi    a9, a7, 1
3:  s32i    a9, sp, 8

    mov a10, a6; movi a11, .Lrpk_name;      call8 rpk_match_pfx; bnez a10, .Lxrm_k_name
    mov a10, a6; movi a11, .Lrpk_pass;      call8 rpk_match_pfx; bnez a10, .Lxrm_k_pass
    mov a10, a6; movi a11, .Lrpk_gpass;     call8 rpk_match_pfx; bnez a10, .Lxrm_k_gpass
    mov a10, a6; movi a11, .Lrpk_owner;     call8 rpk_match_pfx; bnez a10, .Lxrm_k_owner
    mov a10, a6; movi a11, .Lrpk_freq;      call8 rpk_match_pfx; bnez a10, .Lxrm_k_freq
    mov a10, a6; movi a11, .Lrpk_bw;        call8 rpk_match_pfx; bnez a10, .Lxrm_k_bw
    mov a10, a6; movi a11, .Lrpk_sf;        call8 rpk_match_pfx; bnez a10, .Lxrm_k_sf
    mov a10, a6; movi a11, .Lrpk_cr;        call8 rpk_match_pfx; bnez a10, .Lxrm_k_cr
    mov a10, a6; movi a11, .Lrpk_tx;        call8 rpk_match_pfx; bnez a10, .Lxrm_k_tx
    mov a10, a6; movi a11, .Lrpk_rxgain;    call8 rpk_match_pfx; bnez a10, .Lxrm_k_rxgain
    mov a10, a6; movi a11, .Lrpk_disfwd;    call8 rpk_match_pfx; bnez a10, .Lxrm_k_disfwd
    mov a10, a6; movi a11, .Lrpk_af;        call8 rpk_match_pfx; bnez a10, .Lxrm_k_af
    mov a10, a6; movi a11, .Lrpk_seen;      call8 rpk_match_pfx; bnez a10, .Lxrm_k_seen
    mov a10, a6; movi a11, .Lrpk_fttl;      call8 rpk_match_pfx; bnez a10, .Lxrm_k_fttl
    mov a10, a6; movi a11, .Lrpk_ota_root;  call8 rpk_match_pfx; bnez a10, .Lxrm_k_root
    mov a10, a6; movi a11, .Lrpk_ota_owner; call8 rpk_match_pfx; bnez a10, .Lxrm_k_otaown
    j       .Lxrm_next

.Lxrm_k_name:
    l8ui    a8, a10, 0; beqz a8, .Lxrm_next
    addi    a11, a2, NODE_OFF_NAME; movi a12, 31; call8 rpk_copy_cstr; j .Lxrm_next
.Lxrm_k_pass:
    l8ui    a8, a10, 0; beqz a8, .Lxrm_next
    movi    a11, NODE_OFF_ADMIN_PASS; add a11, a2, a11; movi a12, 15; call8 rpk_copy_cstr; j .Lxrm_next
.Lxrm_k_gpass:
    movi    a11, NODE_OFF_GUEST_PASS; add a11, a2, a11; movi a12, 15; call8 rpk_copy_cstr; j .Lxrm_next
.Lxrm_k_owner:
    movi    a11, g_owner_info; movi a12, 120; call8 rpk_copy_cstr; j .Lxrm_next
.Lxrm_k_freq:
    movi    a11, 1000000; call8 rpk_parse_scaled
    movi    a8, 150000000; bltu a10, a8, .Lxrm_next
    movi    a8, 0x9502F900; bltu a8, a10, .Lxrm_next
    s32i    a10, a2, NODE_OFF_RADIO + RCFG_OFF_FREQ_HZ; j .Lxrm_next
.Lxrm_k_bw:
    movi    a11, 1000; call8 rpk_parse_scaled
    movi    a8, 7000; bltu a10, a8, .Lxrm_next
    movi    a8, 500000; bltu a8, a10, .Lxrm_next
    s32i    a10, a2, NODE_OFF_RADIO + RCFG_OFF_BW_HZ; j .Lxrm_next
.Lxrm_k_sf:
    movi    a11, 1; call8 rpk_parse_scaled
    movi    a8, 5; bltu a10, a8, .Lxrm_next
    movi    a8, 12; bltu a8, a10, .Lxrm_next
    s8i     a10, a2, NODE_OFF_RADIO + RCFG_OFF_SF
    movi    a8, 32; movi a9, 8; bgeu a9, a10, 1f; movi a8, 16
1:  s16i    a8, a2, NODE_OFF_RADIO + RCFG_OFF_PREAMBLE; j .Lxrm_next
.Lxrm_k_cr:
    movi    a11, 1; call8 rpk_parse_scaled
    movi    a8, 5; bltu a10, a8, .Lxrm_next
    movi    a8, 8; bltu a8, a10, .Lxrm_next
    s8i     a10, a2, NODE_OFF_RADIO + RCFG_OFF_CR; j .Lxrm_next
.Lxrm_k_tx:
    call8   rpk_parse_i32
    movi    a8, -9; blt a10, a8, .Lxrm_next
    movi    a8, 22; blt a8, a10, .Lxrm_next
    s8i     a10, a2, NODE_OFF_RADIO + RCFG_OFF_TX_POWER; j .Lxrm_next
.Lxrm_k_rxgain:
    movi    a11, 1; call8 rpk_parse_scaled
    l8ui    a8, a2, NODE_OFF_RADIO + RCFG_OFF_FLAGS
    movi    a9, -2; and a8, a8, a9
    beqz    a10, 1f; movi a9, 1; or a8, a8, a9
1:  s8i     a8, a2, NODE_OFF_RADIO + RCFG_OFF_FLAGS; j .Lxrm_next
.Lxrm_k_disfwd:
    movi    a11, 1; call8 rpk_parse_scaled
    l16ui   a8, a2, NODE_OFF_FLAGS
    movi    a9, -2; and a8, a8, a9
    bnez    a10, 1f; movi a9, 1; or a8, a8, a9
1:  s16i    a8, a2, NODE_OFF_FLAGS; j .Lxrm_next
.Lxrm_k_af:
    movi    a11, 1; call8 rpk_parse_scaled
    movi    a8, 99; bltu a8, a10, .Lxrm_next
    movi    a8, g_rptr_af; s32i a10, a8, 0; j .Lxrm_next
.Lxrm_k_seen:
    movi    a11, 1; call8 rpk_parse_scaled
    movi    a8, RPTR_SEEN_MIN; bltu a10, a8, .Lxrm_next
    movi    a8, RPTR_SEEN_MAX; bltu a8, a10, .Lxrm_next
    movi    a8, g_rptr_seen_size; s32i a10, a8, 0; j .Lxrm_next
.Lxrm_k_fttl:
    movi    a11, 1; call8 rpk_parse_scaled
    movi    a8, 60; bltu a8, a10, .Lxrm_next
    movi    a8, g_rptr_flood_ttl; s32i a10, a8, 0; j .Lxrm_next
.Lxrm_k_root:
    movi    a11, g_rptr_ota_roots; call8 rpk_parse_fps
    movi    a8, g_rptr_ota_policy; s32i a10, a8, 4; j .Lxrm_next
.Lxrm_k_otaown:
    movi    a11, g_rptr_ota_owners; call8 rpk_parse_fps
    movi    a8, g_rptr_ota_policy; s32i a10, a8, 12

.Lxrm_next:
    l32i    a9, sp, 8; s32i a9, sp, 4; j .Lxrm_line
.Lxrm_sk1:
    addi    a6, a6, 1; s32i a6, sp, 4; j .Lxrm_line

.Lxrm_acl:
    movi    a8, mc_mcrs_acl_add
    beqz    a8, .Lxrm_done
    mov     a10, a3
    movi    a9, 0x4000; add a11, a4, a9
    movi    a9, 0x5000; add a12, a4, a9
    mov     a13, a5
    movi    a14, 3584
    movi    a8, mc_storage_load_pair_safe
    callx8  a8
    movi    a9, 136
    blt     a10, a9, .Lxrm_done
    mov     a6, a10                 /* len */
    movi    a8, mc_mcrs_acl_clear
    beqz    a8, 1f; callx8 a8
1:  movi    a7, 0                   /* off */
.Lxrm_acl_lp:
    addi    a8, a7, 136
    bltu    a6, a8, .Lxrm_done
    add     a10, a5, a7
    l8ui    a11, a10, 32
    beqz    a11, 2f
    movi    a8, mc_mcrs_acl_add
    callx8  a8
    add     a10, a5, a7
    l8ui    a11, a10, 32
    movi    a12, 0
    call8   mc_repeater_acl_upsert
2:  addi    a7, a7, 136
    j       .Lxrm_acl_lp

.Lxrm_done:
    l32i    a2, sp, 0
    retw.n
    .size mc_repeater_load_mcrs_flash, .-mc_repeater_load_mcrs_flash

/* ============================================================================
 * Over-the-Air Admin Login, CLI, Status/Telemetry/MCRS REQ & Node Discover
 * ============================================================================ */
    .weak mc_pass_throttle_check
    .weak mc_mcrs_handle_cmd

    .align 4
    .global mc_repeater_acl_upsert
    .type mc_repeater_acl_upsert, @function
mc_repeater_acl_upsert:
    /* a2=pub32, a3=perm, a4=last_ts */
    entry   sp, 32
    beqz    a2, .Lxrau_done
    movi    a5, g_rptr_admin_cnt; l32i a6, a5, 0
    movi    a7, g_rptr_admin_acl
    movi    a8, 0
.Lxrau_find:
    bgeu    a8, a6, .Lxrau_add
    movi    a9, 0
1:  add     a10, a7, a9; l8ui a10, a10, 0
    add     a11, a2, a9; l8ui a11, a11, 0
    bne     a10, a11, .Lxrau_nxt
    addi    a9, a9, 1; movi a12, 32; bltu a9, a12, 1b
    j       .Lxrau_wr
.Lxrau_nxt:
    addi    a7, a7, 40; addi a8, a8, 1; j .Lxrau_find
.Lxrau_add:
    movi    a9, 16; bgeu a6, a9, .Lxrau_s0
    addi    a8, a6, 1; s32i a8, a5, 0
    j       .Lxrau_cp
.Lxrau_s0:
    movi    a7, g_rptr_admin_acl
.Lxrau_cp:
    movi    a9, 0
2:  add     a10, a2, a9; l8ui a10, a10, 0
    add     a11, a7, a9; s8i  a10, a11, 0
    addi    a9, a9, 1; movi a12, 32; bltu a9, a12, 2b
.Lxrau_wr:
    s8i     a3, a7, 32
    s32i    a4, a7, 36
.Lxrau_done:
    retw.n
    .size mc_repeater_acl_upsert, .-mc_repeater_acl_upsert

/* u32 mc_repeater_rx_admin_pkt(NodeState *node, const Packet *pkt,
 *                              Packet *out_reply_pkt, Packet *out_ack_pkt)
 *   a2=node, a3=pkt, a4=out_reply_pkt, a5=out_ack_pkt -> 1 if handled, 0 otherwise
 *   Stack frame: 576B (locals in sp+0..520; sp+544..575 window spill):
 *     sp+0..31    secret32
 *     sp+32..215  plain_buf (184B)
 *     sp+216..375 reply_buf (160B)
 *     sp+376..483 sha256_ctx (108B)
 *     sp+488..520 locals
 */
    .align 4
    .global mc_repeater_rx_admin_pkt
    .type mc_repeater_rx_admin_pkt, @function
mc_repeater_rx_admin_pkt:
    entry   sp, 576
    beqz    a2, .Lxrap_ret0
    beqz    a3, .Lxrap_ret0
    beqz    a4, 1f
    movi    a8, 0; s16i a8, a4, PKT_OFF_PAYLOAD_LEN
1:  beqz    a5, 2f
    movi    a8, 0; s16i a8, a5, PKT_OFF_PAYLOAD_LEN
2:
    l8ui    a8, a3, PKT_OFF_HEADER
    extui   a8, a8, MC_PH_TYPE_SHIFT, 4
    movi    a9, MC_PT_ANON_REQ; beq a8, a9, .Lxrap_anon
    movi    a9, MC_PT_TXT_MSG;  beq a8, a9, .Lxrap_txt
    movi    a9, MC_PT_REQ;      beq a8, a9, .Lxrap_req
    movi    a9, MC_PT_CONTROL;  beq a8, a9, .Lxrap_ctrl
    j       .Lxrap_ret0

/* --- ANON_REQ admin login --- */
.Lxrap_anon:
    l16ui   a6, a3, PKT_OFF_PAYLOAD_LEN
    movi    a8, 51; bltu a6, a8, .Lxrap_ret0
    movi    a8, MC_MAX_PACKET_PAYLOAD; bltu a8, a6, .Lxrap_ret0
    l8ui    a8, a3, PKT_OFF_PAYLOAD
    l8ui    a9, a2, NODE_OFF_PUB_KEY
    bne     a8, a9, .Lxrap_ret0

    movi    a8, mc_pass_throttle_check; beqz a8, 1f
    mov     a10, a2; l32i a11, a2, NODE_OFF_UPTIME_MS; movi a12, 0
    callx8  a8
    beqz    a10, .Lxrap_ret0
1:
    addi    a10, a2, NODE_OFF_PRV_KEY
    addi    a11, a3, (PKT_OFF_PAYLOAD + 1)
    mov     a12, sp
    call8   mc_ed25519_key_exchange
    beqz    a10, .Lxrap_ret0

    mov     a10, sp
    addi    a11, sp, 32
    addi    a12, a3, (PKT_OFF_PAYLOAD + 33)
    addi    a13, a6, -33
    call8   mc_mac_then_decrypt
    movi    a8, 5
    blt     a10, a8, .Lxrap_ret0    /* signed check! */
    addi    a7, sp, 32
    add     a8, a7, a10; movi a9, 0; s8i a9, a8, 0

    l8ui    a8, a7, 4; beqz a8, 2f
    movi    a9, ' '; bltu a8, a9, .Lxrap_ret0
2:  addi    a8, a7, 4
    movi    a9, NODE_OFF_ADMIN_PASS; add a9, a2, a9
    movi    a10, 0
3:  add     a11, a8, a10; l8ui a11, a11, 0
    add     a12, a9, a10; l8ui a12, a12, 0
    bne     a11, a12, .Lxrap_bad_pw
    beqz    a11, .Lxrap_login_ok
    addi    a10, a10, 1; movi a13, 16; bltu a10, a13, 3b

.Lxrap_bad_pw:
    movi    a8, mc_pass_throttle_check; beqz a8, .Lxrap_ret0
    mov     a10, a2; l32i a11, a2, NODE_OFF_UPTIME_MS; movi a12, 1
    callx8  a8
    j       .Lxrap_ret0

.Lxrap_login_ok:
    addi    a10, a3, (PKT_OFF_PAYLOAD + 1); movi a11, 3; movi a12, 0
    call8   mc_repeater_acl_upsert
    movi    a8, mc_mcrs_acl_add; beqz a8, 4f
    addi    a10, a3, (PKT_OFF_PAYLOAD + 1); movi a11, 3; callx8 a8
4:  beqz    a4, .Lxrap_ret1
    movi    a7, 216; add a7, sp, a7
    l32i    a8, a2, NODE_OFF_RTC_SEC
    s8i     a8, a7, 0
    extui   a9, a8, 8, 8;  s8i a9, a7, 1
    extui   a9, a8, 16, 8; s8i a9, a7, 2
    extui   a9, a8, 24, 8; s8i a9, a7, 3
    movi    a8, 0;  s8i a8, a7, 4; s8i a8, a7, 5
    movi    a8, 1;  s8i a8, a7, 6
    movi    a8, 3;  s8i a8, a7, 7
    movi    a8, 0;  s8i a8, a7, 8; s8i a8, a7, 9; s8i a8, a7, 10; s8i a8, a7, 11
    movi    a8, 11; s8i a8, a7, 12

    movi    a8, 0; s32i a8, a4, 0; s32i a8, a4, 4; s32i a8, a4, 8
    mov     a10, sp; addi a11, a4, (PKT_OFF_PAYLOAD + 2); mov a12, a7; movi a13, 13
    call8   mc_encrypt_then_mac
    beqz    a10, .Lxrap_ret1
    addi    a10, a10, 2; s16i a10, a4, PKT_OFF_PAYLOAD_LEN
    movi    a8, ((MC_PT_RESPONSE << 2) | MC_ROUTE_FLOOD); s8i a8, a4, PKT_OFF_HEADER
    l8ui    a8, a3, (PKT_OFF_PAYLOAD + 1); s8i a8, a4, (PKT_OFF_PAYLOAD + 0)
    l8ui    a8, a2, NODE_OFF_PUB_KEY;      s8i a8, a4, (PKT_OFF_PAYLOAD + 1)
    j       .Lxrap_ret1

/* --- TXT_MSG from ACL admin --- */
.Lxrap_txt:
    l16ui   a6, a3, PKT_OFF_PAYLOAD_LEN
    movi    a8, 20; bltu a6, a8, .Lxrap_ret0
    movi    a8, MC_MAX_PACKET_PAYLOAD; bltu a8, a6, .Lxrap_ret0
    l8ui    a8, a3, (PKT_OFF_PAYLOAD + 0)
    l8ui    a9, a2, NODE_OFF_PUB_KEY
    bne     a8, a9, .Lxrap_ret0

    movi    a8, 488; add a8, sp, a8
    l8ui    a9, a3, (PKT_OFF_PAYLOAD + 1); s32i a9, a8, 0 /* [488] = src_hash */
    movi    a9, g_rptr_admin_cnt; l32i a9, a9, 0; s32i a9, a8, 4 /* [492] = cnt */
    movi    a7, g_rptr_admin_acl
    movi    a9, 0; s32i a9, a8, 8   /* [496] = idx */

.Lxrap_acl_lp:
    movi    a8, 488; add a8, sp, a8
    l32i    a9, a8, 8; l32i a10, a8, 4
    bgeu    a9, a10, .Lxrap_ret0
    l8ui    a11, a7, 32; movi a12, 3; bltu a11, a12, .Lxrap_acl_nxt
    l8ui    a11, a7, 0; l32i a12, a8, 0; bne a11, a12, .Lxrap_acl_nxt

    addi    a10, a2, NODE_OFF_PRV_KEY; mov a11, a7; mov a12, sp
    call8   mc_ed25519_key_exchange
    beqz    a10, .Lxrap_acl_nxt
    mov     a10, sp; addi a11, sp, 32; addi a12, a3, (PKT_OFF_PAYLOAD + 2); addi a13, a6, -2
    call8   mc_mac_then_decrypt
    movi    a8, 6; bge a10, a8, .Lxrap_txt_dec

.Lxrap_acl_nxt:
    movi    a8, 488; add a8, sp, a8
    l32i    a9, a8, 8; addi a9, a9, 1; s32i a9, a8, 8
    addi    a7, a7, 40; j .Lxrap_acl_lp

.Lxrap_txt_dec:
    mov     a6, a10                 /* dec_len; a7 = admin slot */
    l8ui    a8, sp, 36; srli a8, a8, 2
    movi    a9, MC_TXT_TYPE_CLI_COMMAND; bltu a9, a8, .Lxrap_ret0
    movi    a9, MC_TXT_TYPE_SIGNED_PLAIN; beq a8, a9, .Lxrap_ret0
    movi    a9, 488; add a9, sp, a9
    s32i    a8, a9, 0               /* [488] = txt_type */

    l8ui    a10, sp, 32
    l8ui    a11, sp, 33; slli a11, a11, 8;  or a10, a10, a11
    l8ui    a11, sp, 34; slli a11, a11, 16; or a10, a10, a11
    l8ui    a11, sp, 35; slli a11, a11, 24; or a10, a10, a11
    l32i    a11, a7, 36
    bltu    a10, a11, .Lxrap_ret1
    s32i    a10, a7, 36
    s32i    a10, a2, NODE_OFF_LAST_ADMIN_TS
    s32i    a10, a9, 4              /* [492] = sender_ts */

    addi    a11, sp, 37; addi a12, a6, -5; movi a13, 0
1:  bgeu    a13, a12, 2f
    add     a14, a11, a13; l8ui a14, a14, 0; beqz a14, 2f
    addi    a13, a13, 1; j 1b
2:  mov     a6, a13                 /* text_len */

    l32i    a8, a9, 0               /* txt_type */
    bnez    a8, .Lxrap_run_cli
    beqz    a5, .Lxrap_run_cli
    movi    a10, 376; add a10, sp, a10; call8 mc_sha256_init
    movi    a10, 376; add a10, sp, a10; addi a11, sp, 32; addi a12, a6, 5; call8 mc_sha256_update
    movi    a10, 376; add a10, sp, a10; mov a11, a7; movi a12, 32; call8 mc_sha256_update
    movi    a10, 376; add a10, sp, a10; movi a11, 216; add a11, sp, a11; call8 mc_sha256_final
    movi    a8, 0; s32i a8, a5, 0; s32i a8, a5, 4; s32i a8, a5, 8
    movi    a8, ((MC_PT_ACK << 2) | MC_ROUTE_FLOOD); s8i a8, a5, PKT_OFF_HEADER
    movi    a8, 4; s16i a8, a5, PKT_OFF_PAYLOAD_LEN
    movi    a8, 216; add a8, sp, a8
    l8ui    a9, a8, 0; s8i a9, a5, (PKT_OFF_PAYLOAD + 0)
    l8ui    a9, a8, 1; s8i a9, a5, (PKT_OFF_PAYLOAD + 1)
    l8ui    a9, a8, 2; s8i a9, a5, (PKT_OFF_PAYLOAD + 2)
    l8ui    a9, a8, 3; s8i a9, a5, (PKT_OFF_PAYLOAD + 3)

.Lxrap_run_cli:
    movi    a9, 488; add a9, sp, a9; l32i a10, a9, 4
    movi    a8, g_rptr_cli_sender_ts; s32i a10, a8, 0

    mov     a10, a2; addi a11, sp, 37; mov a12, a6
    movi    a13, (216 + 5); add a13, sp, a13
    movi    a14, 135
    call8   mc_repeater_cli

    movi    a8, g_rptr_cli_sender_ts; movi a9, 0; s32i a9, a8, 0
    beqz    a10, .Lxrap_ret1
    beqz    a4, .Lxrap_ret1
    mov     a6, a10                 /* reply_len */

    movi    a8, 216; add a8, sp, a8
    l32i    a9, a2, NODE_OFF_RTC_SEC
    movi    a10, 488; add a10, sp, a10; l32i a10, a10, 4
    bne     a9, a10, 1f; addi a9, a9, 1
1:  s8i     a9, a8, 0
    extui   a10, a9, 8, 8;  s8i a10, a8, 1
    extui   a10, a9, 16, 8; s8i a10, a8, 2
    extui   a10, a9, 24, 8; s8i a10, a8, 3
    movi    a9, (MC_TXT_TYPE_CLI_DATA << 2); s8i a9, a8, 4

    movi    a9, 0; s32i a9, a4, 0; s32i a9, a4, 4; s32i a9, a4, 8
    mov     a10, sp; addi a11, a4, (PKT_OFF_PAYLOAD + 2); mov a12, a8; addi a13, a6, 5
    call8   mc_encrypt_then_mac
    beqz    a10, .Lxrap_ret1
    addi    a10, a10, 2; s16i a10, a4, PKT_OFF_PAYLOAD_LEN
    movi    a8, ((MC_PT_TXT_MSG << 2) | MC_ROUTE_FLOOD); s8i a8, a4, PKT_OFF_HEADER
    l8ui    a8, a7, 0; s8i a8, a4, (PKT_OFF_PAYLOAD + 0)
    l8ui    a8, a2, NODE_OFF_PUB_KEY; s8i a8, a4, (PKT_OFF_PAYLOAD + 1)
    j       .Lxrap_ret1

/* --- MC_PT_CONTROL (0x0B): CTL_TYPE_NODE_DISCOVER_REQ (0x80) -> RESP (0x92) --- */
.Lxrap_ctrl:
    beqz    a4, .Lxrap_ret0
    l16ui   a6, a3, PKT_OFF_PAYLOAD_LEN
    movi    a8, 6; bltu a6, a8, .Lxrap_ret0
    addi    a7, a3, PKT_OFF_PAYLOAD
    l8ui    a8, a7, 0
    movi    a9, 0xF0; and a9, a8, a9
    movi    a10, CTL_TYPE_NODE_DISCOVER_REQ; bne a9, a10, .Lxrap_ret0
    l8ui    a9, a7, 1; extui a9, a9, MC_ADV_TYPE_REPEATER, 1
    beqz    a9, .Lxrap_ret0

    movi    a9, 0; s32i a9, a4, 0; s32i a9, a4, 4; s32i a9, a4, 8
    movi    a9, ((MC_PT_CONTROL << 2) | MC_ROUTE_DIRECT); s8i a9, a4, PKT_OFF_HEADER
    movi    a9, 0; s8i a9, a4, PKT_OFF_PATH_LEN
    extui   a8, a8, 0, 1
    movi    a9, 32; beqz a8, 1f; movi a9, 8
1:  addi    a10, a9, 6; s16i a10, a4, PKT_OFF_PAYLOAD_LEN
    addi    a10, a4, PKT_OFF_PAYLOAD
    movi    a11, (CTL_TYPE_NODE_DISCOVER_RESP | MC_ADV_TYPE_REPEATER); s8i a11, a10, 0
    l8ui    a11, a3, PKT_OFF_SNR; s8i a11, a10, 1
    movi    a11, 2
2:  add     a12, a7, a11; l8ui a12, a12, 0; add a13, a10, a11; s8i a12, a13, 0
    addi    a11, a11, 1; movi a12, 6; bltu a11, a12, 2b
    movi    a11, 0
3:  addi    a12, a2, NODE_OFF_PUB_KEY; add a12, a12, a11; l8ui a12, a12, 0
    addi    a13, a10, 6; add a13, a13, a11; s8i a12, a13, 0
    addi    a11, a11, 1; bltu a11, a9, 3b
    j       .Lxrap_ret1

/* --- MC_PT_REQ (0x00): GET_STATUS, GET_TELEMETRY, MCRS --- */
.Lxrap_req:
    beqz    a4, .Lxrap_ret0
    l16ui   a6, a3, PKT_OFF_PAYLOAD_LEN
    movi    a8, 20; bltu a6, a8, .Lxrap_ret0
    movi    a8, MC_MAX_PACKET_PAYLOAD; bltu a8, a6, .Lxrap_ret0
    l8ui    a8, a3, (PKT_OFF_PAYLOAD + 0)
    l8ui    a9, a2, NODE_OFF_PUB_KEY
    bne     a8, a9, .Lxrap_ret0

    movi    a8, 488; add a8, sp, a8
    l8ui    a9, a3, (PKT_OFF_PAYLOAD + 1); s32i a9, a8, 0 /* src_hash */
    movi    a9, g_rptr_admin_cnt; l32i a9, a9, 0; s32i a9, a8, 4 /* admin_cnt */
    l32i    a10, a2, NODE_OFF_NEIGHBOR_COUNT
    movi    a11, NEIGHBOR_MAX; bgeu a11, a10, 1f; mov a10, a11
1:  add     a10, a9, a10; s32i a10, a8, 8 /* total */
    movi    a10, 0; s32i a10, a8, 12      /* idx */

.Lxrap_req_lp:
    movi    a8, 488; add a8, sp, a8
    l32i    a10, a8, 12; l32i a11, a8, 8
    bgeu    a10, a11, .Lxrap_ret0
    l32i    a9, a8, 4
    bgeu    a10, a9, .Lxrap_req_nbr
    movi    a11, 40; mull a11, a10, a11
    movi    a7, g_rptr_admin_acl; add a7, a7, a11
    j       .Lxrap_req_chk
.Lxrap_req_nbr:
    sub     a11, a10, a9
    movi    a12, NEIGHBOR_STRIDE; mull a11, a11, a12
    movi    a7, NODE_OFF_NEIGHBORS; add a7, a2, a7; add a7, a7, a11
.Lxrap_req_chk:
    l8ui    a11, a7, 0; l32i a12, a8, 0; bne a11, a12, .Lxrap_req_nxt
    addi    a10, a2, NODE_OFF_PRV_KEY; mov a11, a7; mov a12, sp
    call8   mc_ed25519_key_exchange
    beqz    a10, .Lxrap_req_nxt
    mov     a10, sp; addi a11, sp, 32; addi a12, a3, (PKT_OFF_PAYLOAD + 2); addi a13, a6, -2
    call8   mc_mac_then_decrypt
    movi    a8, 5; bge a10, a8, .Lxrap_req_dec
.Lxrap_req_nxt:
    movi    a8, 488; add a8, sp, a8
    l32i    a10, a8, 12; addi a10, a10, 1; s32i a10, a8, 12
    j       .Lxrap_req_lp

.Lxrap_req_dec:
    mov     a6, a10                 /* dec_len; a7 = peer_pub32 */
    movi    a8, 216; add a8, sp, a8
    movi    a9, 0; movi a10, 0
1:  add     a11, a8, a9; s32i a10, a11, 0; addi a9, a9, 4; movi a12, 64; bltu a9, a12, 1b
    l8ui    a9, sp, 32; s8i a9, a8, 0
    l8ui    a9, sp, 33; s8i a9, a8, 1
    l8ui    a9, sp, 34; s8i a9, a8, 2
    l8ui    a9, sp, 35; s8i a9, a8, 3

    l8ui    a9, sp, 36
    movi    a10, REQ_TYPE_GET_STATUS;    beq a9, a10, .Lxrap_rq_st
    movi    a10, REQ_TYPE_GET_TELEMETRY; beq a9, a10, .Lxrap_rq_tl
    movi    a10, MCRS_OPCODE;            beq a9, a10, .Lxrap_rq_mcrs
    j       .Lxrap_ret0

.Lxrap_rq_st:
    l16ui   a9, a2, NODE_OFF_BATT_MV; s16i a9, a8, 4
    movi    a9, 0xFF90; s16i a9, a8, 8
    movi    a9, 0xFFAA; s16i a9, a8, 10
    l32i    a9, a2, NODE_OFF_RX_COUNT; s32i a9, a8, 12
    l32i    a9, a2, NODE_OFF_TX_COUNT; s32i a9, a8, 16
    l32i    a10, a2, NODE_OFF_UPTIME_MS; movi a11, 1000; call8 xt_udiv32
    movi    a8, 216; add a8, sp, a8
    s32i    a10, a8, 24
    l32i    a9, a2, NODE_OFF_TX_COUNT; s32i a9, a8, 28
    l32i    a9, a2, NODE_OFF_RX_COUNT; s32i a9, a8, 36
    l32i    a9, a2, NODE_OFF_DUP_COUNT; s16i a9, a8, 46
    l32i    a9, a2, NODE_OFF_ERR_COUNT; s32i a9, a8, 52
    movi    a6, 56
    j       .Lxrap_rq_send

.Lxrap_rq_tl:
    movi    a9, 1;           s8i a9, a8, 4
    movi    a9, LPP_VOLTAGE; s8i a9, a8, 5
    l16ui   a10, a2, NODE_OFF_BATT_MV; addi a10, a10, 5; movi a11, 10; call8 xt_udiv32
    movi    a8, 216; add a8, sp, a8
    extui   a9, a10, 8, 8; s8i a9, a8, 6; s8i a10, a8, 7
    movi    a6, 8
    j       .Lxrap_rq_send

.Lxrap_rq_mcrs:
    movi    a9, mc_mcrs_handle_cmd; beqz a9, .Lxrap_ret0
    mov     a10, a2; addi a11, sp, 36; addi a12, a6, -4; addi a13, a8, 4; movi a14, 120
    callx8  a9
    beqz    a10, .Lxrap_ret0
    addi    a6, a10, 4

.Lxrap_rq_send:
    movi    a9, 0; s32i a9, a4, 0; s32i a9, a4, 4; s32i a9, a4, 8
    l8ui    a8, a3, PKT_OFF_HEADER; extui a8, a8, 0, 2
    movi    a9, 1; bltu a9, a8, .Lxrap_rq_dir
    l8ui    a8, a3, PKT_OFF_PATH_LEN
    extui   a9, a8, 6, 2; movi a10, 3; beq a9, a10, .Lxrap_rq_dir
    addi    a9, a9, 1; extui a10, a8, 0, 6; mull a9, a9, a10 /* path_bytes */
    add     a10, a9, a6; addi a10, a10, 2
    movi    a11, 158; bltu a11, a10, .Lxrap_rq_dir

    addi    a10, sp, 32
    s8i     a8, a10, 0
    movi    a11, 0
1:  bgeu    a11, a9, 2f
    addi    a12, a3, PKT_OFF_PATH; add a12, a12, a11; l8ui a12, a12, 0
    addi    a13, a10, 1; add a13, a13, a11; s8i a12, a13, 0
    addi    a11, a11, 1; j 1b
2:  addi    a11, a9, 1
    movi    a12, MC_PT_RESPONSE; add a13, a10, a11; s8i a12, a13, 0
    addi    a11, a11, 1
    movi    a12, 216; add a12, sp, a12
    movi    a13, 0
3:  bgeu    a13, a6, 4f
    add     a14, a12, a13; l8ui a14, a14, 0
    add     a15, a10, a11; add a15, a15, a13; s8i a14, a15, 0
    addi    a13, a13, 1; j 3b
4:  add     a13, a11, a6
    mov     a10, sp; addi a11, a4, (PKT_OFF_PAYLOAD + 2); addi a12, sp, 32
    call8   mc_encrypt_then_mac
    addi    a10, a10, 2; s16i a10, a4, PKT_OFF_PAYLOAD_LEN
    movi    a8, ((MC_PT_PATH << 2) | MC_ROUTE_FLOOD); s8i a8, a4, PKT_OFF_HEADER
    l8ui    a8, a7, 0; s8i a8, a4, (PKT_OFF_PAYLOAD + 0)
    l8ui    a8, a2, NODE_OFF_PUB_KEY; s8i a8, a4, (PKT_OFF_PAYLOAD + 1)
    j       .Lxrap_ret1

.Lxrap_rq_dir:
    mov     a10, sp; addi a11, a4, (PKT_OFF_PAYLOAD + 2)
    movi    a12, 216; add a12, sp, a12; mov a13, a6
    call8   mc_encrypt_then_mac
    addi    a10, a10, 2; s16i a10, a4, PKT_OFF_PAYLOAD_LEN
    movi    a8, ((MC_PT_RESPONSE << 2) | MC_ROUTE_FLOOD); s8i a8, a4, PKT_OFF_HEADER
    l8ui    a8, a7, 0; s8i a8, a4, (PKT_OFF_PAYLOAD + 0)
    l8ui    a8, a2, NODE_OFF_PUB_KEY; s8i a8, a4, (PKT_OFF_PAYLOAD + 1)

.Lxrap_ret1:
    movi    a2, 1
    retw.n
.Lxrap_ret0:
    movi    a2, 0
    retw.n
    .size mc_repeater_rx_admin_pkt, .-mc_repeater_rx_admin_pkt
