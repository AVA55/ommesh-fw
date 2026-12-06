/* ============================================================================
 * MeshCore Pure Xtensa LX7 — v1.19 Common CLI Extensions & Shared State
 *   - #4014: get/set ro.password, password <pw> conflict checks
 *   - #3682: get/set flood.max.unscoped, get/set flood.max.advert
 *   ZERO muluh / mulsh / quou / remu instructions!
 * ============================================================================ */
#undef BOARD_HELTEC_V4
#undef BOARD_HELTEC_V3
#undef BOARD_HELTEC_PAPER
#undef BOARD_T3S3
#include "meshcore_consts.inc"

    .weak g_comp_tz_sec
    .weak g_comp_ts_dirty
    .weak g_comp_gps_dirty
    .weak mc_v119_gps_cli
    .weak mc_cli_ext

    .bss
    .align 4
    .global g_rptr_ro_pass
g_rptr_ro_pass:     .space 16
    .global g_comp_ble_name
g_comp_ble_name:    .space 32
    .global g_gps_cli_cfg
g_gps_cli_cfg:      .space 24

    .section .rodata
    .align 4
.Ls_v19_gt:             .asciz "> "
.Ls_v19_ok:             .asciz "OK"
.Ls_v19_err_rng:        .asciz "Err - out of range"
.Ls_v19_err_ro:         .asciz "Error, must differ from admin and guest passwords"
.Ls_v19_err_adm:        .asciz "Error, must differ from guest and ro passwords"
.Ls_v19_pw_now:         .asciz "password now: "
.Ls_v19_get_ro:         .asciz "get ro.password"
.Ls_v19_set_ro_bare:    .asciz "set ro.password"
.Ls_v19_set_ro:         .asciz "set ro.password "
.Ls_v19_pw:             .asciz "password "
.Ls_v19_get_fmu:        .asciz "get flood.max.unscoped"
.Ls_v19_set_fmu:        .asciz "set flood.max.unscoped "
.Ls_v19_get_fma:        .asciz "get flood.max.advert"
.Ls_v19_set_fma:        .asciz "set flood.max.advert "
.Ls_v19_get_aloc:       .asciz "get advert.loc"
.Ls_v19_set_aloc:       .asciz "set advert.loc "
.Ls_v19_none:           .asciz "none"
.Ls_v19_share:          .asciz "share"
.Ls_v19_prefs:          .asciz "prefs"
.Ls_v19_gt_none:        .asciz "> none"
.Ls_v19_gt_share:       .asciz "> share"
.Ls_v19_gt_prefs:       .asciz "> prefs"
.Ls_v19_err_pol:        .asciz "Error, invalid policy"
.Ls_v19_get_adc:        .asciz "get adc.multiplier"
.Ls_v19_set_adc:        .asciz "set adc.multiplier "
.Ls_v19_adc_def:        .asciz "OK - using default board multiplier"
.Ls_v19_adc_set:        .asciz "OK - multiplier set to "
.Ls_v19_err_adc:        .asciz "Error, must be from 0 to 10"
.Ls_v19_get_ble:        .asciz "get ble.name"
.Ls_v19_set_ble_bare:   .asciz "set ble.name"
.Ls_v19_set_ble:        .asciz "set ble.name "
.Ls_v19_mc_pfx:         .asciz "MeshCore-"
.Ls_v19_ble_rst:        .asciz "> BLE name reset to MeshCore-"
.Ls_v19_ble_now:        .asciz "> BLE name is now "
.Ls_v19_reboot:         .asciz " (reboot to apply)"
.Ls_v19_err_chr:        .asciz "Error, bad chars"
.Ls_v19_get_tz:         .asciz "get tz.offset"
.Ls_v19_set_tz:         .asciz "set tz.offset "
.Ls_v19_err_tz:         .asciz "Error, must be from -12 to +14"
.Ls_v19_q0:             .asciz ".0"
.Ls_v19_q25:            .asciz ".25"
.Ls_v19_q5:             .asciz ".5"
.Ls_v19_q75:            .asciz ".75"

    .section .text.mc_v119_cli, "ax", @progbits

/* u32 v19_puts(resp=a2, cap=a3, pos=a4, cstr=a5) -> new_pos */
    .align 4
    .type v19_puts, @function
v19_puts:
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

/* u32 v19_put_u32(resp=a2, cap=a3, pos=a4, val=a5) -> new_pos (no quou/remu) */
    .align 4
    .type v19_put_u32, @function
