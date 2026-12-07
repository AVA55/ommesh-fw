/* ============================================================================
 * MeshCore Pure Xtensa LX7 Assembly — Repeater Text CLI Handler
 * Windowed ABI, dc232b + ESP32-S3 compatible (uses xt_udiv32, zero quou/remu).
 * ============================================================================ */

#undef BOARD_HELTEC_V4
#undef BOARD_HELTEC_V3
#undef BOARD_HELTEC_PAPER
#undef BOARD_T3S3
#include "meshcore_consts.inc"

    .weak mc_wifi_rt_cli
    .weak mc_v119_cli_ext
    .weak mc_v119_pw_conflict
    .weak mc_timeserve_cli
    .bss
    .align 4
    .global g_owner_info
    .global g_rptr_owner_info
    .global g_rptr_seen_size
    .global g_rptr_flood_ttl
    .global g_rptr_af
    .global g_rptr_af_set
g_owner_info:
g_rptr_owner_info:  .space 128
g_rptr_seen_size:   .space 4
g_rptr_flood_ttl:   .space 4
g_rptr_af:          .space 4
g_rptr_af_set:      .space 4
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
    .global g_rptr_hash_dirty
g_rptr_admin_cnt:   .space 4
g_rptr_admin_acl:   .space (16 * 40)
g_rptr_screen_mode: .space 1
g_rptr_screen_dirty:.space 1
g_rptr_hash_dirty:  .space 1
    .align 4

    .section .rodata
    .align 4
.Lstr_ver:          .asciz "ver"
.Lstr_ver_resp:     .asciz "ommesh-fw 1-rs"
.Lstr_get_name:     .asciz "get name"
.Lstr_set_name:     .asciz "set name "
.Lstr_get_radio:    .asciz "get radio"
.Lstr_set_tx:       .asciz "set tx "
.Lstr_get_tx:       .asciz "get tx"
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
.Lstr_sscan:        .asciz "sensor scan"
.Lstr_sensors:      .asciz "sensors"
.Lstr_slist:        .asciz "sensor list"
.Lstr_telem:        .asciz "telemetry"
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
.Lstr_stats:        .asciz "stats"
.Lstr_neighbors:    .asciz "neighbors"
.Lstr_advert:       .asciz "advert"
.Lstr_get_prv:      .asciz "get prv.key"
.Lstr_reboot:       .asciz "reboot"
.Lstr_clkreboot:    .asciz "clkreboot"
.Lstr_mcrs:         .asciz "mcrs"
.Lstr_fw:           .asciz "fw"
.Lstr_set_gpass_eq: .asciz "set guest.password"
.Lstr_set_gpass_pf: .asciz "set guest.password "
.Lstr_get_gpass:    .asciz "get guest.password"
.Lstr_err_gpass_dup:.asciz "Error, must differ from admin and ro passwords"
.Lstr_set_owner_eq: .asciz "set owner.info"
.Lstr_set_owner_pf: .asciz "set owner.info "
.Lstr_get_owner:    .asciz "get owner.info"
.Lstr_set_seen:     .asciz "set seen.size "
.Lstr_get_seen:     .asciz "get seen.size"
.Lstr_set_fttl:     .asciz "set flood.ttl "
.Lstr_get_fttl:     .asciz "get flood.ttl"
.Lstr_get_phm:      .asciz "get path.hash.mode"
.Lstr_set_phm:      .asciz "set path.hash.mode "
.Lstr_err_phm:      .asciz "Error, must be 0,1, or 2"
.Lstr_set_af:       .asciz "set af "
.Lstr_get_af:       .asciz "get af"
.Lstr_get_dc:       .asciz "get dutycycle"
.Lstr_set_dc:       .asciz "set dutycycle "
.Lstr_err_dc:       .asciz "ERROR: dutycycle must be 1-100"

