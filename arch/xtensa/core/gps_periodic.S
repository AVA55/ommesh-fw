/* ============================================================================
 * MeshCore Pure Xtensa LX7 — Periodic GPS FSM & CLI (v1.19 #3753, #3823, #3845)
 * ZERO muluh / mulsh / quou / remu instructions!
 * ============================================================================ */
#undef BOARD_HELTEC_V4
#undef BOARD_HELTEC_V3
#undef BOARD_HELTEC_PAPER
#undef BOARD_T3S3
#include "meshcore_consts.inc"

    .section .rodata
    .align 4
.Ls_gp_gt:          .asciz "> "
.Ls_gp_ok:          .asciz "OK"
.Ls_gp_err:         .asciz "Err - out of range"
.Ls_gp_on_act:      .asciz "> on (active)"
.Ls_gp_on_wait:     .asciz "> on (waiting)"
.Ls_gp_off:         .asciz "> off"
.Ls_gp_turnon:      .asciz "OK - turning on and acquiring"
.Ls_gp_waking:      .asciz "OK - waking gps"
.Ls_gp_alron:       .asciz "OK - gps already on"
.Ls_gp_cmd_on:      .asciz "gps on"
.Ls_gp_cmd_off:     .asciz "gps off"
.Ls_gp_cmd_per:     .asciz "gps period"
.Ls_gp_cmd_persp:   .asciz "gps period "
.Ls_gp_cmd_ff:      .asciz "gps firstfix"
.Ls_gp_cmd_ffsp:    .asciz "gps firstfix "
.Ls_gp_cmd_once:    .asciz "gps once"
.Ls_gp_cmd_onces:   .asciz "gps once -s"
.Ls_gp_cmd_sync:    .asciz "gps sync"

    .section .text.mc_gps_periodic, "ax", @progbits

    .align 4
    .type gp_puts, @function
gp_puts:
    entry   sp, 16
1:  l8ui    a8, a5, 0
    beqz    a8, 2f
    bgeu    a4, a3, 2f
    add     a9, a2, a4
    s8i     a8, a9, 0
    addi    a4, a4, 1
    addi    a5, a5, 1
    j       1b
2:  mov     a2, a4
    retw.n

    .align 4
    .type gp_put_u32, @function
gp_put_u32:
    entry   sp, 32
    movi    a6, 0
    bnez    a5, 1f
    bgeu    a4, a3, 4f
    movi    a8, '0'; add a9, a2, a4; s8i a8, a9, 0; addi a4, a4, 1; j 4f
1:  beqz    a5, 3f
    mov     a10, a5; movi a11, 10; call8 xt_udiv32
    addi    a11, a11, '0'; add a9, sp, a6; s8i a11, a9, 0; addi a6, a6, 1
    mov     a5, a10; j 1b
3:  beqz    a6, 4f
    addi    a6, a6, -1; bgeu a4, a3, 4f
    add     a9, sp, a6; l8ui a8, a9, 0
    add     a9, a2, a4; s8i a8, a9, 0; addi a4, a4, 1; j 3b
4:  mov     a2, a4
    retw.n

    .align 4
    .type gp_eq, @function
gp_eq:
    entry   sp, 16
    movi    a8, 0
1:  add     a9, a4, a8; l8ui a9, a9, 0; beqz a9, 2f
    bgeu    a8, a3, 3f
    add     a10, a2, a8; l8ui a10, a10, 0; bne a10, a9, 3f
    addi    a8, a8, 1; j 1b
2:  bne     a8, a3, 3f; movi a2, 1; retw.n
3:  movi    a2, 0; retw.n

    .align 4
    .type gp_starts, @function
gp_starts:
    entry   sp, 16
    movi    a8, 0
1:  add     a9, a4, a8; l8ui a9, a9, 0; beqz a9, 2f
    bgeu    a8, a3, 3f
    add     a10, a2, a8; l8ui a10, a10, 0; bne a10, a9, 3f
    addi    a8, a8, 1; j 1b
2:  mov     a2, a8; retw.n
3:  movi    a2, 0; retw.n

/* u32 gp_parse_dur(s=a2, len=a3, out=a4) -> 1/0 (<=86400, no muluh!) */
    .align 4
    .type gp_parse_dur, @function
