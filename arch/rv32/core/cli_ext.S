/* ============================================================================
 * MeshCore Pure Assembly (RV32IMAC) — Common Extended CLI Command Engine
 * Exports:
 *   u32 mc_cli_ext(NodeState *node, const u8 *cmd, u32 cmd_len,
 *                  u8 *resp, u32 resp_cap) -> resp_len (0 if unhandled)
 * ============================================================================ */

.include "meshcore_consts.inc"

.weak g_rptr_af
.weak g_rptr_af_set
.weak g_rptr_admin_cnt
.weak g_rptr_admin_acl
.weak mc_repeater_acl_upsert
.weak g_comp_led_en
.weak mc_mcrs_handle_cmd
.weak mc_powersave_cli
.weak g_ps_state

.section .rodata.cli_ext, "a", @progbits
.Lce_gt:            .asciz "> "
.Lce_ok:            .asciz "OK"
.Lce_on:            .asciz "on"
.Lce_off:           .asciz "off"
.Lce_1:             .asciz "1"
.Lce_0:             .asciz "0"
.Lce_gt_on:         .asciz "> on"
.Lce_gt_off:        .asciz "> off"
.Lce_err_param:     .asciz "Err - bad params"
.Lce_err_range:     .asciz "Err - out of range"
.Lce_err_pubkey:    .asciz "Err - bad pubkey"
.Lce_err_inv:       .asciz "Err - invalid params"
.Lce_err_dc:        .asciz "ERROR: dutycycle must be 1-100"
.Lce_err_led:       .asciz "Error: on or off"
.Lce_ok_zerohop:    .asciz "OK - zerohop advert sent"
.Lce_ok_pwroff:     .asciz "OK - powering off"
.Lce_ok_reboot:     .asciz "OK - rebooting"
.Lce_mcrs_resp:     .asciz "> MCRS v3 (ommesh-fw 1)"
.Lce_mcrs_pfx:      .asciz "> MCRS v"
.Lce_mcrs_mid1:     .asciz " ("
.Lce_mcrs_mid2:     .asciz " local, "
.Lce_mcrs_mid3:     .asciz ", caps 0x"
.Lce_role_rptr:     .asciz "repeater"
.Lce_role_comp:     .asciz "companion"
.Lce_hex_lo:        .ascii "0123456789abcdef"
.Lce_fw_resp:       .asciz "> ommesh-fw 1 (no pending update)"
.Lce_acl_empty:     .asciz "ACL: empty"
.Lce_hex:           .ascii "0123456789ABCDEF"

/* MCRS wire board names (MCRS_BOARD_* 1..10) */
.balign 4
.Lce_mcrs_brd_tbl:
    .word .Lce_brd_def
    .word .Lce_brd_7                    /* 1: heltec-v4 */
    .word .Lce_brd_8                    /* 2: heltec-v3 */
    .word .Lce_brd_6                    /* 3: xiao-c6 */
    .word .Lce_brd_2                    /* 4: t-echo */
    .word .Lce_brd_1                    /* 5: promicro */
    .word .Lce_brd_9                    /* 6: heltec-paper */
    .word .Lce_brd_3                    /* 7: t114 */
    .word .Lce_brd_10                   /* 8: t3s3 */
    .word .Lce_brd_4                    /* 9: t096 */
    .word .Lce_brd_5                    /* 10: mesh-pocket */

/* Board names for board_id 1..10 + fallback */
.Lce_brd_def:       .asciz "ommesh-fw"
.Lce_brd_1:         .asciz "promicro"
.Lce_brd_2:         .asciz "t-echo"
.Lce_brd_3:         .asciz "t114"
.Lce_brd_4:         .asciz "t096"
.Lce_brd_5:         .asciz "mesh-pocket"
.Lce_brd_6:         .asciz "xiao-c6"
.Lce_brd_7:         .asciz "heltec-v4"
.Lce_brd_8:         .asciz "heltec-v3"
.Lce_brd_9:         .asciz "heltec-paper"
.Lce_brd_10:        .asciz "t3s3"

.balign 4
.Lce_brd_tbl:
    .word .Lce_brd_def
    .word .Lce_brd_1
    .word .Lce_brd_2
    .word .Lce_brd_3
    .word .Lce_brd_4
    .word .Lce_brd_5
    .word .Lce_brd_6
    .word .Lce_brd_7
    .word .Lce_brd_8
    .word .Lce_brd_9
    .word .Lce_brd_10

/* Command literals */
.Lce_cmd_board:     .asciz "board"
.Lce_cmd_gname:     .asciz "get name"
.Lce_cmd_sname:     .asciz "set name "
.Lce_cmd_gradio:    .asciz "get radio"
.Lce_cmd_sradio:    .asciz "set radio "
.Lce_cmd_gfreq:     .asciz "get freq"
.Lce_cmd_sfreq:     .asciz "set freq "
.Lce_cmd_gtx:       .asciz "get tx"
.Lce_cmd_stx:       .asciz "set tx "
.Lce_cmd_gaf:       .asciz "get af"
.Lce_cmd_saf:       .asciz "set af "
.Lce_cmd_gdc:       .asciz "get dutycycle"
.Lce_cmd_sdc:       .asciz "set dutycycle "
.Lce_cmd_grep:      .asciz "get repeat"
.Lce_cmd_srep:      .asciz "set repeat "
.Lce_cmd_glat:      .asciz "get lat"
.Lce_cmd_glon:      .asciz "get lon"
.Lce_cmd_slat:      .asciz "set lat "
.Lce_cmd_slon:      .asciz "set lon "
.Lce_cmd_gfmax:     .asciz "get flood.max"
.Lce_cmd_sfmax:     .asciz "set flood.max "
.Lce_cmd_advzh:     .asciz "advert.zerohop"
.Lce_cmd_clrst:     .asciz "clear stats"
.Lce_cmd_pwroff:    .asciz "poweroff"
.Lce_cmd_shutdn:    .asciz "shutdown"
.Lce_cmd_reboot:    .asciz "reboot"
.Lce_cmd_mcrs:      .asciz "mcrs"
.Lce_cmd_fw:        .asciz "fw"
.Lce_cmd_fw_sp:     .asciz "fw "
.Lce_cmd_gled:      .asciz "get led"
.Lce_cmd_sled:      .asciz "set led "
.Lce_cmd_sperm:     .asciz "setperm "
.Lce_cmd_gacl:      .asciz "get acl"
.Lce_cmd_sbridge:   .asciz "set bridge.enabled "

.section .text.mc_cli_ext, "ax", @progbits
.balign 4

/* ----------------------------------------------------------------------------
 * Bounded output helpers using (s3=resp, s4=pos, s5=cap)
 * ---------------------------------------------------------------------------- */
.Lce_putc:
    bgeu    s4, s5, 1f
    add     t0, s3, s4
    sb      a0, 0(t0)
    addi    s4, s4, 1
1:  ret

.Lce_puts:
    mv      t1, a0
1:  lbu     t2, 0(t1)
    beqz    t2, 2f
    bgeu    s4, s5, 2f
    add     t0, s3, s4
    sb      t2, 0(t0)
    addi    s4, s4, 1
    addi    t1, t1, 1
    j       1b
2:  ret

