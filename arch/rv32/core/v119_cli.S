/* ============================================================================
 * MeshCore Pure RISC-V RV32IMAC — v1.19 Common CLI Extensions & Shared State
 *   - #4014: get/set ro.password, password <pw> conflict checks
 *   - #3682: get/set flood.max.unscoped, get/set flood.max.advert
 * ============================================================================ */
.include "meshcore_consts.inc"

.weak g_comp_tz_sec
.weak g_comp_ts_dirty
.weak g_comp_gps_dirty
.weak mc_v119_gps_cli
.weak mc_cli_ext

.section .bss.v119_cli, "aw", @nobits
.align 2
.globl g_rptr_ro_pass
g_rptr_ro_pass:     .space 16
.globl g_comp_ble_name
g_comp_ble_name:    .space 32
.globl g_gps_cli_cfg
g_gps_cli_cfg:      .space 24

.section .rodata.v119_cli, "a", @progbits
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

/* Local bounded writers: s3=resp, s4=pos, s5=cap */
.Lv19_putc:
    bgeu    s4, s5, 1f
    add     t0, s3, s4
    sb      a0, 0(t0)
    addi    s4, s4, 1
1:  ret

.Lv19_puts:
    addi    sp, sp, -16
    sw      ra, 12(sp)
    sw      s6, 8(sp)
    mv      s6, a0
1:  lbu     a0, 0(s6)
    beqz    a0, 2f
    addi    s6, s6, 1
    call    .Lv19_putc
    j       1b
2:  lw      s6, 8(sp)
    lw      ra, 12(sp)
    addi    sp, sp, 16
    ret

.Lv19_put_u32:
    addi    sp, sp, -32
    sw      ra, 28(sp)
    sw      s6, 24(sp)
    li      s6, 0
    li      t1, 10
    bnez    a0, 1f
    li      a0, '0'
    call    .Lv19_putc
    j       3f
1:  beqz    a0, 2f
    remu    t2, a0, t1
    divu    a0, a0, t1
    addi    t2, t2, '0'
    add     t3, sp, s6
    sb      t2, 0(t3)
    addi    s6, s6, 1
    j       1b
2:  beqz    s6, 3f
    addi    s6, s6, -1
    add     t3, sp, s6
    lbu     a0, 0(t3)
    call    .Lv19_putc
    j       2b
3:  lw      s6, 24(sp)
    lw      ra, 28(sp)
    addi    sp, sp, 32
    ret

/* u32 .Lv19_eq(s=a0, len=a1, lit=a2) -> 1/0 */
.Lv19_eq:
    li      t0, 0
1:  add     t1, a2, t0
    lbu     t1, 0(t1)
    beqz    t1, 2f
    bgeu    t0, a1, 3f
    add     t2, a0, t0
    lbu     t2, 0(t2)
    bne     t2, t1, 3f
    addi    t0, t0, 1
    j       1b
2:  bne     t0, a1, 3f
    li      a0, 1
    ret
3:  li      a0, 0
    ret

/* u32 .Lv19_starts(s=a0, len=a1, lit=a2) -> prefix_len or 0 */
.Lv19_starts:
    li      t0, 0
1:  add     t1, a2, t0
    lbu     t1, 0(t1)
    beqz    t1, 2f
    bgeu    t0, a1, 3f
    add     t2, a0, t0
    lbu     t2, 0(t2)
    bne     t2, t1, 3f
    addi    t0, t0, 1
    j       1b
2:  mv      a0, t0
    ret
3:  li      a0, 0
    ret

/* u32 .Lv19_parse_u32(s=a0, len=a1, out=a2) -> 1/0 */
.Lv19_parse_u32:
    beqz    a1, 3f
    li      t0, 0
    li      t1, 0
    li      t3, 10
1:  bgeu    t1, a1, 2f
    add     t2, a0, t1
    lbu     t2, 0(t2)
    addi    t2, t2, -'0'
    bgeu    t2, t3, 3f
    mul     t0, t0, t3
    add     t0, t0, t2
    addi    t1, t1, 1
    j       1b
2:  sw      t0, 0(a2)
    li      a0, 1
    ret
