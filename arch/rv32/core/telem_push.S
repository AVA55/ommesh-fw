/* ============================================================================
 * MeshCore Pure RISC-V RV32IMAC — Repeater Telemetry Push Engine (v1.19 #3892, #3936)
 * ============================================================================ */
.include "meshcore_consts.inc"

.section .bss.telem_push, "aw", @nobits
.align 2
.globl g_telem_subs
g_telem_subs:
    .space (TELEM_SUB_MAX * TELEM_SUB_STRIDE)

.section .text.mc_telem_push, "ax", @progbits

/* u32 .Ltp_lpp_size(a0=type) -> 1, 2, 4, or 9 */
.Ltp_lpp_size:
    beqz    a0, 1f
    li      t0, 0x01; beq a0, t0, 1f
    li      t0, 0x66; beq a0, t0, 1f
    li      t0, 0x68; beq a0, t0, 1f
    li      t0, 0x82; beq a0, t0, 4f
    li      t0, 0x88; beq a0, t0, 9f
    li      a0, 2; ret
1:  li      a0, 1; ret
4:  li      a0, 4; ret
9:  li      a0, 9; ret

/* const u8 *.Ltp_find_lpp(a0=buf, a1=len, a2=ch, a3=type) -> ptr or 0 */
.Ltp_find_lpp:
    addi    sp, sp, -16
    sw      ra, 12(sp)
    mv      t4, a0
    li      t3, 0
1:  addi    t0, t3, 2
    bgeu    t0, a1, 2f
    add     t1, t4, t3
    lbu     t5, 0(t1)               /* cur_ch */
    lbu     t6, 1(t1)               /* cur_type */
    mv      a0, t6
    call    .Ltp_lpp_size           /* a0 = sz */
    addi    t0, t3, 2
    add     t0, t0, a0
    bgtu    t0, a1, 2f
    bne     t5, a2, 3f
    bne     t6, a3, 3f
    add     a0, t4, t3
    addi    a0, a0, 2
    lw      ra, 12(sp)
    addi    sp, sp, 16
    ret
3:  addi    t3, t3, 2
    add     t3, t3, a0
    j       1b
2:  li      a0, 0
    lw      ra, 12(sp)
    addi    sp, sp, 16
    ret

/* i32 .Ltp_read_val(a0=ptr, a1=type, a2=sz) */
.Ltp_read_val:
    beqz    a0, .Lrv_z
    li      t0, 1; beq a2, t0, .Lrv_1
    li      t0, 4; beq a2, t0, .Lrv_4
    lbu     t1, 0(a0)
    lbu     t2, 1(a0)
    slli    t1, t1, 8
    or      t1, t1, t2
    li      t0, 0x02; beq a1, t0, .Lrv_sx
    li      t0, 0x67; beq a1, t0, .Lrv_sx
    mv      a0, t1
    ret
.Lrv_sx:
    slli    t1, t1, 16
    srai    a0, t1, 16
    ret
.Lrv_1:
    lbu     a0, 0(a0)
    ret
.Lrv_4:
    lbu     t1, 0(a0)
    lbu     t2, 1(a0); slli t1, t1, 8; or t1, t1, t2
    lbu     t2, 2(a0); slli t1, t1, 8; or t1, t1, t2
    lbu     t2, 3(a0); slli t1, t1, 8; or a0, t1, t2
    ret
.Lrv_z:
    li      a0, 0
    ret

/* i32 .Ltp_read_s24_be(a0=ptr) */
.Ltp_read_s24_be:
    lbu     t0, 0(a0)
    lbu     t1, 1(a0)
    lbu     t2, 2(a0)
    slli    t0, t0, 24
    slli    t1, t1, 16
    slli    t2, t2, 8
    or      t0, t0, t1
    or      t0, t0, t2
    srai    a0, t0, 8
    ret

/* u32 .Ltp_has_gps_delta(a0=deltas, a1=len) -> 1/0 */
.Ltp_has_gps_delta:
    addi    sp, sp, -16
    sw      ra, 12(sp)
    mv      t4, a0
    li      t3, 0
1:  addi    t0, t3, 2
    bgeu    t0, a1, 2f
    add     t1, t4, t3
    lbu     a0, 1(t1)
    li      t2, LPP_GPS
    beq     a0, t2, 3f
    call    .Ltp_lpp_size
    addi    t3, t3, 2
    add     t3, t3, a0
    j       1b
2:  li      a0, 0
    lw      ra, 12(sp)
    addi    sp, sp, 16
    ret