.Lstr_mcrs_resp:    .asciz "> MCRS v3 (ommesh-fw 1 local, esp32s3/repeater, caps 0x3ffff)"
.Lstr_fw_resp:      .asciz "> ommesh-fw 1 (trial: none)"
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
    /* Optional "XX|" companion radio CLI tag (repeater.rs): strip & echo back */
    entry   sp, 32
1:  beqz    a4, .Lcli_w_notag
    l8ui    a8, a3, 0
    movi    a9, ' '
    bne     a8, a9, 2f
    addi    a3, a3, 1
    addi    a4, a4, -1
    j       1b
2:  movi    a8, 5
    bltu    a4, a8, .Lcli_w_notag
    l8ui    a8, a3, 2
    movi    a9, '|'
    bne     a8, a9, .Lcli_w_notag
    movi    a8, 3
    bltu    a6, a8, .Lcli_w_notag
    l8ui    a8, a3, 0; s8i a8, a5, 0
    l8ui    a8, a3, 1; s8i a8, a5, 1
    s8i     a9, a5, 2
    mov     a10, a2
    addi    a11, a3, 3
    addi    a12, a4, -3
    addi    a13, a5, 3
    addi    a14, a6, -3
    call8   _mc_repeater_cli_inner
    beqz    a10, 3f
    addi    a10, a10, 3
3:  mov     a2, a10
    retw.n
.Lcli_w_notag:
    mov     a10, a2
    mov     a11, a3
    mov     a12, a4
    mov     a13, a5
    mov     a14, a6
    call8   _mc_repeater_cli_inner
    mov     a2, a10
    retw.n
    .size mc_repeater_cli, .-mc_repeater_cli

    .align 4
    .type _mc_repeater_cli_inner, @function
_mc_repeater_cli_inner:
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
    /* 0. Optional pure-ASM Wi-Fi CLI ("wifi status/sta/stop/espnow", "start ota") */
    movi    a8, mc_wifi_rt_cli
    beqz    a8, .Lcli_disp_ver
    mov     a10, a3
    mov     a11, a4
    l32i    a12, a2, NODE_OFF_UPTIME_MS
    mov     a13, a5
    mov     a14, a6
    callx8  a8
    beqz    a10, .Lcli_disp_ver
    mov     a2, a10
    retw.n

.Lcli_disp_ver:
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

    /* bw_hz -> bw_khz . tenths */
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
    mov     a7, a10
    l32i    a10, sp, 0
    movi    a11, 100
    call8   xt_udiv32               /* a10 = tenths (0..9) */
    addi    a13, a10, '0'
    mov     a10, a5
    mov     a11, a6
    mov     a12, a7
    call8   cli_append_byte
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
    beqz    a10, .Lcli_chk_get_tx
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
    l16ui   a8, a2, NODE_OFF_FLAGS
    movi    a9, NODE_FLAG_RADIO_DIRTY
    or      a8, a8, a9
    s16i    a8, a2, NODE_OFF_FLAGS
    j       .Lcli_ret_ok

.Lcli_err_tx:
    mov     a10, a5
    mov     a11, a6
    movi    a12, 0
    movi    a13, .Lstr_err_tx
    call8   cli_append_cstr
    mov     a2, a10
    retw.n

.Lcli_chk_get_tx:
    /* 5b. "get tx" -> "> <signed tx_power>" */
    mov     a10, a3
    mov     a11, a4
    movi    a12, .Lstr_get_tx
    call8   cli_eq
    beqz    a10, .Lcli_chk_get_freq
    mov     a10, a5
    mov     a11, a6
    movi    a12, 0
    movi    a13, .Lstr_gt_sp
    call8   cli_append_cstr
    mov     a12, a10
    l8ui    a13, a2, NODE_OFF_RADIO + RCFG_OFF_TX_POWER
    slli    a13, a13, 24
    srai    a13, a13, 24            /* sign-extend i8 */
    mov     a10, a5
    mov     a11, a6
    call8   cli_append_i32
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
    /* 12. "reboot" / "clkreboot" */
    mov     a10, a3
    mov     a11, a4
    movi    a12, .Lstr_reboot
    call8   cli_eq
    beqz    a10, .Lcli_chk_clkreboot
    l16ui   a8, a2, NODE_OFF_FLAGS
    movi    a9, NODE_FLAG_REBOOT
    or      a8, a8, a9
    s16i    a8, a2, NODE_OFF_FLAGS
    mov     a10, a5
    mov     a11, a6
    movi    a12, 0
    movi    a13, .Lstr_reb_ok
    call8   cli_append_cstr
    mov     a2, a10
    retw.n

