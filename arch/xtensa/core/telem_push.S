/* ============================================================================
 * MeshCore Pure Xtensa LX7 — Repeater Telemetry Push Engine (v1.19 #3892, #3936)
 * ZERO muluh / mulsh / quou / remu instructions!
 * ============================================================================ */
#undef BOARD_HELTEC_V4
#undef BOARD_HELTEC_V3
#undef BOARD_HELTEC_PAPER
#undef BOARD_T3S3
#include "meshcore_consts.inc"

    .bss
    .align 4
    .global g_telem_subs
g_telem_subs:
    .space (TELEM_SUB_MAX * TELEM_SUB_STRIDE)

    .section .text.mc_telem_push, "ax", @progbits

/* u32 tp_lpp_size(a2=type) -> 1, 2, 4, or 9 */
    .align 4
    .type tp_lpp_size, @function
tp_lpp_size:
    entry   sp, 16
    beqz    a2, 1f
    movi    a8, 0x01; beq a2, a8, 1f
    movi    a8, 0x66; beq a2, a8, 1f
    movi    a8, 0x68; beq a2, a8, 1f
    movi    a8, 0x82; beq a2, a8, 4f
    movi    a8, 0x88; beq a2, a8, 9f
    movi    a2, 2; retw.n
1:  movi    a2, 1; retw.n
4:  movi    a2, 4; retw.n
9:  movi    a2, 9; retw.n

/* const u8 *tp_find_lpp(a2=buf, a3=len, a4=ch, a5=type) -> ptr or 0 */
    .align 4
    .type tp_find_lpp, @function
tp_find_lpp:
    entry   sp, 32
    movi    a6, 0                   /* i */
1:  addi    a8, a6, 2
    bgeu    a8, a3, 2f
    add     a9, a2, a6
    l8ui    a7, a9, 0               /* cur_ch */
    l8ui    a10, a9, 1              /* cur_type */
    s32i    a10, sp, 0
    call8   tp_lpp_size             /* a10 = sz */
    l32i    a9, sp, 0               /* cur_type */
    addi    a8, a6, 2
    add     a8, a8, a10
    bltu    a3, a8, 2f
    bne     a7, a4, 3f
    bne     a9, a5, 3f
    add     a2, a2, a6
    addi    a2, a2, 2
    retw.n
3:  addi    a6, a6, 2
    add     a6, a6, a10
    j       1b
2:  movi    a2, 0
    retw.n

/* i32 tp_read_val(a2=ptr, a3=type, a4=sz) */
    .align 4
    .type tp_read_val, @function
tp_read_val:
    entry   sp, 16
    beqz    a2, .Lxrv_z
    movi    a8, 1; beq a4, a8, .Lxrv_1
    movi    a8, 4; beq a4, a8, .Lxrv_4
    l8ui    a8, a2, 0
    l8ui    a9, a2, 1
    slli    a8, a8, 8
    or      a8, a8, a9
    movi    a9, 0x02; beq a3, a9, .Lxrv_sx
    movi    a9, 0x67; beq a3, a9, .Lxrv_sx
    mov     a2, a8
    retw.n
.Lxrv_sx:
    slli    a8, a8, 16
    srai    a2, a8, 16
    retw.n
.Lxrv_1:
    l8ui    a2, a2, 0
    retw.n
.Lxrv_4:
    l8ui    a8, a2, 0
    l8ui    a9, a2, 1; slli a8, a8, 8; or a8, a8, a9
    l8ui    a9, a2, 2; slli a8, a8, 8; or a8, a8, a9
    l8ui    a9, a2, 3; slli a8, a8, 8; or a2, a8, a9
    retw.n
.Lxrv_z:
    movi    a2, 0
    retw.n

/* i32 tp_read_s24_be(a2=ptr) */
    .align 4
    .type tp_read_s24_be, @function
tp_read_s24_be:
    entry   sp, 16
    l8ui    a8, a2, 0
    l8ui    a9, a2, 1
    l8ui    a10, a2, 2
    slli    a8, a8, 24
    slli    a9, a9, 16
    slli    a10, a10, 8
    or      a8, a8, a9
    or      a8, a8, a10
    srai    a2, a8, 8
    retw.n