3:  li      a0, 1
    lw      ra, 12(sp)
    addi    sp, sp, 16
    ret

.balign 4
.globl mc_telem_sub_reset
.type mc_telem_sub_reset, @function
mc_telem_sub_reset:
    la      t0, g_telem_subs
    li      t1, (TELEM_SUB_MAX * TELEM_SUB_STRIDE)
1:  sw      zero, 0(t0)
    addi    t0, t0, 4
    addi    t1, t1, -4
    bnez    t1, 1b
    ret
.size mc_telem_sub_reset, .-mc_telem_sub_reset

/* u32 mc_telem_handle_sub(node=a0, acl_slot=a1, payload=a2, pay_len=a3, reply_after_ts=a4) */
.balign 4
.globl mc_telem_handle_sub
.type mc_telem_handle_sub, @function
mc_telem_handle_sub:
    addi    sp, sp, -48
    sw      ra, 44(sp)
    sw      s0, 40(sp)
    sw      s1, 36(sp)
    sw      s2, 32(sp)
    sw      s3, 28(sp)
    sw      s4, 24(sp)
    sw      s5, 20(sp)
    sw      s6, 16(sp)
    mv      s0, a0                  /* node */
    mv      s1, a1                  /* acl_slot */
    mv      s2, a2                  /* payload */
    mv      s3, a3                  /* pay_len */
    mv      s4, a4                  /* reply_after_ts */

    beqz    s1, .Lts_ret0
    lbu     t0, 32(s1)
    andi    t0, t0, PERM_ACL_ROLE_MASK
    li      t1, PERM_ACL_RO
    bltu    t0, t1, .Lts_ret0
    li      t1, 8
    bltu    s3, t1, .Lts_ret0

    lbu     s5, 7(s2)               /* min_deltas_len */
    li      t0, 3
    bltu    s5, t0, .Lts_err
    li      t0, 24
    bgtu    s5, t0, .Lts_err
    addi    t0, s5, 8
    bltu    s3, t0, .Lts_err

    lbu     s6, 33(s1)              /* shared_login */
    beqz    s6, 1f
    addi    a0, s2, 8
    mv      a1, s5
    call    .Ltp_has_gps_delta
    bnez    a0, .Lts_err
1:
    la      t1, g_telem_subs
    li      t2, 0
    li      t6, 0                   /* slot */
    lw      a5, NODE_OFF_RTC_SEC(s0)
.Lts_scan:
    li      t0, TELEM_SUB_MAX
    bgeu    t2, t0, .Lts_pick
    li      t3, 0
    li      t4, 32
2:  add     t5, t1, t3; lbu t5, 0(t5)
    add     a0, s1, t3; lbu a0, 0(a0)
    bne     t5, a0, .Lts_free
    addi    t3, t3, 1
    bltu    t3, t4, 2b
    mv      t6, t1
    j       .Lts_fill
.Lts_free:
    bnez    t6, .Lts_nxt
    lw      t0, 36(t1)
    beqz    t0, .Lts_take
    bgtu    a5, t0, .Lts_take
    j       .Lts_nxt
.Lts_take:
    mv      t6, t1
.Lts_nxt:
    addi    t1, t1, TELEM_SUB_STRIDE
    addi    t2, t2, 1
    j       .Lts_scan
.Lts_pick:
    bnez    t6, .Lts_fill
    la      t6, g_telem_subs
.Lts_fill:
    li      t0, 0
    li      t1, TELEM_SUB_STRIDE
3:  add     t2, t6, t0; sw zero, 0(t2); addi t0, t0, 4; bltu t0, t1, 3b
    li      t0, 0
    li      t1, 32
4:  add     t2, s1, t0; lbu t2, 0(t2); add t3, t6, t0; sb t2, 0(t3); addi t0, t0, 1; bltu t0, t1, 4b
    /* push_tag */
    lbu     t0, 0(s2)
    lbu     t1, 1(s2); slli t1, t1, 8; or t0, t0, t1
    lbu     t1, 2(s2); slli t1, t1, 16; or t0, t0, t1
    lbu     t1, 3(s2); slli t1, t1, 24; or t0, t0, t1
    sw      t0, 32(t6)
    /* timeout_secs */
    lbu     t0, 4(s2)
    lbu     t1, 5(s2); slli t1, t1, 8; or t0, t0, t1
    li      t1, TELEM_SUBSCRIBE_MAX_SECS
    bleu    t0, t1, 5f
    mv      t0, t1
