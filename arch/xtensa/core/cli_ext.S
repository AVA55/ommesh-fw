/* ============================================================================
 * MeshCore Pure Xtensa LX7 Assembly — Extended CLI Command Pack (mc_cli_ext)
 * Windowed ABI (entry/call8/retw.n), dc232b + ESP32-S3 compatible.
 * ZERO muluh / mulsh / quou / remu instructions! Uses xt_udiv32 + mull only.
 * ============================================================================ */

#undef BOARD_HELTEC_V4
#undef BOARD_HELTEC_V3
#undef BOARD_HELTEC_PAPER
#undef BOARD_T3S3
#include "meshcore_consts.inc"

    .weak g_rptr_af
    .weak g_rptr_af_set
    .weak g_rptr_admin_cnt
    .weak g_rptr_admin_acl
    .weak mc_repeater_acl_upsert
    .weak g_comp_led_en
    .weak mc_mcrs_handle_cmd
    .weak mc_powersave_cli

    .section .rodata
    .align 4

/* Board names (1..10 + fallback) */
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

    .align 4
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

    .align 4
.Lce_mcrs_brd_tbl:
    .word .Lce_brd_def              /* 0 */
    .word .Lce_brd_7                /* 1 = heltec-v4 */
    .word .Lce_brd_8                /* 2 = heltec-v3 */
    .word .Lce_brd_6                /* 3 = xiao-c6 */
    .word .Lce_brd_2                /* 4 = t-echo */
    .word .Lce_brd_1                /* 5 = promicro */
    .word .Lce_brd_9                /* 6 = heltec-paper */
    .word .Lce_brd_3                /* 7 = t114 */
    .word .Lce_brd_10               /* 8 = t3s3 */
    .word .Lce_brd_4                /* 9 = t096 */
    .word .Lce_brd_5                /* 10 = mesh-pocket */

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
.Lce_cmd_adv0:      .asciz "advert.zerohop"
.Lce_cmd_clrstat:   .asciz "clear stats"
.Lce_cmd_pwroff:    .asciz "poweroff"
.Lce_cmd_shutdn:    .asciz "shutdown"
.Lce_cmd_reboot:    .asciz "reboot"
.Lce_cmd_mcrs:      .asciz "mcrs"
.Lce_cmd_fw:        .asciz "fw"
.Lce_cmd_gled:      .asciz "get led"
.Lce_cmd_sled:      .asciz "set led "
.Lce_cmd_setperm:   .asciz "setperm "
.Lce_cmd_gacl:      .asciz "get acl"

/* Common reply strings */
.Lce_gt:            .asciz "> "
.Lce_ok:            .asciz "OK"
.Lce_on:            .asciz "on"
.Lce_off:           .asciz "off"
.Lce_1:             .asciz "1"
.Lce_0:             .asciz "0"
.Lce_gt_on:         .asciz "> on"
.Lce_gt_off:        .asciz "> off"
.Lce_err_bad:       .asciz "Err - bad params"
.Lce_err_rng:       .asciz "Err - out of range"
.Lce_err_dc:        .asciz "ERROR: dutycycle must be 1-100"
.Lce_err_led:       .asciz "Error: on or off"
.Lce_err_pub:       .asciz "Err - bad pubkey"
.Lce_err_inv:       .asciz "Err - invalid params"
.Lce_adv0_ok:       .asciz "OK - zerohop advert sent"
.Lce_pwr_ok:        .asciz "OK - powering off"
.Lce_reb_ok:        .asciz "OK - rebooting"
.Lce_mcrs_resp:     .asciz "> MCRS v3 (ommesh-fw 1)"
.Lce_mcrs_pfx:      .asciz "> MCRS v"
.Lce_mcrs_lp:       .asciz " ("
.Lce_mcrs_loc:      .asciz " local, "
.Lce_mcrs_caps:     .asciz ", caps 0x"
.Lce_role_comp:     .asciz "companion"
.Lce_role_rptr:     .asciz "repeater"
.Lce_hex_lo:        .ascii "0123456789abcdef"
.Lce_fw_resp:       .asciz "> ommesh-fw 1 (no pending update)"
.Lce_acl_empty:     .asciz "ACL: empty"
.Lce_hex_up:        .ascii "0123456789ABCDEF"

    .section .text.mc_cli_ext, "ax", @progbits

/* ============================================================================
 * Internal String, Formatting & Parsing Helpers
 * ============================================================================ */

/* u32 ce_puts(resp=a2, cap=a3, pos=a4, cstr=a5) -> new_pos */
    .align 4
    .type ce_puts, @function
ce_puts:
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
    .size ce_puts, .-ce_puts

/* u32 ce_putc(resp=a2, cap=a3, pos=a4, ch=a5) -> new_pos */
    .align 4
    .type ce_putc, @function
ce_putc:
    entry   sp, 16
    bgeu    a4, a3, 1f
    add     a8, a2, a4
    s8i     a5, a8, 0
    addi    a4, a4, 1
1:  mov     a2, a4
    retw.n
    .size ce_putc, .-ce_putc

/* u32 ce_put_u32(resp=a2, cap=a3, pos=a4, val=a5) -> new_pos */
    .align 4
    .type ce_put_u32, @function
ce_put_u32:
    entry   sp, 48
    movi    a6, 0
    bnez    a5, 1f
    movi    a8, '0'
    s8i     a8, sp, 0
    movi    a6, 1
    j       2f
1:  beqz    a5, 2f
    mov     a10, a5
    movi    a11, 10
    call8   xt_udiv32
    addi    a11, a11, '0'
    add     a8, sp, a6
    s8i     a11, a8, 0
    addi    a6, a6, 1
    mov     a5, a10
    j       1b
2:  beqz    a6, 3f
    addi    a6, a6, -1
    bgeu    a4, a3, 3f
    add     a8, sp, a6
    l8ui    a9, a8, 0
    add     a8, a2, a4
    s8i     a9, a8, 0
    addi    a4, a4, 1
    j       2b
3:  mov     a2, a4
    retw.n
    .size ce_put_u32, .-ce_put_u32

/* u32 ce_put_i32(resp=a2, cap=a3, pos=a4, val=a5) -> new_pos */
    .align 4
    .type ce_put_i32, @function
ce_put_i32:
    entry   sp, 32
    bgez    a5, 1f
    mov     a10, a2
    mov     a11, a3
    mov     a12, a4
    movi    a13, '-'
    call8   ce_putc
    mov     a4, a10
    neg     a5, a5
1:  mov     a10, a2
    mov     a11, a3
    mov     a12, a4
    mov     a13, a5
    call8   ce_put_u32
    mov     a2, a10
    retw.n
    .size ce_put_i32, .-ce_put_i32

/* u32 ce_put_pad3(resp=a2, cap=a3, pos=a4, val=a5) -> new_pos (000..999) */
    .align 4
    .type ce_put_pad3, @function
ce_put_pad3:
    entry   sp, 32
    mov     a10, a5
    movi    a11, 100
    call8   xt_udiv32
    mov     a6, a11
    addi    a13, a10, '0'
    mov     a10, a2
    mov     a11, a3
    mov     a12, a4
    call8   ce_putc
    mov     a4, a10

    mov     a10, a6
    movi    a11, 10
    call8   xt_udiv32
    mov     a6, a11
    addi    a13, a10, '0'
    mov     a10, a2
    mov     a11, a3
    mov     a12, a4
    call8   ce_putc
    mov     a4, a10

    addi    a13, a6, '0'
    mov     a10, a2
    mov     a11, a3
    mov     a12, a4
    call8   ce_putc
    mov     a2, a10
    retw.n
    .size ce_put_pad3, .-ce_put_pad3