3:  li      a0, 0
    ret

/* u32 .Lv19_parse_milli(s=a0, len=a1, out=a2) -> 1/0 (0..10000) */
.Lv19_parse_milli:
    beqz    a1, .Lpm_fail
    li      t0, 0                   /* acc */
    li      t1, 0                   /* i */
    li      t3, 10
    li      t4, 0                   /* saw_digit */
.Lpm_int:
    bgeu    t1, a1, .Lpm_no_frac
    add     t2, a0, t1
    lbu     t2, 0(t2)
    li      t5, '.'
    beq     t2, t5, .Lpm_dot
    addi    t2, t2, -'0'
    bgeu    t2, t3, .Lpm_fail
    li      t4, 1
    mul     t0, t0, t3
    add     t0, t0, t2
    bgtu    t0, t3, .Lpm_fail
    addi    t1, t1, 1
    j       .Lpm_int
.Lpm_no_frac:
    beqz    t4, .Lpm_fail
    li      t5, 1000
    mul     t0, t0, t5
    j       .Lpm_done
.Lpm_dot:
    addi    t1, t1, 1
    li      t5, 1000
    mul     t0, t0, t5
    li      t5, 100                 /* weight */
.Lpm_frac:
    bgeu    t1, a1, .Lpm_fend
    add     t2, a0, t1
    lbu     t2, 0(t2)
    addi    t2, t2, -'0'
    bgeu    t2, t3, .Lpm_fail
    li      t4, 1
    beqz    t5, 1f
    mul     t6, t2, t5
    add     t0, t0, t6
    divu    t5, t5, t3
1:  addi    t1, t1, 1
    j       .Lpm_frac
.Lpm_fend:
    beqz    t4, .Lpm_fail
.Lpm_done:
    li      t5, 10000
    bgtu    t0, t5, .Lpm_fail
    sw      t0, 0(a2)
    li      a0, 1
    ret
.Lpm_fail:
    li      a0, 0
    ret

/* void .Lv19_put_milli(a0=val_x1000) -> prints "X.YYY" */
.Lv19_put_milli:
    addi    sp, sp, -16
    sw      ra, 12(sp)
    sw      s6, 8(sp)
    li      t0, 1000
    remu    s6, a0, t0              /* frac */
    divu    a0, a0, t0              /* whole */
    call    .Lv19_put_u32
    li      a0, '.'
    call    .Lv19_putc
    li      t0, 100
    divu    a0, s6, t0
    remu    s6, s6, t0
    addi    a0, a0, '0'
    call    .Lv19_putc
    li      t0, 10
    divu    a0, s6, t0
    remu    s6, s6, t0
    addi    a0, a0, '0'
    call    .Lv19_putc
    addi    a0, s6, '0'
    call    .Lv19_putc
    lw      s6, 8(sp)
    lw      ra, 12(sp)
    addi    sp, sp, 16
    ret

/* u32 .Lv19_parse_tz_q(s=a0, len=a1, out_q=a2) -> 1/0 (-48..+56) */
.Lv19_parse_tz_q:
    beqz    a1, .Lptz_fail
    li      t0, 0                   /* neg */
    li      t1, 0                   /* i */
    lbu     t2, 0(a0)
    li      t3, '-'
    bne     t2, t3, 1f
    li      t0, 1
    addi    t1, t1, 1
    j       2f
1:  li      t3, '+'
    bne     t2, t3, 2f
    addi    t1, t1, 1
2:  bgeu    t1, a1, .Lptz_fail
    li      t4, 0                   /* hrs */
    li      t5, 0                   /* digits */
    li      t3, 10
.Lptz_hr:
    bgeu    t1, a1, .Lptz_nofrac
    add     t2, a0, t1
    lbu     t2, 0(t2)
    li      t6, '.'
    beq     t2, t6, .Lptz_dot
    addi    t2, t2, -'0'
    bgeu    t2, t3, .Lptz_fail
    mul     t4, t4, t3
    add     t4, t4, t2
    li      t6, 14
    bgtu    t4, t6, .Lptz_fail
    addi    t5, t5, 1
    addi    t1, t1, 1
    j       .Lptz_hr