v19_put_u32:
    entry   sp, 32
    movi    a6, 0
    bnez    a5, 1f
    bgeu    a4, a3, 4f
    movi    a8, '0'
    add     a9, a2, a4
    s8i     a8, a9, 0
    addi    a4, a4, 1
    j       4f
1:  beqz    a5, 3f
    mov     a10, a5
    movi    a11, 10
    call8   xt_udiv32               /* a10=q, a11=r */
    addi    a11, a11, '0'
    add     a9, sp, a6
    s8i     a11, a9, 0
    addi    a6, a6, 1
    mov     a5, a10
    j       1b
3:  beqz    a6, 4f
    addi    a6, a6, -1
    bgeu    a4, a3, 4f
    add     a9, sp, a6
    l8ui    a8, a9, 0
    add     a9, a2, a4
    s8i     a8, a9, 0
    addi    a4, a4, 1
    j       3b
4:  mov     a2, a4
    retw.n

/* u32 v19_eq(s=a2, len=a3, lit=a4) -> 1/0 */
    .align 4
    .type v19_eq, @function
v19_eq:
    entry   sp, 16
    movi    a8, 0
1:  add     a9, a4, a8
    l8ui    a9, a9, 0
    beqz    a9, 2f
    bgeu    a8, a3, 3f
    add     a10, a2, a8
    l8ui    a10, a10, 0
    bne     a10, a9, 3f
    addi    a8, a8, 1
    j       1b
2:  bne     a8, a3, 3f
    movi    a2, 1
    retw.n
3:  movi    a2, 0
    retw.n

/* u32 v19_starts(s=a2, len=a3, lit=a4) -> prefix_len or 0 */
    .align 4
    .type v19_starts, @function
v19_starts:
    entry   sp, 16
    movi    a8, 0
1:  add     a9, a4, a8
    l8ui    a9, a9, 0
    beqz    a9, 2f
    bgeu    a8, a3, 3f
    add     a10, a2, a8
    l8ui    a10, a10, 0
    bne     a10, a9, 3f
    addi    a8, a8, 1
    j       1b
2:  mov     a2, a8
    retw.n
3:  movi    a2, 0
    retw.n

/* u32 v19_parse_u32(s=a2, len=a3, out=a4) -> 1/0 */
    .align 4
    .type v19_parse_u32, @function
v19_parse_u32:
    entry   sp, 16
    beqz    a3, 3f
    movi    a8, 0
    movi    a9, 0
    movi    a11, 10
1:  bgeu    a9, a3, 2f
    add     a10, a2, a9
    l8ui    a10, a10, 0
    addi    a10, a10, -'0'
    bgeu    a10, a11, 3f
    mull    a8, a8, a11
    add     a8, a8, a10
    addi    a9, a9, 1
    j       1b
2:  s32i    a8, a4, 0
    movi    a2, 1
    retw.n
3:  movi    a2, 0
    retw.n

/* u32 v19_parse_milli(s=a2, len=a3, out=a4) -> 1/0 (0..10000) */
    .align 4
    .type v19_parse_milli, @function
v19_parse_milli:
    entry   sp, 16
    beqz    a3, .Lxpm_fail
    movi    a5, 0                   /* acc */
    movi    a6, 0                   /* i */
    movi    a7, 0                   /* saw_digit */
    movi    a11, 10
.Lxpm_int:
    bgeu    a6, a3, .Lxpm_no_frac
    add     a8, a2, a6
    l8ui    a8, a8, 0
    movi    a9, '.'
    beq     a8, a9, .Lxpm_dot
    addi    a8, a8, -'0'
    bgeu    a8, a11, .Lxpm_fail
    movi    a7, 1
    mull    a5, a5, a11
    add     a5, a5, a8
    bltu    a11, a5, .Lxpm_fail
    addi    a6, a6, 1
    j       .Lxpm_int
.Lxpm_no_frac:
    beqz    a7, .Lxpm_fail
    movi    a9, 1000
    mull    a5, a5, a9
    j       .Lxpm_done
.Lxpm_dot:
    addi    a6, a6, 1
    movi    a9, 1000
    mull    a5, a5, a9
    movi    a9, 100                 /* weight: 100, 10, 1, 0 */
