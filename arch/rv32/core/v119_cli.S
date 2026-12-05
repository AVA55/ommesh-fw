/* ============================================================================
 * MeshCore Pure RISC-V RV32IMAC — v1.19 Common CLI Extensions & Shared State
 *   - #4014: get/set ro.password, password <pw> conflict checks
 *   - #3682: get/set flood.max.unscoped, get/set flood.max.advert
 * ============================================================================ */
.include "meshcore_consts.inc"

.section .bss.v119_cli, "aw", @nobits
.align 2
.globl g_rptr_ro_pass
g_rptr_ro_pass:     .space 16
.globl g_comp_ble_name
g_comp_ble_name:    .space 32
.globl g_gps_cli_cfg
g_gps_cli_cfg:      .space 16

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
    beqz    a0, .Lv19_unhandled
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

.Lv19_err_rng:
    la      a0, .Ls_v19_err_rng
    call    .Lv19_puts
    j       .Lv19_ret

.Lv19_unhandled:
    li      s4, 0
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
