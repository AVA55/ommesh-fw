/* ============================================================================
 * MeshCore Pure Assembly (RV32IMAC, ILP32) — Power Saving State & CLI Engine
 *
 * Exports (tri-ISA shared ABI):
 *   g_ps_state                                       (32-byte PowerSaveState)
 *   g_ui_sleep_pct                                   (u8 0..100 for UI)
 *   void mc_powersave_init(u32 now_ms)
 *   void mc_powersave_note_activity(u32 now_ms, u32 grace_ms)
 *   void mc_powersave_record(u32 slept_ms, u32 now_ms)
 *   u32  mc_powersave_format_stats(u32 now_ms, u8 *out, u32 cap)
 *   u32  mc_powersave_cli(NodeState *node, const u8 *cmd, u32 cmd_len,
 *                         u8 *resp, u32 cap)
 * ============================================================================ */

.include "meshcore_consts.inc"

.weak g_comp_gps_dirty

/* PowerSaveState (32 bytes, 4B aligned): supported = 1 by default */
.section .data.powersave, "aw", @progbits
.balign 4
.globl g_ps_state
.type g_ps_state, @object
g_ps_state:
    .word 0                             /* +0  PS_OFF_SLEEP_MS_LO */
    .word 0                             /* +4  PS_OFF_SLEEP_MS_HI */
    .word 0                             /* +8  PS_OFF_WAKE_COUNT */
    .word 0                             /* +12 PS_OFF_STARTED_MS */
    .word 0                             /* +16 PS_OFF_AWAKE_UNTIL_MS */
    .word 0                             /* +20 PS_OFF_LAST_SOF_MS */
    .half 0                             /* +24 PS_OFF_LAST_SOF_NUM */
    .byte 0                             /* +26 PS_OFF_BRIDGE_ACTIVE */
    .byte 0                             /* +27 PS_OFF_PREFS_DIRTY */
    .byte 1                             /* +28 PS_OFF_SUPPORTED */
    .byte 0                             /* +29 PS_OFF_USB_ACTIVE */
    .byte 0                             /* +30 PS_OFF_SLEEP_PCT */
    .byte 0                             /* +31 PS_OFF_FLAGS */
.size g_ps_state, PS_STRUCT_SIZE

.section .bss.powersave, "aw", @nobits
.globl g_ui_sleep_pct
.type g_ui_sleep_pct, @object
g_ui_sleep_pct:
    .space 1
.size g_ui_sleep_pct, 1

.section .rodata.powersave, "a", @progbits
.Lps_cmd_base:      .asciz "powersaving"
.Lps_cmd_on:        .asciz "powersaving on"
.Lps_cmd_off:       .asciz "powersaving off"
.Lps_cmd_stats:     .asciz "powersaving stats"
.Lps_rsp_on:        .asciz "on"
.Lps_rsp_off:       .asciz "off"
.Lps_rsp_on_msg:    .asciz "on - After 2 minutes"
.Lps_rsp_nobrd:     .asciz "Board not supported"
.Lps_rsp_nobrg:     .asciz "Bridge not supported"
.Lps_rsp_nosleep:   .asciz "> no sleep yet"
.Lps_rsp_asleep:    .asciz "> asleep "
.Lps_rsp_pct_of:    .asciz "% of "
.Lps_rsp_min_op:    .asciz " min ("
.Lps_rsp_sleeps:    .asciz " sleeps)"

/* ============================================================================
 * void mc_powersave_init(u32 now_ms)
 * ============================================================================ */
.section .text.mc_powersave_init, "ax", @progbits
.balign 4
.globl mc_powersave_init
.type mc_powersave_init, @function
mc_powersave_init:
    la      t0, g_ps_state
    sw      zero, PS_OFF_SLEEP_MS_LO(t0)
    sw      zero, PS_OFF_SLEEP_MS_HI(t0)
    sw      zero, PS_OFF_WAKE_COUNT(t0)
    sw      a0, PS_OFF_STARTED_MS(t0)
    li      t1, 2000
    add     t1, a0, t1
    sw      t1, PS_OFF_AWAKE_UNTIL_MS(t0)
    sw      zero, PS_OFF_LAST_SOF_MS(t0)
    sh      zero, PS_OFF_LAST_SOF_NUM(t0)
    sb      zero, PS_OFF_BRIDGE_ACTIVE(t0)
    sb      zero, PS_OFF_PREFS_DIRTY(t0)
    li      t1, 1
    sb      t1, PS_OFF_SUPPORTED(t0)
    sb      zero, PS_OFF_USB_ACTIVE(t0)
    sb      zero, PS_OFF_SLEEP_PCT(t0)
    sb      t1, PS_OFF_FLAGS(t0)
    la      t0, g_ui_sleep_pct
    sb      zero, 0(t0)
    ret