/* u32 tp_has_gps_delta(a2=deltas, a3=len) -> 1/0 */
    .align 4
    .type tp_has_gps_delta, @function
tp_has_gps_delta:
    entry   sp, 32
    movi    a4, 0
1:  addi    a8, a4, 2
    bgeu    a8, a3, 2f
    add     a9, a2, a4
    l8ui    a10, a9, 1
    movi    a8, LPP_GPS
    beq     a10, a8, 3f
    call8   tp_lpp_size
    addi    a4, a4, 2
    add     a4, a4, a10
    j       1b
2:  movi    a2, 0
    retw.n
3:  movi    a2, 1
    retw.n

    .align 4
    .global mc_telem_sub_reset
    .type mc_telem_sub_reset, @function
mc_telem_sub_reset:
    entry   sp, 16
    movi    a8, g_telem_subs
    movi    a9, 0
    movi    a10, (TELEM_SUB_MAX * TELEM_SUB_STRIDE)
1:  s32i    a9, a8, 0
    addi    a8, a8, 4
    addi    a10, a10, -4
    bnez    a10, 1b
    retw.n
    .size mc_telem_sub_reset, .-mc_telem_sub_reset

/* u32 mc_telem_handle_sub(node=a2, acl_slot=a3, payload=a4, pay_len=a5, reply_after_ts=a6) */
    .align 4
    .global mc_telem_handle_sub
    .type mc_telem_handle_sub, @function
mc_telem_handle_sub:
    entry   sp, 48
    beqz    a3, .Lxts_ret0
    l8ui    a8, a3, 32
    extui   a8, a8, 0, 2
    movi    a9, PERM_ACL_RO
    bltu    a8, a9, .Lxts_ret0
    movi    a9, 8
    bltu    a5, a9, .Lxts_ret0

    l8ui    a7, a4, 7               /* min_deltas_len */
    movi    a9, 3; bltu a7, a9, .Lxts_err
    movi    a9, 24; bltu a9, a7, .Lxts_err
    addi    a9, a7, 8; bltu a5, a9, .Lxts_err

    l8ui    a8, a3, 33              /* shared_login */
    s32i    a8, sp, 0
    beqz    a8, 1f
    addi    a10, a4, 8
    mov     a11, a7
    call8   tp_has_gps_delta
    bnez    a10, .Lxts_err
1:  movi    a8, g_telem_subs
    movi    a9, 0
    movi    a10, 0                  /* slot */
    l32i    a11, a2, NODE_OFF_RTC_SEC
.Lxts_scan:
    movi    a12, TELEM_SUB_MAX
    bgeu    a9, a12, .Lxts_pick
    movi    a12, 0
    movi    a13, 32
2:  add     a14, a8, a12; l8ui a14, a14, 0
    add     a15, a3, a12; l8ui a15, a15, 0
    bne     a14, a15, .Lxts_free
    addi    a12, a12, 1
    bltu    a12, a13, 2b
    mov     a10, a8
    j       .Lxts_fill
.Lxts_free:
    bnez    a10, .Lxts_nxt
    l32i    a12, a8, 36
    beqz    a12, .Lxts_take
    bltu    a12, a11, .Lxts_take
    j       .Lxts_nxt
.Lxts_take:
    mov     a10, a8
.Lxts_nxt:
    addi    a8, a8, TELEM_SUB_STRIDE
    addi    a9, a9, 1
    j       .Lxts_scan
.Lxts_pick:
    bnez    a10, .Lxts_fill
    movi    a10, g_telem_subs
.Lxts_fill:
    movi    a8, 0
    movi    a9, TELEM_SUB_STRIDE
    movi    a12, 0
3:  add     a13, a10, a8; s32i a12, a13, 0; addi a8, a8, 4; bltu a8, a9, 3b
    movi    a8, 0
    movi    a9, 32