.Lce_put_u32:
    addi    sp, sp, -32
    sw      ra, 28(sp)
    sw      s6, 24(sp)
    li      s6, 0
    li      t1, 10
    bnez    a0, 1f
    li      a0, '0'
    call    .Lce_putc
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
    call    .Lce_putc
    j       2b
3:  lw      s6, 24(sp)
    lw      ra, 28(sp)
    addi    sp, sp, 32
    ret

.Lce_put_i32:
    addi    sp, sp, -16
    sw      ra, 12(sp)
    sw      s6, 8(sp)
    mv      s6, a0
    bgez    s6, 1f
    li      a0, '-'
    call    .Lce_putc
    neg     s6, s6
1:  mv      a0, s6
    call    .Lce_put_u32
    lw      s6, 8(sp)
    lw      ra, 12(sp)
    addi    sp, sp, 16
    ret

/* Print zero-padded unsigned decimal: a0=val, a1=num_digits (1..10) */
.Lce_put_ndig:
    addi    sp, sp, -32
    sw      ra, 28(sp)
    sw      s6, 24(sp)
    li      t0, 0
    li      t1, 10
1:  bgeu    t0, a1, 2f
    remu    t2, a0, t1
    divu    a0, a0, t1
    addi    t2, t2, '0'
    add     t3, sp, t0
    sb      t2, 0(t3)
    addi    t0, t0, 1
    j       1b
2:  mv      s6, a1
3:  beqz    s6, 4f
    addi    s6, s6, -1
    add     t3, sp, s6
    lbu     a0, 0(t3)
    call    .Lce_putc
    j       3b
4:  lw      s6, 24(sp)
    lw      ra, 28(sp)
    addi    sp, sp, 32
    ret

/* Print uppercase hex bytes: a0=ptr, a1=count */
.Lce_put_hex:
    addi    sp, sp, -32
    sw      ra, 28(sp)
    sw      s6, 24(sp)
    sw      s7, 20(sp)
    sw      s8, 16(sp)
    mv      s6, a0
    mv      s7, a1
    la      s8, .Lce_hex
1:  beqz    s7, 2f
    lbu     t0, 0(s6)
    srli    t1, t0, 4
    add     t1, s8, t1
    lbu     a0, 0(t1)
    call    .Lce_putc
    lbu     t0, 0(s6)
    andi    t1, t0, 0x0F
    add     t1, s8, t1
    lbu     a0, 0(t1)
    call    .Lce_putc
    addi    s6, s6, 1
    addi    s7, s7, -1
    j       1b
2:  lw      s8, 16(sp)
    lw      s7, 20(sp)
    lw      s6, 24(sp)
    lw      ra, 28(sp)
    addi    sp, sp, 32
    ret

/* Exact match: a0=buf, a1=len, a2=lit -> a0=1/0 */
.Lce_eq:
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

/* Prefix match: a0=buf, a1=len, a2=lit -> a0=prefix_len or 0 */
.Lce_starts:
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

/* Parse unsigned decimal u32: a0=ptr, a1=len -> a0=val, a1=status (1=ok, 0=syntax, 2=overflow) */
.Lce_parse_u32:
    beqz    a1, .Lpu32_syn
    li      t0, 0                       /* acc */
    li      t1, 10
    li      t4, 0                       /* ovf */
    li      t5, 429496729
.Lpu32_lp:
    beqz    a1, .Lpu32_end
    lbu     t2, 0(a0)
    addi    t2, t2, -'0'
    bgeu    t2, t1, .Lpu32_syn
    bgtu    t0, t5, .Lpu32_ov
    bne     t0, t5, .Lpu32_acc
    li      t3, 5
    bgtu    t2, t3, .Lpu32_ov
.Lpu32_acc:
    mul     t0, t0, t1
    add     t0, t0, t2
    j       .Lpu32_nxt
.Lpu32_ov:
    li      t4, 1
.Lpu32_nxt:
    addi    a0, a0, 1
    addi    a1, a1, -1
    j       .Lpu32_lp
.Lpu32_end:
    bnez    t4, .Lpu32_ret_ov
    mv      a0, t0
    li      a1, 1
    ret
.Lpu32_ret_ov:
    li      a0, 0
    li      a1, 2
    ret
.Lpu32_syn:
    li      a0, 0
    li      a1, 0
    ret

/* Parse signed decimal i32: a0=ptr, a1=len -> a0=val, a1=status (1=ok, 0=syntax, 2=overflow) */
.Lce_parse_i32:
    beqz    a1, .Lpi32_syn
    li      t6, 0                       /* neg */
    lbu     t2, 0(a0)
    li      t3, '-'
    bne     t2, t3, 1f
    li      t6, 1
    addi    a0, a0, 1
    addi    a1, a1, -1
    j       2f
1:  li      t3, '+'
    bne     t2, t3, 2f
    addi    a0, a0, 1
    addi    a1, a1, -1
2:  beqz    a1, .Lpi32_syn
    li      t0, 0
    li      t1, 10
    li      t4, 0                       /* ovf */
    li      t5, 200000000
.Lpi32_lp:
    beqz    a1, .Lpi32_end
    lbu     t2, 0(a0)
    addi    t2, t2, -'0'
    bgeu    t2, t1, .Lpi32_syn
    bgtu    t0, t5, .Lpi32_ov
    mul     t0, t0, t1
    add     t0, t0, t2
    j       .Lpi32_nxt
.Lpi32_ov:
    li      t4, 1
.Lpi32_nxt:
    addi    a0, a0, 1
    addi    a1, a1, -1
    j       .Lpi32_lp
.Lpi32_end:
    bnez    t4, .Lpi32_ret_ov
    beqz    t6, 3f
    neg     t0, t0
3:  mv      a0, t0
    li      a1, 1
    ret
.Lpi32_ret_ov:
    li      a0, 0
    li      a1, 2
    ret
.Lpi32_syn:
    li      a0, 0
    li      a1, 0
    ret

/* Parse decimal scaled by a2 (1000000 or 1000); a3 = allow_sign (0/1).
 * a0=ptr, a1=len -> a0=scaled i32, a1=status (1=ok, 0=syntax, 2=overflow) */
.Lce_parse_scaled:
    beqz    a1, .Lps_syn
    li      t6, 0                       /* neg */
    beqz    a3, .Lps_init
    lbu     t0, 0(a0)
    li      t1, '-'
    bne     t0, t1, 1f
    li      t6, 1
    addi    a0, a0, 1
    addi    a1, a1, -1
    j       .Lps_init
1:  li      t1, '+'
    bne     t0, t1, .Lps_init
    addi    a0, a0, 1
    addi    a1, a1, -1
.Lps_init:
    beqz    a1, .Lps_syn
    li      t0, 0                       /* int_val */
    li      t1, 10
    li      t3, 0                       /* saw_digit */
    li      t4, 0                       /* ovf */
    li      t5, 2000                    /* max safe int before * 1e6 */
.Lps_int:
    beqz    a1, .Lps_nofrac
    lbu     t2, 0(a0)
    li      a4, '.'
    beq     t2, a4, .Lps_dot
    addi    t2, t2, -'0'
    bgeu    t2, t1, .Lps_syn
    li      t3, 1
    bgtu    t0, t5, .Lps_iov
    mul     t0, t0, t1
    add     t0, t0, t2
    bgtu    t0, t5, .Lps_iov
    j       .Lps_inxt
.Lps_iov:
    li      t4, 1