gp_parse_dur:
    entry   sp, 16
    beqz    a3, .Lxgpd_fail
    movi    a5, 0                   /* acc */
    movi    a6, 0                   /* i */
    movi    a7, 0                   /* digits */
    movi    a11, 10
    movi    a12, 86400
1:  bgeu    a6, a3, .Lxgpd_m1
    add     a8, a2, a6; l8ui a8, a8, 0
    addi    a9, a8, -'0'
    bgeu    a9, a11, .Lxgpd_unit
    movi    a7, 1
    mull    a5, a5, a11; add a5, a5, a9
    bltu    a12, a5, .Lxgpd_fail
    addi    a6, a6, 1; j 1b
.Lxgpd_unit:
    beqz    a7, .Lxgpd_fail
    addi    a9, a6, 1; bne a9, a3, .Lxgpd_fail
    movi    a9, 's'; beq a8, a9, .Lxgpd_m1
    movi    a9, 'm'; beq a8, a9, .Lxgpd_m60
    movi    a9, 'h'; beq a8, a9, .Lxgpd_m3600
    movi    a9, 'd'; beq a8, a9, .Lxgpd_m86400
    j       .Lxgpd_fail
.Lxgpd_m60:
    movi    a9, 1440; bltu a9, a5, .Lxgpd_fail
    movi    a9, 60; mull a5, a5, a9; j .Lxgpd_m1
.Lxgpd_m3600:
    movi    a9, 24; bltu a9, a5, .Lxgpd_fail
    movi    a9, 3600; mull a5, a5, a9; j .Lxgpd_m1
.Lxgpd_m86400:
    movi    a9, 1; bltu a9, a5, .Lxgpd_fail
    mull    a5, a5, a12
.Lxgpd_m1:
    beqz    a7, .Lxgpd_fail
    bltu    a12, a5, .Lxgpd_fail
    s32i    a5, a4, 0
    movi    a2, 1
    retw.n
.Lxgpd_fail:
    movi    a2, 0
    retw.n

/* ============================================================================
 * u32 mc_gps_periodic_tick(now_ms=a2, has_valid_fix=a3, time_synced=a4) -> hw_on (0/1)
 * ============================================================================ */
    .align 4
    .global mc_gps_periodic_tick
    .type mc_gps_periodic_tick, @function
mc_gps_periodic_tick:
    entry   sp, 16
    movi    a5, g_gps_cli_cfg
    l8ui    a6, a5, 0               /* enabled */
    l8ui    a7, a5, 2               /* flags */
    bnez    a6, 1f
    bbsi    a7, 1, 1f               /* once_active */
    movi    a8, 0; s8i a8, a5, 1
    movi    a2, 0; retw.n
1:  l32i    a8, a5, 4               /* period_s */
    bnez    a8, 2f
    bbsi    a7, 1, 2f
    movi    a9, 1; s8i a9, a5, 1
    movi    a2, 1; retw.n
2:  l8ui    a9, a5, 1               /* hw_on */
    beqz    a9, .Lxgpt_sleep

    /* Active window */
    beqz    a3, .Lxgpt_nofix
    movi    a9, 0x01; or a7, a7, a9; s8i a7, a5, 2
    l32i    a9, a5, 16              /* fix_at_ms */
    bnez    a9, 3f
    s32i    a2, a5, 16
    movi    a2, 1; retw.n
3:  sub     a9, a2, a9
    movi    a10, GPS_SETTLE_MS
    bltu    a9, a10, .Lxgpt_on
    /* v1.19 (#3845): don't close window before time sync */
    bbci    a7, 2, 4f
    beqz    a4, .Lxgpt_on
4:  movi    a9, ~0x06; and a7, a7, a9; s8i a7, a5, 2
    movi    a9, 0; s8i a9, a5, 1; s32i a9, a5, 16
    s32i    a2, a5, 12
    movi    a2, 0; retw.n

.Lxgpt_nofix:
    movi    a9, 0; s32i a9, a5, 16
    bbsi    a7, 0, 5f               /* first_fix_done? */
    bbci    a7, 3, 6f               /* firstfix_set? */
    l32i    a9, a5, 8               /* firstfix_s */
    beqz    a9, .Lxgpt_on
    j       7f