5:  lw      t2, NODE_OFF_RTC_SEC(s0)
    add     t2, t2, t0
    sw      t2, 36(t6)
    sb      s5, 40(t6)
    sb      s6, 41(t6)
    li      t1, 0
6:  bgeu    t1, s5, 7f
    addi    t2, s2, 8; add t2, t2, t1; lbu t2, 0(t2)
    addi    t3, t6, 44; add t3, t3, t1; sb t2, 0(t3)
    addi    t1, t1, 1
    j       6b
7:  sb      t0, 0(s4)
    srli    t1, t0, 8; sb t1, 1(s4)
    sb      zero, 2(s4)
    sb      zero, 3(s4)
    li      a0, 4
    j       .Lts_out
.Lts_err:
    sb      zero, 0(s4); sb zero, 1(s4); sb zero, 2(s4); sb zero, 3(s4)
    li      a0, 4
    j       .Lts_out
.Lts_ret0:
    li      a0, 0
.Lts_out:
    lw      s6, 16(sp); lw s5, 20(sp); lw s4, 24(sp); lw s3, 28(sp)
    lw      s2, 32(sp); lw s1, 36(sp); lw s0, 40(sp); lw ra, 44(sp)
    addi    sp, sp, 48
    ret
.size mc_telem_handle_sub, .-mc_telem_handle_sub

/* u32 mc_telem_handle_unsub(node=a0, acl_slot=a1, reply_after_ts=a2) */
.balign 4
.globl mc_telem_handle_unsub
.type mc_telem_handle_unsub, @function
mc_telem_handle_unsub:
    beqz    a1, .Ltu_ret0
    lbu     t0, 32(a1)
    andi    t0, t0, PERM_ACL_ROLE_MASK
    li      t1, PERM_ACL_RO
    bltu    t0, t1, .Ltu_ret0
    la      t0, g_telem_subs
    li      t1, 0
    li      t2, TELEM_SUB_MAX
1:  bgeu    t1, t2, 4f
    li      t3, 0
    li      t4, 32
2:  add     t5, t0, t3; lbu t5, 0(t5)
    add     t6, a1, t3; lbu t6, 0(t6)
    bne     t5, t6, 3f
    addi    t3, t3, 1
    bltu    t3, t4, 2b
    sw      zero, 32(t0)
    sw      zero, 36(t0)
    sb      zero, 40(t0)
    j       4f
3:  addi    t0, t0, TELEM_SUB_STRIDE
    addi    t1, t1, 1
    j       1b
4:  sb      zero, 0(a2); sb zero, 1(a2); sb zero, 2(a2); sb zero, 3(a2)
    sb      zero, 4(a2); sb zero, 5(a2); sb zero, 6(a2); sb zero, 7(a2)
    lw      t0, NODE_OFF_UPTIME_MS(a0)
    sb      t0, 8(a2)
    srli    t0, t0, 8; sb t0, 9(a2)
    li      a0, 10
    ret
.Ltu_ret0:
    li      a0, 0
    ret
.size mc_telem_handle_unsub, .-mc_telem_handle_unsub

/* u32 mc_telem_push_check(node=a0, lpp=a1, len=a2, out_pub32=a3, out_resp=a4, out_cap=a5) */
.balign 4
.globl mc_telem_push_check
.type mc_telem_push_check, @function
mc_telem_push_check:
    addi    sp, sp, -80
    sw      ra, 76(sp)
    sw      s0, 72(sp); sw s1, 68(sp); sw s2, 64(sp); sw s3, 60(sp)
    sw      s4, 56(sp); sw s5, 52(sp); sw s6, 48(sp); sw s7, 44(sp)
    sw      s8, 40(sp); sw s9, 36(sp); sw s10, 32(sp); sw s11, 28(sp)
    mv      s0, a0                  /* node */
    mv      s1, a1                  /* lpp_buf */
    mv      s2, a2                  /* lpp_len */
    sw      a3, 0(sp)               /* out_pub32 */
    sw      a4, 4(sp)               /* out_resp */
    sw      a5, 8(sp)               /* out_cap */

    li      s11, 0                  /* sub_idx */
.Ltpc_sub_lp:
    li      t0, TELEM_SUB_MAX
    bgeu    s11, t0, .Ltpc_none
    la      s3, g_telem_subs
    li      t0, TELEM_SUB_STRIDE
    mul     t0, s11, t0
    add     s3, s3, t0              /* s3 = sub */
    lw      t0, 36(s3)
    beqz    t0, .Ltpc_sub_nxt
    lw      t1, NODE_OFF_RTC_SEC(s0)
    bgtu    t1, t0, .Ltpc_sub_nxt
    lbu     s4, 40(s3)              /* min_deltas_len */
    li      t0, 3
    bltu    s4, t0, .Ltpc_sub_nxt

    li      s5, 0                   /* i */
    li      s6, 0                   /* changed */