.Lps_inxt:
    addi    a0, a0, 1
    addi    a1, a1, -1
    j       .Lps_int

.Lps_nofrac:
    beqz    t3, .Lps_syn
    bnez    t4, .Lps_ovf
    mul     t0, t0, a2
    j       .Lps_sign

.Lps_dot:
    addi    a0, a0, 1
    addi    a1, a1, -1
    mul     t0, t0, a2
    divu    a4, a2, t1                  /* weight = scale / 10 */
.Lps_frac:
    beqz    a1, .Lps_fend
    lbu     t2, 0(a0)
    addi    t2, t2, -'0'
    bgeu    t2, t1, .Lps_syn
    li      t3, 1
    beqz    a4, .Lps_fnxt
    bnez    t4, .Lps_fnxt
    mul     a5, t2, a4
    add     t0, t0, a5
    divu    a4, a4, t1
.Lps_fnxt:
    addi    a0, a0, 1
    addi    a1, a1, -1
    j       .Lps_frac

.Lps_fend:
    beqz    t3, .Lps_syn
    bnez    t4, .Lps_ovf

.Lps_sign:
    beqz    t6, 2f
    neg     t0, t0
2:  mv      a0, t0
    li      a1, 1
    ret
.Lps_ovf:
    li      a0, 0
    li      a1, 2
    ret
.Lps_syn:
    li      a0, 0
    li      a1, 0
    ret

/* Decode hex nibble: a0=char -> a0=0..15 or -1 */
.Lce_hex_nib:
    addi    t0, a0, -'0'
    li      t1, 10
    bltu    t0, t1, 1f
    ori     t0, a0, 0x20
    addi    t0, t0, -'a'
    li      t1, 6
    bgeu    t0, t1, 2f
    addi    t0, t0, 10
1:  mv      a0, t0
    ret
2:  li      a0, -1
    ret

/* ============================================================================
 * u32 mc_cli_ext(NodeState *node, const u8 *cmd, u32 cmd_len,
 *                u8 *resp, u32 resp_cap)
 * Register map:
 *   s0 = node, s1 = cmd, s2 = cmd_len, s3 = resp, s4 = resp_pos, s5 = resp_cap
 *   s6..s9 = command-local scratch
 * Frame (112B, 16B aligned):
 *   sp+0..31   pub_buf[32] (for setperm)
 *   sp+32..63  local scratch words (set radio parsed params, etc.)
 *   sp+68..108 saved ra, s0..s9
 * ============================================================================ */
.balign 4
.globl mc_cli_ext
.type mc_cli_ext, @function
mc_cli_ext:
    addi    sp, sp, -112
    sw      ra, 108(sp)
    sw      s0, 104(sp)
    sw      s1, 100(sp)
    sw      s2, 96(sp)
    sw      s3, 92(sp)
    sw      s4, 88(sp)
    sw      s5, 84(sp)
    sw      s6, 80(sp)
    sw      s7, 76(sp)
    sw      s8, 72(sp)
    sw      s9, 68(sp)

    mv      s0, a0
    mv      s1, a1
    mv      s2, a2
    mv      s3, a3
    li      s4, 0
    mv      s5, a4

    beqz    s0, .Lce_ret
    beqz    s1, .Lce_ret
    beqz    s3, .Lce_ret

    /* Trim leading spaces/tabs */
.Lce_trim_l:
    beqz    s2, .Lce_ret
    lbu     t0, 0(s1)
    li      t1, ' '
    beq     t0, t1, .Lce_trim_la
    li      t1, '\t'
    bne     t0, t1, .Lce_trim_r
.Lce_trim_la:
    addi    s1, s1, 1
    addi    s2, s2, -1
    j       .Lce_trim_l

    /* Trim trailing CR/LF/space/tab/NUL */
.Lce_trim_r:
    beqz    s2, .Lce_ret
    add     t0, s1, s2
    lbu     t1, -1(t0)
    beqz    t1, .Lce_trim_rd
    li      t2, '\r'
    beq     t1, t2, .Lce_trim_rd
    li      t2, '\n'
    beq     t1, t2, .Lce_trim_rd
    li      t2, ' '
    beq     t1, t2, .Lce_trim_rd
    li      t2, '\t'
    bne     t1, t2, .Lce_disp
.Lce_trim_rd:
    addi    s2, s2, -1
    j       .Lce_trim_r

.Lce_disp:
    /* 1. "board" */
    mv      a0, s1
    mv      a1, s2
    la      a2, .Lce_cmd_board
    call    .Lce_eq
    beqz    a0, .Lce_gname
    lbu     t0, NODE_OFF_BOARD_ID(s0)
    li      t1, 10
    bleu    t0, t1, 1f
    li      t0, 0
1:  slli    t0, t0, 2
    la      t1, .Lce_brd_tbl
    add     t1, t1, t0
    lw      a0, 0(t1)
    call    .Lce_puts
    j       .Lce_ret

    /* 2. "get name" */
.Lce_gname:
    mv      a0, s1
    mv      a1, s2
    la      a2, .Lce_cmd_gname
    call    .Lce_eq
    beqz    a0, .Lce_sname
    la      a0, .Lce_gt
    call    .Lce_puts
    addi    a0, s0, NODE_OFF_NAME
    call    .Lce_puts
    j       .Lce_ret

    /* 3. "set name <name>" */
.Lce_sname:
    mv      a0, s1
    mv      a1, s2
    la      a2, .Lce_cmd_sname
    call    .Lce_starts
    beqz    a0, .Lce_gradio
    add     t1, s1, a0
    sub     t2, s2, a0
    beqz    t2, .Lce_bad_param
    li      t0, 31
    bleu    t2, t0, 1f
    mv      t2, t0
1:  addi    t3, s0, NODE_OFF_NAME
    li      t0, 0
2:  bgeu    t0, t2, 3f
    add     t4, t1, t0
    lbu     t4, 0(t4)
    add     t5, t3, t0
    sb      t4, 0(t5)
    addi    t0, t0, 1
    j       2b
3:  add     t5, t3, t0
    sb      zero, 0(t5)
    j       .Lce_ret_ok

    /* 4. "get radio" -> "> <freq_mhz>.<3dig>,<bw_khz>.<1dig>,<sf>,<cr>" */
.Lce_gradio:
    mv      a0, s1
    mv      a1, s2
    la      a2, .Lce_cmd_gradio
    call    .Lce_eq
    beqz    a0, .Lce_sradio
    la      a0, .Lce_gt
    call    .Lce_puts
    lw      s6, (NODE_OFF_RADIO + RCFG_OFF_FREQ_HZ)(s0)
    li      t0, 1000000
    divu    a0, s6, t0
    remu    s6, s6, t0
    call    .Lce_put_u32
    li      a0, '.'
    call    .Lce_putc
    li      t0, 1000
    divu    a0, s6, t0
    li      a1, 3
    call    .Lce_put_ndig
    li      a0, ','
    call    .Lce_putc
    lw      s6, (NODE_OFF_RADIO + RCFG_OFF_BW_HZ)(s0)
    li      t0, 1000
    divu    a0, s6, t0
    remu    s6, s6, t0
    call    .Lce_put_u32
    li      a0, '.'
    call    .Lce_putc
    li      t0, 100
    divu    a0, s6, t0
    addi    a0, a0, '0'
    call    .Lce_putc
    li      a0, ','
    call    .Lce_putc
    lbu     a0, (NODE_OFF_RADIO + RCFG_OFF_SF)(s0)
    call    .Lce_put_u32
    li      a0, ','
    call    .Lce_putc
    lbu     a0, (NODE_OFF_RADIO + RCFG_OFF_CR)(s0)
    call    .Lce_put_u32
    j       .Lce_ret

    /* 5. "set radio <freq_mhz>,<bw_khz>,<sf>,<cr>" */