/* u32 ce_put_hex_up(resp=a2, cap=a3, pos=a4, src=a5, len=a6) -> new_pos */
    .align 4
    .type ce_put_hex_up, @function
ce_put_hex_up:
    entry   sp, 16
    movi    a7, .Lce_hex_up
1:  beqz    a6, 2f
    l8ui    a8, a5, 0
    extui   a9, a8, 4, 4
    add     a9, a7, a9
    l8ui    a10, a9, 0
    bgeu    a4, a3, 2f
    add     a11, a2, a4
    s8i     a10, a11, 0
    addi    a4, a4, 1

    extui   a9, a8, 0, 4
    add     a9, a7, a9
    l8ui    a10, a9, 0
    bgeu    a4, a3, 2f
    add     a11, a2, a4
    s8i     a10, a11, 0
    addi    a4, a4, 1

    addi    a5, a5, 1
    addi    a6, a6, -1
    j       1b
2:  mov     a2, a4
    retw.n
    .size ce_put_hex_up, .-ce_put_hex_up

/* u32 ce_eq(s=a2, len=a3, lit=a4) -> 1/0 */
    .align 4
    .type ce_eq, @function
ce_eq:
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
    .size ce_eq, .-ce_eq

/* u32 ce_starts(s=a2, len=a3, lit=a4) -> prefix_len or 0 */
    .align 4
    .type ce_starts, @function
ce_starts:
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
    .size ce_starts, .-ce_starts

/* u32 ce_parse_i32(s=a2, len=a3, out=a4) -> 0=bad_syntax, 1=ok, 2=overflow */
    .align 4
    .type ce_parse_i32, @function
ce_parse_i32:
    entry   sp, 16
    beqz    a3, .Lpi_bad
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
2:  bgeu    a6, a3, .Lpi_bad
    movi    a7, 0                   /* acc */
    movi    a11, 0                  /* ovf */
    movi    a12, 10
    movi    a13, 200000000
3:  bgeu    a6, a3, 4f
    add     a8, a2, a6
    l8ui    a8, a8, 0
    addi    a8, a8, -'0'
    bgeu    a8, a12, .Lpi_bad
    bnez    a11, 31f
    bltu    a13, a7, 30f
    mull    a7, a7, a12
    add     a7, a7, a8
    j       31f
30: movi    a11, 1
31: addi    a6, a6, 1
    j       3b
4:  bnez    a11, .Lpi_ovf
    beqz    a5, 5f
    neg     a7, a7
5:  s32i    a7, a4, 0
    movi    a2, 1
    retw.n
.Lpi_ovf:
    movi    a2, 2
    retw.n
.Lpi_bad:
    movi    a2, 0
    retw.n
    .size ce_parse_i32, .-ce_parse_i32

/* u32 ce_parse_udec_scaled(s=a2, len=a3, scale_mult=a4, max_int=a5, out=a6)
 *   Returns 0=syntax_err, 1=ok (*out set), 2=overflow (out of range).
 *   Stack frame (48B): [0]=saw_digit, [4]=ovf, [8]=weight, [12]=acc */
    .align 4
    .type ce_parse_udec_scaled, @function
ce_parse_udec_scaled:
    entry   sp, 48
    beqz    a3, .Lpds_bad
    movi    a8, 0
    s32i    a8, sp, 0               /* saw_digit */
    s32i    a8, sp, 4               /* ovf */
    movi    a7, 0                   /* i */
    movi    a9, 0                   /* int_acc */
    movi    a11, 10
.Lpds_int:
    bgeu    a7, a3, .Lpds_no_dot
    add     a8, a2, a7
    l8ui    a8, a8, 0
    movi    a10, '.'
    beq     a8, a10, .Lpds_dot
    addi    a8, a8, -'0'
    bgeu    a8, a11, .Lpds_bad
    movi    a10, 1
    s32i    a10, sp, 0
    l32i    a10, sp, 4
    bnez    a10, 1f
    bltu    a5, a9, 2f
    mull    a9, a9, a11
    add     a9, a9, a8
    bltu    a5, a9, 2f
    j       1f
2:  movi    a10, 1
    s32i    a10, sp, 4
1:  addi    a7, a7, 1
    j       .Lpds_int

.Lpds_no_dot:
    l32i    a8, sp, 0
    beqz    a8, .Lpds_bad
    l32i    a8, sp, 4
    bnez    a8, .Lpds_ovf
    mull    a9, a9, a4
    s32i    a9, a6, 0
    movi    a2, 1
    retw.n

.Lpds_dot:
    addi    a7, a7, 1
    mull    a9, a9, a4
    s32i    a9, sp, 12              /* acc */
    mov     a10, a4
    movi    a11, 10
    call8   xt_udiv32
    s32i    a10, sp, 8              /* weight = scale_mult / 10 */
.Lpds_frac:
    bgeu    a7, a3, .Lpds_fend
    add     a8, a2, a7
    l8ui    a8, a8, 0
    addi    a8, a8, -'0'
    movi    a11, 10
    bgeu    a8, a11, .Lpds_bad
    movi    a10, 1
    s32i    a10, sp, 0
    l32i    a10, sp, 4
    bnez    a10, 3f
    l32i    a9, sp, 8               /* weight */
    beqz    a9, 3f
    mull    a10, a8, a9
    l32i    a12, sp, 12
    add     a12, a12, a10
    s32i    a12, sp, 12
    mov     a10, a9
    movi    a11, 10
    call8   xt_udiv32
    s32i    a10, sp, 8
3:  addi    a7, a7, 1
    j       .Lpds_frac

.Lpds_fend:
    l32i    a8, sp, 0
    beqz    a8, .Lpds_bad
    l32i    a8, sp, 4
    bnez    a8, .Lpds_ovf
    l32i    a9, sp, 12
    s32i    a9, a6, 0
    movi    a2, 1
    retw.n
.Lpds_ovf:
    movi    a2, 2
    retw.n
.Lpds_bad:
    movi    a2, 0
    retw.n
    .size ce_parse_udec_scaled, .-ce_parse_udec_scaled

/* i32 ce_hex_nib(ch=a2) -> 0..15 or -1 */
    .align 4
    .type ce_hex_nib, @function
ce_hex_nib:
    entry   sp, 16
    addi    a8, a2, -'0'
    movi    a9, 10
    bltu    a8, a9, 1f
    addi    a8, a2, -'A'
    movi    a9, 6
    bltu    a8, a9, 2f
    addi    a8, a2, -'a'
    bltu    a8, a9, 2f
    movi    a2, -1
    retw.n
2:  addi    a8, a8, 10
1:  mov     a2, a8
    retw.n
    .size ce_hex_nib, .-ce_hex_nib

/* u32 ce_put_deg6(resp=a2, cap=a3, pos=a4, udeg=a5) -> new_pos
 *   Formats signed microdegrees as "[-]<int>.<6digits>". */
    .align 4
    .type ce_put_deg6, @function
ce_put_deg6:
    entry   sp, 48
    bgez    a5, 1f
    mov     a10, a2
    mov     a11, a3
    mov     a12, a4
    movi    a13, '-'
    call8   ce_putc
    mov     a4, a10
    neg     a5, a5
