/* ============================================================================
 * MeshCore Pure Xtensa LX7 Assembly — Power Saving State, Stats & CLI
 * Shared tri-ISA ABI matching meshcore_rust (power.rs / repeater.rs):
 *   g_ps_state (32B PowerSaveState), g_ui_sleep_pct (u8)
 *   mc_powersave_init(now_ms)
 *   mc_powersave_note_activity(now_ms, grace_ms)
 *   mc_powersave_record(slept_ms, now_ms)
 *   mc_powersave_format_stats(now_ms, out, cap) -> len
 *   mc_powersave_cli(node, cmd, cmd_len, resp, cap) -> len (0 if unhandled)
 *
 * Windowed ABI, dc232b + ESP32-S3 compatible:
 *   ZERO muluh / mulsh / quou / remu instructions! Uses shift-subtract divmod.
 * ============================================================================ */

#undef BOARD_HELTEC_V4
#undef BOARD_HELTEC_V3
#undef BOARD_HELTEC_PAPER
#undef BOARD_T3S3
#include "meshcore_consts.inc"

    .weak g_comp_gps_dirty

    .section .data.powersave, "aw", @progbits
    .align 4
    .global g_ps_state
g_ps_state:
    .word 0                         /* +0  sleep_ms_lo */
    .word 0                         /* +4  sleep_ms_hi */
    .word 0                         /* +8  wake_count */
    .word 0                         /* +12 started_ms */
    .word 0                         /* +16 awake_until_ms */
    .word 0                         /* +20 last_sof_ms */
    .short 0                        /* +24 last_sof_num */
    .byte 0                         /* +26 bridge_active */
    .byte 0                         /* +27 prefs_dirty */
    .byte 1                         /* +28 supported (default 1 on all boards) */
    .byte 0                         /* +29 usb_active */
    .byte 0                         /* +30 sleep_pct */
    .byte 0                         /* +31 flags */

    .section .bss.powersave, "aw", @nobits
    .align 4
    .global g_ui_sleep_pct
g_ui_sleep_pct:
    .space 1

    .section .rodata.powersave, "a", @progbits
    .align 4
.Lps_cmd_ps:        .asciz "powersaving"
.Lps_cmd_on:        .asciz "powersaving on"
.Lps_cmd_off:       .asciz "powersaving off"
.Lps_cmd_stats:     .asciz "powersaving stats"
.Lps_cmd_br_pfx:    .asciz "set bridge.enabled "
.Lps_str_on:        .asciz "on"
.Lps_str_off:       .asciz "off"
.Lps_str_ok:        .asciz "OK"
.Lps_str_on_2m:     .asciz "on - After 2 minutes"
.Lps_str_nosup:     .asciz "Board not supported"
.Lps_str_nobridge:  .asciz "Bridge not supported"
.Lps_str_nosleep:   .asciz "> no sleep yet"
.Lps_str_asleep:    .asciz "> asleep "
.Lps_str_pct_of:    .asciz "% of "
.Lps_str_min_lp:    .asciz " min ("
.Lps_str_sleeps:    .asciz " sleeps)"

/* ----------------------------------------------------------------------------
 * Internal helper: (u32 q_lo, u32 rem) = ps_udiv64_32(u32 hi, u32 lo, u32 div)
 *   a2 = hi, a3 = lo, a4 = div (must be < 2^31)
 *   Returns a2 = quot_lo, a3 = rem. ZERO quou/remu!
 * ---------------------------------------------------------------------------- */
    .section .text.ps_udiv64_32, "ax", @progbits
    .align 4
    .type ps_udiv64_32, @function
ps_udiv64_32:
    entry   sp, 16
    beqz    a4, .Lpdiv_zero
    movi    a5, 0                   /* rem */
    movi    a6, 0                   /* q_lo */
    movi    a7, 64                  /* bit counter */