.Lcli_chk_clkreboot:
    mov     a10, a3
    mov     a11, a4
    movi    a12, .Lstr_clkreboot
    call8   cli_eq
    beqz    a10, .Lcli_chk_fw
    movi    a8, 1715806200
    s32i    a8, a2, NODE_OFF_RTC_SEC
    movi    a8, mc_timesync_note_set
    beqz    a8, 1f
    mov     a10, a2
    movi    a11, TIME_CLOCK_UNKNOWN
    callx8  a8
1:  l16ui   a8, a2, NODE_OFF_FLAGS
    movi    a9, 0x0A00
    or      a8, a8, a9
    s16i    a8, a2, NODE_OFF_FLAGS
    mov     a10, a5
    mov     a11, a6
    movi    a12, 0
    movi    a13, .Lstr_reb_ok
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
    /* v1.19 (#4014): guest password must differ from admin and ro passwords */
    movi    a12, mc_v119_pw_conflict
    beqz    a12, .Lcli_sgp_store
    mov     a10, a2
    mov     a11, a8
    mov     a13, a12
    mov     a12, a9
    mov     a14, a13
    movi    a13, 1
    callx8  a14
    beqz    a10, .Lcli_sgp_recalc
    mov     a10, a5
    mov     a11, a6
    movi    a12, 0
    movi    a13, .Lstr_err_gpass_dup
    call8   cli_append_cstr
    mov     a2, a10
    retw.n
.Lcli_sgp_recalc:
    addi    a8, a3, 19              /* strlen("set guest.password ") */
    addi    a9, a4, -19
    movi    a11, 15
    bgeu    a11, a9, .Lcli_sgp_store
    mov     a9, a11
.Lcli_sgp_store:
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
    beqz    a10, .Lcli_chk_get_phm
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

.Lcli_chk_get_phm:
    /* 24b. "get path.hash.mode" -> "> 0|1|2" */
    mov     a10, a3
    mov     a11, a4
    movi    a12, .Lstr_get_phm
    call8   cli_eq
    beqz    a10, .Lcli_chk_set_phm
    mov     a10, a5
    mov     a11, a6
    movi    a12, 0
    movi    a13, .Lstr_gt_sp
    call8   cli_append_cstr
    mov     a12, a10
    l16ui   a13, a2, NODE_OFF_FLAGS
    extui   a13, a13, NODE_FLAG_HASH_MODE_SHIFT, 2
    mov     a10, a5
    mov     a11, a6
    call8   cli_append_u32
    mov     a2, a10
    retw.n

.Lcli_chk_set_phm:
    /* 24c. "set path.hash.mode <0|1|2>" */
    mov     a10, a3
    mov     a11, a4
    movi    a12, .Lstr_set_phm
    call8   cli_prefix
    beqz    a10, .Lcli_chk_set_af
    add     a12, a3, a10
    sub     a13, a4, a10
    mov     a10, a12
    mov     a11, a13
    call8   cli_parse_i32
    beqz    a11, .Lcli_err_phm
    bltz    a10, .Lcli_err_phm
    movi    a8, 2
    blt     a8, a10, .Lcli_err_phm
    l16ui   a8, a2, NODE_OFF_FLAGS
    movi    a9, ~NODE_FLAG_HASH_MODE_MASK
    and     a8, a8, a9
    slli    a10, a10, NODE_FLAG_HASH_MODE_SHIFT
    or      a8, a8, a10
    s16i    a8, a2, NODE_OFF_FLAGS
    movi    a8, g_rptr_hash_dirty
    movi    a9, 1
    s8i     a9, a8, 0
    j       .Lcli_ret_ok