.size mc_powersave_init, .-mc_powersave_init

/* ============================================================================
 * void mc_powersave_note_activity(u32 now_ms, u32 grace_ms)
 * ============================================================================ */
.section .text.mc_powersave_note_activity, "ax", @progbits
.balign 4
.globl mc_powersave_note_activity
.type mc_powersave_note_activity, @function
mc_powersave_note_activity:
    la      t0, g_ps_state
    add     t1, a0, a1                  /* deadline = now_ms + grace_ms */
    lw      t2, PS_OFF_AWAKE_UNTIL_MS(t0)
    beqz    t2, 1f
    sub     t3, t1, t2
    blez    t3, 2f
1:  sw      t1, PS_OFF_AWAKE_UNTIL_MS(t0)
2:  ret
.size mc_powersave_note_activity, .-mc_powersave_note_activity

/* ============================================================================
 * void mc_powersave_record(u32 slept_ms, u32 now_ms)
 * ============================================================================ */
.section .text.mc_powersave_record, "ax", @progbits
.balign 4
.globl mc_powersave_record
.type mc_powersave_record, @function
mc_powersave_record:
    la      t0, g_ps_state
    /* Mark initialized */
    lbu     t1, PS_OFF_FLAGS(t0)
    ori     t1, t1, 1
    sb      t1, PS_OFF_FLAGS(t0)

    /* 64-bit accumulate sleep_ms_hi:sleep_ms_lo += slept_ms */
    lw      t1, PS_OFF_SLEEP_MS_LO(t0)
    lw      t2, PS_OFF_SLEEP_MS_HI(t0)
    add     t3, t1, a0
    sltu    t4, t3, t1
    add     t2, t2, t4
    sw      t3, PS_OFF_SLEEP_MS_LO(t0)
    sw      t2, PS_OFF_SLEEP_MS_HI(t0)

    /* wake_count++ */
    lw      t4, PS_OFF_WAKE_COUNT(t0)
    addi    t4, t4, 1
    sw      t4, PS_OFF_WAKE_COUNT(t0)

    /* elapsed = max(1, now_ms - started_ms) */
    lw      t4, PS_OFF_STARTED_MS(t0)
    sub     t4, a1, t4
    bnez    t4, 1f
    li      t4, 1
1:
    /* Fast 32-bit path when hi == 0 and sleep_ms_lo < 40,000,000 (~11 hours) */
    bnez    t2, .Lpsr_div64
    li      t5, 40000000
    bgeu    t3, t5, .Lpsr_div64
    li      t5, 100
    mul     t5, t3, t5
    divu    t5, t5, t4
    j       .Lpsr_clamp

.Lpsr_div64:
    /* Divide 64-bit (t2:t3) by 1000 -> sleep_sec in t5 */
    li      t6, 1000
    li      t5, 0                       /* quotient */
    li      a2, 0                       /* remainder */
    li      a3, 64
.Lpsr_d64_lp:
    srli    a4, t2, 31
    slli    a2, a2, 1
    or      a2, a2, a4
    srli    a4, t3, 31
    slli    t2, t2, 1
    or      t2, t2, a4
    slli    t3, t3, 1
    slli    t5, t5, 1
    bltu    a2, t6, .Lpsr_d64_nx
    sub     a2, a2, t6
    ori     t5, t5, 1
.Lpsr_d64_nx:
    addi    a3, a3, -1
    bnez    a3, .Lpsr_d64_lp

    /* elapsed_s = max(1, elapsed / 1000) */
    divu    t4, t4, t6
    bnez    t4, 2f
    li      t4, 1
2:  li      a2, 40000000
    bgeu    t5, a2, 3f
    li      a2, 100
    mul     t5, t5, a2
    divu    t5, t5, t4
    j       .Lpsr_clamp
3:  li      a2, 100
    divu    t4, t4, a2
    bnez    t4, 4f
    li      t4, 1
4:  divu    t5, t5, t4

.Lpsr_clamp:
    li      t6, 100
    bleu    t5, t6, 5f
    mv      t5, t6
5:  sb      t5, PS_OFF_SLEEP_PCT(t0)
    la      t1, g_ui_sleep_pct
    sb      t5, 0(t1)
    ret
.size mc_powersave_record, .-mc_powersave_record

/* ============================================================================
 * u32 mc_powersave_format_stats(u32 now_ms, u8 *out, u32 cap) -> u32 len
 *   a0 = now_ms, a1 = out, a2 = cap
 * ============================================================================ */
