/* ============================================================================
 * MeshCore Pure ARM Thumb-2 — Periodic GPS FSM & CLI (v1.19 #3753, #3823, #3845)
 *   g_gps_cli_cfg (24B in v119_cli.S):
 *     +0  u8  enabled (0=off, 1=on)
 *     +1  u8  hw_on   (0=sleep/off, 1=active/acquiring)
 *     +2  u8  flags   (bit0=first_fix_done, bit1=once_active,
 *                      bit2=sync_needed (#3845), bit3=firstfix_set)
 *     +3  u8  pad
 *     +4  u32 period_s     (0=continuous, 1..86400=periodic interval)
 *     +8  u32 firstfix_s   (0..86400; default 3600 when firstfix_set==0)
 *     +12 u32 win_start_ms
 *     +16 u32 fix_at_ms
 *     +20 u32 acq_count
 * ============================================================================ */
    .syntax unified
    .thumb
    .include "meshcore_consts.inc"

    .text

/* ---- Bounded writers (r8=resp, r9=pos, r10=cap) ---- */
    .type _gp_putc, %function
    .thumb_func
_gp_putc:
    cmp     r9, r10
    bhs     1f
    strb    r0, [r8, r9]
    adds    r9, r9, #1
1:  bx      lr

    .type _gp_puts, %function
    .thumb_func
_gp_puts:
    push    {r4, lr}
    mov     r4, r0
1:  ldrb    r0, [r4], #1
    cbz     r0, 2f
    bl      _gp_putc
    b       1b
2:  pop     {r4, pc}

    .type _gp_put_u32, %function
    .thumb_func
_gp_put_u32:
    push    {r4-r6, lr}
    sub     sp, sp, #16
    movs    r4, #0
    movs    r5, #10
    cmp     r0, #0
    bne     1f
    movs    r0, #'0'
    bl      _gp_putc
    b       3f
1:  cbz     r0, 2f
    udiv    r6, r0, r5
    mls     r1, r6, r5, r0
    adds    r1, r1, #'0'
    strb    r1, [sp, r4]
    adds    r4, r4, #1
    mov     r0, r6
    b       1b
2:  cbz     r4, 3f
    subs    r4, r4, #1
    ldrb    r0, [sp, r4]
    bl      _gp_putc
    b       2b
3:  add     sp, sp, #16
    pop     {r4-r6, pc}

    .type _gp_eq, %function
    .thumb_func
_gp_eq:
    movs    r3, #0
1:  ldrb    r12, [r2, r3]
    cmp     r12, #0
    beq     2f
    cmp     r3, r1
    bhs     3f
    push    {r0}
    ldrb    r0, [r0, r3]
    cmp     r0, r12
    pop     {r0}
    bne     3f
    adds    r3, r3, #1
    b       1b
2:  cmp     r3, r1
    bne     3f
    movs    r0, #1
    bx      lr
3:  movs    r0, #0
    bx      lr

    .type _gp_starts, %function
    .thumb_func
_gp_starts:
    movs    r3, #0
1:  ldrb    r12, [r2, r3]
    cmp     r12, #0
    beq     2f
    cmp     r3, r1
    bhs     3f
    push    {r0}
    ldrb    r0, [r0, r3]
    cmp     r0, r12
    pop     {r0}
    bne     3f
    adds    r3, r3, #1
    b       1b
2:  mov     r0, r3
    bx      lr
3:  movs    r0, #0
    bx      lr

/* u32 _gp_parse_dur(const u8 *s, u32 len, u32 *out_secs) -> 1/0 (supports s/m/h/d suffix, <=86400) */
    .type _gp_parse_dur, %function
    .thumb_func
_gp_parse_dur:
    push    {r4-r7, lr}
    cmp     r1, #0
    beq     .Lgpd_fail
    movs    r4, #0                  /* acc */
    movs    r5, #0                  /* i */
    movs    r6, #10
    movs    r7, #0                  /* digits */
1:  cmp     r5, r1
    bhs     .Lgpd_mult1
    ldrb    r3, [r0, r5]
    subs    r12, r3, #'0'
    cmp     r12, #9
    bhi     .Lgpd_unit
    movs    r7, #1
    mul     r4, r4, r6
    add     r4, r4, r12
    ldr     r12, =86400
    cmp     r4, r12
    bhi     .Lgpd_fail
    adds    r5, r5, #1
    b       1b
.Lgpd_unit:
    cmp     r7, #0
    beq     .Lgpd_fail
    adds    r12, r5, #1
    cmp     r12, r1
    bne     .Lgpd_fail
    cmp     r3, #'s'; beq .Lgpd_mult1
    cmp     r3, #'m'; beq .Lgpd_mult60
    cmp     r3, #'h'; beq .Lgpd_mult3600
    cmp     r3, #'d'; beq .Lgpd_mult86400
    b       .Lgpd_fail