.Lptz_nofrac:
    beqz    t5, .Lptz_fail
    slli    t4, t4, 2
    j       .Lptz_sign
.Lptz_dot:
    beqz    t5, .Lptz_fail
    addi    t1, t1, 1
    sub     t5, a1, t1              /* frac_len */
    beqz    t5, .Lptz_fail
    li      t6, 2
    bgtu    t5, t6, .Lptz_fail
    add     t2, a0, t1
    lbu     t2, 0(t2)
    addi    t2, t2, -'0'
    bgeu    t2, t3, .Lptz_fail
    mul     t2, t2, t3
    li      t6, 2
    bne     t5, t6, 3f
    addi    t1, t1, 1
    add     t6, a0, t1
    lbu     t6, 0(t6)
    addi    t6, t6, -'0'
    bgeu    t6, t3, .Lptz_fail
    add     t2, t2, t6
3:  slli    t4, t4, 2
    beqz    t2, .Lptz_sign
    li      t6, 25
    bne     t2, t6, 31f
    addi    t4, t4, 1
    j       .Lptz_sign
31: li      t6, 50
    bne     t2, t6, 32f
    addi    t4, t4, 2
    j       .Lptz_sign
32: li      t6, 75
    bne     t2, t6, .Lptz_fail
    addi    t4, t4, 3
.Lptz_sign:
    beqz    t0, 4f
    neg     t4, t4
4:  li      t6, -48
    blt     t4, t6, .Lptz_fail
    li      t6, 56
    bgt     t4, t6, .Lptz_fail
    sw      t4, 0(a2)
    li      a0, 1
    ret
.Lptz_fail:
    li      a0, 0
    ret

/* void .Lv19_put_tz_q(a0=i32 q) */
.Lv19_put_tz_q:
    addi    sp, sp, -16
    sw      ra, 12(sp)
    sw      s6, 8(sp)
    mv      s6, a0
    bgez    s6, 1f
    li      a0, '-'
    call    .Lv19_putc
    neg     s6, s6
1:  srli    a0, s6, 2
    andi    s6, s6, 3
    call    .Lv19_put_u32
    beqz    s6, 10f
    li      t0, 1
    beq     s6, t0, 11f
    li      t0, 2
    beq     s6, t0, 12f
    la      a0, .Ls_v19_q75
    j       13f
10: la      a0, .Ls_v19_q0
    j       13f
11: la      a0, .Ls_v19_q25
    j       13f
12: la      a0, .Ls_v19_q5
13: call    .Lv19_puts
    lw      s6, 8(sp)
    lw      ra, 12(sp)
    addi    sp, sp, 16
    ret

/* ============================================================================
 * u32 mc_v119_pw_conflict(node=a0, pw=a1, pw_len=a2, kind=a3) -> 1/0
 * ============================================================================ */
.balign 4
.globl mc_v119_pw_conflict
.type mc_v119_pw_conflict, @function
mc_v119_pw_conflict:
    addi    sp, sp, -32
    sw      ra, 28(sp)
    sw      s0, 24(sp)
    sw      s1, 20(sp)
    sw      s2, 16(sp)
    sw      s3, 12(sp)
    mv      s0, a0
    mv      s1, a1
    mv      s2, a2
    mv      s3, a3
    beqz    s2, .Lpwc_ok
    li      t0, 15
    bleu    s2, t0, 1f
    mv      s2, t0
1:
    beqz    s3, .Lpwc_guest
    mv      a0, s1
    mv      a1, s2
    addi    a2, s0, NODE_OFF_ADMIN_PASS
    call    .Lv19_eq
    bnez    a0, .Lpwc_hit

.Lpwc_guest:
    li      t0, 1
    beq     s3, t0, .Lpwc_ro
    addi    a2, s0, NODE_OFF_GUEST_PASS
    lbu     t0, 0(a2)
    beqz    t0, .Lpwc_ro
    mv      a0, s1
    mv      a1, s2
    call    .Lv19_eq
    bnez    a0, .Lpwc_hit