.Lcli_err_phm:
    mov     a10, a5
    mov     a11, a6
    movi    a12, 0
    movi    a13, .Lstr_err_phm
    call8   cli_append_cstr
    mov     a2, a10
    retw.n

.Lcli_chk_set_af:
    /* 25. FIX #23/#28: "set af <0..99>" */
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
    bltz    a10, .Lcli_err_arg
    movi    a8, 99
    blt     a8, a10, .Lcli_err_arg
    movi    a8, g_rptr_af
    s32i    a10, a8, 0
    movi    a8, g_rptr_af_set
    movi    a9, 1
    s32i    a9, a8, 0
    j       .Lcli_ret_ok

.Lcli_chk_get_af:
    /* 26. "get af" */
    mov     a10, a3
    mov     a11, a4
    movi    a12, .Lstr_get_af
    call8   cli_eq
    beqz    a10, .Lcli_chk_get_dc
    mov     a10, a5
    mov     a11, a6
    movi    a12, 0
    movi    a13, .Lstr_gt_sp
    call8   cli_append_cstr
    mov     a12, a10
    movi    a8, g_rptr_af_set
    l32i    a8, a8, 0
    movi    a13, 1
    beqz    a8, .Lcli_gaf_ok
    movi    a8, g_rptr_af
    l32i    a13, a8, 0
.Lcli_gaf_ok:
    mov     a10, a5
    mov     a11, a6
    call8   cli_append_u32
    mov     a2, a10
    retw.n

.Lcli_chk_get_dc:
    /* 26b. "get dutycycle" -> "> <dc>%" */
    mov     a10, a3
    mov     a11, a4
    movi    a12, .Lstr_get_dc
    call8   cli_eq
    beqz    a10, .Lcli_chk_set_dc
    mov     a10, a5
    mov     a11, a6
    movi    a12, 0
    movi    a13, .Lstr_gt_sp
    call8   cli_append_cstr
    mov     a7, a10
    movi    a8, g_rptr_af_set
    l32i    a8, a8, 0
    movi    a11, 1
    beqz    a8, 1f
    movi    a8, g_rptr_af
    l32i    a11, a8, 0
1:  addi    a11, a11, 1
    movi    a10, 100
    call8   xt_udiv32               /* a10 = 100 / (af + 1) */
    mov     a13, a10
    mov     a10, a5
    mov     a11, a6
    mov     a12, a7
    call8   cli_append_u32
    mov     a12, a10
    mov     a10, a5
    mov     a11, a6
    movi    a13, '%'
    call8   cli_append_byte
    mov     a2, a10
    retw.n

.Lcli_chk_set_dc:
    /* 26c. "set dutycycle <1..100>" */
    mov     a10, a3
    mov     a11, a4
    movi    a12, .Lstr_set_dc
    call8   cli_prefix
    beqz    a10, .Lcli_chk_clock_sync
    add     a12, a3, a10
    sub     a13, a4, a10
    mov     a10, a12
    mov     a11, a13
    call8   cli_parse_i32           /* a10 = val, a11 = ok */
    beqz    a11, .Lcli_err_dc
    movi    a8, 1
    blt     a10, a8, .Lcli_err_dc
    movi    a8, 100
    blt     a8, a10, .Lcli_err_dc
    mov     a11, a10
    movi    a10, 100
    call8   xt_udiv32               /* a10 = 100 / dc */
    addi    a10, a10, -1            /* af = (100 / dc) - 1 */
    movi    a8, g_rptr_af
    s32i    a10, a8, 0
    movi    a8, g_rptr_af_set
    movi    a9, 1
    s32i    a9, a8, 0
    j       .Lcli_ret_ok