.Ltpc_chk_lp:
    addi    t0, s5, 2
    bgeu    t0, s4, .Ltpc_chk_done
    addi    t1, s3, 44
    add     t1, t1, s5
    lbu     s7, 0(t1)               /* ch */
    lbu     s8, 1(t1)               /* type */
    mv      a0, s8
    call    .Ltp_lpp_size
    mv      s9, a0                  /* sz */
    addi    t0, s5, 2
    add     t0, t0, s9
    bgtu    t0, s4, .Ltpc_chk_done

    mv      a0, s1
    mv      a1, s2
    mv      a2, s7
    mv      a3, s8
    call    .Ltp_find_lpp
    mv      s10, a0                 /* curr_ptr */

    li      t0, LPP_GPS
    beq     s8, t0, .Ltpc_gps_cmp

    mv      a0, s10
    mv      a1, s8
    mv      a2, s9
    call    .Ltp_read_val
    mv      s10, a0                 /* curr_val */

    addi    a0, s3, 68
    add     a0, a0, s5
    addi    a0, a0, 2
    mv      a1, s8
    mv      a2, s9
    call    .Ltp_read_val
    sub     s10, s10, a0
    bgez    s10, 1f
    neg     s10, s10
1:  addi    a0, s3, 44
    add     a0, a0, s5
    addi    a0, a0, 2
    mv      a1, s8
    mv      a2, s9
    call    .Ltp_read_val
    ble     s10, a0, .Ltpc_chk_nxt
    li      s6, 1
    j       .Ltpc_chk_done

.Ltpc_gps_cmp:
    addi    a0, s3, 44
    add     a0, a0, s5
    addi    a0, a0, 2
    li      a1, LPP_DISTANCE
    li      a2, 4
    call    .Ltp_read_val
    sw      a0, 12(sp)              /* min_dist_mm */

    li      t0, 0
    li      t1, 0
    beqz    s10, 1f
    mv      a0, s10
    call    .Ltp_read_s24_be
    sw      a0, 16(sp)              /* curr_lat */
    addi    a0, s10, 3
    call    .Ltp_read_s24_be
    sw      a0, 20(sp)              /* curr_lon */
    j       2f
1:  sw      zero, 16(sp)
    sw      zero, 20(sp)
2:  addi    a0, s3, 68
    add     a0, a0, s5
    addi    a0, a0, 2
    call    .Ltp_read_s24_be
    mv      s7, a0                  /* prev_lat */
    addi    a0, s3, 68
    add     a0, a0, s5
    addi    a0, a0, 5
    call    .Ltp_read_s24_be
    mv      s8, a0                  /* prev_lon */
    lw      t0, 16(sp)              /* curr_lat */
    lw      t1, 20(sp)              /* curr_lon */
    sub     t2, t0, s7
    bgez    t2, 3f; neg t2, t2      /* dlat */
3:  sub     t3, t1, s8
    bgez    t3, 4f; neg t3, t3      /* dlon */
4:  li      t4, 300000
    bgtu    t2, t4, .Ltpc_gps_mv
    bgtu    t3, t4, .Ltpc_gps_mv
    li      t4, 11132
    mul     t2, t2, t4              /* dy_mm */
    bgez    t0, 5f; neg t0, t0
5:  li      t5, 10000; divu t0, t0, t5
    mul     t0, t0, t0
    li      t5, 155; mul t0, t0, t5
    li      t5, 1000; divu t0, t0, t5
    li      t5, 1024; sub t0, t5, t0
    li      t5, 64; bge t0, t5, 6f; mv t0, t5
6:  mul     t3, t3, t4
    srli    t3, t3, 10
    mul     t3, t3, t0              /* dx_mm */
    bgeu    t2, t3, 7f
    mv      t4, t3; mv t5, t2; j 8f
7:  mv      t4, t2; mv t5, t3
8:  slli    t6, t5, 1; add t5, t5, t6
    srli    t5, t5, 3
    add     t4, t4, t5              /* dist_mm */
    lw      t6, 12(sp)              /* min_dist_mm */
    bleu    t4, t6, .Ltpc_chk_nxt
.Ltpc_gps_mv:
    li      s6, 1
    j       .Ltpc_chk_done

