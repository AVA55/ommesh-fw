/* ============================================================================
 * MeshCore Pure RISC-V RV32IMAC — Periodic GPS FSM & CLI (v1.19 #3753, #3823, #3845)
 * ============================================================================ */
.include "meshcore_consts.inc"

.section .rodata.gps_periodic, "a", @progbits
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

/* Bounded writers: s3=resp, s4=pos, s5=cap */
.Lgp_putc:
    bgeu    s4, s5, 1f
    add     t0, s3, s4
    sb      a0, 0(t0)
    addi    s4, s4, 1
1:  ret

.Lgp_puts:
    addi    sp, sp, -16; sw ra, 12(sp); sw s6, 8(sp)
    mv      s6, a0
1:  lbu     a0, 0(s6); beqz a0, 2f
    addi    s6, s6, 1; call .Lgp_putc; j 1b
2:  lw      s6, 8(sp); lw ra, 12(sp); addi sp, sp, 16; ret

.Lgp_put_u32:
    addi    sp, sp, -32; sw ra, 28(sp); sw s6, 24(sp)
    li      s6, 0; li t1, 10
    bnez    a0, 1f
    li      a0, '0'; call .Lgp_putc; j 3f
1:  beqz    a0, 2f
    remu    t2, a0, t1; divu a0, a0, t1
    addi    t2, t2, '0'; add t3, sp, s6; sb t2, 0(t3); addi s6, s6, 1; j 1b
2:  beqz    s6, 3f
    addi    s6, s6, -1; add t3, sp, s6; lbu a0, 0(t3); call .Lgp_putc; j 2b
3:  lw      s6, 24(sp); lw ra, 28(sp); addi sp, sp, 32; ret

.Lgp_eq:
    li      t0, 0
1:  add     t1, a2, t0; lbu t1, 0(t1); beqz t1, 2f
    bgeu    t0, a1, 3f
    add     t2, a0, t0; lbu t2, 0(t2); bne t2, t1, 3f
    addi    t0, t0, 1; j 1b
2:  bne     t0, a1, 3f; li a0, 1; ret
3:  li      a0, 0; ret

.Lgp_starts:
    li      t0, 0
1:  add     t1, a2, t0; lbu t1, 0(t1); beqz t1, 2f
    bgeu    t0, a1, 3f
    add     t2, a0, t0; lbu t2, 0(t2); bne t2, t1, 3f
    addi    t0, t0, 1; j 1b
2:  mv      a0, t0; ret
3:  li      a0, 0; ret

/* u32 .Lgp_parse_dur(a0=s, a1=len, a2=out_secs) -> 1/0 (<=86400) */
.Lgp_parse_dur:
    beqz    a1, .Lgpd_fail
    li      t0, 0                   /* acc */
    li      t1, 0                   /* i */
    li      t3, 10
    li      t4, 0                   /* digits */
    li      t6, 86400
1:  bgeu    t1, a1, .Lgpd_m1
    add     t2, a0, t1; lbu t2, 0(t2)
    addi    t5, t2, -'0'
    bgeu    t5, t3, .Lgpd_unit
    li      t4, 1
    mul     t0, t0, t3; add t0, t0, t5
    bgtu    t0, t6, .Lgpd_fail
    addi    t1, t1, 1; j 1b
.Lgpd_unit:
    beqz    t4, .Lgpd_fail
    addi    t5, t1, 1; bne t5, a1, .Lgpd_fail
    li      t5, 's'; beq t2, t5, .Lgpd_m1
    li      t5, 'm'; beq t2, t5, .Lgpd_m60
    li      t5, 'h'; beq t2, t5, .Lgpd_m3600
    li      t5, 'd'; beq t2, t5, .Lgpd_m86400
    j       .Lgpd_fail
.Lgpd_m60:
    li      t5, 60; j .Lgpd_mul
.Lgpd_m3600:
    li      t5, 3600; j .Lgpd_mul
.Lgpd_m86400:
    li      t5, 86400
.Lgpd_mul:
    mulhu   t3, t0, t5; bnez t3, .Lgpd_fail
    mul     t0, t0, t5
.Lgpd_m1:
    beqz    t4, .Lgpd_fail
    bgtu    t0, t6, .Lgpd_fail
    sw      t0, 0(a2)
    li      a0, 1
    ret
.Lgpd_fail:
    li      a0, 0
    ret

/* ============================================================================
 * u32 mc_gps_periodic_tick(now_ms=a0, has_valid_fix=a1, time_synced=a2) -> hw_on (0/1)
 * ============================================================================ */
.balign 4
.globl mc_gps_periodic_tick
.type mc_gps_periodic_tick, @function
mc_gps_periodic_tick:
    la      t0, g_gps_cli_cfg
    lbu     t1, 0(t0)               /* enabled */
    lbu     t2, 2(t0)               /* flags */
    bnez    t1, 1f
    andi    t3, t2, 0x02
    bnez    t3, 1f
    sb      zero, 1(t0)
    li      a0, 0
    ret