.Lpdiv_lp:
    extui   a8, a2, 31, 1           /* msb of hi */
    extui   a9, a3, 31, 1           /* msb of lo */
    slli    a2, a2, 1
    or      a2, a2, a9
    slli    a3, a3, 1
    slli    a5, a5, 1
    or      a5, a5, a8
    slli    a6, a6, 1
    bltu    a5, a4, 1f
    sub     a5, a5, a4
    addi    a6, a6, 1
1:
    addi    a7, a7, -1
    bnez    a7, .Lpdiv_lp
    mov     a2, a6
    mov     a3, a5
    retw.n
.Lpdiv_zero:
    movi    a2, 0
    movi    a3, 0
    retw.n
    .size ps_udiv64_32, .-ps_udiv64_32

/* ----------------------------------------------------------------------------
 * Internal helper: (u32 hi, u32 lo) = ps_mul64_100(u32 hi, u32 lo)
 *   a2 = hi, a3 = lo -> returns 64-bit (hi:lo) * 100 in (a2, a3).
 *   Uses 100 = 64 + 32 + 4 (shift-add only, ZERO muluh!).
 * ---------------------------------------------------------------------------- */
    .section .text.ps_mul64_100, "ax", @progbits
    .align 4
    .type ps_mul64_100, @function
ps_mul64_100:
    entry   sp, 16
    /* x4 = x << 2 -> (a4, a5) */
    slli    a4, a2, 2
    extui   a8, a3, 30, 2
    or      a4, a4, a8
    slli    a5, a3, 2

    /* x32 = x << 5 -> (a6, a7) */
    slli    a6, a2, 5
    extui   a8, a3, 27, 5
    or      a6, a6, a8
    slli    a7, a3, 5

    /* acc = x4 + x32 -> (a4, a5) */
    add     a8, a5, a7
    add     a4, a4, a6
    bgeu    a8, a5, 1f
    addi    a4, a4, 1
1:
    mov     a5, a8

    /* x64 = x << 6 -> (a6, a7) */
    slli    a6, a2, 6
    extui   a8, a3, 26, 6
    or      a6, a6, a8
    slli    a7, a3, 6

    /* res = acc + x64 -> (a2, a3) */
    add     a3, a5, a7
    add     a2, a4, a6
    bgeu    a3, a5, 2f
    addi    a2, a2, 1
2:
    retw.n
    .size ps_mul64_100, .-ps_mul64_100

/* ----------------------------------------------------------------------------
 * Internal helpers: ps_puts / ps_put_u32 / ps_eq / ps_starts
 * ---------------------------------------------------------------------------- */
    .section .text.ps_puts, "ax", @progbits
    .align 4
    .type ps_puts, @function
ps_puts:
    /* a2=out, a3=cap, a4=pos, a5=cstr -> a2=new_pos */
    entry   sp, 16
1:
    l8ui    a8, a5, 0
    beqz    a8, 2f
    bgeu    a4, a3, 2f
    add     a9, a2, a4
    s8i     a8, a9, 0
    addi    a4, a4, 1
    addi    a5, a5, 1
    j       1b
2:
    mov     a2, a4
    retw.n
    .size ps_puts, .-ps_puts

    .section .text.ps_put_u32, "ax", @progbits
    .align 4
    .type ps_put_u32, @function
ps_put_u32:
    /* a2=out, a3=cap, a4=pos, a5=val -> a2=new_pos */
    entry   sp, 48
    movi    a6, 0
    bnez    a5, 1f
    movi    a8, '0'
    s8i     a8, sp, 0
    movi    a6, 1
    j       2f
1:
    beqz    a5, 2f
    movi    a10, 0
    mov     a11, a5
    movi    a12, 10
    call8   ps_udiv64_32
    addi    a11, a11, '0'
    add     a8, sp, a6
    s8i     a11, a8, 0
    addi    a6, a6, 1
    mov     a5, a10
    j       1b
2:
    beqz    a6, 3f
    addi    a6, a6, -1
    bgeu    a4, a3, 3f
    add     a8, sp, a6
    l8ui    a9, a8, 0
    add     a8, a2, a4
    s8i     a9, a8, 0
    addi    a4, a4, 1
    j       2b