6:  movi    a9, GPS_FIRST_FIX_DEFAULT_S
7:  movi    a10, 1000
    mull    a9, a9, a10
    j       8f
5:  movi    a9, GPS_PERIODIC_ACQ_TIMEOUT_MS
8:  l32i    a10, a5, 12
    sub     a10, a2, a10
    bltu    a10, a9, .Lxgpt_on
    movi    a9, ~0x02; and a7, a7, a9; s8i a7, a5, 2
    movi    a9, 0; s8i a9, a5, 1
    s32i    a2, a5, 12
    movi    a2, 0; retw.n

.Lxgpt_on:
    movi    a2, 1; retw.n

.Lxgpt_sleep:
    bbsi    a7, 1, 9f
    movi    a10, 1000
    mull    a9, a8, a10
    l32i    a10, a5, 12
    sub     a10, a2, a10
    bltu    a10, a9, 10f
9:  movi    a9, 1; s8i a9, a5, 1
    movi    a9, 0; s32i a9, a5, 16
    s32i    a2, a5, 12
    l32i    a9, a5, 20; addi a9, a9, 1; s32i a9, a5, 20
    movi    a2, 1; retw.n
10: movi    a2, 0; retw.n
    .size mc_gps_periodic_tick, .-mc_gps_periodic_tick

/* ============================================================================
 * u32 mc_v119_gps_cli(node=a2, cmd=a3, cmd_len=a4, resp=a5, resp_cap=a6)
 * ============================================================================ */
    .align 4
    .global mc_v119_gps_cli
    .type mc_v119_gps_cli, @function
mc_v119_gps_cli:
    entry   sp, 32
    movi    a7, g_gps_cli_cfg

    movi    a8, 3; bltu a4, a8, .Lxgpc_unh
    l8ui    a8, a3, 0; movi a9, 'g'; bne a8, a9, .Lxgpc_unh
    l8ui    a8, a3, 1; movi a9, 'p'; bne a8, a9, .Lxgpc_unh
    l8ui    a8, a3, 2; movi a9, 's'; bne a8, a9, .Lxgpc_unh

    /* 1. "gps" */
    movi    a8, 3; bne a4, a8, .Lxgpc_on
    l8ui    a8, a7, 0; beqz a8, 1f
    l8ui    a8, a7, 1; beqz a8, 2f
    movi    a13, .Ls_gp_on_act; j .Lxgpc_cstr
2:  movi    a13, .Ls_gp_on_wait; j .Lxgpc_cstr
1:  movi    a13, .Ls_gp_off; j .Lxgpc_cstr

.Lxgpc_on:
    mov     a10, a3; mov a11, a4; movi a12, .Ls_gp_cmd_on; call8 gp_eq; beqz a10, .Lxgpc_off
    movi    a8, 1; s8i a8, a7, 0; s8i a8, a7, 1
    l8ui    a8, a7, 2; movi a9, 0x04; or a8, a8, a9; s8i a8, a7, 2
    l32i    a8, a2, NODE_OFF_UPTIME_MS; s32i a8, a7, 12
    movi    a8, 0; s32i a8, a7, 16
    movi    a13, .Ls_gp_ok; j .Lxgpc_cstr

.Lxgpc_off:
    mov     a10, a3; mov a11, a4; movi a12, .Ls_gp_cmd_off; call8 gp_eq; beqz a10, .Lxgpc_gper
    movi    a8, 0; s8i a8, a7, 0; s8i a8, a7, 1
    l8ui    a8, a7, 2; movi a9, ~0x02; and a8, a8, a9; s8i a8, a7, 2
    movi    a13, .Ls_gp_ok; j .Lxgpc_cstr

.Lxgpc_gper:
    mov     a10, a3; mov a11, a4; movi a12, .Ls_gp_cmd_per; call8 gp_eq; beqz a10, .Lxgpc_sper
    mov     a10, a5; mov a11, a6; movi a12, 0; movi a13, .Ls_gp_gt; call8 gp_puts
    mov     a12, a10; mov a10, a5; mov a11, a6; l32i a13, a7, 4; call8 gp_put_u32
    bgeu    a10, a6, 9f
    movi    a8, 's'; add a9, a5, a10; s8i a8, a9, 0; addi a10, a10, 1