.section .text.mc_powersave_format_stats, "ax", @progbits
.balign 4
.globl mc_powersave_format_stats
.type mc_powersave_format_stats, @function
mc_powersave_format_stats:
    beqz    a1, .Lpsf_zero
    beqz    a2, .Lpsf_zero
    addi    sp, sp, -48
    sw      ra, 44(sp)
    sw      s0, 40(sp)
    sw      s1, 36(sp)
    sw      s2, 32(sp)
    sw      s3, 28(sp)
    sw      s4, 24(sp)
    sw      s5, 20(sp)

    mv      s0, a0                      /* now_ms */
    mv      s1, a1                      /* out */
    mv      s2, a2                      /* cap */
    li      s3, 0                       /* pos */
    la      s4, g_ps_state
    lw      s5, PS_OFF_WAKE_COUNT(s4)
    bnez    s5, .Lpsf_fmt

    la      a0, .Lps_rsp_nosleep
    call    .Lps_puts
    j       .Lpsf_ret

.Lpsf_fmt:
    la      a0, .Lps_rsp_asleep
    call    .Lps_puts

    lbu     a0, PS_OFF_SLEEP_PCT(s4)
    call    .Lps_put_u32

    la      a0, .Lps_rsp_pct_of
    call    .Lps_puts

    lw      t0, PS_OFF_STARTED_MS(s4)
    li      a0, 0
    bltu    s0, t0, 1f
    sub     a0, s0, t0
    li      t1, 60000
    divu    a0, a0, t1
1:  call    .Lps_put_u32

    la      a0, .Lps_rsp_min_op
    call    .Lps_puts

    mv      a0, s5
    call    .Lps_put_u32

    la      a0, .Lps_rsp_sleeps
    call    .Lps_puts

.Lpsf_ret:
    mv      a0, s3
    lw      s5, 20(sp)
    lw      s4, 24(sp)
    lw      s3, 28(sp)
    lw      s2, 32(sp)
    lw      s1, 36(sp)
    lw      s0, 40(sp)
    lw      ra, 44(sp)
    addi    sp, sp, 48
    ret
.Lpsf_zero:
    li      a0, 0
    ret

/* Local bounded append helpers using (s1=out, s2=cap, s3=pos) */
.Lps_putc:
    bgeu    s3, s2, 1f
    add     t0, s1, s3
    sb      a0, 0(t0)
    addi    s3, s3, 1
1:  ret

.Lps_puts:
    mv      t1, a0
1:  lbu     t2, 0(t1)
    beqz    t2, 2f
    bgeu    s3, s2, 2f
    add     t0, s1, s3
    sb      t2, 0(t0)
    addi    s3, s3, 1
    addi    t1, t1, 1
    j       1b
2:  ret

.Lps_put_u32:
    addi    sp, sp, -32
    sw      ra, 28(sp)
    sw      s6, 24(sp)
    li      s6, 0
    li      t1, 10
    bnez    a0, 1f
    li      a0, '0'
    call    .Lps_putc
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
    call    .Lps_putc
    j       2b
3:  lw      s6, 24(sp)
    lw      ra, 28(sp)
    addi    sp, sp, 32
    ret
.size mc_powersave_format_stats, .-mc_powersave_format_stats

/* ============================================================================
 * u32 mc_powersave_cli(NodeState *node, const u8 *cmd, u32 cmd_len,
 *                      u8 *resp, u32 cap) -> u32 len (0 if unhandled)
 * ============================================================================ */
.section .text.mc_powersave_cli, "ax", @progbits
.balign 4
.globl mc_powersave_cli
.type mc_powersave_cli, @function
mc_powersave_cli:
    beqz    a0, .Lpsc_zero
    beqz    a1, .Lpsc_zero
    beqz    a3, .Lpsc_zero
    beqz    a4, .Lpsc_zero

    addi    sp, sp, -32
    sw      ra, 28(sp)
    sw      s0, 24(sp)
    sw      s1, 20(sp)
    sw      s2, 16(sp)
    sw      s3, 12(sp)
    sw      s4, 8(sp)

    mv      s0, a0                      /* node */
    mv      s1, a1                      /* cmd */
    mv      s2, a2                      /* cmd_len */
    mv      s3, a3                      /* resp */
    mv      s4, a4                      /* cap */

    /* Trim leading spaces/tabs */
1:  beqz    s2, .Lpsc_unh
    lbu     t0, 0(s1)
    li      t1, ' '
    beq     t0, t1, 2f
    li      t1, '\t'
    bne     t0, t1, 3f