3:
    mov     a2, a4
    retw.n
    .size ps_put_u32, .-ps_put_u32

    .section .text.ps_eq, "ax", @progbits
    .align 4
    .type ps_eq, @function
ps_eq:
    /* a2=s, a3=len, a4=lit -> 1/0 */
    entry   sp, 16
    movi    a8, 0
1:
    add     a9, a4, a8
    l8ui    a9, a9, 0
    beqz    a9, 2f
    bgeu    a8, a3, 3f
    add     a10, a2, a8
    l8ui    a10, a10, 0
    bne     a10, a9, 3f
    addi    a8, a8, 1
    j       1b
2:
    bne     a8, a3, 3f
    movi    a2, 1
    retw.n
3:
    movi    a2, 0
    retw.n
    .size ps_eq, .-ps_eq

    .section .text.ps_starts, "ax", @progbits
    .align 4
    .type ps_starts, @function
ps_starts:
    /* a2=s, a3=len, a4=lit -> pfx_len or 0 */
    entry   sp, 16
    movi    a8, 0
1:
    add     a9, a4, a8
    l8ui    a9, a9, 0
    beqz    a9, 2f
    bgeu    a8, a3, 3f
    add     a10, a2, a8
    l8ui    a10, a10, 0
    bne     a10, a9, 3f
    addi    a8, a8, 1
    j       1b
2:
    mov     a2, a8
    retw.n
3:
    movi    a2, 0
    retw.n
    .size ps_starts, .-ps_starts

/* ============================================================================
 * void mc_powersave_init(u32 now_ms)
 *   a2 = now_ms
 * ============================================================================ */
    .section .text.mc_powersave_init, "ax", @progbits
    .align 4
    .global mc_powersave_init
    .type mc_powersave_init, @function
mc_powersave_init:
    entry   sp, 16
    movi    a4, g_ps_state
    movi    a5, 0
    s32i    a5, a4, 0
    s32i    a5, a4, 4
    s32i    a5, a4, 8
    s32i    a2, a4, PS_OFF_STARTED_MS
    movi    a6, 2000
    add     a6, a2, a6
    s32i    a6, a4, PS_OFF_AWAKE_UNTIL_MS
    s32i    a5, a4, 20
    s32i    a5, a4, 24
    s32i    a5, a4, 28
    movi    a6, 1
    s8i     a6, a4, PS_OFF_SUPPORTED
    s8i     a6, a4, PS_OFF_FLAGS
    movi    a4, g_ui_sleep_pct
    s8i     a5, a4, 0
    retw.n
    .size mc_powersave_init, .-mc_powersave_init

/* ============================================================================
 * void mc_powersave_note_activity(u32 now_ms, u32 grace_ms)
 *   a2 = now_ms, a3 = grace_ms
 * ============================================================================ */
    .section .text.mc_powersave_note_activity, "ax", @progbits
    .align 4
    .global mc_powersave_note_activity
    .type mc_powersave_note_activity, @function
mc_powersave_note_activity:
    entry   sp, 16
    movi    a4, g_ps_state
    add     a5, a2, a3              /* deadline = now_ms + grace_ms */
    l32i    a6, a4, PS_OFF_AWAKE_UNTIL_MS
    sub     a7, a5, a6              /* signed wrapping delta */
    bltz    a7, 1f
    beqz    a7, 1f
    s32i    a5, a4, PS_OFF_AWAKE_UNTIL_MS
1:
    retw.n
    .size mc_powersave_note_activity, .-mc_powersave_note_activity

/* ============================================================================
 * void mc_powersave_record(u32 slept_ms, u32 now_ms)
 *   a2 = slept_ms, a3 = now_ms
 * ============================================================================ */
    .section .text.mc_powersave_record, "ax", @progbits
    .align 4
    .global mc_powersave_record
    .type mc_powersave_record, @function
mc_powersave_record:
    entry   sp, 32
    movi    a4, g_ps_state

    /* Mark initialized bit0 if not yet set */
    l8ui    a8, a4, PS_OFF_FLAGS
    bbsi    a8, 0, 1f
    movi    a9, 1
    or      a8, a8, a9
    s8i     a8, a4, PS_OFF_FLAGS