.Lce_sradio:
    mv      a0, s1
    mv      a1, s2
    la      a2, .Lce_cmd_sradio
    call    .Lce_starts
    beqz    a0, .Lce_gfreq
    add     s6, s1, a0                  /* ptr */
    sub     s7, s2, a0                  /* rem */
    /* Locate 3 commas -> 4 non-empty fields */
    li      t0, 0
    li      t1, ','
    /* Field 0: freq_mhz */
.Lsr_c1:
    bgeu    t0, s7, .Lce_bad_param
    add     t2, s6, t0
    lbu     t2, 0(t2)
    beq     t2, t1, .Lsr_f0
    addi    t0, t0, 1
    j       .Lsr_c1
.Lsr_f0:
    sw      s6, 32(sp)                  /* f0_ptr */
    sw      t0, 36(sp)                  /* f0_len */
    addi    t0, t0, 1
    add     s6, s6, t0
    sub     s7, s7, t0
    /* Field 1: bw_khz */
    li      t0, 0
.Lsr_c2:
    bgeu    t0, s7, .Lce_bad_param
    add     t2, s6, t0
    lbu     t2, 0(t2)
    beq     t2, t1, .Lsr_f1
    addi    t0, t0, 1
    j       .Lsr_c2
.Lsr_f1:
    sw      s6, 40(sp)                  /* f1_ptr */
    sw      t0, 44(sp)                  /* f1_len */
    addi    t0, t0, 1
    add     s6, s6, t0
    sub     s7, s7, t0
    /* Field 2: sf */
    li      t0, 0
.Lsr_c3:
    bgeu    t0, s7, .Lce_bad_param
    add     t2, s6, t0
    lbu     t2, 0(t2)
    beq     t2, t1, .Lsr_f2
    addi    t0, t0, 1
    j       .Lsr_c3
.Lsr_f2:
    sw      s6, 48(sp)                  /* f2_ptr */
    sw      t0, 52(sp)                  /* f2_len */
    addi    t0, t0, 1
    add     s6, s6, t0
    sub     s7, s7, t0
    /* Field 3: cr (s6, s7) - must contain no comma */
    beqz    s7, .Lce_bad_param
    sw      s6, 56(sp)                  /* f3_ptr */
    sw      s7, 60(sp)                  /* f3_len */

    /* Parse all 4 fields: syntax errors first, then range checks */
    li      s9, 0                       /* range_err flag */
    lw      a0, 32(sp)
    lw      a1, 36(sp)
    li      a2, 1000000
    li      a3, 0
    call    .Lce_parse_scaled
    beqz    a1, .Lce_bad_param
    li      t0, 2
    bne     a1, t0, 1f
    li      s9, 1
1:  mv      s6, a0                      /* freq_hz */

    lw      a0, 40(sp)
    lw      a1, 44(sp)
    li      a2, 1000
    li      a3, 0
    call    .Lce_parse_scaled
    beqz    a1, .Lce_bad_param
    li      t0, 2
    bne     a1, t0, 2f
    li      s9, 1
2:  mv      s7, a0                      /* bw_hz */

    lw      a0, 48(sp)
    lw      a1, 52(sp)
    call    .Lce_parse_u32
    beqz    a1, .Lce_bad_param
    li      t0, 2
    bne     a1, t0, 3f
    li      s9, 1
3:  mv      s8, a0                      /* sf */

    lw      a0, 56(sp)
    lw      a1, 60(sp)
    call    .Lce_parse_u32
    beqz    a1, .Lce_bad_param
    li      t0, 2
    bne     a1, t0, 4f
    li      s9, 1
4:  bnez    s9, .Lce_out_range

    /* Range checks: freq 150e6..960e6, bw 7800..500000, sf 5..12, cr 5..8 */
    li      t0, 150000000
    bltu    s6, t0, .Lce_out_range
    li      t0, 960000000
    bgtu    s6, t0, .Lce_out_range
    li      t0, 7800
    bltu    s7, t0, .Lce_out_range
    li      t0, 500000
    bgtu    s7, t0, .Lce_out_range
    li      t0, 5
    bltu    s8, t0, .Lce_out_range
    li      t0, 12
    bgtu    s8, t0, .Lce_out_range
    li      t0, 5
    bltu    a0, t0, .Lce_out_range
    li      t0, 8
    bgtu    a0, t0, .Lce_out_range

    sw      s6, (NODE_OFF_RADIO + RCFG_OFF_FREQ_HZ)(s0)
    sw      s7, (NODE_OFF_RADIO + RCFG_OFF_BW_HZ)(s0)
    sb      s8, (NODE_OFF_RADIO + RCFG_OFF_SF)(s0)
    sb      a0, (NODE_OFF_RADIO + RCFG_OFF_CR)(s0)
    lhu     t0, NODE_OFF_FLAGS(s0)
    ori     t0, t0, NODE_FLAG_RADIO_DIRTY
    sh      t0, NODE_OFF_FLAGS(s0)
    j       .Lce_ret_ok

    /* 6. "get freq" -> "> <freq_mhz>.<3dig>" */
.Lce_gfreq:
    mv      a0, s1
    mv      a1, s2
    la      a2, .Lce_cmd_gfreq
    call    .Lce_eq
    beqz    a0, .Lce_sfreq
    la      a0, .Lce_gt
    call    .Lce_puts
    lw      s6, (NODE_OFF_RADIO + RCFG_OFF_FREQ_HZ)(s0)
    li      t0, 1000000
    divu    a0, s6, t0
    remu    s6, s6, t0
    call    .Lce_put_u32
    li      a0, '.'
    call    .Lce_putc
    li      t0, 1000
    divu    a0, s6, t0
    li      a1, 3
    call    .Lce_put_ndig
    j       .Lce_ret

    /* 7. "set freq <freq_mhz>" */
.Lce_sfreq:
    mv      a0, s1
    mv      a1, s2
    la      a2, .Lce_cmd_sfreq
    call    .Lce_starts
    beqz    a0, .Lce_gtx
    add     a1, s1, a0
    sub     a2, s2, a0
    mv      a0, a1
    mv      a1, a2
    li      a2, 1000000
    li      a3, 0
    call    .Lce_parse_scaled
    beqz    a1, .Lce_bad_param
    li      t0, 2
    beq     a1, t0, .Lce_out_range
    li      t0, 150000000
    bltu    a0, t0, .Lce_out_range
    li      t0, 960000000
    bgtu    a0, t0, .Lce_out_range
    sw      a0, (NODE_OFF_RADIO + RCFG_OFF_FREQ_HZ)(s0)
    lhu     t0, NODE_OFF_FLAGS(s0)
    ori     t0, t0, NODE_FLAG_RADIO_DIRTY
    sh      t0, NODE_OFF_FLAGS(s0)
    j       .Lce_ret_ok

    /* 8. "get tx" */
