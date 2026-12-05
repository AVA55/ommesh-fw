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

    .bss
    .align 4
    .global g_rptr_ro_pass
g_rptr_ro_pass:     .space 16
    .global g_comp_ble_name
g_comp_ble_name:    .space 32
    .global g_gps_cli_cfg
g_gps_cli_cfg:      .space 16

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
    beqz    a10, .Lxv19_unhandled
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
    movi    a2, 0
    retw.n
    .size mc_v119_cli_ext, .-mc_v119_cli_ext