.Ltpc_chk_nxt:
    addi    s5, s5, 2
    add     s5, s5, s9
    j       .Ltpc_chk_lp

.Ltpc_chk_done:
    beqz    s6, .Ltpc_sub_nxt

    /* Snapshot all monitored values into sub->prev_telem */
    li      s5, 0
.Ltpc_snap_lp:
    addi    t0, s5, 2
    bgeu    t0, s4, .Ltpc_emit
    addi    t1, s3, 44; add t1, t1, s5
    lbu     s7, 0(t1); lbu s8, 1(t1)
    mv      a0, s8; call .Ltp_lpp_size; mv s9, a0
    addi    t0, s5, 2; add t0, t0, s9; bgtu t0, s4, .Ltpc_emit
    addi    t2, s3, 68; add t2, t2, s5
    sb      s7, 0(t2); sb s8, 1(t2)
    mv      a0, s1; mv a1, s2; mv a2, s7; mv a3, s8; call .Ltp_find_lpp
    addi    t2, s3, 68; add t2, t2, s5; addi t2, t2, 2
    li      t3, 0
1:  bgeu    t3, s9, 2f
    li      t4, 0
    beqz    a0, 11f
    add     t4, a0, t3; lbu t4, 0(t4)
11: add     t5, t2, t3; sb t4, 0(t5)
    addi    t3, t3, 1; j 1b
2:  addi    s5, s5, 2; add s5, s5, s9; j .Ltpc_snap_lp

.Ltpc_emit:
    lw      t0, 92(s3); addi t0, t0, 1; sw t0, 92(s3)
    lw      t0, 0(sp)               /* out_pub32 */
    beqz    t0, 1f
    li      t1, 0; li t2, 32
2:  add     t3, s3, t1; lbu t3, 0(t3); add t4, t0, t1; sb t3, 0(t4); addi t1, t1, 1; bltu t1, t2, 2b
1:  lw      s4, 4(sp)               /* out_resp */
    lw      s5, 8(sp)               /* out_cap */
    li      t0, 8; bltu s5, t0, .Ltpc_none
    lw      t0, 32(s3)
    sb      t0, 0(s4); srli t1, t0, 8; sb t1, 1(s4); srli t1, t0, 16; sb t1, 2(s4); srli t1, t0, 24; sb t1, 3(s4)
    lw      t0, NODE_OFF_RTC_SEC(s0)
    sb      t0, 4(s4); srli t1, t0, 8; sb t1, 5(s4); srli t1, t0, 16; sb t1, 6(s4); srli t1, t0, 24; sb t1, 7(s4)
    li      s6, 8                   /* out_pos */
    lbu     s7, 41(s3)              /* shared_login */
    li      s8, 0                   /* src_i */
.Ltpc_cp_lpp:
    addi    t0, s8, 2; bgeu t0, s2, .Ltpc_done
    add     t1, s1, s8; lbu s9, 1(t1) /* type */
    mv      a0, s9; call .Ltp_lpp_size
    addi    s10, a0, 2              /* rec_len */
    add     t0, s8, s10; bgtu t0, s2, .Ltpc_done
    beqz    s7, 1f
    li      t0, LPP_GPS; beq s9, t0, .Ltpc_cp_skip
1:  add     t0, s6, s10; bgtu t0, s5, .Ltpc_done
    li      t1, 0
2:  bgeu    t1, s10, 3f
    add     t2, s8, t1; add t2, s1, t2; lbu t2, 0(t2)
    add     t3, s6, t1; add t3, s4, t3; sb t2, 0(t3)
    addi    t1, t1, 1; j 2b
3:  add     s6, s6, s10
.Ltpc_cp_skip:
    add     s8, s8, s10
    j       .Ltpc_cp_lpp

.Ltpc_done:
    mv      a0, s6
    j       .Ltpc_ret
.Ltpc_sub_nxt:
    addi    s11, s11, 1
    j       .Ltpc_sub_lp
.Ltpc_none:
    li      a0, 0
.Ltpc_ret:
    lw      s11, 28(sp); lw s10, 32(sp); lw s9, 36(sp); lw s8, 40(sp)
    lw      s7, 44(sp); lw s6, 48(sp); lw s5, 52(sp); lw s4, 56(sp)
    lw      s3, 60(sp); lw s2, 64(sp); lw s1, 68(sp); lw s0, 72(sp)
    lw      ra, 76(sp)
    addi    sp, sp, 80
    ret
.size mc_telem_push_check, .-mc_telem_push_check