1:  mov     a10, a5
    movi    a11, 1000000
    call8   xt_udiv32               /* a10 = deg, a11 = frac (0..999999) */
    s32i    a11, sp, 0
    mov     a13, a10
    mov     a10, a2
    mov     a11, a3
    mov     a12, a4
    call8   ce_put_u32
    mov     a12, a10
    mov     a10, a2
    mov     a11, a3
    movi    a13, '.'
    call8   ce_putc
    mov     a4, a10

    l32i    a10, sp, 0
    movi    a11, 1000
    call8   xt_udiv32               /* a10 = hi3, a11 = lo3 */
    s32i    a11, sp, 0
    mov     a13, a10
    mov     a10, a2
    mov     a11, a3
    mov     a12, a4
    call8   ce_put_pad3
    mov     a12, a10
    mov     a10, a2
    mov     a11, a3
    l32i    a13, sp, 0
    call8   ce_put_pad3
    mov     a2, a10
    retw.n
    .size ce_put_deg6, .-ce_put_deg6


/* ============================================================================
 * u32 mc_cli_ext(NodeState *node, const u8 *cmd, u32 cmd_len,
 *                u8 *resp, u32 resp_cap)
 *   Register map: a2=node, a3=cmd, a4=cmd_len, a5=resp, a6=resp_cap, a7=scratch
 *   Stack frame (128B):
 *     sp+0..31   pub32 / hex prefix buffer
 *     sp+32..63  parsed values / field temps
 *     sp+64..95  saved pointers & counters
 *     sp+96..127 window spill save area
 * ============================================================================ */
    .align 4
    .global mc_cli_ext
    .type mc_cli_ext, @function
mc_cli_ext:
    entry   sp, 128
    beqz    a2, .Lce_ret0
    beqz    a3, .Lce_ret0
    beqz    a5, .Lce_ret0

    /* Trim trailing whitespace */
.Lce_rtrim:
    beqz    a4, .Lce_ret0
    addi    a8, a4, -1
    add     a9, a3, a8
    l8ui    a10, a9, 0
    movi    a11, ' ';  beq a10, a11, 1f
    movi    a11, '\r'; beq a10, a11, 1f
    movi    a11, '\n'; beq a10, a11, 1f
    movi    a11, '\t'; bne a10, a11, .Lce_ltrim
1:  mov     a4, a8
    j       .Lce_rtrim

    /* Trim leading whitespace */
.Lce_ltrim:
    beqz    a4, .Lce_ret0
    l8ui    a10, a3, 0
    movi    a11, ' ';  beq a10, a11, 1f
    movi    a11, '\t'; bne a10, a11, .Lce_1_board
1:  addi    a3, a3, 1
    addi    a4, a4, -1
    j       .Lce_ltrim

    /* 1. "board" */
.Lce_1_board:
    mov     a10, a3
    mov     a11, a4
    movi    a12, .Lce_cmd_board
    call8   ce_eq
    beqz    a10, .Lce_2_gname
    l8ui    a8, a2, NODE_OFF_BOARD_ID
    movi    a9, 10
    bgeu    a9, a8, 1f
    movi    a8, 0
1:  slli    a8, a8, 2
    movi    a9, .Lce_brd_tbl
    add     a9, a9, a8
    l32i    a13, a9, 0
    j       .Lce_ret_cstr

    /* 2. "get name" */
.Lce_2_gname:
    mov     a10, a3
    mov     a11, a4
    movi    a12, .Lce_cmd_gname
    call8   ce_eq
    beqz    a10, .Lce_3_sname
    mov     a10, a5
    mov     a11, a6
    movi    a12, 0
    movi    a13, .Lce_gt
    call8   ce_puts
    mov     a12, a10
    mov     a10, a5
    mov     a11, a6
    addi    a13, a2, NODE_OFF_NAME
    call8   ce_puts
    mov     a2, a10
    retw.n

    /* 3. "set name <name>" */
.Lce_3_sname:
    mov     a10, a3
    mov     a11, a4
    movi    a12, .Lce_cmd_sname
    call8   ce_starts
    beqz    a10, .Lce_4_gradio
    add     a8, a3, a10
    sub     a9, a4, a10
    movi    a11, 31
    bgeu    a11, a9, 1f
    mov     a9, a11
1:  addi    a12, a2, NODE_OFF_NAME
    movi    a13, 0
2:  bgeu    a13, a9, 3f
    add     a14, a8, a13
    l8ui    a14, a14, 0
    add     a15, a12, a13
    s8i     a14, a15, 0
    addi    a13, a13, 1
    j       2b
3:  add     a15, a12, a13
    movi    a14, 0
    s8i     a14, a15, 0
    j       .Lce_ret_ok

    /* 4. "get radio" -> "> <freq_mhz>.<3dig>,<bw_khz>.<1dig>,<sf>,<cr>" */
.Lce_4_gradio:
    mov     a10, a3
    mov     a11, a4
    movi    a12, .Lce_cmd_gradio
    call8   ce_eq
    beqz    a10, .Lce_5_sradio
    mov     a10, a5
    mov     a11, a6
    movi    a12, 0
    movi    a13, .Lce_gt
    call8   ce_puts
    mov     a7, a10

    l32i    a10, a2, NODE_OFF_RADIO + RCFG_OFF_FREQ_HZ
    movi    a11, 1000
    call8   xt_udiv32
    movi    a11, 1000
    call8   xt_udiv32               /* a10=MHz, a11=kHz */
    s32i    a11, sp, 32
    mov     a13, a10
    mov     a10, a5
    mov     a11, a6
    mov     a12, a7
    call8   ce_put_u32
    mov     a12, a10
    mov     a10, a5
    mov     a11, a6
    movi    a13, '.'
    call8   ce_putc
    mov     a12, a10
    mov     a10, a5
    mov     a11, a6
    l32i    a13, sp, 32
    call8   ce_put_pad3
    mov     a12, a10
    mov     a10, a5
    mov     a11, a6
    movi    a13, ','
    call8   ce_putc
    mov     a7, a10

    l32i    a10, a2, NODE_OFF_RADIO + RCFG_OFF_BW_HZ
    movi    a11, 1000
    call8   xt_udiv32               /* a10=bw_khz, a11=rem_hz */
    s32i    a11, sp, 32
    mov     a13, a10
    mov     a10, a5
    mov     a11, a6
    mov     a12, a7
    call8   ce_put_u32
    mov     a12, a10
    mov     a10, a5
    mov     a11, a6
    movi    a13, '.'
    call8   ce_putc
    mov     a7, a10
    l32i    a10, sp, 32
    movi    a11, 100
    call8   xt_udiv32               /* a10=tenths */
    addi    a13, a10, '0'
    mov     a10, a5
    mov     a11, a6
    mov     a12, a7
    call8   ce_putc
    mov     a12, a10
    mov     a10, a5
    mov     a11, a6
    movi    a13, ','
    call8   ce_putc
    mov     a12, a10

    mov     a10, a5
    mov     a11, a6
    l8ui    a13, a2, NODE_OFF_RADIO + RCFG_OFF_SF
    call8   ce_put_u32
    mov     a12, a10
    mov     a10, a5
    mov     a11, a6
    movi    a13, ','
    call8   ce_putc
    mov     a12, a10

    mov     a10, a5
    mov     a11, a6
    l8ui    a13, a2, NODE_OFF_RADIO + RCFG_OFF_CR
    call8   ce_put_u32
    mov     a2, a10
    retw.n

    /* 5. "set radio <freq_mhz>,<bw_khz>,<sf>,<cr>" */