.Lcli_err_dc:
    mov     a10, a5
    mov     a11, a6
    movi    a12, 0
    movi    a13, .Lstr_err_dc
    call8   cli_append_cstr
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
    /* Gateway TimeServe CLI ("time beacon", "get/set time.{serve,beacon,server}") */
    movi    a8, mc_timeserve_cli
    beqz    a8, 1f
    mov     a10, a2; mov a11, a3; mov a12, a4; mov a13, a5; mov a14, a6
    callx8  a8
    beqz    a10, 1f
    mov     a2, a10; retw.n
1:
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
    beqz    a10, .Lcli_chk_sscan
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

.Lcli_chk_sscan:
    mov     a10, a3; mov a11, a4; movi a12, .Lstr_sscan; call8 cli_eq
    beqz    a10, .Lcli_chk_sensors
    mov     a10, a5; mov a11, a6; movi a12, 0; movi a13, .Lstr_gt_sp; call8 cli_append_cstr
    mov     a7, a10
    movi    a8, hal_sensors_format_scan; beqz a8, 1f
    add     a10, a5, a7; sub a11, a6, a7; callx8 a8
    beqz    a10, 1f; add a2, a7, a10; retw.n
1:  mov     a10, a5; mov a11, a6; mov a12, a7; movi a13, .Lstr_no_i2c; call8 cli_append_cstr
    mov     a2, a10; retw.n

.Lcli_chk_sensors:
    mov     a10, a3; mov a11, a4; movi a12, .Lstr_sensors; call8 cli_eq; bnez a10, 1f
    mov     a10, a3; mov a11, a4; movi a12, .Lstr_slist;   call8 cli_eq; bnez a10, 1f
    mov     a10, a3; mov a11, a4; movi a12, .Lstr_telem;   call8 cli_eq; beqz a10, .Lcli_unknown
1:  mov     a10, a5; mov a11, a6; movi a12, 0; movi a13, .Lstr_gt_sp; call8 cli_append_cstr
    mov     a7, a10
    movi    a8, hal_sensors_format_readings; beqz a8, 2f
    mov     a10, a2; add a11, a5, a7; sub a12, a6, a7; callx8 a8
    beqz    a10, 2f; add a2, a7, a10; retw.n
2:  mov     a10, a5; mov a11, a6; mov a12, a7; movi a13, .Lstr_batt_pfx; call8 cli_append_cstr
    mov     a12, a10; mov a10, a5; mov a11, a6; l16ui a13, a2, NODE_OFF_BATT_MV; call8 cli_append_u32
    mov     a12, a10; mov a10, a5; mov a11, a6; movi a13, .Lstr_mv_sfx; call8 cli_append_cstr
    mov     a2, a10; retw.n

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
    movi    a8, mc_v119_cli_ext
    beqz    a8, 1f
    mov     a10, a2
    mov     a11, a3
    mov     a12, a4
    mov     a13, a5
    mov     a14, a6
    callx8  a8
    beqz    a10, 1f
    mov     a2, a10
    retw.n
1:  mov     a10, a5
    mov     a11, a6
    movi    a12, 0
    movi    a13, .Lstr_unknown
    call8   cli_append_cstr
    mov     a2, a10
    retw.n
    .size _mc_repeater_cli_inner, .-_mc_repeater_cli_inner

/* ============================================================================
 * Read-Only MCRS Repeater Blob Loader (ESP32-S3 meshcore partition)
 * u32 mc_repeater_load_mcrs_flash(NodeState *node=a2, const FlashOps *fl=a3,
 *                                 u32 data_base=a4, u8 *scratch_4k=a5) -> got_id
 * ZERO muluh / mulsh / quou / remu instructions!
 * ============================================================================ */

    .weak mc_timesync_note_set
    .weak mc_timesync_build_req
    .weak mc_timesync_get_mode
    .weak mc_timesync_set_mode
    .weak mc_timesync_get_clock_state
    .weak mc_timesync_set_key
    .weak hal_sensors_format_scan
    .weak hal_sensors_format_readings