.Lce_gtx:
    mv      a0, s1
    mv      a1, s2
    la      a2, .Lce_cmd_gtx
    call    .Lce_eq
    beqz    a0, .Lce_stx
    la      a0, .Lce_gt
    call    .Lce_puts
    lb      a0, (NODE_OFF_RADIO + RCFG_OFF_TX_POWER)(s0)
    call    .Lce_put_i32
    j       .Lce_ret

    /* 9. "set tx <dbm>" */
.Lce_stx:
    mv      a0, s1
    mv      a1, s2
    la      a2, .Lce_cmd_stx
    call    .Lce_starts
    beqz    a0, .Lce_gaf
    add     a1, s1, a0
    sub     a2, s2, a0
    mv      a0, a1
    mv      a1, a2
    call    .Lce_parse_i32
    beqz    a1, .Lce_bad_param
    li      t0, 2
    beq     a1, t0, .Lce_out_range
    li      t0, -9
    blt     a0, t0, .Lce_out_range
    li      t0, 22
    bgt     a0, t0, .Lce_out_range
    sb      a0, (NODE_OFF_RADIO + RCFG_OFF_TX_POWER)(s0)
    lhu     t0, NODE_OFF_FLAGS(s0)
    ori     t0, t0, NODE_FLAG_RADIO_DIRTY
    sh      t0, NODE_OFF_FLAGS(s0)
    j       .Lce_ret_ok

    /* 10. "get af" */
.Lce_gaf:
    mv      a0, s1
    mv      a1, s2
    la      a2, .Lce_cmd_gaf
    call    .Lce_eq
    beqz    a0, .Lce_saf
    la      a0, .Lce_gt
    call    .Lce_puts
    li      a0, 1
    la      t0, g_rptr_af_set
    beqz    t0, 1f
    lw      t1, 0(t0)
    beqz    t1, 1f
    la      t0, g_rptr_af
    beqz    t0, 1f
    lw      a0, 0(t0)
1:  call    .Lce_put_u32
    j       .Lce_ret

    /* 11. "set af <0..99>" */
.Lce_saf:
    mv      a0, s1
    mv      a1, s2
    la      a2, .Lce_cmd_saf
    call    .Lce_starts
    beqz    a0, .Lce_gdc
    add     a1, s1, a0
    sub     a2, s2, a0
    mv      a0, a1
    mv      a1, a2
    call    .Lce_parse_u32
    beqz    a1, .Lce_bad_param
    li      t0, 2
    beq     a1, t0, .Lce_out_range
    li      t0, 99
    bgtu    a0, t0, .Lce_out_range
    la      t1, g_rptr_af
    beqz    t1, 1f
    sw      a0, 0(t1)
1:  la      t1, g_rptr_af_set
    beqz    t1, 2f
    li      t0, 1
    sw      t0, 0(t1)
2:  j       .Lce_ret_ok

    /* 12. "get dutycycle" */
.Lce_gdc:
    mv      a0, s1
    mv      a1, s2
    la      a2, .Lce_cmd_gdc
    call    .Lce_eq
    beqz    a0, .Lce_sdc
    la      a0, .Lce_gt
    call    .Lce_puts
    li      t2, 1
    la      t0, g_rptr_af_set
    beqz    t0, 1f
    lw      t1, 0(t0)
    beqz    t1, 1f
    la      t0, g_rptr_af
    beqz    t0, 1f
    lw      t2, 0(t0)
1:  addi    t2, t2, 1
    li      t3, 100
    divu    a0, t3, t2
    call    .Lce_put_u32
    li      a0, '%'
    call    .Lce_putc
    j       .Lce_ret

    /* 13. "set dutycycle <1..100>" */
.Lce_sdc:
    mv      a0, s1
    mv      a1, s2
    la      a2, .Lce_cmd_sdc
    call    .Lce_starts
    beqz    a0, .Lce_grep
    add     a1, s1, a0
    sub     a2, s2, a0
    mv      a0, a1
    mv      a1, a2
    call    .Lce_parse_u32
    li      t0, 1
    bne     a1, t0, .Lce_dc_err
    beqz    a0, .Lce_dc_err
    li      t1, 100
    bgtu    a0, t1, .Lce_dc_err
    divu    t2, t1, a0
    addi    t2, t2, -1
    la      t0, g_rptr_af
    beqz    t0, 1f
    sw      t2, 0(t0)
1:  la      t0, g_rptr_af_set
    beqz    t0, 2f
    li      t1, 1
    sw      t1, 0(t0)
2:  j       .Lce_ret_ok
.Lce_dc_err:
    la      a0, .Lce_err_dc
    call    .Lce_puts
    j       .Lce_ret

    /* 14. "get repeat" */
.Lce_grep:
    mv      a0, s1
    mv      a1, s2
    la      a2, .Lce_cmd_grep
    call    .Lce_eq
    beqz    a0, .Lce_srep
    lhu     t0, NODE_OFF_FLAGS(s0)
    andi    t0, t0, 1
    la      a0, .Lce_gt_on
    bnez    t0, 1f
    la      a0, .Lce_gt_off
1:  call    .Lce_puts
    j       .Lce_ret

    /* 15. "set repeat <on|off>" */
.Lce_srep:
    mv      a0, s1
    mv      a1, s2
    la      a2, .Lce_cmd_srep
    call    .Lce_starts
    beqz    a0, .Lce_glat
    add     s6, s1, a0
    sub     s7, s2, a0
    mv      a0, s6
    mv      a1, s7
    la      a2, .Lce_on
    call    .Lce_eq
    beqz    a0, 1f
    lhu     t0, NODE_OFF_FLAGS(s0)
    ori     t0, t0, 1
    sh      t0, NODE_OFF_FLAGS(s0)
    j       .Lce_ret_ok
1:  mv      a0, s6
    mv      a1, s7
    la      a2, .Lce_off
    call    .Lce_eq
    beqz    a0, .Lce_bad_param
    lhu     t0, NODE_OFF_FLAGS(s0)
    andi    t0, t0, ~1
    sh      t0, NODE_OFF_FLAGS(s0)
    j       .Lce_ret_ok

    /* 16. "get lat" / "get lon" */
.Lce_glat:
    mv      a0, s1
    mv      a1, s2
    la      a2, .Lce_cmd_glat
    call    .Lce_eq
    beqz    a0, .Lce_glon
    lw      s6, NODE_OFF_LAT(s0)
    j       .Lce_put_coord

.Lce_glon:
    mv      a0, s1
    mv      a1, s2
    la      a2, .Lce_cmd_glon
    call    .Lce_eq
    beqz    a0, .Lce_slat
    lw      s6, NODE_OFF_LON(s0)

.Lce_put_coord:
    la      a0, .Lce_gt
    call    .Lce_puts
    bgez    s6, 1f
    li      a0, '-'
    call    .Lce_putc
    neg     s6, s6
1:  li      t0, 1000000
    divu    a0, s6, t0
    remu    s6, s6, t0
    call    .Lce_put_u32
    li      a0, '.'
    call    .Lce_putc
    mv      a0, s6
    li      a1, 6
    call    .Lce_put_ndig
    j       .Lce_ret

    /* 17. "set lat <deg>" / "set lon <deg>" */