.Lce_5_sradio:
    mov     a10, a3
    mov     a11, a4
    movi    a12, .Lce_cmd_sradio
    call8   ce_starts
    beqz    a10, .Lce_6_gfreq

    /* Split 4 comma-separated fields into sp+64..95 (ptr, len pairs) */
    add     a8, a3, a10             /* p */
    sub     a9, a4, a10             /* rem */
    movi    a7, 0                   /* field index 0..3 */
.Lsr_split:
    movi    a10, 0                  /* flen */
1:  bgeu    a10, a9, 2f
    add     a11, a8, a10
    l8ui    a11, a11, 0
    movi    a12, ','
    beq     a11, a12, 2f
    addi    a10, a10, 1
    j       1b
2:  slli    a11, a7, 3              /* field_idx * 8 */
    addi    a12, sp, 64
    add     a12, a12, a11
    s32i    a8, a12, 0              /* field_ptr */
    s32i    a10, a12, 4             /* field_len */
    movi    a13, 3
    beq     a7, a13, .Lsr_chk_end
    bgeu    a10, a9, .Lce_ret_bad   /* missing comma */
    add     a8, a8, a10
    addi    a8, a8, 1               /* skip ',' */
    sub     a9, a9, a10
    addi    a9, a9, -1
    addi    a7, a7, 1
    j       .Lsr_split
.Lsr_chk_end:
    bne     a10, a9, .Lce_ret_bad   /* extra comma in 4th field */

    /* Parse all 4 fields: syntax errors -> "Err - bad params"; track range/ovf */
    movi    a7, 0                   /* out_of_range flag */

    /* Field 0: freq_mhz -> freq_hz (scale 1_000_000) */
    l32i    a10, sp, 64
    l32i    a11, sp, 68
    movi    a12, 1000000
    movi    a13, 4000
    addi    a14, sp, 32
    call8   ce_parse_udec_scaled
    beqz    a10, .Lce_ret_bad
    movi    a8, 2
    bne     a10, a8, 1f
    movi    a7, 1
1:  /* Field 1: bw_khz -> bw_hz (scale 1_000) */
    l32i    a10, sp, 72
    l32i    a11, sp, 76
    movi    a12, 1000
    movi    a13, 4000000
    addi    a14, sp, 36
    call8   ce_parse_udec_scaled
    beqz    a10, .Lce_ret_bad
    movi    a8, 2
    bne     a10, a8, 2f
    movi    a7, 1
2:  /* Field 2: sf */
    l32i    a10, sp, 80
    l32i    a11, sp, 84
    addi    a12, sp, 40
    call8   ce_parse_i32
    beqz    a10, .Lce_ret_bad
    movi    a8, 2
    bne     a10, a8, 3f
    movi    a7, 1
3:  /* Field 3: cr */
    l32i    a10, sp, 88
    l32i    a11, sp, 92
    addi    a12, sp, 44
    call8   ce_parse_i32
    beqz    a10, .Lce_ret_bad
    movi    a8, 2
    bne     a10, a8, 4f
    movi    a7, 1
4:  bnez    a7, .Lce_ret_rng

    /* Range checks */
    l32i    a8, sp, 32              /* freq_hz */
    movi    a9, 150000000
    bltu    a8, a9, .Lce_ret_rng
    movi    a9, 960000000
    bltu    a9, a8, .Lce_ret_rng

    l32i    a9, sp, 36              /* bw_hz */
    movi    a10, 7800
    bltu    a9, a10, .Lce_ret_rng
    movi    a10, 500000
    bltu    a10, a9, .Lce_ret_rng

    l32i    a10, sp, 40             /* sf */
    movi    a11, 5
    blt     a10, a11, .Lce_ret_rng
    movi    a11, 12
    blt     a11, a10, .Lce_ret_rng

    l32i    a11, sp, 44             /* cr */
    movi    a12, 5
    blt     a11, a12, .Lce_ret_rng
    movi    a12, 8
    blt     a12, a11, .Lce_ret_rng

    s32i    a8,  a2, NODE_OFF_RADIO + RCFG_OFF_FREQ_HZ
    s32i    a9,  a2, NODE_OFF_RADIO + RCFG_OFF_BW_HZ
    s8i     a10, a2, NODE_OFF_RADIO + RCFG_OFF_SF
    s8i     a11, a2, NODE_OFF_RADIO + RCFG_OFF_CR
    l16ui   a8,  a2, NODE_OFF_FLAGS
    movi    a9, NODE_FLAG_RADIO_DIRTY
    or      a8, a8, a9
    s16i    a8,  a2, NODE_OFF_FLAGS
    j       .Lce_ret_ok

    /* 6. "get freq" -> "> <freq_mhz>.<3dig>" */
.Lce_6_gfreq:
    mov     a10, a3
    mov     a11, a4
    movi    a12, .Lce_cmd_gfreq
    call8   ce_eq
    beqz    a10, .Lce_7_sfreq
    mov     a10, a5
    mov     a11, a6
    movi    a12, 0
    movi    a13, .Lce_gt
    call8   ce_puts
    mov     a7, a10
    l32i    a10, a2, NODE_OFF_RADIO + RCFG_OFF_FREQ_HZ
    movi    a11, 1000
    call8   xt_udiv32
    movi    a11, 1000
    call8   xt_udiv32
    s32i    a11, sp, 32
    mov     a13, a10
    mov     a10, a5
    mov     a11, a6
    mov     a12, a7
    call8   ce_put_u32
    mov     a12, a10
    mov     a10, a5
    mov     a11, a6
    movi    a13, '.'
    call8   ce_putc
    mov     a12, a10
    mov     a10, a5
    mov     a11, a6
    l32i    a13, sp, 32
    call8   ce_put_pad3
    mov     a2, a10
    retw.n

    /* 7. "set freq <freq_mhz>" */
.Lce_7_sfreq:
    mov     a10, a3
    mov     a11, a4
    movi    a12, .Lce_cmd_sfreq
    call8   ce_starts
    beqz    a10, .Lce_8_gtx
    add     a8, a3, a10
    sub     a9, a4, a10
    mov     a10, a8
    mov     a11, a9
    movi    a12, 1000000
    movi    a13, 4000
    addi    a14, sp, 32
    call8   ce_parse_udec_scaled
    movi    a8, 1
    bne     a10, a8, .Lce_ret_rng
    l32i    a8, sp, 32
    movi    a9, 150000000
    bltu    a8, a9, .Lce_ret_rng
    movi    a9, 960000000
    bltu    a9, a8, .Lce_ret_rng
    s32i    a8, a2, NODE_OFF_RADIO + RCFG_OFF_FREQ_HZ
    l16ui   a8, a2, NODE_OFF_FLAGS
    movi    a9, NODE_FLAG_RADIO_DIRTY
    or      a8, a8, a9
    s16i    a8, a2, NODE_OFF_FLAGS
    j       .Lce_ret_ok

    /* 8. "get tx" -> "> <signed tx_power>" */
.Lce_8_gtx:
    mov     a10, a3
    mov     a11, a4
    movi    a12, .Lce_cmd_gtx
    call8   ce_eq
    beqz    a10, .Lce_9_stx
    mov     a10, a5
    mov     a11, a6
    movi    a12, 0
    movi    a13, .Lce_gt
    call8   ce_puts
    mov     a12, a10
    l8ui    a13, a2, NODE_OFF_RADIO + RCFG_OFF_TX_POWER
    slli    a13, a13, 24
    srai    a13, a13, 24
    mov     a10, a5
    mov     a11, a6
    call8   ce_put_i32
    mov     a2, a10
    retw.n

    /* 9. "set tx <dbm>" */