.Lxpm_frac:
    bgeu    a6, a3, .Lxpm_fend
    add     a8, a2, a6
    l8ui    a8, a8, 0
    addi    a8, a8, -'0'
    bgeu    a8, a11, .Lxpm_fail
    movi    a7, 1
    beqz    a9, 1f
    mull    a10, a8, a9
    add     a5, a5, a10
    movi    a10, 100
    beq     a9, a10, 2f
    movi    a10, 10
    beq     a9, a10, 3f
    movi    a9, 0
    j       1f
2:  movi    a9, 10
    j       1f
3:  movi    a9, 1
1:  addi    a6, a6, 1
    j       .Lxpm_frac
.Lxpm_fend:
    beqz    a7, .Lxpm_fail
.Lxpm_done:
    movi    a9, 10000
    bltu    a9, a5, .Lxpm_fail
    s32i    a5, a4, 0
    movi    a2, 1
    retw.n
.Lxpm_fail:
    movi    a2, 0
    retw.n

/* u32 v19_put_milli(resp=a2, cap=a3, pos=a4, val_x1000=a5) -> new_pos */
    .align 4
    .type v19_put_milli, @function
v19_put_milli:
    entry   sp, 32
    mov     a10, a5
    movi    a11, 1000
    call8   xt_udiv32               /* a10=whole, a11=frac */
    mov     a6, a11
    mov     a13, a10
    mov     a10, a2
    mov     a11, a3
    mov     a12, a4
    call8   v19_put_u32
    mov     a4, a10
    bgeu    a4, a3, 9f
    movi    a8, '.'
    add     a9, a2, a4
    s8i     a8, a9, 0
    addi    a4, a4, 1
    mov     a10, a6
    movi    a11, 100
    call8   xt_udiv32
    mov     a6, a11
    bgeu    a4, a3, 9f
    addi    a10, a10, '0'
    add     a9, a2, a4
    s8i     a10, a9, 0
    addi    a4, a4, 1
    mov     a10, a6
    movi    a11, 10
    call8   xt_udiv32
    mov     a6, a11
    bgeu    a4, a3, 9f
    addi    a10, a10, '0'
    add     a9, a2, a4
    s8i     a10, a9, 0
    addi    a4, a4, 1
    bgeu    a4, a3, 9f
    addi    a6, a6, '0'
    add     a9, a2, a4
    s8i     a6, a9, 0
    addi    a4, a4, 1
9:  mov     a2, a4
    retw.n

/* u32 v19_parse_tz_q(s=a2, len=a3, out_q=a4) -> 1/0 (-48..+56) */
    .align 4
    .type v19_parse_tz_q, @function
v19_parse_tz_q:
    entry   sp, 16
    beqz    a3, .Lxptz_fail
    movi    a5, 0                   /* neg */
    movi    a6, 0                   /* i */
    l8ui    a8, a2, 0
    movi    a9, '-'
    bne     a8, a9, 1f
    movi    a5, 1
    addi    a6, a6, 1
    j       2f
1:  movi    a9, '+'
    bne     a8, a9, 2f
    addi    a6, a6, 1
2:  bgeu    a6, a3, .Lxptz_fail
    movi    a7, 0                   /* hrs */
    movi    a10, 0                  /* digits */
    movi    a11, 10
.Lxptz_hr:
    bgeu    a6, a3, .Lxptz_nofrac
    add     a8, a2, a6
    l8ui    a8, a8, 0
    movi    a9, '.'
    beq     a8, a9, .Lxptz_dot
    addi    a8, a8, -'0'
    bgeu    a8, a11, .Lxptz_fail
    mull    a7, a7, a11
    add     a7, a7, a8
    movi    a9, 14
    bltu    a9, a7, .Lxptz_fail
    addi    a10, a10, 1
    addi    a6, a6, 1
    j       .Lxptz_hr
.Lxptz_nofrac:
    beqz    a10, .Lxptz_fail
    slli    a7, a7, 2
    j       .Lxptz_sign
.Lxptz_dot:
    beqz    a10, .Lxptz_fail
    addi    a6, a6, 1
    sub     a10, a3, a6             /* frac_len */
    beqz    a10, .Lxptz_fail
    movi    a9, 2
    bltu    a9, a10, .Lxptz_fail
    add     a8, a2, a6
    l8ui    a8, a8, 0
    addi    a8, a8, -'0'
    bgeu    a8, a11, .Lxptz_fail
    mull    a8, a8, a11
    bne     a10, a9, 3f
    addi    a6, a6, 1
    add     a9, a2, a6
    l8ui    a9, a9, 0
    addi    a9, a9, -'0'
    bgeu    a9, a11, .Lxptz_fail
    add     a8, a8, a9