1:
    /* 64-bit sleep_ms += slept_ms */
    l32i    a5, a4, PS_OFF_SLEEP_MS_LO
    l32i    a6, a4, PS_OFF_SLEEP_MS_HI
    add     a7, a5, a2
    bgeu    a7, a5, 2f
    addi    a6, a6, 1
2:
    s32i    a7, a4, PS_OFF_SLEEP_MS_LO
    s32i    a6, a4, PS_OFF_SLEEP_MS_HI

    /* wake_count++ */
    l32i    a8, a4, PS_OFF_WAKE_COUNT
    addi    a8, a8, 1
    s32i    a8, a4, PS_OFF_WAKE_COUNT

    /* elapsed_ms = max(1, now_ms - started_ms) */
    l32i    a8, a4, PS_OFF_STARTED_MS
    sub     a5, a3, a8
    bnez    a5, 3f
    movi    a5, 1
3:
    /* If elapsed_ms < 60000: pct = (sleep_ms * 100) / elapsed_ms
     * Else: pct = ((sleep_ms / 1000) * 100) / (elapsed_ms / 1000) */
    movi    a8, 60000
    bgeu    a5, a8, .Lpsr_sec

    mov     a10, a6                 /* hi */
    mov     a11, a7                 /* lo */
    call8   ps_mul64_100            /* a10:a11 = sleep_ms * 100 */
    mov     a12, a5                 /* elapsed_ms (< 60000 < 2^31) */
    call8   ps_udiv64_32            /* a10 = pct */
    j       .Lpsr_clamp

.Lpsr_sec:
    mov     a10, a6                 /* sleep_ms_hi */
    mov     a11, a7                 /* sleep_ms_lo */
    movi    a12, 1000
    call8   ps_udiv64_32            /* a10 = sleep_s */
    mov     a6, a10                 /* save sleep_s */

    movi    a10, 0
    mov     a11, a5                 /* elapsed_ms */
    movi    a12, 1000
    call8   ps_udiv64_32            /* a10 = elap_s */
    bnez    a10, 4f
    movi    a10, 1
4:
    mov     a7, a10                 /* save elap_s */

    movi    a10, 0
    mov     a11, a6                 /* sleep_s */
    call8   ps_mul64_100            /* a10:a11 = sleep_s * 100 */
    mov     a12, a7                 /* elap_s */
    call8   ps_udiv64_32            /* a10 = pct */

.Lpsr_clamp:
    movi    a8, 100
    bgeu    a8, a10, 5f
    mov     a10, a8
5:
    s8i     a10, a4, PS_OFF_SLEEP_PCT
    movi    a8, g_ui_sleep_pct
    s8i     a10, a8, 0
    retw.n
    .size mc_powersave_record, .-mc_powersave_record

/* ============================================================================
 * u32 mc_powersave_format_stats(u32 now_ms, u8 *out, u32 cap) -> len
 *   a2 = now_ms, a3 = out, a4 = cap
 * ============================================================================ */
    .section .text.mc_powersave_format_stats, "ax", @progbits
    .align 4
    .global mc_powersave_format_stats
    .type mc_powersave_format_stats, @function
mc_powersave_format_stats:
    entry   sp, 32
    beqz    a3, .Lpfs_zero
    beqz    a4, .Lpfs_zero

    movi    a5, g_ps_state
    l32i    a6, a5, PS_OFF_WAKE_COUNT
    bnez    a6, .Lpfs_has

    mov     a10, a3
    mov     a11, a4
    movi    a12, 0
    movi    a13, .Lps_str_nosleep
    call8   ps_puts
    mov     a2, a10
    retw.n