1:  lw      t4, 4(t0)               /* period_s */
    bnez    t4, 2f
    andi    t3, t2, 0x02
    bnez    t3, 2f
    li      t3, 1; sb t3, 1(t0); li a0, 1; ret
2:  lbu     t3, 1(t0)               /* hw_on */
    beqz    t3, .Lgpt_sleep

    /* Active window */
    beqz    a1, .Lgpt_nofix
    ori     t2, t2, 0x01
    sb      t2, 2(t0)
    lw      t3, 16(t0)              /* fix_at_ms */
    bnez    t3, 3f
    sw      a0, 16(t0)
    li      a0, 1; ret
3:  sub     t3, a0, t3
    li      t5, GPS_SETTLE_MS
    bltu    t3, t5, .Lgpt_on
    /* v1.19 (#3845): don't close window before time sync */
    andi    t3, t2, 0x04
    beqz    t3, 4f
    beqz    a2, .Lgpt_on
4:  andi    t2, t2, ~0x06
    sb      t2, 2(t0)
    sb      zero, 1(t0)
    sw      zero, 16(t0)
    sw      a0, 12(t0)
    li      a0, 0; ret

.Lgpt_nofix:
    sw      zero, 16(t0)
    andi    t3, t2, 0x01
    bnez    t3, 5f
    andi    t3, t2, 0x08
    beqz    t3, 6f
    lw      t3, 8(t0)               /* firstfix_s */
    beqz    t3, .Lgpt_on
    j       7f
6:  li      t3, GPS_FIRST_FIX_DEFAULT_S
7:  li      t5, 1000
    mul     t3, t3, t5
    j       8f
5:  li      t3, GPS_PERIODIC_ACQ_TIMEOUT_MS
8:  lw      t5, 12(t0)
    sub     t5, a0, t5
    bltu    t5, t3, .Lgpt_on
    andi    t2, t2, ~0x02
    sb      t2, 2(t0)
    sb      zero, 1(t0)
    sw      a0, 12(t0)
    li      a0, 0; ret

.Lgpt_on:
    li      a0, 1; ret

.Lgpt_sleep:
    andi    t3, t2, 0x02
    bnez    t3, 9f
    li      t5, 1000
    mul     t3, t4, t5
    lw      t5, 12(t0)
    sub     t5, a0, t5
    bltu    t5, t3, 10f
9:  li      t3, 1; sb t3, 1(t0)
    sw      zero, 16(t0)
    sw      a0, 12(t0)
    lw      t3, 20(t0); addi t3, t3, 1; sw t3, 20(t0)
    li      a0, 1; ret
10: li      a0, 0; ret
.size mc_gps_periodic_tick, .-mc_gps_periodic_tick

/* ============================================================================
 * u32 mc_v119_gps_cli(node=a0, cmd=a1, cmd_len=a2, resp=a3, resp_cap=a4)
 * ============================================================================ */
.balign 4
.globl mc_v119_gps_cli
.type mc_v119_gps_cli, @function
mc_v119_gps_cli:
    addi    sp, sp, -48
    sw      ra, 44(sp)
    sw      s0, 40(sp); sw s1, 36(sp); sw s2, 32(sp); sw s3, 28(sp)
    sw      s4, 24(sp); sw s5, 20(sp); sw s6, 16(sp); sw s7, 12(sp)
    mv      s0, a0; mv s1, a1; mv s2, a2; mv s3, a3; li s4, 0; mv s5, a4
    la      s7, g_gps_cli_cfg

    li      t0, 3; bltu s2, t0, .Lgpc_unh
    lbu     t0, 0(s1); li t1, 'g'; bne t0, t1, .Lgpc_unh
    lbu     t0, 1(s1); li t1, 'p'; bne t0, t1, .Lgpc_unh
    lbu     t0, 2(s1); li t1, 's'; bne t0, t1, .Lgpc_unh

    /* 1. "gps" */
    li      t0, 3; bne s2, t0, .Lgpc_on
    lbu     t0, 0(s7); beqz t0, 1f
    lbu     t0, 1(s7); beqz t0, 2f
    la      a0, .Ls_gp_on_act; j 3f
2:  la      a0, .Ls_gp_on_wait; j 3f
1:  la      a0, .Ls_gp_off
3:  call    .Lgp_puts; j .Lgpc_ret

.Lgpc_on:
    mv      a0, s1; mv a1, s2; la a2, .Ls_gp_cmd_on; call .Lgp_eq; beqz a0, .Lgpc_off
    li      t0, 1; sb t0, 0(s7); sb t0, 1(s7)
    lbu     t0, 2(s7); ori t0, t0, 0x04; sb t0, 2(s7)
    lw      t0, NODE_OFF_UPTIME_MS(s0); sw t0, 12(s7)
    sw      zero, 16(s7)
    la      a0, .Ls_gp_ok; call .Lgp_puts; j .Lgpc_ret