3:  slli    a7, a7, 2
    beqz    a8, .Lxptz_sign
    movi    a9, 25
    bne     a8, a9, 31f
    addi    a7, a7, 1
    j       .Lxptz_sign
31: movi    a9, 50
    bne     a8, a9, 32f
    addi    a7, a7, 2
    j       .Lxptz_sign
32: movi    a9, 75
    bne     a8, a9, .Lxptz_fail
    addi    a7, a7, 3
.Lxptz_sign:
    beqz    a5, 4f
    neg     a7, a7
4:  movi    a9, -48
    blt     a7, a9, .Lxptz_fail
    movi    a9, 56
    blt     a9, a7, .Lxptz_fail
    s32i    a7, a4, 0
    movi    a2, 1
    retw.n
.Lxptz_fail:
    movi    a2, 0
    retw.n

/* u32 v19_put_tz_q(resp=a2, cap=a3, pos=a4, q=a5) -> new_pos */
    .align 4
    .type v19_put_tz_q, @function
v19_put_tz_q:
    entry   sp, 32
    bgez    a5, 1f
    bgeu    a4, a3, 9f
    movi    a8, '-'
    add     a9, a2, a4
    s8i     a8, a9, 0
    addi    a4, a4, 1
    neg     a5, a5
1:  extui   a6, a5, 0, 2            /* rem 0..3 */
    srli    a13, a5, 2              /* hrs */
    mov     a10, a2
    mov     a11, a3
    mov     a12, a4
    call8   v19_put_u32
    mov     a12, a10
    mov     a10, a2
    mov     a11, a3
    beqz    a6, 10f
    movi    a8, 1
    beq     a6, a8, 11f
    movi    a8, 2
    beq     a6, a8, 12f
    movi    a13, .Ls_v19_q75
    j       13f
10: movi    a13, .Ls_v19_q0
    j       13f
11: movi    a13, .Ls_v19_q25
    j       13f
12: movi    a13, .Ls_v19_q5
13: call8   v19_puts
    mov     a2, a10
    retw.n
9:  mov     a2, a4
    retw.n

/* ============================================================================
 * u32 mc_v119_pw_conflict(node=a2, pw=a3, pw_len=a4, kind=a5) -> 1/0
 * ============================================================================ */
    .align 4
    .global mc_v119_pw_conflict
    .type mc_v119_pw_conflict, @function
mc_v119_pw_conflict:
    entry   sp, 32
    beqz    a4, .Lxpwc_ok
    movi    a8, 15
    bgeu    a8, a4, 1f
    mov     a4, a8
1:
    beqz    a5, .Lxpwc_guest
    mov     a10, a3
    mov     a11, a4
    movi    a8, NODE_OFF_ADMIN_PASS
    add     a12, a2, a8
    call8   v19_eq
    bnez    a10, .Lxpwc_hit

.Lxpwc_guest:
    movi    a8, 1
    beq     a5, a8, .Lxpwc_ro
    movi    a8, NODE_OFF_GUEST_PASS
    add     a12, a2, a8
    l8ui    a8, a12, 0
    beqz    a8, .Lxpwc_ro
    mov     a10, a3
    mov     a11, a4
    call8   v19_eq
    bnez    a10, .Lxpwc_hit

.Lxpwc_ro:
    movi    a8, 2
    beq     a5, a8, .Lxpwc_ok
    movi    a12, g_rptr_ro_pass
    l8ui    a8, a12, 0
    beqz    a8, .Lxpwc_ok
    mov     a10, a3
    mov     a11, a4
    call8   v19_eq
    bnez    a10, .Lxpwc_hit

.Lxpwc_ok:
    movi    a2, 0
    retw.n
.Lxpwc_hit:
    movi    a2, 1
    retw.n
    .size mc_v119_pw_conflict, .-mc_v119_pw_conflict

/* ============================================================================
 * u32 mc_v119_cli_ext(node=a2, cmd=a3, cmd_len=a4, resp=a5, resp_cap=a6)
 * Register map: a2=node, a3=cmd, a4=cmd_len, a5=resp, a6=cap, a7=pos
 * ============================================================================ */
    .align 4
    .global mc_v119_cli_ext
    .type mc_v119_cli_ext, @function