.Lce_9_stx:
    mov     a10, a3
    mov     a11, a4
    movi    a12, .Lce_cmd_stx
    call8   ce_starts
    beqz    a10, .Lce_10_gaf
    add     a8, a3, a10
    sub     a9, a4, a10
    mov     a10, a8
    mov     a11, a9
    addi    a12, sp, 32
    call8   ce_parse_i32
    movi    a8, 1
    bne     a10, a8, .Lce_ret_rng
    l32i    a8, sp, 32
    movi    a9, -9
    blt     a8, a9, .Lce_ret_rng
    movi    a9, 22
    blt     a9, a8, .Lce_ret_rng
    s8i     a8, a2, NODE_OFF_RADIO + RCFG_OFF_TX_POWER
    l16ui   a8, a2, NODE_OFF_FLAGS
    movi    a9, NODE_FLAG_RADIO_DIRTY
    or      a8, a8, a9
    s16i    a8, a2, NODE_OFF_FLAGS
    j       .Lce_ret_ok

    /* 10. "get af" */
.Lce_10_gaf:
    mov     a10, a3
    mov     a11, a4
    movi    a12, .Lce_cmd_gaf
    call8   ce_eq
    beqz    a10, .Lce_11_saf
    mov     a10, a5
    mov     a11, a6
    movi    a12, 0
    movi    a13, .Lce_gt
    call8   ce_puts
    mov     a12, a10
    movi    a13, 1
    movi    a8, g_rptr_af_set
    beqz    a8, 1f
    l32i    a8, a8, 0
    beqz    a8, 1f
    movi    a8, g_rptr_af
    beqz    a8, 1f
    l32i    a13, a8, 0
1:  mov     a10, a5
    mov     a11, a6
    call8   ce_put_u32
    mov     a2, a10
    retw.n

    /* 11. "set af <0..99>" */
.Lce_11_saf:
    mov     a10, a3
    mov     a11, a4
    movi    a12, .Lce_cmd_saf
    call8   ce_starts
    beqz    a10, .Lce_12_gdc
    add     a8, a3, a10
    sub     a9, a4, a10
    mov     a10, a8
    mov     a11, a9
    addi    a12, sp, 32
    call8   ce_parse_i32
    movi    a8, 1
    bne     a10, a8, .Lce_ret_rng
    l32i    a8, sp, 32
    bltz    a8, .Lce_ret_rng
    movi    a9, 99
    blt     a9, a8, .Lce_ret_rng
    movi    a9, g_rptr_af
    beqz    a9, 1f
    s32i    a8, a9, 0
1:  movi    a9, g_rptr_af_set
    beqz    a9, 2f
    movi    a10, 1
    s32i    a10, a9, 0
2:  j       .Lce_ret_ok

    /* 12. "get dutycycle" -> "> <dc>%" */
.Lce_12_gdc:
    mov     a10, a3
    mov     a11, a4
    movi    a12, .Lce_cmd_gdc
    call8   ce_eq
    beqz    a10, .Lce_13_sdc
    mov     a10, a5
    mov     a11, a6
    movi    a12, 0
    movi    a13, .Lce_gt
    call8   ce_puts
    mov     a7, a10
    movi    a11, 1
    movi    a8, g_rptr_af_set
    beqz    a8, 1f
    l32i    a8, a8, 0
    beqz    a8, 1f
    movi    a8, g_rptr_af
    beqz    a8, 1f
    l32i    a11, a8, 0
1:  addi    a11, a11, 1
    movi    a10, 100
    call8   xt_udiv32
    mov     a13, a10
    mov     a10, a5
    mov     a11, a6
    mov     a12, a7
    call8   ce_put_u32
    mov     a12, a10
    mov     a10, a5
    mov     a11, a6
    movi    a13, '%'
    call8   ce_putc
    mov     a2, a10
    retw.n

    /* 13. "set dutycycle <1..100>" */
.Lce_13_sdc:
    mov     a10, a3
    mov     a11, a4
    movi    a12, .Lce_cmd_sdc
    call8   ce_starts
    beqz    a10, .Lce_14_grep
    add     a8, a3, a10
    sub     a9, a4, a10
    mov     a10, a8
    mov     a11, a9
    addi    a12, sp, 32
    call8   ce_parse_i32
    movi    a8, 1
    bne     a10, a8, .Lce_dc_err
    l32i    a11, sp, 32
    movi    a8, 1
    blt     a11, a8, .Lce_dc_err
    movi    a8, 100
    blt     a8, a11, .Lce_dc_err
    movi    a10, 100
    call8   xt_udiv32
    addi    a10, a10, -1
    movi    a8, g_rptr_af
    beqz    a8, 1f
    s32i    a10, a8, 0
1:  movi    a8, g_rptr_af_set
    beqz    a8, 2f
    movi    a9, 1
    s32i    a9, a8, 0
2:  j       .Lce_ret_ok
.Lce_dc_err:
    movi    a13, .Lce_err_dc
    j       .Lce_ret_cstr

    /* 14. "get repeat" */
.Lce_14_grep:
    mov     a10, a3
    mov     a11, a4
    movi    a12, .Lce_cmd_grep
    call8   ce_eq
    beqz    a10, .Lce_15_srep
    l16ui   a8, a2, NODE_OFF_FLAGS
    extui   a8, a8, 0, 1
    movi    a13, .Lce_gt_on
    bnez    a8, .Lce_ret_cstr
    movi    a13, .Lce_gt_off
    j       .Lce_ret_cstr

    /* 15. "set repeat <on|off>" */
.Lce_15_srep:
    mov     a10, a3
    mov     a11, a4
    movi    a12, .Lce_cmd_srep
    call8   ce_starts
    beqz    a10, .Lce_16_glat
    add     a7, a3, a10
    sub     a8, a4, a10
    s32i    a7, sp, 64
    s32i    a8, sp, 68
    mov     a10, a7
    mov     a11, a8
    movi    a12, .Lce_on
    call8   ce_eq
    beqz    a10, 1f
    l16ui   a8, a2, NODE_OFF_FLAGS
    movi    a9, 1
    or      a8, a8, a9
    s16i    a8, a2, NODE_OFF_FLAGS
    j       .Lce_ret_ok
1:  l32i    a10, sp, 64
    l32i    a11, sp, 68
    movi    a12, .Lce_off
    call8   ce_eq
    beqz    a10, .Lce_ret_bad
    l16ui   a8, a2, NODE_OFF_FLAGS
    movi    a9, ~1
    and     a8, a8, a9
    s16i    a8, a2, NODE_OFF_FLAGS
    j       .Lce_ret_ok

    /* 16a. "get lat" */
.Lce_16_glat:
    mov     a10, a3
    mov     a11, a4
    movi    a12, .Lce_cmd_glat
    call8   ce_eq
    beqz    a10, .Lce_16_glon
    mov     a10, a5
    mov     a11, a6
    movi    a12, 0
    movi    a13, .Lce_gt
    call8   ce_puts
    mov     a12, a10
    mov     a10, a5
    mov     a11, a6
    l32i    a13, a2, NODE_OFF_LAT
    call8   ce_put_deg6
    mov     a2, a10
    retw.n

    /* 16b. "get lon" */
.Lce_16_glon:
    mov     a10, a3
    mov     a11, a4
    movi    a12, .Lce_cmd_glon
    call8   ce_eq
    beqz    a10, .Lce_17_slat
    mov     a10, a5
    mov     a11, a6
    movi    a12, 0
    movi    a13, .Lce_gt
    call8   ce_puts
    mov     a12, a10
    mov     a10, a5
    mov     a11, a6
    l32i    a13, a2, NODE_OFF_LON
    call8   ce_put_deg6
    mov     a2, a10
    retw.n

    /* 17a. "set lat <deg>" (-90..+90) */