9:  mov     a2, a10; retw.n

.Lxgpc_sper:
    mov     a10, a3; mov a11, a4; movi a12, .Ls_gp_cmd_persp; call8 gp_starts; beqz a10, .Lxgpc_gff
    add     a8, a3, a10; sub a9, a4, a10
    mov     a10, a8; mov a11, a9; addi a12, sp, 0; call8 gp_parse_dur; beqz a10, .Lxgpc_err
    l32i    a8, sp, 0; s32i a8, a7, 4
    movi    a9, 0xFFFF; bgeu a9, a8, 1f; mov a8, a9
1:  movi    a9, NODE_OFF_GPS_PERIOD_S; add a9, a2, a9; s16i a8, a9, 0
    movi    a13, .Ls_gp_ok; j .Lxgpc_cstr

.Lxgpc_gff:
    mov     a10, a3; mov a11, a4; movi a12, .Ls_gp_cmd_ff; call8 gp_eq; beqz a10, .Lxgpc_sff
    mov     a10, a5; mov a11, a6; movi a12, 0; movi a13, .Ls_gp_gt; call8 gp_puts
    mov     a12, a10; mov a10, a5; mov a11, a6
    l8ui    a8, a7, 2; bbsi a8, 3, 1f
    movi    a13, GPS_FIRST_FIX_DEFAULT_S; j 2f
1:  l32i    a13, a7, 8
2:  call8   gp_put_u32
    bgeu    a10, a6, 9f
    movi    a8, 's'; add a9, a5, a10; s8i a8, a9, 0; addi a10, a10, 1
9:  mov     a2, a10; retw.n

.Lxgpc_sff:
    mov     a10, a3; mov a11, a4; movi a12, .Ls_gp_cmd_ffsp; call8 gp_starts; beqz a10, .Lxgpc_once
    add     a8, a3, a10; sub a9, a4, a10
    mov     a10, a8; mov a11, a9; addi a12, sp, 0; call8 gp_parse_dur; beqz a10, .Lxgpc_err
    l32i    a8, sp, 0; s32i a8, a7, 8
    l8ui    a8, a7, 2; movi a9, 0x08; or a8, a8, a9; s8i a8, a7, 2
    movi    a13, .Ls_gp_ok; j .Lxgpc_cstr

.Lxgpc_once:
    mov     a10, a3; mov a11, a4; movi a12, .Ls_gp_cmd_once; call8 gp_eq; bnez a10, .Lxgpc_do_once
    mov     a10, a3; mov a11, a4; movi a12, .Ls_gp_cmd_onces; call8 gp_eq; beqz a10, .Lxgpc_sync
    l8ui    a8, a7, 2; movi a9, 0x04; or a8, a8, a9; s8i a8, a7, 2
.Lxgpc_do_once:
    l8ui    a8, a7, 2; movi a9, 0x02; or a8, a8, a9; s8i a8, a7, 2
    l8ui    a9, a7, 1; bnez a9, 1f
    movi    a8, 1; s8i a8, a7, 1
    l32i    a8, a2, NODE_OFF_UPTIME_MS; s32i a8, a7, 12
    movi    a8, 0; s32i a8, a7, 16
    l8ui    a9, a7, 0; beqz a9, 2f
    movi    a13, .Ls_gp_waking; j .Lxgpc_cstr
2:  movi    a13, .Ls_gp_turnon; j .Lxgpc_cstr
1:  movi    a13, .Ls_gp_alron; j .Lxgpc_cstr

.Lxgpc_sync:
    mov     a10, a3; mov a11, a4; movi a12, .Ls_gp_cmd_sync; call8 gp_eq; beqz a10, .Lxgpc_unh
    l8ui    a8, a7, 2; movi a9, 0x04; or a8, a8, a9; s8i a8, a7, 2
    movi    a13, .Ls_gp_ok; j .Lxgpc_cstr

.Lxgpc_err:
    movi    a13, .Ls_gp_err
.Lxgpc_cstr:
    mov     a10, a5; mov a11, a6; movi a12, 0; call8 gp_puts
    mov     a2, a10; retw.n
.Lxgpc_unh:
    movi    a2, 0; retw.n
    .size mc_v119_gps_cli, .-mc_v119_gps_cli