mc_v119_cli_ext:
    entry   sp, 48
    movi    a7, 0

    /* 1. "get ro.password" */
    mov     a10, a3
    mov     a11, a4
    movi    a12, .Ls_v19_get_ro
    call8   v19_eq
    beqz    a10, .Lxv19_set_ro_bare
    mov     a10, a5
    mov     a11, a6
    mov     a12, a7
    movi    a13, .Ls_v19_gt
    call8   v19_puts
    mov     a12, a10
    mov     a10, a5
    mov     a11, a6
    movi    a13, g_rptr_ro_pass
    call8   v19_puts
    mov     a2, a10
    retw.n

    /* 2. "set ro.password" */
.Lxv19_set_ro_bare:
    mov     a10, a3
    mov     a11, a4
    movi    a12, .Ls_v19_set_ro_bare
    call8   v19_eq
    beqz    a10, .Lxv19_set_ro
    movi    a8, g_rptr_ro_pass
    movi    a9, 0
    s8i     a9, a8, 0
    j       .Lxv19_ret_ok

    /* 3. "set ro.password <pw>" */
.Lxv19_set_ro:
    mov     a10, a3
    mov     a11, a4
    movi    a12, .Ls_v19_set_ro
    call8   v19_starts
    beqz    a10, .Lxv19_set_adm
    add     a8, a3, a10
    sub     a9, a4, a10
    movi    a11, 15
    bgeu    a11, a9, 1f
    mov     a9, a11
1:  s32i    a8, sp, 0
    s32i    a9, sp, 4
    mov     a10, a2
    mov     a11, a8
    mov     a12, a9
    movi    a13, 2
    call8   mc_v119_pw_conflict
    beqz    a10, 2f
    movi    a13, .Ls_v19_err_ro
    j       .Lxv19_ret_cstr
2:  l32i    a8, sp, 0
    l32i    a9, sp, 4
    movi    a10, g_rptr_ro_pass
    movi    a11, 0
3:  bgeu    a11, a9, 4f
    add     a12, a8, a11
    l8ui    a12, a12, 0
    add     a13, a10, a11
    s8i     a12, a13, 0
    addi    a11, a11, 1
    j       3b
4:  add     a13, a10, a11
    movi    a12, 0
    s8i     a12, a13, 0
    j       .Lxv19_ret_ok

    /* 4. "password <pw>" */
.Lxv19_set_adm:
    mov     a10, a3
    mov     a11, a4
    movi    a12, .Ls_v19_pw
    call8   v19_starts
    beqz    a10, .Lxv19_get_fmu
    add     a8, a3, a10
    sub     a9, a4, a10
    movi    a11, 15
    bgeu    a11, a9, 1f
    mov     a9, a11
1:  s32i    a8, sp, 0
    s32i    a9, sp, 4
    mov     a10, a2
    mov     a11, a8
    mov     a12, a9
    movi    a13, 0
    call8   mc_v119_pw_conflict
    beqz    a10, 2f
    movi    a13, .Ls_v19_err_adm
    j       .Lxv19_ret_cstr
2:  l32i    a8, sp, 0
    l32i    a9, sp, 4
    movi    a10, NODE_OFF_ADMIN_PASS
    add     a10, a2, a10
    movi    a11, 0
3:  bgeu    a11, a9, 4f
    add     a12, a8, a11
    l8ui    a12, a12, 0
    add     a13, a10, a11
    s8i     a12, a13, 0
    addi    a11, a11, 1
    j       3b
4:  add     a13, a10, a11
    movi    a12, 0
    s8i     a12, a13, 0
    mov     a10, a5
    mov     a11, a6
    movi    a12, 0
    movi    a13, .Ls_v19_pw_now
    call8   v19_puts
    mov     a12, a10
    mov     a10, a5
    mov     a11, a6
    movi    a13, NODE_OFF_ADMIN_PASS
    add     a13, a2, a13
    call8   v19_puts
    mov     a2, a10
    retw.n

    /* 5. "get flood.max.unscoped" */
.Lxv19_get_fmu:
    mov     a10, a3
    mov     a11, a4
    movi    a12, .Ls_v19_get_fmu
    call8   v19_eq
    beqz    a10, .Lxv19_set_fmu
    mov     a10, a5
    mov     a11, a6
    movi    a12, 0
    movi    a13, .Ls_v19_gt
    call8   v19_puts
    mov     a12, a10
    mov     a10, a5
    mov     a11, a6
    movi    a8, NODE_OFF_FLOOD_MAX_UNSCOPED
    add     a8, a2, a8
    l8ui    a13, a8, 0
    call8   v19_put_u32
    mov     a2, a10
    retw.n

    /* 6. "set flood.max.unscoped <0..64>" */