.Lce_17_slat:
    mov     a10, a3
    mov     a11, a4
    movi    a12, .Lce_cmd_slat
    call8   ce_starts
    beqz    a10, .Lce_17_slon
    movi    a7, 0                   /* is_lon = 0 */
    j       .Lce_set_coord

    /* 17b. "set lon <deg>" (-180..+180) */
.Lce_17_slon:
    mov     a10, a3
    mov     a11, a4
    movi    a12, .Lce_cmd_slon
    call8   ce_starts
    beqz    a10, .Lce_18_gfmax
    movi    a7, 1                   /* is_lon = 1 */

.Lce_set_coord:
    add     a8, a3, a10
    sub     a9, a4, a10
    beqz    a9, .Lce_ret_rng
    movi    a11, 0                  /* neg */
    l8ui    a12, a8, 0
    movi    a13, '-'
    bne     a12, a13, 1f
    movi    a11, 1
    addi    a8, a8, 1
    addi    a9, a9, -1
    j       2f
1:  movi    a13, '+'
    bne     a12, a13, 2f
    addi    a8, a8, 1
    addi    a9, a9, -1
2:  s32i    a11, sp, 64             /* save neg */
    mov     a10, a8
    mov     a11, a9
    movi    a12, 1000000
    movi    a13, 200
    addi    a14, sp, 32
    call8   ce_parse_udec_scaled
    movi    a8, 1
    bne     a10, a8, .Lce_ret_rng
    l32i    a8, sp, 32              /* abs udeg */
    movi    a9, 90000000
    beqz    a7, 3f
    movi    a9, 180000000
3:  bltu    a9, a8, .Lce_ret_rng
    l32i    a10, sp, 64             /* neg */
    beqz    a10, 4f
    neg     a8, a8
4:  bnez    a7, 5f
    s32i    a8, a2, NODE_OFF_LAT
    j       .Lce_ret_ok
5:  s32i    a8, a2, NODE_OFF_LON
    j       .Lce_ret_ok

    /* 18. "get flood.max" */
.Lce_18_gfmax:
    mov     a10, a3
    mov     a11, a4
    movi    a12, .Lce_cmd_gfmax
    call8   ce_eq
    beqz    a10, .Lce_19_sfmax
    mov     a10, a5
    mov     a11, a6
    movi    a12, 0
    movi    a13, .Lce_gt
    call8   ce_puts
    mov     a12, a10
    mov     a10, a5
    mov     a11, a6
    l8ui    a13, a2, NODE_OFF_MAX_HOPS
    call8   ce_put_u32
    mov     a2, a10
    retw.n

    /* 19. "set flood.max <1..64>" */
.Lce_19_sfmax:
    mov     a10, a3
    mov     a11, a4
    movi    a12, .Lce_cmd_sfmax
    call8   ce_starts
    beqz    a10, .Lce_20_adv0
    add     a8, a3, a10
    sub     a9, a4, a10
    mov     a10, a8
    mov     a11, a9
    addi    a12, sp, 32
    call8   ce_parse_i32
    movi    a8, 1
    bne     a10, a8, .Lce_ret_rng
    l32i    a8, sp, 32
    movi    a9, 1
    blt     a8, a9, .Lce_ret_rng
    movi    a9, 64
    blt     a9, a8, .Lce_ret_rng
    s8i     a8, a2, NODE_OFF_MAX_HOPS
    j       .Lce_ret_ok

    /* 20. "advert.zerohop" */
.Lce_20_adv0:
    mov     a10, a3
    mov     a11, a4
    movi    a12, .Lce_cmd_adv0
    call8   ce_eq
    beqz    a10, .Lce_21_clrstat
    l16ui   a8, a2, NODE_OFF_FLAGS
    movi    a9, (NODE_FLAG_ADVERT | NODE_FLAG_ADVERT_ZEROHOP)
    or      a8, a8, a9
    movi    a9, ~NODE_FLAG_ADVERT_FLOOD
    and     a8, a8, a9
    s16i    a8, a2, NODE_OFF_FLAGS
    movi    a13, .Lce_adv0_ok
    j       .Lce_ret_cstr

    /* 21. "clear stats" */
.Lce_21_clrstat:
    mov     a10, a3
    mov     a11, a4
    movi    a12, .Lce_cmd_clrstat
    call8   ce_eq
    beqz    a10, .Lce_22_pwroff
    movi    a8, 0
    s32i    a8, a2, NODE_OFF_RX_COUNT
    s32i    a8, a2, NODE_OFF_TX_COUNT
    s32i    a8, a2, NODE_OFF_FWD_COUNT
    s32i    a8, a2, NODE_OFF_DUP_COUNT
    s32i    a8, a2, NODE_OFF_ERR_COUNT
    j       .Lce_ret_ok

    /* 22. "poweroff" / "shutdown" */
.Lce_22_pwroff:
    mov     a10, a3
    mov     a11, a4
    movi    a12, .Lce_cmd_pwroff
    call8   ce_eq
    bnez    a10, .Lce_do_pwroff
    mov     a10, a3
    mov     a11, a4
    movi    a12, .Lce_cmd_shutdn
    call8   ce_eq
    beqz    a10, .Lce_23_reboot
.Lce_do_pwroff:
    l16ui   a8, a2, NODE_OFF_FLAGS
    movi    a9, NODE_FLAG_POWEROFF
    or      a8, a8, a9
    s16i    a8, a2, NODE_OFF_FLAGS
    movi    a13, .Lce_pwr_ok
    j       .Lce_ret_cstr

    /* 23. "reboot" */
.Lce_23_reboot:
    mov     a10, a3
    mov     a11, a4
    movi    a12, .Lce_cmd_reboot
    call8   ce_eq
    beqz    a10, .Lce_24_mcrs
    l16ui   a8, a2, NODE_OFF_FLAGS
    movi    a9, NODE_FLAG_REBOOT
    or      a8, a8, a9
    s16i    a8, a2, NODE_OFF_FLAGS
    movi    a13, .Lce_reb_ok
    j       .Lce_ret_cstr

    /* 24. "mcrs" — format real board name, role & caps from mc_mcrs_handle_cmd(SUB_INFO) */
.Lce_24_mcrs:
    mov     a10, a3
    mov     a11, a4
    movi    a12, .Lce_cmd_mcrs
    call8   ce_eq
    beqz    a10, .Lce_25_fw
    movi    a8, mc_mcrs_handle_cmd
    beqz    a8, .Lce_mcrs_fb
    movi    a9, MCRS_OPCODE
    s8i     a9, sp, 60
    movi    a9, MCRS_SUB_INFO
    s8i     a9, sp, 61
    mov     a10, a2
    addi    a11, sp, 60
    movi    a12, 2
    mov     a13, sp
    movi    a14, 48
    callx8  a8
    movi    a9, 15
    bltu    a10, a9, .Lce_mcrs_fb

    mov     a10, a5
    mov     a11, a6
    movi    a12, 0
    movi    a13, .Lce_mcrs_pfx
    call8   ce_puts
    mov     a12, a10
    mov     a10, a5
    mov     a11, a6
    l8ui    a13, sp, 2              /* ver */
    call8   ce_put_u32
    mov     a12, a10
    mov     a10, a5
    mov     a11, a6
    movi    a13, .Lce_mcrs_lp
    call8   ce_puts
    mov     a7, a10

    /* Copy product_version (vlen at sp+13, chars at sp+14..) */
    l8ui    a8, sp, 13
    movi    a9, 31
    bgeu    a9, a8, 1f
    mov     a8, a9