.Lce_slat:
    mv      a0, s1
    mv      a1, s2
    la      a2, .Lce_cmd_slat
    call    .Lce_starts
    beqz    a0, .Lce_slon
    add     a1, s1, a0
    sub     a2, s2, a0
    mv      a0, a1
    mv      a1, a2
    li      a2, 1000000
    li      a3, 1
    call    .Lce_parse_scaled
    beqz    a1, .Lce_bad_param
    li      t0, 2
    beq     a1, t0, .Lce_out_range
    li      t0, -90000000
    blt     a0, t0, .Lce_out_range
    li      t0, 90000000
    bgt     a0, t0, .Lce_out_range
    sw      a0, NODE_OFF_LAT(s0)
    j       .Lce_ret_ok

.Lce_slon:
    mv      a0, s1
    mv      a1, s2
    la      a2, .Lce_cmd_slon
    call    .Lce_starts
    beqz    a0, .Lce_gfmax
    add     a1, s1, a0
    sub     a2, s2, a0
    mv      a0, a1
    mv      a1, a2
    li      a2, 1000000
    li      a3, 1
    call    .Lce_parse_scaled
    beqz    a1, .Lce_bad_param
    li      t0, 2
    beq     a1, t0, .Lce_out_range
    li      t0, -180000000
    blt     a0, t0, .Lce_out_range
    li      t0, 180000000
    bgt     a0, t0, .Lce_out_range
    sw      a0, NODE_OFF_LON(s0)
    j       .Lce_ret_ok

    /* 18. "get flood.max" */
.Lce_gfmax:
    mv      a0, s1
    mv      a1, s2
    la      a2, .Lce_cmd_gfmax
    call    .Lce_eq
    beqz    a0, .Lce_sfmax
    la      a0, .Lce_gt
    call    .Lce_puts
    lbu     a0, NODE_OFF_MAX_HOPS(s0)
    call    .Lce_put_u32
    j       .Lce_ret

    /* 19. "set flood.max <1..64>" */
.Lce_sfmax:
    mv      a0, s1
    mv      a1, s2
    la      a2, .Lce_cmd_sfmax
    call    .Lce_starts
    beqz    a0, .Lce_advzh
    add     a1, s1, a0
    sub     a2, s2, a0
    mv      a0, a1
    mv      a1, a2
    call    .Lce_parse_u32
    beqz    a1, .Lce_bad_param
    li      t0, 2
    beq     a1, t0, .Lce_out_range
    beqz    a0, .Lce_out_range
    li      t0, 64
    bgtu    a0, t0, .Lce_out_range
    sb      a0, NODE_OFF_MAX_HOPS(s0)
    j       .Lce_ret_ok

    /* 20. "advert.zerohop" */
.Lce_advzh:
    mv      a0, s1
    mv      a1, s2
    la      a2, .Lce_cmd_advzh
    call    .Lce_eq
    beqz    a0, .Lce_clrst
    lhu     t0, NODE_OFF_FLAGS(s0)
    li      t1, (NODE_FLAG_ADVERT | NODE_FLAG_ADVERT_ZEROHOP)
    or      t0, t0, t1
    li      t1, ~NODE_FLAG_ADVERT_FLOOD
    and     t0, t0, t1
    sh      t0, NODE_OFF_FLAGS(s0)
    la      a0, .Lce_ok_zerohop
    call    .Lce_puts
    j       .Lce_ret

    /* 21. "clear stats" */
.Lce_clrst:
    mv      a0, s1
    mv      a1, s2
    la      a2, .Lce_cmd_clrst
    call    .Lce_eq
    beqz    a0, .Lce_pwroff
    sw      zero, NODE_OFF_RX_COUNT(s0)
    sw      zero, NODE_OFF_TX_COUNT(s0)
    sw      zero, NODE_OFF_FWD_COUNT(s0)
    sw      zero, NODE_OFF_DUP_COUNT(s0)
    sw      zero, NODE_OFF_ERR_COUNT(s0)
    j       .Lce_ret_ok

    /* 22. "poweroff" / "shutdown" */
.Lce_pwroff:
    mv      a0, s1
    mv      a1, s2
    la      a2, .Lce_cmd_pwroff
    call    .Lce_eq
    bnez    a0, .Lce_do_pwroff
    mv      a0, s1
    mv      a1, s2
    la      a2, .Lce_cmd_shutdn
    call    .Lce_eq
    beqz    a0, .Lce_reboot
.Lce_do_pwroff:
    lhu     t0, NODE_OFF_FLAGS(s0)
    li      t1, NODE_FLAG_POWEROFF
    or      t0, t0, t1
    sh      t0, NODE_OFF_FLAGS(s0)
    la      a0, .Lce_ok_pwroff
    call    .Lce_puts
    j       .Lce_ret

    /* 23. "reboot" */
.Lce_reboot:
    mv      a0, s1
    mv      a1, s2
    la      a2, .Lce_cmd_reboot
    call    .Lce_eq
    beqz    a0, .Lce_mcrs
    lhu     t0, NODE_OFF_FLAGS(s0)
    ori     t0, t0, NODE_FLAG_REBOOT
    sh      t0, NODE_OFF_FLAGS(s0)
    la      a0, .Lce_ok_reboot
    call    .Lce_puts
    j       .Lce_ret

    /* 24. "mcrs" */
.Lce_mcrs:
    mv      a0, s1
    mv      a1, s2
    la      a2, .Lce_cmd_mcrs
    call    .Lce_eq
    beqz    a0, .Lce_fw
    mv      a0, s0
    mv      a1, s3
    mv      a2, s5
    call    mc_cli_format_mcrs
    mv      s4, a0
    j       .Lce_ret

    /* 25. "fw" / "fw ..." */
.Lce_fw:
    mv      a0, s1
    mv      a1, s2
    la      a2, .Lce_cmd_fw
    call    .Lce_eq
    bnez    a0, .Lce_do_fw
    mv      a0, s1
    mv      a1, s2
    la      a2, .Lce_cmd_fw_sp
    call    .Lce_starts
    beqz    a0, .Lce_gled
.Lce_do_fw:
    la      a0, .Lce_fw_resp
    call    .Lce_puts
    j       .Lce_ret

    /* 26. "get led" */
.Lce_gled:
    mv      a0, s1
    mv      a1, s2
    la      a2, .Lce_cmd_gled
    call    .Lce_eq
    beqz    a0, .Lce_sled
    lhu     t0, NODE_OFF_FLAGS(s0)
    andi    t0, t0, NODE_FLAG_LED_OFF
    la      a0, .Lce_gt_on
    beqz    t0, 1f
    la      a0, .Lce_gt_off
1:  call    .Lce_puts
    j       .Lce_ret

    /* 27. "set led <on|off|1|0>" */
.Lce_sled:
    mv      a0, s1
    mv      a1, s2
    la      a2, .Lce_cmd_sled
    call    .Lce_starts
    beqz    a0, .Lce_sperm
    add     s6, s1, a0
    sub     s7, s2, a0
    mv      a0, s6
    mv      a1, s7
    la      a2, .Lce_on
    call    .Lce_eq
    bnez    a0, .Lce_led_on
    mv      a0, s6
    mv      a1, s7
    la      a2, .Lce_1
    call    .Lce_eq
    bnez    a0, .Lce_led_on
    mv      a0, s6
    mv      a1, s7
    la      a2, .Lce_off
    call    .Lce_eq
    bnez    a0, .Lce_led_off
    mv      a0, s6
    mv      a1, s7
    la      a2, .Lce_0
    call    .Lce_eq
    bnez    a0, .Lce_led_off
    la      a0, .Lce_err_led
    call    .Lce_puts
    j       .Lce_ret