.Lpfs_has:
    /* "> asleep <pct>% of <up_min> min (<wakes> sleeps)" */
    mov     a10, a3
    mov     a11, a4
    movi    a12, 0
    movi    a13, .Lps_str_asleep
    call8   ps_puts
    mov     a7, a10

    mov     a10, a3
    mov     a11, a4
    mov     a12, a7
    l8ui    a13, a5, PS_OFF_SLEEP_PCT
    call8   ps_put_u32
    mov     a7, a10

    mov     a10, a3
    mov     a11, a4
    mov     a12, a7
    movi    a13, .Lps_str_pct_of
    call8   ps_puts
    mov     a7, a10

    l32i    a8, a5, PS_OFF_STARTED_MS
    sub     a11, a2, a8             /* elapsed_ms */
    movi    a10, 0
    movi    a12, 60000
    call8   ps_udiv64_32            /* a10 = up_min */
    mov     a13, a10
    mov     a10, a3
    mov     a11, a4
    mov     a12, a7
    call8   ps_put_u32
    mov     a7, a10

    mov     a10, a3
    mov     a11, a4
    mov     a12, a7
    movi    a13, .Lps_str_min_lp
    call8   ps_puts
    mov     a7, a10

    mov     a10, a3
    mov     a11, a4
    mov     a12, a7
    mov     a13, a6                 /* wakes */
    call8   ps_put_u32
    mov     a7, a10

    mov     a10, a3
    mov     a11, a4
    mov     a12, a7
    movi    a13, .Lps_str_sleeps
    call8   ps_puts
    mov     a2, a10
    retw.n

.Lpfs_zero:
    movi    a2, 0
    retw.n
    .size mc_powersave_format_stats, .-mc_powersave_format_stats

/* ============================================================================
 * u32 mc_powersave_cli(NodeState *node, const u8 *cmd, u32 cmd_len,
 *                      u8 *resp, u32 cap) -> len (0 if unhandled)
 *   a2=node, a3=cmd, a4=cmd_len, a5=resp, a6=cap
 * ============================================================================ */
    .section .text.mc_powersave_cli, "ax", @progbits
    .align 4
    .global mc_powersave_cli
    .type mc_powersave_cli, @function
mc_powersave_cli:
    entry   sp, 32
    beqz    a2, .Lpc_ret0
    beqz    a3, .Lpc_ret0
    beqz    a5, .Lpc_ret0
    beqz    a6, .Lpc_ret0

    /* Trim trailing whitespace */
.Lpc_rtrim:
    beqz    a4, .Lpc_ret0
    addi    a8, a4, -1
    add     a9, a3, a8
    l8ui    a10, a9, 0
    movi    a11, ' ';  beq a10, a11, 1f
    movi    a11, '\r'; beq a10, a11, 1f
    movi    a11, '\n'; beq a10, a11, 1f
    movi    a11, '\t'; bne a10, a11, .Lpc_ltrim
1:
    mov     a4, a8
    j       .Lpc_rtrim

    /* Trim leading whitespace */
.Lpc_ltrim:
    beqz    a4, .Lpc_ret0
    l8ui    a10, a3, 0
    movi    a11, ' ';  beq a10, a11, 1f
    movi    a11, '\t'; bne a10, a11, .Lpc_chk_query
1:
    addi    a3, a3, 1
    addi    a4, a4, -1
    j       .Lpc_ltrim

    /* 1. "powersaving" -> "on" / "off" */
.Lpc_chk_query:
    mov     a10, a3
    mov     a11, a4
    movi    a12, .Lps_cmd_ps
    call8   ps_eq
    beqz    a10, .Lpc_chk_on
    l16ui   a8, a2, NODE_OFF_FLAGS
    movi    a9, NODE_FLAG_POWERSAVING
    and     a8, a8, a9
    movi    a13, .Lps_str_on
    bnez    a8, .Lpc_ret_cstr
    movi    a13, .Lps_str_off
    j       .Lpc_ret_cstr

    /* 2. "powersaving on" */