2:  addi    s1, s1, 1
    addi    s2, s2, -1
    j       1b
3:  /* Trim trailing spaces/tabs/CR/LF */
    beqz    s2, .Lpsc_unh
    addi    t0, s2, -1
    add     t0, s1, t0
    lbu     t0, 0(t0)
    li      t1, ' '
    beq     t0, t1, 4f
    li      t1, '\t'
    beq     t0, t1, 4f
    li      t1, '\r'
    beq     t0, t1, 4f
    li      t1, '\n'
    bne     t0, t1, 5f
4:  addi    s2, s2, -1
    j       3b

5:  /* 1. "powersaving" */
    mv      a0, s1
    mv      a1, s2
    la      a2, .Lps_cmd_base
    call    .Lpsc_eq
    beqz    a0, .Lpsc_chk_on
    lhu     t0, NODE_OFF_FLAGS(s0)
    andi    t0, t0, NODE_FLAG_POWERSAVING
    la      a0, .Lps_rsp_off
    beqz    t0, .Lpsc_copy_ret
    la      a0, .Lps_rsp_on
    j       .Lpsc_copy_ret

.Lpsc_chk_on:
    /* 2. "powersaving on" */
    mv      a0, s1
    mv      a1, s2
    la      a2, .Lps_cmd_on
    call    .Lpsc_eq
    beqz    a0, .Lpsc_chk_off
    la      t0, g_ps_state
    lbu     t1, PS_OFF_SUPPORTED(t0)
    beqz    t1, .Lpsc_nobrd
    lbu     t1, PS_OFF_BRIDGE_ACTIVE(t0)
    bnez    t1, .Lpsc_nobrg
    lhu     t1, NODE_OFF_FLAGS(s0)
    ori     t1, t1, NODE_FLAG_POWERSAVING
    sh      t1, NODE_OFF_FLAGS(s0)
    li      t1, 1
    sb      t1, PS_OFF_PREFS_DIRTY(t0)
    la      t2, g_comp_gps_dirty
    beqz    t2, 1f
    sb      t1, 0(t2)
1:  la      a0, .Lps_rsp_on_msg
    j       .Lpsc_copy_ret
.Lpsc_nobrd:
    la      a0, .Lps_rsp_nobrd
    j       .Lpsc_copy_ret
.Lpsc_nobrg:
    la      a0, .Lps_rsp_nobrg
    j       .Lpsc_copy_ret

.Lpsc_chk_off:
    /* 3. "powersaving off" */
    mv      a0, s1
    mv      a1, s2
    la      a2, .Lps_cmd_off
    call    .Lpsc_eq
    beqz    a0, .Lpsc_chk_stats
    lhu     t1, NODE_OFF_FLAGS(s0)
    andi    t1, t1, ~NODE_FLAG_POWERSAVING
    sh      t1, NODE_OFF_FLAGS(s0)
    la      t0, g_ps_state
    li      t1, 1
    sb      t1, PS_OFF_PREFS_DIRTY(t0)
    la      t2, g_comp_gps_dirty
    beqz    t2, 1f
    sb      t1, 0(t2)
1:  la      a0, .Lps_rsp_off
    j       .Lpsc_copy_ret

.Lpsc_chk_stats:
    /* 4. "powersaving stats" */
    mv      a0, s1
    mv      a1, s2
    la      a2, .Lps_cmd_stats
    call    .Lpsc_eq
    beqz    a0, .Lpsc_unh
    lw      a0, NODE_OFF_UPTIME_MS(s0)
    mv      a1, s3
    mv      a2, s4
    call    mc_powersave_format_stats
    j       .Lpsc_ret

.Lpsc_copy_ret:
    /* Copy NUL-terminated string a0 into s3 (cap s4) -> len in a0 */
    mv      t0, a0
    li      a0, 0
1:  bgeu    a0, s4, .Lpsc_ret
    lbu     t1, 0(t0)
    beqz    t1, .Lpsc_ret
    add     t2, s3, a0
    sb      t1, 0(t2)
    addi    a0, a0, 1
    addi    t0, t0, 1
    j       1b

.Lpsc_unh:
    li      a0, 0
.Lpsc_ret:
    lw      s4, 8(sp)
    lw      s3, 12(sp)
    lw      s2, 16(sp)
    lw      s1, 20(sp)
    lw      s0, 24(sp)
    lw      ra, 28(sp)
    addi    sp, sp, 32
    ret
.Lpsc_zero:
    li      a0, 0
    ret

/* Exact match: a0=buf, a1=len, a2=lit -> a0=1/0 */
.Lpsc_eq:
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
.size mc_powersave_cli, .-mc_powersave_cli