4:  add     a12, a3, a8; l8ui a12, a12, 0; add a13, a10, a8; s8i a12, a13, 0; addi a8, a8, 1; bltu a8, a9, 4b
    /* push_tag */
    l8ui    a8, a4, 0
    l8ui    a9, a4, 1; slli a9, a9, 8;  or a8, a8, a9
    l8ui    a9, a4, 2; slli a9, a9, 16; or a8, a8, a9
    l8ui    a9, a4, 3; slli a9, a9, 24; or a8, a8, a9
    s32i    a8, a10, 32
    /* timeout_secs */
    l8ui    a8, a4, 4
    l8ui    a9, a4, 5; slli a9, a9, 8; or a8, a8, a9
    movi    a9, TELEM_SUBSCRIBE_MAX_SECS
    bgeu    a9, a8, 5f
    mov     a8, a9
5:  l32i    a9, a2, NODE_OFF_RTC_SEC
    add     a9, a9, a8
    s32i    a9, a10, 36
    s8i     a7, a10, 40
    l32i    a9, sp, 0
    s8i     a9, a10, 41
    movi    a9, 0
6:  bgeu    a9, a7, 7f
    addi    a12, a4, 8; add a12, a12, a9; l8ui a12, a12, 0
    addi    a13, a10, 44; add a13, a13, a9; s8i a12, a13, 0
    addi    a9, a9, 1; j 6b
7:  s8i     a8, a6, 0
    extui   a9, a8, 8, 8; s8i a9, a6, 1
    movi    a9, 0
    s8i     a9, a6, 2
    s8i     a9, a6, 3
    movi    a2, 4
    retw.n
.Lxts_err:
    movi    a8, 0
    s8i     a8, a6, 0; s8i a8, a6, 1; s8i a8, a6, 2; s8i a8, a6, 3
    movi    a2, 4
    retw.n
.Lxts_ret0:
    movi    a2, 0
    retw.n
    .size mc_telem_handle_sub, .-mc_telem_handle_sub

/* u32 mc_telem_handle_unsub(node=a2, acl_slot=a3, reply_after_ts=a4) */
    .align 4
    .global mc_telem_handle_unsub
    .type mc_telem_handle_unsub, @function
mc_telem_handle_unsub:
    entry   sp, 16
    beqz    a3, .Lxtu_ret0
    l8ui    a8, a3, 32
    extui   a8, a8, 0, 2
    movi    a9, PERM_ACL_RO
    bltu    a8, a9, .Lxtu_ret0
    movi    a8, g_telem_subs
    movi    a9, 0
    movi    a10, TELEM_SUB_MAX
1:  bgeu    a9, a10, 4f
    movi    a11, 0
    movi    a12, 32
2:  add     a13, a8, a11; l8ui a13, a13, 0
    add     a14, a3, a11; l8ui a14, a14, 0
    bne     a13, a14, 3f
    addi    a11, a11, 1; bltu a11, a12, 2b
    movi    a11, 0
    s32i    a11, a8, 32; s32i a11, a8, 36; s8i a11, a8, 40
    j       4f
3:  addi    a8, a8, TELEM_SUB_STRIDE
    addi    a9, a9, 1; j 1b
4:  movi    a8, 0
    s8i     a8, a4, 0; s8i a8, a4, 1; s8i a8, a4, 2; s8i a8, a4, 3
    s8i     a8, a4, 4; s8i a8, a4, 5; s8i a8, a4, 6; s8i a8, a4, 7
    l32i    a8, a2, NODE_OFF_UPTIME_MS
    s8i     a8, a4, 8
    extui   a8, a8, 8, 8; s8i a8, a4, 9
    movi    a2, 10
    retw.n
.Lxtu_ret0:
    movi    a2, 0
    retw.n
    .size mc_telem_handle_unsub, .-mc_telem_handle_unsub

/* u32 mc_telem_push_check(node=a2, lpp=a3, len=a4, out_pub32=a5, out_resp=a6, out_cap=a7) */
    .align 4
    .global mc_telem_push_check
    .type mc_telem_push_check, @function