.Lxv19_set_fmu:
    mov     a10, a3
    mov     a11, a4
    movi    a12, .Ls_v19_set_fmu
    call8   v19_starts
    beqz    a10, .Lxv19_get_fma
    add     a8, a3, a10
    sub     a9, a4, a10
    mov     a10, a8
    mov     a11, a9
    addi    a12, sp, 8
    call8   v19_parse_u32
    beqz    a10, .Lxv19_err_rng
    l32i    a8, sp, 8
    movi    a9, 64
    bltu    a9, a8, .Lxv19_err_rng
    movi    a9, NODE_OFF_FLOOD_MAX_UNSCOPED
    add     a9, a2, a9
    s8i     a8, a9, 0
    j       .Lxv19_ret_ok

    /* 7. "get flood.max.advert" */
.Lxv19_get_fma:
    mov     a10, a3
    mov     a11, a4
    movi    a12, .Ls_v19_get_fma
    call8   v19_eq
    beqz    a10, .Lxv19_set_fma
    mov     a10, a5
    mov     a11, a6
    movi    a12, 0
    movi    a13, .Ls_v19_gt
    call8   v19_puts
    mov     a12, a10
    mov     a10, a5
    mov     a11, a6
    movi    a8, NODE_OFF_FLOOD_MAX_ADVERT
    add     a8, a2, a8
    l8ui    a13, a8, 0
    call8   v19_put_u32
    mov     a2, a10
    retw.n

    /* 8. "set flood.max.advert <0..64>" */
.Lxv19_set_fma:
    mov     a10, a3
    mov     a11, a4
    movi    a12, .Ls_v19_set_fma
    call8   v19_starts
    beqz    a10, .Lxv19_get_aloc
    add     a8, a3, a10
    sub     a9, a4, a10
    mov     a10, a8
    mov     a11, a9
    addi    a12, sp, 8
    call8   v19_parse_u32
    beqz    a10, .Lxv19_err_rng
    l32i    a8, sp, 8
    movi    a9, 64
    bltu    a9, a8, .Lxv19_err_rng
    movi    a9, NODE_OFF_FLOOD_MAX_ADVERT
    add     a9, a2, a9
    s8i     a8, a9, 0
    j       .Lxv19_ret_ok

    /* 9. "get advert.loc" (#3815) */
.Lxv19_get_aloc:
    mov     a10, a3
    mov     a11, a4
    movi    a12, .Ls_v19_get_aloc
    call8   v19_eq
    beqz    a10, .Lxv19_set_aloc
    movi    a8, NODE_OFF_ADVERT_LOC_POLICY
    add     a8, a2, a8
    l8ui    a8, a8, 0
    beqz    a8, 1f
    movi    a9, ADVERT_LOC_SHARE
    beq     a8, a9, 2f
    movi    a9, ADVERT_LOC_PREFS
    beq     a8, a9, 3f
    movi    a13, .Ls_v19_err_pol
    j       .Lxv19_ret_cstr
1:  movi    a13, .Ls_v19_gt_none
    j       .Lxv19_ret_cstr
2:  movi    a13, .Ls_v19_gt_share
    j       .Lxv19_ret_cstr
3:  movi    a13, .Ls_v19_gt_prefs
    j       .Lxv19_ret_cstr

    /* 10. "set advert.loc <none|share|prefs>" (#3815) */
.Lxv19_set_aloc:
    mov     a10, a3
    mov     a11, a4
    movi    a12, .Ls_v19_set_aloc
    call8   v19_starts
    beqz    a10, .Lxv19_get_adc
    add     a8, a3, a10
    sub     a9, a4, a10
    s32i    a8, sp, 0
    s32i    a9, sp, 4
    mov     a10, a8
    mov     a11, a9
    movi    a12, .Ls_v19_none
    call8   v19_eq
    beqz    a10, 1f
    movi    a8, ADVERT_LOC_NONE
    j       4f
1:  l32i    a10, sp, 0
    l32i    a11, sp, 4
    movi    a12, .Ls_v19_share
    call8   v19_eq
    beqz    a10, 2f
    movi    a8, ADVERT_LOC_SHARE
    j       4f
2:  l32i    a10, sp, 0
    l32i    a11, sp, 4
    movi    a12, .Ls_v19_prefs
    call8   v19_eq
    beqz    a10, 3f
    movi    a8, ADVERT_LOC_PREFS
    j       4f