.Lpwc_ro:
    li      t0, 2
    beq     s3, t0, .Lpwc_ok
    la      a2, g_rptr_ro_pass
    lbu     t0, 0(a2)
    beqz    t0, .Lpwc_ok
    mv      a0, s1
    mv      a1, s2
    call    .Lv19_eq
    bnez    a0, .Lpwc_hit

.Lpwc_ok:
    li      a0, 0
    j       .Lpwc_ret
.Lpwc_hit:
    li      a0, 1
.Lpwc_ret:
    lw      s3, 12(sp)
    lw      s2, 16(sp)
    lw      s1, 20(sp)
    lw      s0, 24(sp)
    lw      ra, 28(sp)
    addi    sp, sp, 32
    ret
.size mc_v119_pw_conflict, .-mc_v119_pw_conflict

/* ============================================================================
 * u32 mc_v119_cli_ext(node=a0, cmd=a1, cmd_len=a2, resp=a3, resp_cap=a4)
 * Register map: s0=node, s1=cmd, s2=cmd_len, s3=resp, s4=pos, s5=cap
 * ============================================================================ */
.balign 4
.globl mc_v119_cli_ext
.type mc_v119_cli_ext, @function
mc_v119_cli_ext:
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

    mv      s0, a0
    mv      s1, a1
    mv      s2, a2
    mv      s3, a3
    li      s4, 0
    mv      s5, a4

    /* 1. "get ro.password" */
    mv      a0, s1
    mv      a1, s2
    la      a2, .Ls_v19_get_ro
    call    .Lv19_eq
    beqz    a0, .Lv19_set_ro_bare
    la      a0, .Ls_v19_gt
    call    .Lv19_puts
    la      a0, g_rptr_ro_pass
    call    .Lv19_puts
    j       .Lv19_ret

    /* 2. "set ro.password" */
.Lv19_set_ro_bare:
    mv      a0, s1
    mv      a1, s2
    la      a2, .Ls_v19_set_ro_bare
    call    .Lv19_eq
    beqz    a0, .Lv19_set_ro
    la      t0, g_rptr_ro_pass
    sb      zero, 0(t0)
    la      a0, .Ls_v19_ok
    call    .Lv19_puts
    j       .Lv19_ret

    /* 3. "set ro.password <pw>" */
.Lv19_set_ro:
    mv      a0, s1
    mv      a1, s2
    la      a2, .Ls_v19_set_ro
    call    .Lv19_starts
    beqz    a0, .Lv19_set_admin_pw
    add     s6, s1, a0
    sub     s7, s2, a0
    li      t0, 15
    bleu    s7, t0, 1f
    mv      s7, t0
1:  mv      a0, s0
    mv      a1, s6
    mv      a2, s7
    li      a3, 2
    call    mc_v119_pw_conflict
    beqz    a0, 2f
    la      a0, .Ls_v19_err_ro
    call    .Lv19_puts
    j       .Lv19_ret
2:  la      t0, g_rptr_ro_pass
    li      t1, 0
3:  bgeu    t1, s7, 4f
    add     t2, s6, t1
    lbu     t2, 0(t2)
    add     t3, t0, t1
    sb      t2, 0(t3)
    addi    t1, t1, 1
    j       3b
4:  add     t3, t0, t1
    sb      zero, 0(t3)
    la      a0, .Ls_v19_ok
    call    .Lv19_puts
    j       .Lv19_ret

    /* 4. "password <pw>" */
.Lv19_set_admin_pw:
    mv      a0, s1
    mv      a1, s2
    la      a2, .Ls_v19_pw
    call    .Lv19_starts
    beqz    a0, .Lv19_get_fmu
    add     s6, s1, a0
    sub     s7, s2, a0
    li      t0, 15
    bleu    s7, t0, 1f
    mv      s7, t0
1:  mv      a0, s0
    mv      a1, s6
    mv      a2, s7
    li      a3, 0
    call    mc_v119_pw_conflict
    beqz    a0, 2f
    la      a0, .Ls_v19_err_adm
    call    .Lv19_puts
    j       .Lv19_ret
2:  addi    t0, s0, NODE_OFF_ADMIN_PASS
    li      t1, 0
3:  bgeu    t1, s7, 4f
    add     t2, s6, t1
    lbu     t2, 0(t2)
    add     t3, t0, t1
    sb      t2, 0(t3)
    addi    t1, t1, 1
    j       3b