mc_telem_push_check:
    /* Stack locals: sp+0=sub_idx, sp+4=sub_ptr, sp+8=md_len, sp+12=i, sp+16=ch,
     * sp+20=type, sp+24=sz, sp+28=changed, sp+32=curr_ptr, sp+36=min_dist,
     * sp+40=curr_lat, sp+44=curr_lon, sp+48=prev_lat, sp+52=prev_lon */
    entry   sp, 96
    movi    a8, 0
    s32i    a8, sp, 0
.Lxtpc_sub_lp:
    l32i    a8, sp, 0
    movi    a9, TELEM_SUB_MAX
    bgeu    a8, a9, .Lxtpc_none
    movi    a9, TELEM_SUB_STRIDE
    mull    a8, a8, a9
    movi    a9, g_telem_subs
    add     a8, a9, a8
    s32i    a8, sp, 4               /* sub_ptr */
    l32i    a9, a8, 36
    beqz    a9, .Lxtpc_sub_nxt
    l32i    a10, a2, NODE_OFF_RTC_SEC
    bltu    a9, a10, .Lxtpc_sub_nxt
    l8ui    a9, a8, 40
    movi    a10, 3; bltu a9, a10, .Lxtpc_sub_nxt
    s32i    a9, sp, 8               /* md_len */
    movi    a9, 0
    s32i    a9, sp, 12              /* i */
    s32i    a9, sp, 28              /* changed */

.Lxtpc_chk_lp:
    l32i    a8, sp, 12              /* i */
    l32i    a9, sp, 8               /* md_len */
    addi    a10, a8, 2
    bgeu    a10, a9, .Lxtpc_chk_done
    l32i    a11, sp, 4              /* sub */
    addi    a11, a11, 44
    add     a11, a11, a8
    l8ui    a12, a11, 0             /* ch */
    l8ui    a10, a11, 1             /* type */
    s32i    a12, sp, 16
    s32i    a10, sp, 20
    call8   tp_lpp_size
    s32i    a10, sp, 24             /* sz */
    l32i    a8, sp, 12
    l32i    a9, sp, 8
    addi    a11, a8, 2
    add     a11, a11, a10
    bltu    a9, a11, .Lxtpc_chk_done

    mov     a10, a3
    mov     a11, a4
    l32i    a12, sp, 16
    l32i    a13, sp, 20
    call8   tp_find_lpp
    s32i    a10, sp, 32             /* curr_ptr */

    l32i    a8, sp, 20
    movi    a9, LPP_GPS
    beq     a8, a9, .Lxtpc_gps_cmp

    /* Scalar LPP compare */
    l32i    a10, sp, 32
    l32i    a11, sp, 20
    l32i    a12, sp, 24
    call8   tp_read_val
    s32i    a10, sp, 40             /* curr_val */

    l32i    a10, sp, 4
    l32i    a8, sp, 12
    addi    a10, a10, 68
    add     a10, a10, a8
    addi    a10, a10, 2
    l32i    a11, sp, 20
    l32i    a12, sp, 24
    call8   tp_read_val
    l32i    a8, sp, 40
    sub     a8, a8, a10
    bgez    a8, 1f; neg a8, a8
1:  s32i    a8, sp, 40              /* |curr - prev| */

    l32i    a10, sp, 4
    l32i    a8, sp, 12
    addi    a10, a10, 44
    add     a10, a10, a8
    addi    a10, a10, 2
    l32i    a11, sp, 20
    l32i    a12, sp, 24
    call8   tp_read_val             /* min_delta */
    l32i    a8, sp, 40
    bge     a10, a8, .Lxtpc_chk_nxt
    movi    a8, 1
    s32i    a8, sp, 28
    j       .Lxtpc_chk_done

.Lxtpc_gps_cmp:
    l32i    a10, sp, 4
    l32i    a8, sp, 12
    addi    a10, a10, 44; add a10, a10, a8; addi a10, a10, 2
    movi    a11, LPP_DISTANCE
    movi    a12, 4
    call8   tp_read_val
    s32i    a10, sp, 36             /* min_dist_mm */

    l32i    a8, sp, 32              /* curr_ptr */
    beqz    a8, 1f
    mov     a10, a8; call8 tp_read_s24_be; s32i a10, sp, 40
    l32i    a10, sp, 32; addi a10, a10, 3; call8 tp_read_s24_be; s32i a10, sp, 44
    j       2f