.Lce_led_on:
    lhu     t0, NODE_OFF_FLAGS(s0)
    andi    t0, t0, ~NODE_FLAG_LED_OFF
    sh      t0, NODE_OFF_FLAGS(s0)
    la      t0, g_comp_led_en
    beqz    t0, .Lce_ret_ok
    li      t1, 1
    sb      t1, 0(t0)
    j       .Lce_ret_ok
.Lce_led_off:
    lhu     t0, NODE_OFF_FLAGS(s0)
    ori     t0, t0, NODE_FLAG_LED_OFF
    sh      t0, NODE_OFF_FLAGS(s0)
    la      t0, g_comp_led_en
    beqz    t0, .Lce_ret_ok
    sb      zero, 0(t0)
    j       .Lce_ret_ok

    /* 28. "setperm <pubkey_hex> <perm>" */
.Lce_sperm:
    mv      a0, s1
    mv      a1, s2
    la      a2, .Lce_cmd_sperm
    call    .Lce_starts
    beqz    a0, .Lce_gacl
    add     s6, s1, a0                  /* hex_ptr */
    sub     s7, s2, a0                  /* total_rem */
    /* Find space separating hex and perm */
    li      t0, 0
    li      t1, ' '
1:  bgeu    t0, s7, .Lce_bad_param
    add     t2, s6, t0
    lbu     t2, 0(t2)
    beq     t2, t1, 2f
    addi    t0, t0, 1
    j       1b
2:  beqz    t0, .Lce_bad_param
    mv      s8, t0                      /* hex_len */
    add     t2, s6, t0
    sub     t3, s7, t0
    /* Skip spaces before perm */
3:  beqz    t3, .Lce_bad_param
    lbu     t4, 0(t2)
    bne     t4, t1, 4f
    addi    t2, t2, 1
    addi    t3, t3, -1
    j       3b
4:  sw      t2, 32(sp)                  /* perm_ptr */
    sw      t3, 36(sp)                  /* perm_len */

    /* Validate hex_len: even, 2..64 */
    andi    t0, s8, 1
    bnez    t0, .Lce_bad_pubkey
    li      t0, 2
    bltu    s8, t0, .Lce_bad_pubkey
    li      t0, 64
    bgtu    s8, t0, .Lce_bad_pubkey

    /* Decode hex into sp[0..nbytes-1] */
    srli    s9, s8, 1                   /* nbytes (1..32) */
    li      s7, 0                       /* byte idx */
5:  bgeu    s7, s9, 6f
    slli    t0, s7, 1
    add     t1, s6, t0
    lbu     a0, 0(t1)
    call    .Lce_hex_nib
    bltz    a0, .Lce_bad_pubkey
    slli    t5, a0, 4
    slli    t0, s7, 1
    add     t1, s6, t0
    lbu     a0, 1(t1)
    call    .Lce_hex_nib
    bltz    a0, .Lce_bad_pubkey
    or      t5, t5, a0
    add     t2, sp, s7
    sb      t5, 0(t2)
    addi    s7, s7, 1
    j       5b

6:  /* Parse perm (0..255) */
    lw      a0, 32(sp)
    lw      a1, 36(sp)
    call    .Lce_parse_u32
    li      t0, 1
    bne     a1, t0, .Lce_inv_param
    li      t0, 255
    bgtu    a0, t0, .Lce_inv_param
    mv      s7, a0                      /* perm */

    /* If nbytes < 32, match prefix in g_rptr_admin_acl */
    li      t0, 32
    beq     s9, t0, .Lce_sp_upsert
    la      t0, g_rptr_admin_cnt
    beqz    t0, .Lce_bad_pubkey
    lw      t1, 0(t0)
    li      t2, 16
    bleu    t1, t2, 7f
    mv      t1, t2
7:  la      t2, g_rptr_admin_acl
    beqz    t2, .Lce_bad_pubkey
    li      t3, 0
8:  bgeu    t3, t1, .Lce_bad_pubkey
    li      t4, 0
9:  bgeu    t4, s9, 10f
    add     t5, t2, t4
    lbu     t5, 0(t5)
    add     t6, sp, t4
    lbu     t6, 0(t6)
    bne     t5, t6, 11f
    addi    t4, t4, 1
    j       9b
10: /* Prefix matched ACL entry t2 -> copy full 32B pubkey into sp[0..31] */
    li      t4, 0
    li      t5, 32
12: add     t6, t2, t4
    lbu     t6, 0(t6)
    add     a4, sp, t4
    sb      t6, 0(a4)
    addi    t4, t4, 1
    bltu    t4, t5, 12b
    j       .Lce_sp_upsert
11: addi    t2, t2, 40
    addi    t3, t3, 1
    j       8b

.Lce_sp_upsert:
    la      t0, mc_repeater_acl_upsert
    beqz    t0, .Lce_inv_param
    mv      a0, sp
    mv      a1, s7
    li      a2, 0
    jalr    ra, t0, 0
    beqz    a0, .Lce_inv_param
    j       .Lce_ret_ok

    /* 29. "get acl" */
.Lce_gacl:
    mv      a0, s1
    mv      a1, s2
    la      a2, .Lce_cmd_gacl
    call    .Lce_eq
    beqz    a0, .Lce_sbridge
    la      t0, g_rptr_admin_cnt
    beqz    t0, .Lce_gacl_empty
    lw      s6, 0(t0)
    li      t0, 16
    bleu    s6, t0, 1f
    mv      s6, t0
1:  la      s7, g_rptr_admin_acl
    beqz    s7, .Lce_gacl_empty
    li      s8, 0                       /* i */
    li      s9, 0                       /* found */
2:  bgeu    s8, s6, 3f
    lbu     t0, 32(s7)
    beqz    t0, 4f
    li      s9, 1
    addi    a0, s7, 32
    li      a1, 1
    call    .Lce_put_hex
    li      a0, ' '
    call    .Lce_putc
    mv      a0, s7
    li      a1, 32
    call    .Lce_put_hex
    li      a0, '\n'
    call    .Lce_putc
4:  addi    s7, s7, 40
    addi    s8, s8, 1
    j       2b
3:  bnez    s9, .Lce_ret
.Lce_gacl_empty:
    la      a0, .Lce_acl_empty
    call    .Lce_puts
    j       .Lce_ret

    /* 30. "set bridge.enabled <on|off|1|0>" — mutual exclusion with powersaving */
.Lce_sbridge:
    mv      a0, s1
    mv      a1, s2
    la      a2, .Lce_cmd_sbridge
    call    .Lce_starts
    beqz    a0, .Lce_powersave
    add     s6, s1, a0
    sub     s7, s2, a0
    mv      a0, s6
    mv      a1, s7
    la      a2, .Lce_on
    call    .Lce_eq
    bnez    a0, .Lce_br_on
    mv      a0, s6
    mv      a1, s7
    la      a2, .Lce_1
    call    .Lce_eq
    bnez    a0, .Lce_br_on
    mv      a0, s6
    mv      a1, s7
    la      a2, .Lce_off
    call    .Lce_eq
    bnez    a0, .Lce_br_off
    mv      a0, s6
    mv      a1, s7
    la      a2, .Lce_0
    call    .Lce_eq
    bnez    a0, .Lce_br_off
    j       .Lce_bad_param