4:  add     t3, t0, t1
    sb      zero, 0(t3)
    la      a0, .Ls_v19_pw_now
    call    .Lv19_puts
    addi    a0, s0, NODE_OFF_ADMIN_PASS
    call    .Lv19_puts
    j       .Lv19_ret

    /* 5. "get flood.max.unscoped" */
.Lv19_get_fmu:
    mv      a0, s1
    mv      a1, s2
    la      a2, .Ls_v19_get_fmu
    call    .Lv19_eq
    beqz    a0, .Lv19_set_fmu
    la      a0, .Ls_v19_gt
    call    .Lv19_puts
    lbu     a0, NODE_OFF_FLOOD_MAX_UNSCOPED(s0)
    call    .Lv19_put_u32
    j       .Lv19_ret

    /* 6. "set flood.max.unscoped <0..64>" */
.Lv19_set_fmu:
    mv      a0, s1
    mv      a1, s2
    la      a2, .Ls_v19_set_fmu
    call    .Lv19_starts
    beqz    a0, .Lv19_get_fma
    add     a1, s1, a0
    sub     a2, s2, a0
    mv      a0, a1
    mv      a1, a2
    addi    a2, sp, 4
    call    .Lv19_parse_u32
    beqz    a0, .Lv19_err_rng
    lw      t0, 4(sp)
    li      t1, 64
    bgtu    t0, t1, .Lv19_err_rng
    sb      t0, NODE_OFF_FLOOD_MAX_UNSCOPED(s0)
    la      a0, .Ls_v19_ok
    call    .Lv19_puts
    j       .Lv19_ret

    /* 7. "get flood.max.advert" */
.Lv19_get_fma:
    mv      a0, s1
    mv      a1, s2
    la      a2, .Ls_v19_get_fma
    call    .Lv19_eq
    beqz    a0, .Lv19_set_fma
    la      a0, .Ls_v19_gt
    call    .Lv19_puts
    lbu     a0, NODE_OFF_FLOOD_MAX_ADVERT(s0)
    call    .Lv19_put_u32
    j       .Lv19_ret

    /* 8. "set flood.max.advert <0..64>" */
.Lv19_set_fma:
    mv      a0, s1
    mv      a1, s2
    la      a2, .Ls_v19_set_fma
    call    .Lv19_starts
    beqz    a0, .Lv19_get_aloc
    add     a1, s1, a0
    sub     a2, s2, a0
    mv      a0, a1
    mv      a1, a2
    addi    a2, sp, 4
    call    .Lv19_parse_u32
    beqz    a0, .Lv19_err_rng
    lw      t0, 4(sp)
    li      t1, 64
    bgtu    t0, t1, .Lv19_err_rng
    sb      t0, NODE_OFF_FLOOD_MAX_ADVERT(s0)
    la      a0, .Ls_v19_ok
    call    .Lv19_puts
    j       .Lv19_ret

    /* 9. "get advert.loc" (#3815) */
.Lv19_get_aloc:
    mv      a0, s1
    mv      a1, s2
    la      a2, .Ls_v19_get_aloc
    call    .Lv19_eq
    beqz    a0, .Lv19_set_aloc
    lbu     t0, NODE_OFF_ADVERT_LOC_POLICY(s0)
    beqz    t0, 1f
    li      t1, ADVERT_LOC_SHARE
    beq     t0, t1, 2f
    li      t1, ADVERT_LOC_PREFS
    beq     t0, t1, 3f
    la      a0, .Ls_v19_err_pol
    j       4f
1:  la      a0, .Ls_v19_gt_none
    j       4f
2:  la      a0, .Ls_v19_gt_share
    j       4f
3:  la      a0, .Ls_v19_gt_prefs
4:  call    .Lv19_puts
    j       .Lv19_ret

    /* 10. "set advert.loc <none|share|prefs>" (#3815) */