.Lgpc_off:
    mv      a0, s1; mv a1, s2; la a2, .Ls_gp_cmd_off; call .Lgp_eq; beqz a0, .Lgpc_gper
    sb      zero, 0(s7); sb zero, 1(s7)
    lbu     t0, 2(s7); andi t0, t0, ~0x02; sb t0, 2(s7)
    la      a0, .Ls_gp_ok; call .Lgp_puts; j .Lgpc_ret

.Lgpc_gper:
    mv      a0, s1; mv a1, s2; la a2, .Ls_gp_cmd_per; call .Lgp_eq; beqz a0, .Lgpc_sper
    la      a0, .Ls_gp_gt; call .Lgp_puts
    lw      a0, 4(s7); call .Lgp_put_u32
    li      a0, 's'; call .Lgp_putc; j .Lgpc_ret

.Lgpc_sper:
    mv      a0, s1; mv a1, s2; la a2, .Ls_gp_cmd_persp; call .Lgp_starts; beqz a0, .Lgpc_gff
    add     a1, s1, a0; sub a2, s2, a0; mv a0, a1; mv a1, a2; addi a2, sp, 4
    call    .Lgp_parse_dur; beqz a0, .Lgpc_err
    lw      t0, 4(sp); sw t0, 4(s7)
    li      t1, 0xFFFF; bleu t0, t1, 1f; mv t0, t1
1:  sh      t0, NODE_OFF_GPS_PERIOD_S(s0)
    la      a0, .Ls_gp_ok; call .Lgp_puts; j .Lgpc_ret

.Lgpc_gff:
    mv      a0, s1; mv a1, s2; la a2, .Ls_gp_cmd_ff; call .Lgp_eq; beqz a0, .Lgpc_sff
    la      a0, .Ls_gp_gt; call .Lgp_puts
    lbu     t0, 2(s7); andi t0, t0, 0x08; bnez t0, 1f
    li      a0, GPS_FIRST_FIX_DEFAULT_S; j 2f
1:  lw      a0, 8(s7)
2:  call    .Lgp_put_u32
    li      a0, 's'; call .Lgp_putc; j .Lgpc_ret

.Lgpc_sff:
    mv      a0, s1; mv a1, s2; la a2, .Ls_gp_cmd_ffsp; call .Lgp_starts; beqz a0, .Lgpc_once
    add     a1, s1, a0; sub a2, s2, a0; mv a0, a1; mv a1, a2; addi a2, sp, 4
    call    .Lgp_parse_dur; beqz a0, .Lgpc_err
    lw      t0, 4(sp); sw t0, 8(s7)
    lbu     t0, 2(s7); ori t0, t0, 0x08; sb t0, 2(s7)
    la      a0, .Ls_gp_ok; call .Lgp_puts; j .Lgpc_ret

.Lgpc_once:
    mv      a0, s1; mv a1, s2; la a2, .Ls_gp_cmd_once; call .Lgp_eq; bnez a0, .Lgpc_do_once
    mv      a0, s1; mv a1, s2; la a2, .Ls_gp_cmd_onces; call .Lgp_eq; beqz a0, .Lgpc_sync
    lbu     t0, 2(s7); ori t0, t0, 0x04; sb t0, 2(s7)
.Lgpc_do_once:
    lbu     t0, 2(s7); ori t0, t0, 0x02; sb t0, 2(s7)
    lbu     t1, 1(s7); bnez t1, 1f
    li      t0, 1; sb t0, 1(s7)
    lw      t0, NODE_OFF_UPTIME_MS(s0); sw t0, 12(s7)
    sw      zero, 16(s7)
    lbu     t2, 0(s7); beqz t2, 2f
    la      a0, .Ls_gp_waking; call .Lgp_puts; j .Lgpc_ret
2:  la      a0, .Ls_gp_turnon; call .Lgp_puts; j .Lgpc_ret
1:  la      a0, .Ls_gp_alron; call .Lgp_puts; j .Lgpc_ret

.Lgpc_sync:
    mv      a0, s1; mv a1, s2; la a2, .Ls_gp_cmd_sync; call .Lgp_eq; beqz a0, .Lgpc_unh
    lbu     t0, 2(s7); ori t0, t0, 0x04; sb t0, 2(s7)
    la      a0, .Ls_gp_ok; call .Lgp_puts; j .Lgpc_ret

.Lgpc_err:
    la      a0, .Ls_gp_err; call .Lgp_puts; j .Lgpc_ret
.Lgpc_unh:
    li      s4, 0
.Lgpc_ret:
    mv      a0, s4
    lw      s7, 12(sp); lw s6, 16(sp); lw s5, 20(sp); lw s4, 24(sp)
    lw      s3, 28(sp); lw s2, 32(sp); lw s1, 36(sp); lw s0, 40(sp); lw ra, 44(sp)
    addi    sp, sp, 48
    ret
.size mc_v119_gps_cli, .-mc_v119_gps_cli