1:  s32i    a8, sp, 64              /* vlen */
    movi    a8, 0
    s32i    a8, sp, 68              /* i */
2:  l32i    a8, sp, 68
    l32i    a9, sp, 64
    bgeu    a8, a9, 3f
    addi    a10, sp, 14
    add     a10, a10, a8
    l8ui    a13, a10, 0
    mov     a10, a5
    mov     a11, a6
    mov     a12, a7
    call8   ce_putc
    mov     a7, a10
    l32i    a8, sp, 68
    addi    a8, a8, 1
    s32i    a8, sp, 68
    j       2b
3:  mov     a10, a5
    mov     a11, a6
    mov     a12, a7
    movi    a13, .Lce_mcrs_loc
    call8   ce_puts
    mov     a12, a10
    l8ui    a8, sp, 3               /* wire board_id */
    movi    a9, 10
    bgeu    a9, a8, 4f
    movi    a8, 0
4:  slli    a8, a8, 2
    movi    a9, .Lce_mcrs_brd_tbl
    add     a9, a9, a8
    l32i    a13, a9, 0
    mov     a10, a5
    mov     a11, a6
    call8   ce_puts
    mov     a12, a10
    mov     a10, a5
    mov     a11, a6
    movi    a13, '/'
    call8   ce_putc
    mov     a12, a10
    l8ui    a8, sp, 4               /* wire role */
    movi    a9, MCRS_ROLE_COMPANION
    movi    a13, .Lce_role_comp
    beq     a8, a9, 5f
    movi    a13, .Lce_role_rptr
5:  mov     a10, a5
    mov     a11, a6
    call8   ce_puts
    mov     a12, a10
    mov     a10, a5
    mov     a11, a6
    movi    a13, .Lce_mcrs_caps
    call8   ce_puts
    mov     a7, a10

    /* Format u32 LE caps at sp+9..12 as lowercase hex (no leading zeros) */
    l8ui    a8, sp, 9
    l8ui    a9, sp, 10
    slli    a9, a9, 8
    or      a8, a8, a9
    l8ui    a9, sp, 11
    slli    a9, a9, 16
    or      a8, a8, a9
    l8ui    a9, sp, 12
    slli    a9, a9, 24
    or      a8, a8, a9
    s32i    a8, sp, 64              /* caps */
    movi    a8, 28
    s32i    a8, sp, 68              /* shift */
    movi    a8, 0
    s32i    a8, sp, 72              /* started */
6:  l32i    a8, sp, 64
    l32i    a9, sp, 68
    ssr     a9
    srl     a10, a8
    extui   a10, a10, 0, 4
    bnez    a10, 7f
    l32i    a11, sp, 72
    bnez    a11, 7f
    beqz    a9, 7f
    j       8f
7:  movi    a11, 1
    s32i    a11, sp, 72
    movi    a11, .Lce_hex_lo
    add     a11, a11, a10
    l8ui    a13, a11, 0
    mov     a10, a5
    mov     a11, a6
    mov     a12, a7
    call8   ce_putc
    mov     a7, a10
8:  l32i    a9, sp, 68
    beqz    a9, 9f
    addi    a9, a9, -4
    s32i    a9, sp, 68
    j       6b
9:  mov     a10, a5
    mov     a11, a6
    mov     a12, a7
    movi    a13, ')'
    call8   ce_putc
    mov     a2, a10
    retw.n

.Lce_mcrs_fb:
    movi    a13, .Lce_mcrs_resp
    j       .Lce_ret_cstr

    /* 25. "fw" */
.Lce_25_fw:
    mov     a10, a3
    mov     a11, a4
    movi    a12, .Lce_cmd_fw
    call8   ce_eq
    beqz    a10, .Lce_26_gled
    movi    a13, .Lce_fw_resp
    j       .Lce_ret_cstr

    /* 26. "get led" */
.Lce_26_gled:
    mov     a10, a3
    mov     a11, a4
    movi    a12, .Lce_cmd_gled
    call8   ce_eq
    beqz    a10, .Lce_27_sled
    l16ui   a8, a2, NODE_OFF_FLAGS
    movi    a9, NODE_FLAG_LED_OFF
    and     a8, a8, a9
    movi    a13, .Lce_gt_on
    beqz    a8, .Lce_ret_cstr
    movi    a13, .Lce_gt_off
    j       .Lce_ret_cstr

    /* 27. "set led <on|off|1|0>" */
.Lce_27_sled:
    mov     a10, a3
    mov     a11, a4
    movi    a12, .Lce_cmd_sled
    call8   ce_starts
    beqz    a10, .Lce_28_setperm
    add     a8, a3, a10
    sub     a9, a4, a10
    s32i    a8, sp, 64
    s32i    a9, sp, 68

    mov     a10, a8
    mov     a11, a9
    movi    a12, .Lce_on
    call8   ce_eq
    bnez    a10, .Lce_led_on
    l32i    a10, sp, 64
    l32i    a11, sp, 68
    movi    a12, .Lce_1
    call8   ce_eq
    bnez    a10, .Lce_led_on

    l32i    a10, sp, 64
    l32i    a11, sp, 68
    movi    a12, .Lce_off
    call8   ce_eq
    bnez    a10, .Lce_led_off
    l32i    a10, sp, 64
    l32i    a11, sp, 68
    movi    a12, .Lce_0
    call8   ce_eq
    bnez    a10, .Lce_led_off

    movi    a13, .Lce_err_led
    j       .Lce_ret_cstr

.Lce_led_on:
    l16ui   a8, a2, NODE_OFF_FLAGS
    movi    a9, ~NODE_FLAG_LED_OFF
    and     a8, a8, a9
    s16i    a8, a2, NODE_OFF_FLAGS
    movi    a8, g_comp_led_en
    beqz    a8, .Lce_ret_ok
    movi    a9, 1
    s8i     a9, a8, 0
    j       .Lce_ret_ok

.Lce_led_off:
    l16ui   a8, a2, NODE_OFF_FLAGS
    movi    a9, NODE_FLAG_LED_OFF
    or      a8, a8, a9
    s16i    a8, a2, NODE_OFF_FLAGS
    movi    a8, g_comp_led_en
    beqz    a8, .Lce_ret_ok
    movi    a9, 0
    s8i     a9, a8, 0
    j       .Lce_ret_ok

    /* 28. "setperm <pubkey_hex> <perm>" */
.Lce_28_setperm:
    mov     a10, a3
    mov     a11, a4
    movi    a12, .Lce_cmd_setperm
    call8   ce_starts
    beqz    a10, .Lce_29_gacl

    add     a8, a3, a10             /* arg ptr */
    sub     a9, a4, a10             /* arg len */
    /* Find space separating pubkey_hex and perm */
    movi    a10, 0
1:  bgeu    a10, a9, .Lce_ret_bad
    add     a11, a8, a10
    l8ui    a11, a11, 0
    movi    a12, ' '
    beq     a11, a12, 2f
    addi    a10, a10, 1
    j       1b
2:  beqz    a10, .Lce_ret_bad
    s32i    a8, sp, 64              /* hex_ptr */
    s32i    a10, sp, 68             /* hex_len */
    /* Skip spaces before perm */