1:  movi    a8, 0; s32i a8, sp, 40; s32i a8, sp, 44
2:  l32i    a10, sp, 4; l32i a8, sp, 12; addi a10, a10, 68; add a10, a10, a8; addi a10, a10, 2
    call8   tp_read_s24_be; s32i a10, sp, 48
    l32i    a10, sp, 4; l32i a8, sp, 12; addi a10, a10, 68; add a10, a10, a8; addi a10, a10, 5
    call8   tp_read_s24_be; s32i a10, sp, 52

    l32i    a8, sp, 40; l32i a9, sp, 48; sub a8, a8, a9
    bgez    a8, 3f; neg a8, a8      /* dlat */
3:  l32i    a9, sp, 44; l32i a10, sp, 52; sub a9, a9, a10
    bgez    a9, 4f; neg a9, a9      /* dlon */
4:  movi    a10, 300000
    bltu    a10, a8, .Lxtpc_gps_mv
    bltu    a10, a9, .Lxtpc_gps_mv
    movi    a12, 11132
    mull    a8, a8, a12             /* dy_mm */
    s32i    a8, sp, 48              /* save dy_mm */
    mull    a9, a9, a12
    srli    a9, a9, 10
    s32i    a9, sp, 52              /* save (dlon*11132)>>10 */
    l32i    a10, sp, 40
    bgez    a10, 5f; neg a10, a10
5:  movi    a11, 10000; call8 xt_udiv32 /* lat_deg */
    mull    a10, a10, a10
    movi    a11, 155; mull a10, a10, a11
    movi    a11, 1000; call8 xt_udiv32
    movi    a11, 1024; sub a10, a11, a10
    movi    a11, 64; bge a10, a11, 6f; mov a10, a11
6:  l32i    a9, sp, 52
    mull    a9, a9, a10             /* dx_mm */
    l32i    a8, sp, 48              /* dy_mm */
    bgeu    a8, a9, 7f
    mov     a10, a9; mov a11, a8; j 8f
7:  mov     a10, a8; mov a11, a9
8:  slli    a12, a11, 1; add a11, a11, a12
    srli    a11, a11, 3
    add     a10, a10, a11           /* dist_mm */
    l32i    a11, sp, 36             /* min_dist_mm */
    bgeu    a11, a10, .Lxtpc_chk_nxt
.Lxtpc_gps_mv:
    movi    a8, 1
    s32i    a8, sp, 28
    j       .Lxtpc_chk_done

.Lxtpc_chk_nxt:
    l32i    a8, sp, 12
    l32i    a9, sp, 24
    addi    a8, a8, 2
    add     a8, a8, a9
    s32i    a8, sp, 12
    j       .Lxtpc_chk_lp

.Lxtpc_chk_done:
    l32i    a8, sp, 28
    beqz    a8, .Lxtpc_sub_nxt

    /* Snapshot all monitored values into sub->prev_telem */
    movi    a8, 0
    s32i    a8, sp, 12
.Lxtpc_snap_lp:
    l32i    a8, sp, 12
    l32i    a9, sp, 8
    addi    a10, a8, 2
    bgeu    a10, a9, .Lxtpc_emit
    l32i    a11, sp, 4; addi a11, a11, 44; add a11, a11, a8
    l8ui    a12, a11, 0; l8ui a10, a11, 1
    s32i    a12, sp, 16; s32i a10, sp, 20
    call8   tp_lpp_size; s32i a10, sp, 24
    l32i    a8, sp, 12; l32i a9, sp, 8
    addi    a11, a8, 2; add a11, a11, a10; bltu a9, a11, .Lxtpc_emit
    l32i    a11, sp, 4; addi a11, a11, 68; add a11, a11, a8
    l32i    a12, sp, 16; s8i a12, a11, 0
    l32i    a12, sp, 20; s8i a12, a11, 1
    mov     a10, a3; mov a11, a4; l32i a12, sp, 16; l32i a13, sp, 20
    call8   tp_find_lpp             /* a10 = ptr or 0 */
    l32i    a11, sp, 4; l32i a8, sp, 12; addi a11, a11, 68; add a11, a11, a8; addi a11, a11, 2
    l32i    a9, sp, 24              /* sz */
    movi    a12, 0