.Lv19_set_aloc:
    mv      a0, s1
    mv      a1, s2
    la      a2, .Ls_v19_set_aloc
    call    .Lv19_starts
    beqz    a0, .Lv19_get_adc
    add     s6, s1, a0
    sub     s7, s2, a0
    mv      a0, s6
    mv      a1, s7
    la      a2, .Ls_v19_none
    call    .Lv19_eq
    beqz    a0, 1f
    li      t0, ADVERT_LOC_NONE
    j       4f
1:  mv      a0, s6
    mv      a1, s7
    la      a2, .Ls_v19_share
    call    .Lv19_eq
    beqz    a0, 2f
    li      t0, ADVERT_LOC_SHARE
    j       4f
2:  mv      a0, s6
    mv      a1, s7
    la      a2, .Ls_v19_prefs
    call    .Lv19_eq
    beqz    a0, 3f
    li      t0, ADVERT_LOC_PREFS
    j       4f
3:  la      a0, .Ls_v19_err_pol
    call    .Lv19_puts
    j       .Lv19_ret
4:  sb      t0, NODE_OFF_ADVERT_LOC_POLICY(s0)
    la      a0, .Ls_v19_ok
    call    .Lv19_puts
    j       .Lv19_ret

    /* 11. "get adc.multiplier" (#3785) */
.Lv19_get_adc:
    mv      a0, s1
    mv      a1, s2
    la      a2, .Ls_v19_get_adc
    call    .Lv19_eq
    beqz    a0, .Lv19_set_adc
    la      a0, .Ls_v19_gt
    call    .Lv19_puts
    lhu     a0, NODE_OFF_ADC_MULT_X1000(s0)
    call    .Lv19_put_milli
    j       .Lv19_ret

    /* 12. "set adc.multiplier <0.0..10.0>" (#3785) */
.Lv19_set_adc:
    mv      a0, s1
    mv      a1, s2
    la      a2, .Ls_v19_set_adc
    call    .Lv19_starts
    beqz    a0, .Lv19_get_ble
    add     a1, s1, a0
    sub     a2, s2, a0
    mv      a0, a1
    mv      a1, a2
    addi    a2, sp, 4
    call    .Lv19_parse_milli
    beqz    a0, 1f
    lw      s6, 4(sp)
    sh      s6, NODE_OFF_ADC_MULT_X1000(s0)
    bnez    s6, 2f
    la      a0, .Ls_v19_adc_def
    call    .Lv19_puts
    j       .Lv19_ret
2:  la      a0, .Ls_v19_adc_set
    call    .Lv19_puts
    mv      a0, s6
    call    .Lv19_put_milli
    j       .Lv19_ret
1:  la      a0, .Ls_v19_err_adc
    call    .Lv19_puts
    j       .Lv19_ret

    /* 13. "get ble.name" (#3754) */
.Lv19_get_ble:
    mv      a0, s1
    mv      a1, s2
    la      a2, .Ls_v19_get_ble
    call    .Lv19_eq
    beqz    a0, .Lv19_set_ble_bare
    la      a0, .Ls_v19_gt
    call    .Lv19_puts
    la      s6, g_comp_ble_name
    lbu     t0, 0(s6)
    beqz    t0, 1f
    mv      a0, s6
    call    .Lv19_puts
    j       .Lv19_ret
1:  la      a0, .Ls_v19_mc_pfx
    call    .Lv19_puts
    addi    a0, s0, NODE_OFF_NAME
    call    .Lv19_puts
    j       .Lv19_ret

    /* 14. "set ble.name" */
.Lv19_set_ble_bare:
    mv      a0, s1
    mv      a1, s2
    la      a2, .Ls_v19_set_ble_bare
    call    .Lv19_eq
    beqz    a0, .Lv19_set_ble
    la      t0, g_comp_ble_name
    sb      zero, 0(t0)
    la      a0, .Ls_v19_ble_rst
    call    .Lv19_puts
    addi    a0, s0, NODE_OFF_NAME
    call    .Lv19_puts
    la      a0, .Ls_v19_reboot
    call    .Lv19_puts
    j       .Lv19_ret

    /* 15. "set ble.name <name>" (#3754) */