3:  bgeu    a10, a9, .Lce_ret_bad
    add     a11, a8, a10
    l8ui    a11, a11, 0
    movi    a12, ' '
    bne     a11, a12, 4f
    addi    a10, a10, 1
    j       3b
4:  add     a11, a8, a10
    sub     a12, a9, a10
    beqz    a12, .Lce_ret_bad
    s32i    a11, sp, 72             /* perm_ptr */
    s32i    a12, sp, 76             /* perm_len */

    /* Validate hex_len: even, 2..64 */
    l32i    a9, sp, 68
    extui   a10, a9, 0, 1
    bnez    a10, .Lce_ret_pub
    movi    a10, 2
    bltu    a9, a10, .Lce_ret_pub
    movi    a10, 64
    bltu    a10, a9, .Lce_ret_pub
    srli    a7, a9, 1               /* pfx_bytes = hex_len / 2 */

    /* Decode hex into sp+0..sp+pfx_bytes-1 */
    movi    a8, 0
    s32i    a8, sp, 80              /* byte idx */
.Lsp_hex_lp:
    l32i    a8, sp, 80
    bgeu    a8, a7, .Lsp_hex_done
    l32i    a9, sp, 64
    slli    a10, a8, 1
    add     a9, a9, a10
    l8ui    a10, a9, 0
    call8   ce_hex_nib
    bltz    a10, .Lce_ret_pub
    slli    a10, a10, 4
    s32i    a10, sp, 84             /* hi nibble */
    l32i    a8, sp, 80
    l32i    a9, sp, 64
    slli    a10, a8, 1
    add     a9, a9, a10
    l8ui    a10, a9, 1
    call8   ce_hex_nib
    bltz    a10, .Lce_ret_pub
    l32i    a11, sp, 84
    or      a10, a10, a11
    l32i    a8, sp, 80
    add     a9, sp, a8
    s8i     a10, a9, 0
    addi    a8, a8, 1
    s32i    a8, sp, 80
    j       .Lsp_hex_lp

.Lsp_hex_done:
    /* If pfx_bytes < 32, look up full 32B pubkey in g_rptr_admin_acl */
    movi    a8, 32
    beq     a7, a8, .Lsp_parse_perm
    movi    a8, g_rptr_admin_cnt
    beqz    a8, .Lce_ret_pub
    movi    a9, g_rptr_admin_acl
    beqz    a9, .Lce_ret_pub
    l32i    a8, a8, 0
    movi    a10, 16
    bgeu    a10, a8, 1f
    mov     a8, a10
1:  movi    a10, 0                  /* slot idx */
.Lsp_acl_lp:
    bgeu    a10, a8, .Lce_ret_pub
    movi    a11, 0                  /* byte j */
2:  bgeu    a11, a7, .Lsp_acl_hit
    add     a12, a9, a11
    l8ui    a12, a12, 0
    add     a13, sp, a11
    l8ui    a13, a13, 0
    bne     a12, a13, 3f
    addi    a11, a11, 1
    j       2b
3:  addi    a9, a9, 40
    addi    a10, a10, 1
    j       .Lsp_acl_lp

.Lsp_acl_hit:
    /* Copy full 32B pubkey from a9 into sp+0..31 */
    movi    a11, 0
    movi    a12, 32
4:  add     a13, a9, a11
    l8ui    a13, a13, 0
    add     a14, sp, a11
    s8i     a13, a14, 0
    addi    a11, a11, 1
    bltu    a11, a12, 4b

.Lsp_parse_perm:
    l32i    a10, sp, 72
    l32i    a11, sp, 76
    addi    a12, sp, 32
    call8   ce_parse_i32
    movi    a8, 1
    bne     a10, a8, .Lce_ret_inv
    l32i    a8, sp, 32
    bltz    a8, .Lce_ret_inv
    movi    a9, 255
    blt     a9, a8, .Lce_ret_inv
    movi    a9, mc_repeater_acl_upsert
    beqz    a9, .Lce_ret_inv
    mov     a10, sp                 /* pub32 */
    mov     a11, a8                 /* perm */
    movi    a12, 0                  /* last_ts = 0 */
    callx8  a9
    beqz    a10, .Lce_ret_inv
    j       .Lce_ret_ok

    /* 29. "get acl" */
.Lce_29_gacl:
    mov     a10, a3
    mov     a11, a4
    movi    a12, .Lce_cmd_gacl
    call8   ce_eq
    beqz    a10, .Lce_30_powersave

    movi    a8, g_rptr_admin_cnt
    beqz    a8, .Lce_acl_none
    movi    a9, g_rptr_admin_acl
    beqz    a9, .Lce_acl_none
    l32i    a8, a8, 0
    movi    a10, 16
    bgeu    a10, a8, 1f
    mov     a8, a10
1:  s32i    a8, sp, 64              /* cnt */
    s32i    a9, sp, 68              /* slot ptr */
    movi    a10, 0
    s32i    a10, sp, 72             /* idx */
    movi    a7, 0                   /* pos = 0 */

.Lga_loop:
    l32i    a8, sp, 72
    l32i    a9, sp, 64
    bgeu    a8, a9, .Lga_done
    l32i    a9, sp, 68
    l8ui    a10, a9, 32             /* perm */
    beqz    a10, .Lga_next
    /* Append "<2-hex-upper-perm> <64-hex-upper-pub>\n" */
    s8i     a10, sp, 32
    mov     a10, a5
    mov     a11, a6
    mov     a12, a7
    addi    a13, sp, 32
    movi    a14, 1
    call8   ce_put_hex_up
    mov     a12, a10
    mov     a10, a5
    mov     a11, a6
    movi    a13, ' '
    call8   ce_putc
    mov     a12, a10
    mov     a10, a5
    mov     a11, a6
    l32i    a13, sp, 68
    movi    a14, 32
    call8   ce_put_hex_up
    mov     a12, a10
    mov     a10, a5
    mov     a11, a6
    movi    a13, '\n'
    call8   ce_putc
    mov     a7, a10

.Lga_next:
    l32i    a8, sp, 72
    addi    a8, a8, 1
    s32i    a8, sp, 72
    l32i    a9, sp, 68
    addi    a9, a9, 40
    s32i    a9, sp, 68
    j       .Lga_loop

.Lga_done:
    beqz    a7, .Lce_acl_none
    mov     a2, a7
    retw.n
.Lce_acl_none:
    movi    a13, .Lce_acl_empty
    j       .Lce_ret_cstr

    /* 30. "powersaving ..." & "set bridge.enabled ..." */
.Lce_30_powersave:
    movi    a8, mc_powersave_cli
    beqz    a8, .Lce_ret0
    mov     a10, a2
    mov     a11, a3
    mov     a12, a4
    mov     a13, a5
    mov     a14, a6
    callx8  a8
    mov     a2, a10
    retw.n

/* Common reply exits */
.Lce_ret_ok:
    movi    a13, .Lce_ok
    j       .Lce_ret_cstr
.Lce_ret_bad:
    movi    a13, .Lce_err_bad
    j       .Lce_ret_cstr
.Lce_ret_rng:
    movi    a13, .Lce_err_rng
    j       .Lce_ret_cstr
.Lce_ret_pub:
    movi    a13, .Lce_err_pub
    j       .Lce_ret_cstr
.Lce_ret_inv:
    movi    a13, .Lce_err_inv
.Lce_ret_cstr:
    mov     a10, a5
    mov     a11, a6
    movi    a12, 0
    call8   ce_puts
    mov     a2, a10
    retw.n

.Lce_ret0:
    movi    a2, 0
    retw.n
    .size mc_cli_ext, .-mc_cli_ext