.Lpc_chk_on:
    mov     a10, a3
    mov     a11, a4
    movi    a12, .Lps_cmd_on
    call8   ps_eq
    beqz    a10, .Lpc_chk_off
    movi    a7, g_ps_state
    l8ui    a8, a7, PS_OFF_SUPPORTED
    movi    a13, .Lps_str_nosup
    beqz    a8, .Lpc_ret_cstr
    l8ui    a8, a7, PS_OFF_BRIDGE_ACTIVE
    movi    a13, .Lps_str_nobridge
    bnez    a8, .Lpc_ret_cstr
    l16ui   a8, a2, NODE_OFF_FLAGS
    movi    a9, NODE_FLAG_POWERSAVING
    or      a8, a8, a9
    s16i    a8, a2, NODE_OFF_FLAGS
    movi    a9, 1
    s8i     a9, a7, PS_OFF_PREFS_DIRTY
    movi    a8, g_comp_gps_dirty
    beqz    a8, 2f
    s8i     a9, a8, 0
2:
    movi    a13, .Lps_str_on_2m
    j       .Lpc_ret_cstr

    /* 3. "powersaving off" */
.Lpc_chk_off:
    mov     a10, a3
    mov     a11, a4
    movi    a12, .Lps_cmd_off
    call8   ps_eq
    beqz    a10, .Lpc_chk_stats
    l16ui   a8, a2, NODE_OFF_FLAGS
    movi    a9, ~NODE_FLAG_POWERSAVING
    and     a8, a8, a9
    s16i    a8, a2, NODE_OFF_FLAGS
    movi    a7, g_ps_state
    movi    a9, 1
    s8i     a9, a7, PS_OFF_PREFS_DIRTY
    movi    a8, g_comp_gps_dirty
    beqz    a8, 3f
    s8i     a9, a8, 0
3:
    movi    a13, .Lps_str_off
    j       .Lpc_ret_cstr

    /* 4. "powersaving stats" */
.Lpc_chk_stats:
    mov     a10, a3
    mov     a11, a4
    movi    a12, .Lps_cmd_stats
    call8   ps_eq
    beqz    a10, .Lpc_chk_bridge
    l32i    a10, a2, NODE_OFF_UPTIME_MS
    mov     a11, a5
    mov     a12, a6
    call8   mc_powersave_format_stats
    mov     a2, a10
    retw.n

    /* 5. "set bridge.enabled <on|off|1|0>" — mutual exclusion with powersaving */
.Lpc_chk_bridge:
    mov     a10, a3
    mov     a11, a4
    movi    a12, .Lps_cmd_br_pfx
    call8   ps_starts
    beqz    a10, .Lpc_ret0
    add     a8, a3, a10
    sub     a9, a4, a10
    beqz    a9, .Lpc_ret0
    l8ui    a10, a8, 0
    movi    a7, g_ps_state
    movi    a11, '1'
    beq     a10, a11, .Lpc_br_on
    movi    a11, '0'
    beq     a10, a11, .Lpc_br_off
    movi    a11, 'o'
    bne     a10, a11, .Lpc_ret0
    movi    a11, 2
    bltu    a9, a11, .Lpc_ret0
    l8ui    a10, a8, 1
    movi    a11, 'n'
    beq     a10, a11, .Lpc_br_on
    movi    a11, 'f'
    beq     a10, a11, .Lpc_br_off
    j       .Lpc_ret0

.Lpc_br_on:
    movi    a8, 1
    s8i     a8, a7, PS_OFF_BRIDGE_ACTIVE
    l16ui   a8, a2, NODE_OFF_FLAGS
    movi    a9, ~NODE_FLAG_POWERSAVING
    and     a8, a8, a9
    s16i    a8, a2, NODE_OFF_FLAGS
    movi    a13, .Lps_str_ok
    j       .Lpc_ret_cstr

.Lpc_br_off:
    movi    a8, 0
    s8i     a8, a7, PS_OFF_BRIDGE_ACTIVE
    movi    a13, .Lps_str_ok
    j       .Lpc_ret_cstr

.Lpc_ret_cstr:
    mov     a10, a5
    mov     a11, a6
    movi    a12, 0
    call8   ps_puts
    mov     a2, a10
    retw.n

.Lpc_ret0:
    movi    a2, 0
    retw.n
    .size mc_powersave_cli, .-mc_powersave_cli