3:  movi    a13, .Ls_v19_err_pol
    j       .Lxv19_ret_cstr
4:  movi    a9, NODE_OFF_ADVERT_LOC_POLICY
    add     a9, a2, a9
    s8i     a8, a9, 0
    j       .Lxv19_ret_ok

    /* 11. "get adc.multiplier" (#3785) */
.Lxv19_get_adc:
    mov     a10, a3
    mov     a11, a4
    movi    a12, .Ls_v19_get_adc
    call8   v19_eq
    beqz    a10, .Lxv19_set_adc
    mov     a10, a5
    mov     a11, a6
    movi    a12, 0
    movi    a13, .Ls_v19_gt
    call8   v19_puts
    mov     a12, a10
    mov     a10, a5
    mov     a11, a6
    movi    a8, NODE_OFF_ADC_MULT_X1000
    add     a8, a2, a8
    l16ui   a13, a8, 0
    call8   v19_put_milli
    mov     a2, a10
    retw.n

    /* 12. "set adc.multiplier <0.0..10.0>" (#3785) */
.Lxv19_set_adc:
    mov     a10, a3
    mov     a11, a4
    movi    a12, .Ls_v19_set_adc
    call8   v19_starts
    beqz    a10, .Lxv19_get_ble
    add     a8, a3, a10
    sub     a9, a4, a10
    mov     a10, a8
    mov     a11, a9
    addi    a12, sp, 8
    call8   v19_parse_milli
    beqz    a10, 1f
    l32i    a8, sp, 8
    movi    a9, NODE_OFF_ADC_MULT_X1000
    add     a9, a2, a9
    s16i    a8, a9, 0
    bnez    a8, 2f
    movi    a13, .Ls_v19_adc_def
    j       .Lxv19_ret_cstr
2:  mov     a10, a5
    mov     a11, a6
    movi    a12, 0
    movi    a13, .Ls_v19_adc_set
    call8   v19_puts
    mov     a12, a10
    mov     a10, a5
    mov     a11, a6
    l32i    a13, sp, 8
    call8   v19_put_milli
    mov     a2, a10
    retw.n
1:  movi    a13, .Ls_v19_err_adc
    j       .Lxv19_ret_cstr

    /* 13. "get ble.name" (#3754) */
.Lxv19_get_ble:
    mov     a10, a3
    mov     a11, a4
    movi    a12, .Ls_v19_get_ble
    call8   v19_eq
    beqz    a10, .Lxv19_set_ble_bare
    mov     a10, a5
    mov     a11, a6
    movi    a12, 0
    movi    a13, .Ls_v19_gt
    call8   v19_puts
    mov     a12, a10
    movi    a8, g_comp_ble_name
    l8ui    a9, a8, 0
    beqz    a9, 1f
    mov     a10, a5
    mov     a11, a6
    mov     a13, a8
    call8   v19_puts
    mov     a2, a10
    retw.n
1:  mov     a10, a5
    mov     a11, a6
    movi    a13, .Ls_v19_mc_pfx
    call8   v19_puts
    mov     a12, a10
    mov     a10, a5
    mov     a11, a6
    movi    a13, NODE_OFF_NAME
    add     a13, a2, a13
    call8   v19_puts
    mov     a2, a10
    retw.n

    /* 14. "set ble.name" */
.Lxv19_set_ble_bare:
    mov     a10, a3
    mov     a11, a4
    movi    a12, .Ls_v19_set_ble_bare
    call8   v19_eq
    beqz    a10, .Lxv19_set_ble
    movi    a8, g_comp_ble_name
    movi    a9, 0
    s8i     a9, a8, 0
    mov     a10, a5
    mov     a11, a6
    movi    a12, 0
    movi    a13, .Ls_v19_ble_rst
    call8   v19_puts
    mov     a12, a10
    mov     a10, a5
    mov     a11, a6
    movi    a13, NODE_OFF_NAME
    add     a13, a2, a13
    call8   v19_puts
    mov     a12, a10
    mov     a10, a5
    mov     a11, a6
    movi    a13, .Ls_v19_reboot
    call8   v19_puts
    mov     a2, a10
    retw.n

    /* 15. "set ble.name <name>" (#3754) */
.Lxv19_set_ble:
    mov     a10, a3
    mov     a11, a4
    movi    a12, .Ls_v19_set_ble
    call8   v19_starts
    beqz    a10, .Lxv19_get_tz
    add     a8, a3, a10
    sub     a9, a4, a10
    beqz    a9, .Lxv19_bad_ble
    movi    a11, 31
    bgeu    a11, a9, 1f
    mov     a9, a11