1:  bgeu    a12, a9, 2f
    movi    a13, 0
    beqz    a10, 11f
    add     a13, a10, a12; l8ui a13, a13, 0
11: add     a14, a11, a12; s8i a13, a14, 0
    addi    a12, a12, 1; j 1b
2:  l32i    a8, sp, 12; addi a8, a8, 2; add a8, a8, a9; s32i a8, sp, 12
    j       .Lxtpc_snap_lp

.Lxtpc_emit:
    l32i    a8, sp, 4
    l32i    a9, a8, 92; addi a9, a9, 1; s32i a9, a8, 92
    beqz    a5, 1f
    movi    a9, 0; movi a10, 32
2:  add     a11, a8, a9; l8ui a11, a11, 0; add a12, a5, a9; s8i a11, a12, 0
    addi    a9, a9, 1; bltu a9, a10, 2b
1:  movi    a9, 8; bltu a7, a9, .Lxtpc_none
    l32i    a9, a8, 32
    s8i     a9, a6, 0; extui a10, a9, 8, 8; s8i a10, a6, 1
    extui   a10, a9, 16, 8; s8i a10, a6, 2; extui a10, a9, 24, 8; s8i a10, a6, 3
    l32i    a9, a2, NODE_OFF_RTC_SEC
    s8i     a9, a6, 4; extui a10, a9, 8, 8; s8i a10, a6, 5
    extui   a10, a9, 16, 8; s8i a10, a6, 6; extui a10, a9, 24, 8; s8i a10, a6, 7
    l8ui    a9, a8, 41              /* shared_login */
    s32i    a9, sp, 28
    movi    a8, 8; s32i a8, sp, 16  /* out_pos */
    movi    a8, 0; s32i a8, sp, 12  /* src_i */
.Lxtpc_cp_lpp:
    l32i    a8, sp, 12
    addi    a9, a8, 2; bgeu a9, a4, .Lxtpc_done
    add     a9, a3, a8; l8ui a10, a9, 1
    s32i    a10, sp, 20             /* type */
    call8   tp_lpp_size
    addi    a10, a10, 2             /* rec_len */
    s32i    a10, sp, 24
    l32i    a8, sp, 12; add a9, a8, a10; bltu a4, a9, .Lxtpc_done
    l32i    a9, sp, 28              /* shared_login */
    beqz    a9, 1f
    l32i    a9, sp, 20; movi a11, LPP_GPS; beq a9, a11, .Lxtpc_cp_skip
1:  l32i    a9, sp, 16              /* out_pos */
    add     a11, a9, a10; bltu a7, a11, .Lxtpc_done
    movi    a11, 0
2:  bgeu    a11, a10, 3f
    add     a12, a8, a11; add a12, a3, a12; l8ui a12, a12, 0
    add     a13, a9, a11; add a13, a6, a13; s8i a12, a13, 0
    addi    a11, a11, 1; j 2b
3:  add     a9, a9, a10; s32i a9, sp, 16
.Lxtpc_cp_skip:
    l32i    a8, sp, 12; l32i a10, sp, 24; add a8, a8, a10; s32i a8, sp, 12
    j       .Lxtpc_cp_lpp

.Lxtpc_done:
    l32i    a2, sp, 16
    retw.n

.Lxtpc_sub_nxt:
    l32i    a8, sp, 0
    addi    a8, a8, 1
    s32i    a8, sp, 0
    j       .Lxtpc_sub_lp
.Lxtpc_none:
    movi    a2, 0
    retw.n
    .size mc_telem_push_check, .-mc_telem_push_check