.Lce_br_on:
    lhu     t0, NODE_OFF_FLAGS(s0)
    andi    t0, t0, ~NODE_FLAG_POWERSAVING
    sh      t0, NODE_OFF_FLAGS(s0)
    la      t0, g_ps_state
    beqz    t0, .Lce_ret_ok
    li      t1, 1
    sb      t1, PS_OFF_BRIDGE_ACTIVE(t0)
    j       .Lce_ret_ok
.Lce_br_off:
    la      t0, g_ps_state
    beqz    t0, .Lce_ret_ok
    sb      zero, PS_OFF_BRIDGE_ACTIVE(t0)
    j       .Lce_ret_ok

    /* 31. Power saving CLI ("powersaving", "powersaving on|off|stats") */
.Lce_powersave:
    la      t0, mc_powersave_cli
    beqz    t0, .Lce_unhandled
    mv      a0, s0
    mv      a1, s1
    mv      a2, s2
    mv      a3, s3
    mv      a4, s5
    jalr    ra, t0, 0
    beqz    a0, .Lce_unhandled
    mv      s4, a0
    j       .Lce_ret

.Lce_ret_ok:
    la      a0, .Lce_ok
    call    .Lce_puts
    j       .Lce_ret
.Lce_bad_param:
    la      a0, .Lce_err_param
    call    .Lce_puts
    j       .Lce_ret
.Lce_out_range:
    la      a0, .Lce_err_range
    call    .Lce_puts
    j       .Lce_ret
.Lce_bad_pubkey:
    la      a0, .Lce_err_pubkey
    call    .Lce_puts
    j       .Lce_ret
.Lce_inv_param:
    la      a0, .Lce_err_inv
    call    .Lce_puts
    j       .Lce_ret
.Lce_unhandled:
    li      s4, 0
.Lce_ret:
    mv      a0, s4
    lw      s9, 68(sp)
    lw      s8, 72(sp)
    lw      s7, 76(sp)
    lw      s6, 80(sp)
    lw      s5, 84(sp)
    lw      s4, 88(sp)
    lw      s3, 92(sp)
    lw      s2, 96(sp)
    lw      s1, 100(sp)
    lw      s0, 104(sp)
    lw      ra, 108(sp)
    addi    sp, sp, 112
    ret
.size mc_cli_ext, .-mc_cli_ext

/* ============================================================================
 * u32 mc_cli_format_mcrs(NodeState *node, u8 *resp, u32 cap) -> u32 len
 *   Queries mc_mcrs_handle_cmd(SUB_INFO) and formats:
 *     "> MCRS v<ver> (<prod_ver> local, <board>/<role>, caps 0x<hex>)"
 * ============================================================================ */
.section .text.mc_cli_format_mcrs, "ax", @progbits
.balign 4
.globl mc_cli_format_mcrs
.type mc_cli_format_mcrs, @function
mc_cli_format_mcrs:
    addi    sp, sp, -96
    sw      ra, 92(sp)
    sw      s0, 88(sp)
    sw      s3, 84(sp)
    sw      s4, 80(sp)
    sw      s5, 76(sp)
    sw      s6, 72(sp)
    sw      s7, 68(sp)

    mv      s0, a0                      /* node */
    mv      s3, a1                      /* resp */
    li      s4, 0                       /* pos */
    mv      s5, a2                      /* cap */

    la      t0, mc_mcrs_handle_cmd
    beqz    t0, .Lcfm_fallback
    li      t1, MCRS_OPCODE
    sb      t1, 0(sp)
    li      t1, MCRS_SUB_INFO
    sb      t1, 1(sp)
    mv      a0, s0
    mv      a1, sp
    li      a2, 2
    addi    a3, sp, 8
    li      a4, 56
    jalr    ra, t0, 0
    li      t0, 15
    bltu    a0, t0, .Lcfm_fallback
    lbu     t0, 8(sp)
    li      t1, MCRS_OPCODE
    bne     t0, t1, .Lcfm_fallback
    lbu     t0, 9(sp)
    li      t1, MCRS_SUB_INFO
    bne     t0, t1, .Lcfm_fallback

    /* "> MCRS v<ver> (" */
    la      a0, .Lce_mcrs_pfx
    call    .Lce_puts
    lbu     a0, 10(sp)
    call    .Lce_put_u32
    la      a0, .Lce_mcrs_mid1
    call    .Lce_puts

    /* product_version */
    lbu     s6, 21(sp)
    li      t0, 31
    bleu    s6, t0, 1f
    mv      s6, t0
1:  li      s7, 0
2:  bgeu    s7, s6, 3f
    addi    t0, sp, 22
    add     t0, t0, s7
    lbu     a0, 0(t0)
    call    .Lce_putc
    addi    s7, s7, 1
    j       2b

3:  /* " local, <board>/<role>, caps 0x<hex>)" */
    la      a0, .Lce_mcrs_mid2
    call    .Lce_puts
    lbu     t0, 11(sp)
    li      t1, 10
    bleu    t0, t1, 4f
    li      t0, 0
4:  slli    t0, t0, 2
    la      t1, .Lce_mcrs_brd_tbl
    add     t1, t1, t0
    lw      a0, 0(t1)
    call    .Lce_puts
    li      a0, '/'
    call    .Lce_putc
    lbu     t0, 12(sp)
    li      t1, MCRS_ROLE_COMPANION
    la      a0, .Lce_role_rptr
    bne     t0, t1, 5f
    la      a0, .Lce_role_comp
5:  call    .Lce_puts

    la      a0, .Lce_mcrs_mid3
    call    .Lce_puts

    /* Read caps u32 LE at sp+17..20 */
    lbu     s6, 17(sp)
    lbu     t0, 18(sp)
    slli    t0, t0, 8
    or      s6, s6, t0
    lbu     t0, 19(sp)
    slli    t0, t0, 16
    or      s6, s6, t0
    lbu     t0, 20(sp)
    slli    t0, t0, 24
    or      s6, s6, t0

    /* Print lowercase hex without leading zeros */
    li      s7, 28
    li      t4, 0                       /* started */
6:  srl     t0, s6, s7
    andi    t0, t0, 0x0F
    bnez    t4, 7f
    bnez    t0, 7f
    bnez    s7, 8f
7:  li      t4, 1
    la      t1, .Lce_hex_lo
    add     t1, t1, t0
    lbu     a0, 0(t1)
    sw      t4, 4(sp)
    call    .Lce_putc
    lw      t4, 4(sp)
8:  beqz    s7, 9f
    addi    s7, s7, -4
    j       6b
9:  li      a0, ')'
    call    .Lce_putc
    j       .Lcfm_ret

.Lcfm_fallback:
    la      a0, .Lce_mcrs_resp
    call    .Lce_puts
.Lcfm_ret:
    mv      a0, s4
    lw      s7, 68(sp)
    lw      s6, 72(sp)
    lw      s5, 76(sp)
    lw      s4, 80(sp)
    lw      s3, 84(sp)
    lw      s0, 88(sp)
    lw      ra, 92(sp)
    addi    sp, sp, 96
    ret
.size mc_cli_format_mcrs, .-mc_cli_format_mcrs