1:  movi    a10, 0
    movi    a12, 0x20
    movi    a13, 0x7F
2:  bgeu    a10, a9, 3f
    add     a11, a8, a10
    l8ui    a11, a11, 0
    bltu    a11, a12, .Lxv19_bad_ble
    beq     a11, a13, .Lxv19_bad_ble
    addi    a10, a10, 1
    j       2b
3:  movi    a10, g_comp_ble_name
    movi    a11, 0
4:  bgeu    a11, a9, 5f
    add     a12, a8, a11
    l8ui    a12, a12, 0
    add     a13, a10, a11
    s8i     a12, a13, 0
    addi    a11, a11, 1
    j       4b
5:  add     a13, a10, a11
    movi    a12, 0
    s8i     a12, a13, 0
    mov     a10, a5
    mov     a11, a6
    movi    a12, 0
    movi    a13, .Ls_v19_ble_now
    call8   v19_puts
    mov     a12, a10
    mov     a10, a5
    mov     a11, a6
    movi    a13, g_comp_ble_name
    call8   v19_puts
    mov     a12, a10
    mov     a10, a5
    mov     a11, a6
    movi    a13, .Ls_v19_reboot
    call8   v19_puts
    mov     a2, a10
    retw.n
.Lxv19_bad_ble:
    movi    a13, .Ls_v19_err_chr
    j       .Lxv19_ret_cstr

    /* 16. "get tz.offset" (#3610, #3617) */
.Lxv19_get_tz:
    mov     a10, a3
    mov     a11, a4
    movi    a12, .Ls_v19_get_tz
    call8   v19_eq
    beqz    a10, .Lxv19_set_tz
    mov     a10, a5
    mov     a11, a6
    movi    a12, 0
    movi    a13, .Ls_v19_gt
    call8   v19_puts
    mov     a12, a10
    mov     a10, a5
    mov     a11, a6
    movi    a8, NODE_OFF_TZ_QUARTER_HRS
    add     a8, a2, a8
    l8ui    a13, a8, 0
    slli    a13, a13, 24
    srai    a13, a13, 24            /* sign-extend i8 */
    call8   v19_put_tz_q
    mov     a2, a10
    retw.n

    /* 17. "set tz.offset <float>" (#3610, #3617) */
.Lxv19_set_tz:
    mov     a10, a3
    mov     a11, a4
    movi    a12, .Ls_v19_set_tz
    call8   v19_starts
    beqz    a10, .Lxv19_unhandled
    add     a8, a3, a10
    sub     a9, a4, a10
    mov     a10, a8
    mov     a11, a9
    addi    a12, sp, 8
    call8   v19_parse_tz_q
    beqz    a10, 1f
    l32i    a8, sp, 8
    movi    a9, NODE_OFF_TZ_QUARTER_HRS
    add     a9, a2, a9
    s8i     a8, a9, 0
    movi    a9, g_comp_tz_sec
    beqz    a9, 2f
    movi    a10, 900
    mull    a10, a8, a10
    s32i    a10, a9, 0
2:  movi    a9, g_comp_ts_dirty
    beqz    a9, 3f
    movi    a10, 1
    s8i     a10, a9, 0
3:  movi    a9, g_comp_gps_dirty
    beqz    a9, 4f
    movi    a10, 1
    s8i     a10, a9, 0
4:  j       .Lxv19_ret_ok
1:  movi    a13, .Ls_v19_err_tz
    j       .Lxv19_ret_cstr

.Lxv19_err_rng:
    movi    a13, .Ls_v19_err_rng
    j       .Lxv19_ret_cstr
.Lxv19_ret_ok:
    movi    a13, .Ls_v19_ok
.Lxv19_ret_cstr:
    mov     a10, a5
    mov     a11, a6
    movi    a12, 0
    call8   v19_puts
    mov     a2, a10
    retw.n

.Lxv19_unhandled:
    movi    a8, mc_v119_gps_cli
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
1:  movi    a8, mc_cli_ext
    beqz    a8, 2f
    mov     a10, a2
    mov     a11, a3
    mov     a12, a4
    mov     a13, a5
    mov     a14, a6
    callx8  a8
    mov     a2, a10
    retw.n
2:  movi    a2, 0
    retw.n
    .size mc_v119_cli_ext, .-mc_v119_cli_ext