.Lgpd_mult60:
    movs    r6, #60; b .Lgpd_do_mul
.Lgpd_mult3600:
    movw    r6, #3600; b .Lgpd_do_mul
.Lgpd_mult86400:
    ldr     r6, =86400
.Lgpd_do_mul:
    umull   r4, r12, r4, r6
    cmp     r12, #0
    bne     .Lgpd_fail
.Lgpd_mult1:
    cmp     r7, #0
    beq     .Lgpd_fail
    ldr     r12, =86400
    cmp     r4, r12
    bhi     .Lgpd_fail
    str     r4, [r2]
    movs    r0, #1
    pop     {r4-r7, pc}
.Lgpd_fail:
    movs    r0, #0
    pop     {r4-r7, pc}

/* ============================================================================
 * u32 mc_gps_periodic_tick(u32 now_ms, u32 has_valid_fix, u32 time_synced) -> hw_on (0/1)
 * Implements #3753 (periodic/on-demand), #3823 (first-fix limit), #3845 (settle waits for time sync).
 * ============================================================================ */
    .section .text.mc_gps_periodic, "ax", %progbits
    .balign 4
    .global mc_gps_periodic_tick
    .type mc_gps_periodic_tick, %function
    .thumb_func
mc_gps_periodic_tick:
    push    {r4-r7, lr}
    ldr     r4, =g_gps_cli_cfg
    ldrb    r5, [r4, #0]            /* enabled */
    ldrb    r6, [r4, #2]            /* flags */
    /* If disabled and !once_active -> off */
    cmp     r5, #0
    bne     1f
    tst     r6, #0x02
    bne     1f
    movs    r0, #0
    strb    r0, [r4, #1]
    pop     {r4-r7, pc}
1:  /* Continuous mode: period_s == 0 && !once_active -> always on */
    ldr     r7, [r4, #4]            /* period_s */
    cmp     r7, #0
    bne     2f
    tst     r6, #0x02
    bne     2f
    movs    r0, #1
    strb    r0, [r4, #1]
    pop     {r4-r7, pc}
2:  ldrb    r3, [r4, #1]            /* hw_on */
    cmp     r3, #0
    beq     .Lgpt_sleeping

    /* Active acquisition window */
    cmp     r1, #0                  /* has_valid_fix */
    beq     .Lgpt_no_fix
    orr     r6, r6, #0x01           /* first_fix_done = 1 */
    strb    r6, [r4, #2]
    ldr     r3, [r4, #16]           /* fix_at_ms */
    cmp     r3, #0
    bne     3f
    str     r0, [r4, #16]           /* record first fix time in this window */
    movs    r0, #1
    pop     {r4-r7, pc}
3:  subs    r3, r0, r3              /* settle elapsed */
    movw    r12, #GPS_SETTLE_MS
    cmp     r3, r12
    blo     .Lgpt_stay_on
    /* v1.19 (#3845): don't let settle time close window before time sync completes */
    tst     r6, #0x04               /* sync_needed? */
    beq     4f
    cmp     r2, #0                  /* time_synced? */
    beq     .Lgpt_stay_on
4:  bic     r6, r6, #0x06           /* clear once_active & sync_needed */
    strb    r6, [r4, #2]
    movs    r3, #0
    strb    r3, [r4, #1]            /* hw_on = 0 (enter sleep) */
    str     r3, [r4, #16]           /* fix_at_ms = 0 */
    str     r0, [r4, #12]           /* win_start_ms = now_ms */
    movs    r0, #0
    pop     {r4-r7, pc}

.Lgpt_no_fix:
    movs    r3, #0
    str     r3, [r4, #16]           /* clear fix_at_ms */
    /* Determine timeout: #3823 first-fix limit vs 5-min periodic timeout */
    tst     r6, #0x01               /* first_fix_done? */
    bne     5f
    tst     r6, #0x08               /* firstfix_set? */
    beq     6f
    ldr     r3, [r4, #8]            /* firstfix_s */
    cmp     r3, #0
    beq     .Lgpt_stay_on           /* explicit 0 = no limit */
    b       7f
6:  movw    r3, #GPS_FIRST_FIX_DEFAULT_S
7:  movw    r12, #1000
    mul     r3, r3, r12             /* limit_ms */
    b       8f
5:  ldr     r3, =GPS_PERIODIC_ACQ_TIMEOUT_MS
8:  ldr     r12, [r4, #12]          /* win_start_ms */
    subs    r12, r0, r12
    cmp     r12, r3
    blo     .Lgpt_stay_on
    /* Acquisition timed out -> sleep */
    bic     r6, r6, #0x02           /* clear once_active */
    strb    r6, [r4, #2]
    movs    r3, #0
    strb    r3, [r4, #1]
    str     r0, [r4, #12]
    movs    r0, #0
    pop     {r4-r7, pc}

.Lgpt_stay_on:
    movs    r0, #1
    pop     {r4-r7, pc}

.Lgpt_sleeping:
    /* Wake immediately if once_active, else after period_s * 1000 */
    tst     r6, #0x02
    bne     9f
    movw    r12, #1000
    mul     r3, r7, r12             /* period_ms */
    ldr     r12, [r4, #12]          /* win_start_ms */
    subs    r12, r0, r12
    cmp     r12, r3
    blo     10f
9:  movs    r3, #1
    strb    r3, [r4, #1]            /* hw_on = 1 */
    movs    r3, #0
    str     r3, [r4, #16]
    str     r0, [r4, #12]
    ldr     r3, [r4, #20]
    adds    r3, r3, #1
    str     r3, [r4, #20]
    movs    r0, #1
    pop     {r4-r7, pc}
10: movs    r0, #0
    pop     {r4-r7, pc}
    .size mc_gps_periodic_tick, . - mc_gps_periodic_tick

/* ============================================================================
 * u32 mc_v119_gps_cli(NodeState *node, const u8 *cmd, u32 cmd_len,
 *                     u8 *resp, u32 resp_cap) -> resp_len (0 if unhandled)
 * ============================================================================ */
    .balign 4
    .global mc_v119_gps_cli
    .type mc_v119_gps_cli, %function
    .thumb_func
mc_v119_gps_cli:
    push    {r4-r10, lr}            /* 32B -> resp_cap=[sp,#32] */
    sub     sp, sp, #16
    mov     r4, r0
    mov     r5, r1
    mov     r6, r2
    mov     r8, r3
    movs    r9, #0
    ldr     r10, [sp, #48]
    ldr     r7, =g_gps_cli_cfg

    /* Quick prefix guard: must start with "gps" */
    cmp     r6, #3
    blo     .Lgpc_unhandled
    ldrb    r0, [r5, #0]; cmp r0, #'g'; bne .Lgpc_unhandled
    ldrb    r0, [r5, #1]; cmp r0, #'p'; bne .Lgpc_unhandled
    ldrb    r0, [r5, #2]; cmp r0, #'s'; bne .Lgpc_unhandled

    /* 1. "gps" */
    cmp     r6, #3
    bne     .Lgpc_on
    ldrb    r0, [r7, #0]
    cmp     r0, #0
    beq     1f
    ldrb    r0, [r7, #1]
    cmp     r0, #0
    beq     2f
    ldr     r0, =.Ls_gp_on_act
    b       3f
2:  ldr     r0, =.Ls_gp_on_wait
    b       3f
1:  ldr     r0, =.Ls_gp_off
3:  bl      _gp_puts
    b       .Lgpc_ret

    /* 2. "gps on" */
.Lgpc_on:
    mov     r0, r5; mov r1, r6; ldr r2, =.Ls_gp_cmd_on; bl _gp_eq
    cmp     r0, #0; beq .Lgpc_off
    movs    r0, #1
    strb    r0, [r7, #0]
    strb    r0, [r7, #1]
    ldrb    r0, [r7, #2]; orr r0, r0, #0x04; strb r0, [r7, #2]
    ldr     r0, [r4, #NODE_OFF_UPTIME_MS]; str r0, [r7, #12]
    movs    r0, #0; str r0, [r7, #16]
    ldr     r0, =.Ls_gp_ok; bl _gp_puts
    b       .Lgpc_ret

    /* 3. "gps off" */
.Lgpc_off:
    mov     r0, r5; mov r1, r6; ldr r2, =.Ls_gp_cmd_off; bl _gp_eq
    cmp     r0, #0; beq .Lgpc_get_per
    movs    r0, #0
    strb    r0, [r7, #0]
    strb    r0, [r7, #1]
    ldrb    r0, [r7, #2]; bic r0, r0, #0x02; strb r0, [r7, #2]
    ldr     r0, =.Ls_gp_ok; bl _gp_puts
    b       .Lgpc_ret

    /* 4. "gps period" */
.Lgpc_get_per:
    mov     r0, r5; mov r1, r6; ldr r2, =.Ls_gp_cmd_per; bl _gp_eq
    cmp     r0, #0; beq .Lgpc_set_per
    ldr     r0, =.Ls_gp_gt; bl _gp_puts
    ldr     r0, [r7, #4]; bl _gp_put_u32
    movs    r0, #'s'; bl _gp_putc
    b       .Lgpc_ret

    /* 5. "gps period <dur>" */
.Lgpc_set_per:
    mov     r0, r5; mov r1, r6; ldr r2, =.Ls_gp_cmd_persp; bl _gp_starts
    cmp     r0, #0; beq .Lgpc_get_ff
    add     r1, r5, r0; sub r2, r6, r0
    mov     r0, r1; mov r1, r2; add r2, sp, #4
    bl      _gp_parse_dur
    cmp     r0, #0; beq .Lgpc_err
    ldr     r0, [sp, #4]
    str     r0, [r7, #4]
    movw    r1, #0xFFFF
    cmp     r0, r1; it hi; movhi r0, r1
    strh    r0, [r4, #NODE_OFF_GPS_PERIOD_S]
    ldr     r0, =.Ls_gp_ok; bl _gp_puts
    b       .Lgpc_ret

    /* 6. "gps firstfix" */
.Lgpc_get_ff:
    mov     r0, r5; mov r1, r6; ldr r2, =.Ls_gp_cmd_ff; bl _gp_eq
    cmp     r0, #0; beq .Lgpc_set_ff
    ldr     r0, =.Ls_gp_gt; bl _gp_puts
    ldrb    r0, [r7, #2]
    tst     r0, #0x08
    bne     1f
    movw    r0, #GPS_FIRST_FIX_DEFAULT_S
    b       2f
1:  ldr     r0, [r7, #8]
2:  bl      _gp_put_u32
    movs    r0, #'s'; bl _gp_putc
    b       .Lgpc_ret

    /* 7. "gps firstfix <dur>" */
.Lgpc_set_ff:
    mov     r0, r5; mov r1, r6; ldr r2, =.Ls_gp_cmd_ffsp; bl _gp_starts
    cmp     r0, #0; beq .Lgpc_once
    add     r1, r5, r0; sub r2, r6, r0
    mov     r0, r1; mov r1, r2; add r2, sp, #4
    bl      _gp_parse_dur
    cmp     r0, #0; beq .Lgpc_err
    ldr     r0, [sp, #4]
    str     r0, [r7, #8]
    ldrb    r0, [r7, #2]; orr r0, r0, #0x08; strb r0, [r7, #2]
    ldr     r0, =.Ls_gp_ok; bl _gp_puts
    b       .Lgpc_ret

    /* 8. "gps once" / "gps once -s" */
.Lgpc_once:
    mov     r0, r5; mov r1, r6; ldr r2, =.Ls_gp_cmd_once; bl _gp_eq
    cmp     r0, #0; bne .Lgpc_do_once_nosync
    mov     r0, r5; mov r1, r6; ldr r2, =.Ls_gp_cmd_onces; bl _gp_eq
    cmp     r0, #0; beq .Lgpc_sync
    ldrb    r0, [r7, #2]; orr r0, r0, #0x04; strb r0, [r7, #2]
.Lgpc_do_once_nosync:
    ldrb    r0, [r7, #2]; orr r0, r0, #0x02; strb r0, [r7, #2]
    ldrb    r1, [r7, #1]            /* old hw_on */
    cmp     r1, #0
    bne     1f
    movs    r0, #1; strb r0, [r7, #1]
    ldr     r0, [r4, #NODE_OFF_UPTIME_MS]; str r0, [r7, #12]
    movs    r0, #0; str r0, [r7, #16]
    ldrb    r2, [r7, #0]            /* enabled? */
    cmp     r2, #0
    beq     2f
    ldr     r0, =.Ls_gp_waking; bl _gp_puts; b .Lgpc_ret
2:  ldr     r0, =.Ls_gp_turnon; bl _gp_puts; b .Lgpc_ret
1:  ldr     r0, =.Ls_gp_alron; bl _gp_puts; b .Lgpc_ret

    /* 9. "gps sync" */
.Lgpc_sync:
    mov     r0, r5; mov r1, r6; ldr r2, =.Ls_gp_cmd_sync; bl _gp_eq
    cmp     r0, #0; beq .Lgpc_unhandled
    ldrb    r0, [r7, #2]; orr r0, r0, #0x04; strb r0, [r7, #2]
    ldr     r0, =.Ls_gp_ok; bl _gp_puts
    b       .Lgpc_ret

.Lgpc_err:
    ldr     r0, =.Ls_gp_err; bl _gp_puts
    b       .Lgpc_ret
.Lgpc_unhandled:
    movs    r9, #0
.Lgpc_ret:
    mov     r0, r9
    add     sp, sp, #16
    pop     {r4-r10, pc}
    .size mc_v119_gps_cli, . - mc_v119_gps_cli
    .ltorg

    .section .rodata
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