.Lv19_set_ble:
    mv      a0, s1
    mv      a1, s2
    la      a2, .Ls_v19_set_ble
    call    .Lv19_starts
    beqz    a0, .Lv19_get_tz
    add     s6, s1, a0
    sub     s7, s2, a0
    beqz    s7, .Lv19_bad_ble
    li      t0, 31
    bleu    s7, t0, 1f
    mv      s7, t0
1:  li      t1, 0
    li      t3, 0x20
    li      t4, 0x7F
2:  bgeu    t1, s7, 3f
    add     t2, s6, t1
    lbu     t2, 0(t2)
    bltu    t2, t3, .Lv19_bad_ble
    beq     t2, t4, .Lv19_bad_ble
    addi    t1, t1, 1
    j       2b
3:  la      t0, g_comp_ble_name
    li      t1, 0
4:  bgeu    t1, s7, 5f
    add     t2, s6, t1
    lbu     t2, 0(t2)
    add     t3, t0, t1
    sb      t2, 0(t3)
    addi    t1, t1, 1
    j       4b
5:  add     t3, t0, t1
    sb      zero, 0(t3)
    la      a0, .Ls_v19_ble_now
    call    .Lv19_puts
    la      a0, g_comp_ble_name
    call    .Lv19_puts
    la      a0, .Ls_v19_reboot
    call    .Lv19_puts
    j       .Lv19_ret
.Lv19_bad_ble:
    la      a0, .Ls_v19_err_chr
    call    .Lv19_puts
    j       .Lv19_ret

    /* 16. "get tz.offset" (#3610, #3617) */
.Lv19_get_tz:
    mv      a0, s1
    mv      a1, s2
    la      a2, .Ls_v19_get_tz
    call    .Lv19_eq
    beqz    a0, .Lv19_set_tz
    la      a0, .Ls_v19_gt
    call    .Lv19_puts
    lb      a0, NODE_OFF_TZ_QUARTER_HRS(s0)
    call    .Lv19_put_tz_q
    j       .Lv19_ret

    /* 17. "set tz.offset <float>" (#3610, #3617) */
.Lv19_set_tz:
    mv      a0, s1
    mv      a1, s2
    la      a2, .Ls_v19_set_tz
    call    .Lv19_starts
    beqz    a0, .Lv19_unhandled
    add     a1, s1, a0
    sub     a2, s2, a0
    mv      a0, a1
    mv      a1, a2
    addi    a2, sp, 4
    call    .Lv19_parse_tz_q
    beqz    a0, 1f
    lw      t0, 4(sp)
    sb      t0, NODE_OFF_TZ_QUARTER_HRS(s0)
    la      t1, g_comp_tz_sec
    beqz    t1, 2f
    li      t2, 900
    mul     t2, t0, t2
    sw      t2, 0(t1)
2:  la      t1, g_comp_ts_dirty
    beqz    t1, 3f
    li      t2, 1
    sb      t2, 0(t1)
3:  la      t1, g_comp_gps_dirty
    beqz    t1, 4f
    li      t2, 1
    sb      t2, 0(t1)
4:  la      a0, .Ls_v19_ok
    call    .Lv19_puts
    j       .Lv19_ret
1:  la      a0, .Ls_v19_err_tz
    call    .Lv19_puts
    j       .Lv19_ret

.Lv19_err_rng:
    la      a0, .Ls_v19_err_rng
    call    .Lv19_puts
    j       .Lv19_ret

.Lv19_unhandled:
    la      t0, mc_v119_gps_cli
    beqz    t0, .Lv19_try_ext
    mv      a0, s0
    mv      a1, s1
    mv      a2, s2
    mv      a3, s3
    mv      a4, s5
    jalr    ra, t0, 0
    beqz    a0, .Lv19_try_ext
    mv      s4, a0
    j       .Lv19_ret
.Lv19_try_ext:
    la      t0, mc_cli_ext
    beqz    t0, 1f
    mv      a0, s0
    mv      a1, s1
    mv      a2, s2
    mv      a3, s3
    mv      a4, s5
    jalr    ra, t0, 0
    mv      s4, a0
    j       .Lv19_ret
1:  li      s4, 0
.Lv19_ret:
    mv      a0, s4
    lw      s7, 12(sp)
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
.size mc_v119_cli_ext, .-mc_v119_cli_ext
