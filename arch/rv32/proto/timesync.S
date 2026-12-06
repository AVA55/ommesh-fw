/* ============================================================================
 * MeshCore-RS Phase 2 — RISC-V RV32IMAC Signed Network Time Sync
 * Split from arch/rv32/proto/region_room.S for modular navigation.
 * ============================================================================ */

#ifdef BOARD_XIAO_C6
#undef BOARD_XIAO_C6
#endif
.include "meshcore_consts.inc"
#include "proto_consts.inc"

.section .rodata.timesync, "a", @progbits
.Lts_ctx_str:       .ascii "meshcore-time/1"       /* 15 bytes */

/* ============================================================================
 * 3. Signed Network Time Sync:
 *    mc_timesync_verify_token(tok85, server_pub32, expected_nonce8_or_null, out_unix_ms) -> 1/0
 *    mc_timesync_apply(st, tok85, server_pub32, expected_nonce8_or_null, rtt_ms) -> 1/0
 * ============================================================================ */

.section .text.mc_timesync_verify_token, "ax", @progbits
.balign 4
.globl mc_timesync_verify_token
.type mc_timesync_verify_token, @function
mc_timesync_verify_token:
    beqz    a0, .Ltsv_fail
    beqz    a1, .Ltsv_fail

    /* Token layout (85B):
     *   [0]:     ver == 1
     *   [1..8]:  unix_ms (u64 LE)
     *   [9..16]: nonce[8]
     *   [17..20]: key_id[4] == SHA-256(server_pub32)[0..4]
     *   [21..84]: Ed25519 sig over "meshcore-time/1" || tok[0..17] (32B) */
    lbu     t0, 0(a0)
    li      t1, TIME_TOKEN_VERSION
    bne     t0, t1, .Ltsv_fail

    /* Optional nonce check */
    beqz    a2, .Ltsv_nonce_ok
    li      t0, 0
    li      t1, 8
.Ltsv_ncmp:
    addi    t2, a0, 9
    add     t2, t2, t0
    lbu     t2, 0(t2)
    add     t3, a2, t0
    lbu     t3, 0(t3)
    bne     t2, t3, .Ltsv_fail
    addi    t0, t0, 1
    bltu    t0, t1, .Ltsv_ncmp
.Ltsv_nonce_ok:

    /* Stack (96B): 0..31 = sha256(pub) / sign_msg32, 64..95 = saved */
    addi    sp, sp, -96
    sw      ra, 92(sp)
    sw      s0, 88(sp)
    sw      s1, 84(sp)
    sw      s2, 80(sp)

    mv      s0, a0                      /* tok85 */
    mv      s1, a1                      /* server_pub32 */
    mv      s2, a3                      /* out_unix_ms */

    /* Verify key_id == SHA-256(server_pub32)[0..4] */
    mv      a0, s1
    li      a1, MC_PUB_KEY_SIZE
    mv      a2, sp
    call    mc_sha256

    li      t0, 0
    li      t1, 4
.Ltsv_kcmp:
    add     t2, sp, t0
    lbu     t2, 0(t2)
    addi    t3, s0, 17
    add     t3, t3, t0
    lbu     t3, 0(t3)
    bne     t2, t3, .Ltsv_pop_fail
    addi    t0, t0, 1
    bltu    t0, t1, .Ltsv_kcmp

    /* Build 32-byte sign message at sp[0..31]: "meshcore-time/1" (15B) || tok[0..17] */
    la      t0, .Lts_ctx_str
    mv      t1, sp
    li      t2, 15
.Ltsv_cp1:
    lbu     t3, 0(t0)
    sb      t3, 0(t1)
    addi    t0, t0, 1
    addi    t1, t1, 1
    addi    t2, t2, -1
    bnez    t2, .Ltsv_cp1

    mv      t0, s0
    li      t2, 17
.Ltsv_cp2:
    lbu     t3, 0(t0)
    sb      t3, 0(t1)
    addi    t0, t0, 1
    addi    t1, t1, 1
    addi    t2, t2, -1
    bnez    t2, .Ltsv_cp2

    /* Verify Ed25519 signature */
    mv      a0, s1                      /* pub32 */
    mv      a1, sp                      /* msg32 */
    li      a2, 32
    addi    a3, s0, 21                  /* sig64 */
    call    mc_ed25519_verify
    beqz    a0, .Ltsv_pop_fail

    /* Output unix_ms (8B LE) if out_unix_ms != NULL */
    beqz    s2, .Ltsv_ok
    li      t0, 0
    li      t1, 8
.Ltsv_cp_ms:
    addi    t2, s0, 1
    add     t2, t2, t0
    lbu     t2, 0(t2)
    add     t3, s2, t0
    sb      t2, 0(t3)
    addi    t0, t0, 1
    bltu    t0, t1, .Ltsv_cp_ms

.Ltsv_ok:
    li      a0, 1
    j       .Ltsv_ret
.Ltsv_pop_fail:
    li      a0, 0
.Ltsv_ret:
    lw      ra, 92(sp)
    lw      s0, 88(sp)
    lw      s1, 84(sp)
    lw      s2, 80(sp)
    addi    sp, sp, 96
    ret
.Ltsv_fail:
    li      a0, 0
    ret
.size mc_timesync_verify_token, .-mc_timesync_verify_token

/* u32 mc_timesync_apply(TimeSyncState *st, const u8 *tok85, const u8 *pub32,
 *                       const u8 *nonce8_or_null, u32 rtt_ms) -> 1=applied, 0=rejected
 *   TimeSyncState (12B): +0 u32 unix_ms_lo, +4 u32 unix_ms_hi, +8 u32 trusted */
.section .text.mc_timesync_apply, "ax", @progbits
.balign 4
.globl mc_timesync_apply
.type mc_timesync_apply, @function
mc_timesync_apply:
    beqz    a0, .Ltsa_fail
    /* For nonce request, enforce RTT <= TIME_MAX_RTT_MS (30000 ms) */
    beqz    a3, .Ltsa_go
    li      t0, TIME_MAX_RTT_MS
    bgtu    a4, t0, .Ltsa_fail

.Ltsa_go:
    addi    sp, sp, -32
    sw      ra, 28(sp)
    sw      s0, 24(sp)
    sw      s1, 20(sp)
    sw      s2, 16(sp)

    mv      s0, a0                      /* st */
    mv      s1, a3                      /* nonce8_or_null */
    mv      s2, a4                      /* rtt_ms */

    mv      a0, a1                      /* tok85 */
    mv      a1, a2                      /* pub32 */
    mv      a2, s1                      /* nonce */
    mv      a3, sp                      /* out_unix_ms at sp[0..7] */
    call    mc_timesync_verify_token
    beqz    a0, .Ltsa_pop_fail

    lw      t0, 0(sp)                   /* new_lo */
    lw      t1, 4(sp)                   /* new_hi */

    bnez    s1, .Ltsa_nonce_apply
    /* Beacon: enforce strictly forward-only (new > cur) */
    lw      t2, 0(s0)                   /* cur_lo */
    lw      t3, 4(s0)                   /* cur_hi */
    bltu    t1, t3, .Ltsa_pop_fail
    bgtu    t1, t3, .Ltsa_store
    bleu    t0, t2, .Ltsa_pop_fail
    j       .Ltsa_store

.Ltsa_nonce_apply:
    /* Fresh nonce answer: add rtt_ms / 2, may move clock forward OR backward */
    srli    t2, s2, 1
    add     t3, t0, t2
    sltu    t4, t3, t0                  /* carry */
    mv      t0, t3
    add     t1, t1, t4

.Ltsa_store:
    sw      t0, 0(s0)
    sw      t1, 4(s0)
    li      t2, 1
    sw      t2, 8(s0)
    li      a0, 1
    j       .Ltsa_ret

.Ltsa_pop_fail:
    li      a0, 0
.Ltsa_ret:
    lw      ra, 28(sp)
    lw      s0, 24(sp)
    lw      s1, 20(sp)
    lw      s2, 16(sp)
    addi    sp, sp, 32
    ret
.Ltsa_fail:
    li      a0, 0
    ret
.size mc_timesync_apply, .-mc_timesync_apply

/* ============================================================================
 * 3b. Live Air Network Time Engine (RV32IMAC — timesync.rs wire parity)
 *   - Passive #time GRP_DATA (0x06) beacon receiver (AES-128 + HMAC-SHA256 +
 *     0xFF01 header + nw.ommesh.ru Ed25519 verify + hop airtime lag + drift window)
 *   - ADVERT FEAT1_TIME_SERVER (0x4000) gateway & route discovery
 *   - Active ANON_REQ (0x1E) builder (X25519 ECDH + reversed direct route + nonce8)
 *   - RESPONSE (0x01) & bundled PATH+RESPONSE (0x08) answer verifier (RTT/2, steps
 *     forward OR backward, works even when gateway is also a contact/ACL peer)
 * ============================================================================ */
.weak mc_companion_find_pub_by_prefix6
.weak hal_rng_fill


.section .rodata.timesync_live, "a", @progbits
.balign 4
.Ls_time_chan_secret32:
    .byte 0x5d, 0x13, 0x04, 0x3d, 0x9a, 0x5e, 0x61, 0xbc
    .byte 0x61, 0xae, 0xb6, 0x32, 0x08, 0xf5, 0xc6, 0x4e
    .zero 16
.Ls_time_server_pub32:
    .byte 0x98, 0xe9, 0x6c, 0x7e, 0x4b, 0xa3, 0x76, 0xea
    .byte 0xa8, 0x19, 0xd9, 0xac, 0xc4, 0x6a, 0xc4, 0x30
    .byte 0x6a, 0xe0, 0xf9, 0xdb, 0x9e, 0xbd, 0x7d, 0x7c
    .byte 0x01, 0x3d, 0xd7, 0xc2, 0xf1, 0xfe, 0x65, 0x80

.section .bss.timesync_live, "aw", @nobits
.balign 8
.globl g_ts_ctx
g_ts_ctx:           .space 72
g_ts_gateways:      .space (TS_GW_MAX * TS_GW_STRIDE)
g_ts_pending:       .space 92

.section .text.timesync_live, "ax", @progbits
.balign 4

/* Unsigned 64-bit (a0=lo, a1=hi) / 1000 -> a0 = u32 seconds */
_ts_u64_div1000:
    li      t0, 0                       /* rem */
    li      t1, 1000
    li      t2, 64
1:  srli    t3, a1, 31
    slli    t0, t0, 1
    or      t0, t0, t3
    srli    t4, a0, 31
    slli    a1, a1, 1
    or      a1, a1, t4
    slli    a0, a0, 1
    bltu    t0, t1, 2f
    sub     t0, t0, t1
    ori     a0, a0, 1
2:  addi    t2, t2, -1
    bnez    t2, 1b
    ret

/* Sync g_ts_ctx.unix_ms with node->rtc_sec (a0 = node) */
_ts_sync_from_node:
    la      t0, g_ts_ctx
    lw      t1, NODE_OFF_RTC_SEC(a0)
    lw      t2, 8(t0)                   /* last_rtc_sec */
    beq     t1, t2, 2f
    beqz    t2, 1f
    addi    t3, t2, 1
    bne     t1, t3, 1f
    sw      t1, 8(t0)
    lw      t3, 0(t0)
    lw      t4, 4(t0)
    addi    t5, t3, 1000
    sltu    t6, t5, t3
    add     t4, t4, t6
    sw      t5, 0(t0)
    sw      t4, 4(t0)
    ret
1:  sw      t1, 8(t0)
    li      t3, 1000
    mul     t4, t1, t3
    mulhu   t5, t1, t3
    sw      t4, 0(t0)
    sw      t5, 4(t0)
2:  ret

.globl mc_timesync_get_mode
.type mc_timesync_get_mode, @function
mc_timesync_get_mode:
    la      t0, g_ts_ctx
    lbu     a0, 16(t0)
    beqz    a0, 1f
    addi    a0, a0, -1
    ret
1:  li      a0, TIME_MODE_LISTEN
    ret
.size mc_timesync_get_mode, .-mc_timesync_get_mode

.globl mc_timesync_set_mode
.type mc_timesync_set_mode, @function
mc_timesync_set_mode:
    li      t0, 2
    bleu    a0, t0, 1f
    li      a0, TIME_MODE_LISTEN
1:  addi    a0, a0, 1
    la      t0, g_ts_ctx
    sb      a0, 16(t0)
    sb      zero, 19(t0)
    ret
.size mc_timesync_set_mode, .-mc_timesync_set_mode

.globl mc_timesync_get_clock_state
.type mc_timesync_get_clock_state, @function
mc_timesync_get_clock_state:
    la      t0, g_ts_ctx
    lbu     a0, 17(t0)
    ret
.size mc_timesync_get_clock_state, .-mc_timesync_get_clock_state

.globl mc_timesync_note_set
.type mc_timesync_note_set, @function
mc_timesync_note_set:
    la      t0, g_ts_ctx
    sb      a1, 17(t0)
    beqz    a0, 1f
    lw      t1, NODE_OFF_RTC_SEC(a0)
    sw      t1, 8(t0)
    li      t2, 1000
    mul     t3, t1, t2
    mulhu   t4, t1, t2
    sw      t3, 0(t0)
    sw      t4, 4(t0)
    li      t2, TIME_CLOCK_TRUSTED
    bne     a1, t2, 1f
    lw      t1, NODE_OFF_UPTIME_MS(a0)
    sw      t1, 12(t0)
1:  ret
.size mc_timesync_note_set, .-mc_timesync_note_set

.globl mc_timesync_set_key
.type mc_timesync_set_key, @function
mc_timesync_set_key:
    la      t0, g_ts_ctx
    bnez    a0, 1f
    sb      zero, 18(t0)
    ret
1:  addi    t1, t0, 40
    li      t2, 0
    li      t3, 32
2:  add     t4, a0, t2; lbu t4, 0(t4)
    add     t5, t1, t2; sb  t4, 0(t5)
    addi    t2, t2, 1; bltu t2, t3, 2b
    li      t2, 1
    sb      t2, 18(t0)
    ret
.size mc_timesync_set_key, .-mc_timesync_set_key

.globl mc_timesync_learn_pub
.type mc_timesync_learn_pub, @function
mc_timesync_learn_pub:
    beqz    a0, 4f
    la      t0, g_ts_ctx
    lbu     t1, 31(t0)
    la      t2, g_ts_gateways
    li      t3, 0
1:  bgeu    t3, t1, 4f
    li      t4, 0; li t5, 6
2:  add     t6, t2, t4; lbu t6, 0(t6)
    add     a2, a0, t4; lbu a2, 0(a2)
    bne     t6, a2, 3f
    addi    t4, t4, 1; bltu t4, t5, 2b
    li      t4, 0; li t5, 32
5:  add     a2, a0, t4; lbu a2, 0(a2)
    addi    t6, t2, 8; add t6, t6, t4; sb a2, 0(t6)
    addi    t4, t4, 1; bltu t4, t5, 5b
    li      t4, 1; sb t4, 6(t2)
    ret
3:  addi    t2, t2, TS_GW_STRIDE
    addi    t3, t3, 1; j 1b
4:  ret
.size mc_timesync_learn_pub, .-mc_timesync_learn_pub

/* Upsert gateway slot & route: a0=node, a1=pkt, a2=prefix6, a3=pub32_or_null */
_ts_upsert_gw_route:
    addi    sp, sp, -32
    sw      ra, 28(sp)
    sw      s0, 24(sp)
    sw      s1, 20(sp)
    sw      s2, 16(sp)
    sw      s3, 12(sp)
    sw      s4, 8(sp)
    mv      s0, a0
    mv      s1, a1
    mv      s2, a2
    mv      s3, a3

    la      t0, g_ts_ctx
    lbu     t1, 31(t0)
    la      s4, g_ts_gateways
    li      t2, 0
.Ltug_find:
    bgeu    t2, t1, .Ltug_alloc
    li      t3, 0; li t4, 6
1:  add     t5, s4, t3; lbu t5, 0(t5)
    add     t6, s2, t3; lbu t6, 0(t6)
    bne     t5, t6, .Ltug_fnxt
    addi    t3, t3, 1; bltu t3, t4, 1b
    j       .Ltug_fill
.Ltug_fnxt:
    addi    s4, s4, TS_GW_STRIDE
    addi    t2, t2, 1; j .Ltug_find

.Ltug_alloc:
    li      t3, TS_GW_MAX
    bgeu    t1, t3, .Ltug_evict
    addi    t2, t1, 1
    sb      t2, 31(t0)
    j       .Ltug_init
.Ltug_evict:
    la      s4, g_ts_gateways
    mv      t2, s4
    lw      t3, 108(s4)
    li      t4, 1
    addi    t5, s4, TS_GW_STRIDE
2:  li      t6, TS_GW_MAX
    bgeu    t4, t6, 3f
    lw      a4, 108(t5)
    bgeu    a4, t3, 4f
    mv      t3, a4; mv t2, t5
4:  addi    t5, t5, TS_GW_STRIDE
    addi    t4, t4, 1; j 2b
3:  mv      s4, t2

.Ltug_init:
    sb      zero, 6(s4)
    sb      zero, 7(s4)
    li      t3, 0; li t4, 6
5:  add     t5, s2, t3; lbu t5, 0(t5)
    add     t6, s4, t3; sb  t5, 0(t6)
    addi    t3, t3, 1; bltu t3, t4, 5b

.Ltug_fill:
    beqz    s3, .Ltug_try_lookup
    li      t3, 0; li t4, 32
6:  add     t5, s3, t3; lbu t5, 0(t5)
    addi    t6, s4, 8; add t6, t6, t3; sb t5, 0(t6)
    addi    t3, t3, 1; bltu t3, t4, 6b
    li      t3, 1; sb t3, 6(s4)
    j       .Ltug_route

.Ltug_try_lookup:
    lbu     t3, 6(s4)
    bnez    t3, .Ltug_route
    lw      t0, NODE_OFF_NEIGHBOR_COUNT(s0)
    li      t1, NEIGHBOR_MAX
    bleu    t0, t1, 7f; mv t0, t1
7:  addi    t1, s0, NODE_OFF_NEIGHBORS
    li      t2, 0
.Ltug_nblp:
    bgeu    t2, t0, .Ltug_try_comp
    li      t3, 0; li t4, 6
8:  add     t5, t1, t3; lbu t5, 0(t5)
    add     t6, s4, t3; lbu t6, 0(t6)
    bne     t5, t6, 9f
    addi    t3, t3, 1; bltu t3, t4, 8b
    li      t3, 0; li t4, 32
10: add     t5, t1, t3; lbu t5, 0(t5)
    addi    t6, s4, 8; add t6, t6, t3; sb t5, 0(t6)
    addi    t3, t3, 1; bltu t3, t4, 10b
    li      t3, 1; sb t3, 6(s4)
    j       .Ltug_route
9:  addi    t1, t1, NEIGHBOR_STRIDE
    addi    t2, t2, 1; j .Ltug_nblp

.Ltug_try_comp:
    la      t0, mc_companion_find_pub_by_prefix6
    beqz    t0, .Ltug_route
    mv      a0, s4
    addi    a1, s4, 8
    jalr    ra, t0, 0
    beqz    a0, .Ltug_route
    li      t3, 1; sb t3, 6(s4)

.Ltug_route:
    beqz    s1, .Ltug_done
    lbu     t0, PKT_OFF_HEADER(s1)
    andi    t0, t0, MC_PH_ROUTE_MASK
    li      t1, MC_ROUTE_FLOOD
    beq     t0, t1, .Ltug_rflood
    beqz    t0, .Ltug_rflood            /* MC_ROUTE_TRANSPORT_FLOOD == 0 */
    sb      zero, 40(s4)
    li      t1, 1; sb t1, 7(s4)
    j       .Ltug_stamp
.Ltug_rflood:
    lbu     t0, PKT_OFF_PATH_LEN(s1)
    sb      t0, 40(s4)
    srli    t1, t0, 6
    li      t2, 3
    beq     t1, t2, .Ltug_done
    addi    t1, t1, 1
    andi    t0, t0, MC_PATH_HASH_COUNT_MASK
    mul     t1, t0, t1
    li      t2, MC_MAX_PATH_SIZE
    bleu    t1, t2, 1f; mv t1, t2
1:  addi    t2, s1, PKT_OFF_PATH
    addi    t3, s4, 41
    li      t4, 0
2:  bgeu    t4, t1, 3f
    add     t5, t2, t4; lbu t5, 0(t5)
    add     t6, t3, t4; sb  t5, 0(t6)
    addi    t4, t4, 1; j 2b
3:  li      t1, 1; sb t1, 7(s4)
.Ltug_stamp:
    lw      t0, NODE_OFF_UPTIME_MS(s0)
    sw      t0, 108(s4)
.Ltug_done:
    lw      ra, 28(sp)
    lw      s0, 24(sp)
    lw      s1, 20(sp)
    lw      s2, 16(sp)
    lw      s3, 12(sp)
    lw      s4, 8(sp)
    addi    sp, sp, 32
    ret

/* Commit trusted est_ms: a0=est_lo, a1=est_hi, a2=node -> a0 = 1/0 */
_ts_commit_trusted:
    addi    sp, sp, -32
    sw      ra, 28(sp)
    sw      s0, 24(sp)
    sw      s1, 20(sp)
    sw      s2, 16(sp)
    sw      s3, 12(sp)
    mv      s0, a0
    mv      s1, a1
    mv      s2, a2
    la      s3, g_ts_ctx

    lbu     t0, 17(s3)
    li      t1, TIME_CLOCK_TRUSTED
    bne     t0, t1, .Ltct_ok

    lw      t2, 0(s3)
    lw      t3, 4(s3)
    /* |est - cur| */
    bltu    s1, t3, .Ltct_neg
    bgtu    s1, t3, .Ltct_pos
    bltu    s0, t2, .Ltct_neg
.Ltct_pos:
    sub     t0, s0, t2
    sltu    t4, s0, t2
    sub     t1, s1, t3
    sub     t1, t1, t4
    j       .Ltct_chk_win
.Ltct_neg:
    sub     t0, t2, s0
    sltu    t4, t2, s0
    sub     t1, t3, s1
    sub     t1, t1, t4
.Ltct_chk_win:
    bnez    t1, .Ltct_rej
    lw      t2, NODE_OFF_UPTIME_MS(s2)
    lw      t3, 12(s3)
    sub     t2, t2, t3
    li      t3, 200
    divu    t2, t2, t3
    li      t3, 30000
    add     t2, t2, t3
    bgtu    t0, t2, .Ltct_rej

.Ltct_ok:
    sw      s0, 0(s3)
    sw      s1, 4(s3)
    mv      a0, s0
    mv      a1, s1
    call    _ts_u64_div1000
    sw      a0, NODE_OFF_RTC_SEC(s2)
    sw      a0, 8(s3)
    li      t0, TIME_CLOCK_TRUSTED
    sb      t0, 17(s3)
    lw      t0, NODE_OFF_UPTIME_MS(s2)
    sw      t0, 12(s3)
    sb      zero, 19(s3)
    li      a0, 1
    j       .Ltct_ret
.Ltct_rej:
    li      a0, 0
.Ltct_ret:
    lw      ra, 28(sp)
    lw      s0, 24(sp)
    lw      s1, 20(sp)
    lw      s2, 16(sp)
    lw      s3, 12(sp)
    addi    sp, sp, 32
    ret

/* u32 mc_timesync_rx_packet(NodeState *node, const Packet *pkt) -> 0/1/2 */
.globl mc_timesync_rx_packet
.type mc_timesync_rx_packet, @function
mc_timesync_rx_packet:
    addi    sp, sp, -256                /* 0..7 tok_ms, 16..207 plain_buf, 216..255 saved */
    sw      ra, 252(sp)
    sw      s0, 248(sp)
    sw      s1, 244(sp)
    sw      s2, 240(sp)
    sw      s3, 236(sp)
    sw      s4, 232(sp)
    sw      s5, 228(sp)
    sw      s6, 224(sp)
    sw      s7, 220(sp)

    beqz    a0, .Ltsrx_ret0
    beqz    a1, .Ltsrx_ret0
    mv      s0, a0                      /* node */
    mv      s1, a1                      /* pkt */

    call    _ts_sync_from_node
    call    mc_timesync_get_mode
    mv      s2, a0                      /* mode */

    lbu     t0, PKT_OFF_HEADER(s1)
    srli    s3, t0, MC_PH_TYPE_SHIFT
    andi    s3, s3, MC_PH_TYPE_MASK

    li      t1, MC_PT_GRP_DATA; beq s3, t1, .Ltsrx_grp
    li      t1, MC_PT_ADVERT;   beq s3, t1, .Ltsrx_adv
    li      t1, MC_PT_RESPONSE; beq s3, t1, .Ltsrx_resp
    li      t1, MC_PT_PATH;     beq s3, t1, .Ltsrx_resp
    j       .Ltsrx_ret0

.Ltsrx_adv:
    li      t0, TIME_MODE_OFF
    beq     s2, t0, .Ltsrx_ret0
    lhu     t0, PKT_OFF_PAYLOAD_LEN(s1)
    li      t1, 103
    bltu    t0, t1, .Ltsrx_ret0
    addi    t0, t0, -100
    addi    t1, s1, (PKT_OFF_PAYLOAD + 100)
    lbu     t2, 0(t1)
    andi    t3, t2, MC_ADV_FEAT1_MASK
    beqz    t3, .Ltsrx_ret0
    li      t3, 1
    andi    t4, t2, MC_ADV_LATLON_MASK
    beqz    t4, 1f; addi t3, t3, 8
1:  addi    t4, t3, 2
    bgtu    t4, t0, .Ltsrx_ret0
    add     t4, t1, t3
    lbu     t5, 0(t4)
    lbu     t6, 1(t4)
    slli    t6, t6, 8
    or      t5, t5, t6
    li      t6, FEAT1_TIME_SERVER
    and     t5, t5, t6
    beqz    t5, .Ltsrx_ret0
    mv      a0, s0
    mv      a1, s1
    addi    a2, s1, PKT_OFF_PAYLOAD
    mv      a3, a2
    call    _ts_upsert_gw_route
    j       .Ltsrx_ret0

.Ltsrx_grp:
    lhu     s4, PKT_OFF_PAYLOAD_LEN(s1)
    li      t0, TIME_BEACON_MIN_RAW_LEN
    bltu    s4, t0, .Ltsrx_ret0
    li      t0, MC_MAX_PACKET_PAYLOAD
    bgtu    s4, t0, .Ltsrx_ret0
    lbu     t0, PKT_OFF_PAYLOAD(s1)
    li      t1, TIME_CHAN_HASH
    bne     t0, t1, .Ltsrx_ret0

    la      a0, .Ls_time_chan_secret32
    addi    a1, sp, 16
    addi    a2, s1, (PKT_OFF_PAYLOAD + 1)
    addi    a3, s4, -1
    call    mc_mac_then_decrypt
    li      t0, TIME_BEACON_PLAIN_LEN
    blt     a0, t0, .Ltsrx_ret0

    lbu     t0, 16(sp)
    lbu     t1, 17(sp); slli t1, t1, 8; or t0, t0, t1
    li      t1, TIME_BEACON_DATA_TYPE
    bne     t0, t1, .Ltsrx_ret0
    lbu     t0, 18(sp)
    li      t1, TIME_BEACON_PAYLOAD_LEN
    bne     t0, t1, .Ltsrx_ret0

    la      s5, g_ts_ctx
    lbu     t0, 18(s5)
    bnez    t0, 1f
    la      a1, .Ls_time_server_pub32
    j       2f
1:  addi    a1, s5, 40
2:  addi    a0, sp, 25
    li      a2, 0
    mv      a3, sp
    call    mc_timesync_verify_token
    li      t0, 1
    bne     a0, t0, .Ltsrx_ret0

.weak mc_timeserve_on_beacon_heard
    li      t0, 1; sb t0, 30(s5)
    lw      t0, NODE_OFF_UPTIME_MS(s0); sw t0, 32(s5)
    la      t0, mc_timeserve_on_beacon_heard
    beqz    t0, 1f
    mv      a0, s0
    addi    a1, sp, 19
    jalr    ra, t0, 0
1:
    li      t0, TIME_MODE_OFF
    beq     s2, t0, .Ltsrx_ret1

    mv      a0, s0
    mv      a1, s1
    addi    a2, sp, 19
    li      a3, 0
    call    _ts_upsert_gw_route

    lbu     t0, PKT_OFF_HEADER(s1)
    andi    t1, t0, MC_PH_ROUTE_MASK
    li      s6, 0                       /* hops */
    li      t2, 2
    beqz    t1, 1f                      /* TRANSPORT_FLOOD */
    li      t3, MC_ROUTE_TRANSPORT_DIRECT
    bne     t1, t3, 2f
1:  addi    t2, t2, 4
2:  lbu     t3, PKT_OFF_PATH_LEN(s1)
    srli    t4, t3, 6; addi t4, t4, 1
    andi    t3, t3, MC_PATH_HASH_COUNT_MASK
    mul     t4, t3, t4
    li      t5, MC_ROUTE_FLOOD
    beq     t1, t5, 3f
    bnez    t1, 4f
3:  mv      s6, t3
4:  add     a1, t2, t4
    add     a1, a1, s4
    addi    a0, s0, NODE_OFF_RADIO
    call    mc_radio_airtime_ms

    addi    t0, s6, 1
    li      t1, TIME_MAX_CORRECTED_HOPS
    bleu    t0, t1, 5f; mv t0, t1
5:  mul     t0, a0, t0                  /* lag_ms */

    lw      s4, 0(sp)
    lw      s7, 4(sp)
    add     t1, s4, t0
    sltu    t2, t1, s4
    mv      s4, t1
    add     s7, s7, t2                  /* s7:s4 = est_ms */

    lw      t2, 0(s5)                   /* cur_lo */
    lw      t3, 4(s5)                   /* cur_hi */
    sub     t4, t2, s4
    sw      t4, 36(s5)

    addi    t0, t2, TIME_MIN_STEP_MS
    sltu    t1, t0, t2
    add     t1, t3, t1
    bltu    s7, t1, .Ltsrx_b_behind
    bgtu    s7, t1, .Ltsrx_b_step
    bltu    s4, t0, .Ltsrx_b_behind

.Ltsrx_b_step:
    mv      a0, s4
    mv      a1, s7
    mv      a2, s0
    call    _ts_commit_trusted
    beqz    a0, .Ltsrx_ret1
    li      t0, 1; sb t0, 20(s5)
    sb      s6, 21(s5)
    sh      zero, 22(s5)
    j       .Ltsrx_ret2

.Ltsrx_b_behind:
    li      t0, TIME_AHEAD_MS
    add     t0, s4, t0
    sltu    t1, t0, s4
    add     t1, s7, t1
    bltu    t3, t1, .Ltsrx_b_approx
    bgtu    t3, t1, .Ltsrx_b_ahead
    bleu    t2, t0, .Ltsrx_b_approx
.Ltsrx_b_ahead:
    li      t0, TIME_MODE_AUTO
    bne     s2, t0, .Ltsrx_ret1
    li      t0, 1; sb t0, 19(s5)
    j       .Ltsrx_ret1

.Ltsrx_b_approx:
    lbu     t0, 17(s5)
    bnez    t0, .Ltsrx_ret1
    li      t0, TIME_CLOCK_APPROX; sb t0, 17(s5)
    j       .Ltsrx_ret1

.Ltsrx_resp:
    la      s5, g_ts_pending
    lbu     t0, 0(s5)
    beqz    t0, .Ltsrx_ret0
    lhu     s4, PKT_OFF_PAYLOAD_LEN(s1)
    li      t0, 20; bltu s4, t0, .Ltsrx_ret0
    li      t0, MC_MAX_PACKET_PAYLOAD; bgtu s4, t0, .Ltsrx_ret0

    lbu     t0, (PKT_OFF_PAYLOAD + 0)(s1)
    lbu     t1, NODE_OFF_PUB_KEY(s0)
    bne     t0, t1, .Ltsrx_ret0
    lbu     t0, (PKT_OFF_PAYLOAD + 1)(s1)
    lbu     t1, 20(s5)
    bne     t0, t1, .Ltsrx_ret0

    addi    a0, s5, 52
    addi    a1, sp, 16
    addi    a2, s1, (PKT_OFF_PAYLOAD + 2)
    addi    a3, s4, -2
    call    mc_mac_then_decrypt
    li      t0, 5
    blt     a0, t0, .Ltsrx_ret0

    addi    s6, sp, 16                  /* data */
    mv      s7, a0                      /* len */
    li      t0, MC_PT_PATH
    bne     s3, t0, .Ltsrx_chk_ans

    lbu     t0, 0(s6)
    srli    t1, t0, 6
    li      t2, 3; beq t1, t2, .Ltsrx_ret0
    addi    t1, t1, 1
    andi    t0, t0, MC_PATH_HASH_COUNT_MASK
    mul     t1, t0, t1
    li      t2, MC_MAX_PATH_SIZE; bgtu t1, t2, .Ltsrx_ret0
    addi    t1, t1, 1
    bgeu    t1, s7, .Ltsrx_ret0
    add     t2, s6, t1; lbu t0, 0(t2); andi t0, t0, 0x0F
    li      t2, MC_PT_RESPONSE; bne t0, t2, .Ltsrx_ret0
    addi    t1, t1, 1
    add     s6, s6, t1
    sub     s7, s7, t1
    li      t0, 5; blt s7, t0, .Ltsrx_ret0

.Ltsrx_chk_ans:
    lbu     t0, 0(s6)
    lbu     t1, 1(s6); slli t1, t1, 8;  or t0, t0, t1
    lbu     t1, 2(s6); slli t1, t1, 16; or t0, t0, t1
    lbu     t1, 3(s6); slli t1, t1, 24; or t0, t0, t1
    lw      t1, 4(s5)
    bne     t0, t1, .Ltsrx_ret0

    sb      zero, 0(s5)                 /* consume pending */
    lbu     t0, 4(s6)
    bnez    t0, .Ltsrx_ret1
    li      t0, (5 + TIME_TOKEN_LEN)
    bltu    s7, t0, .Ltsrx_ret1

    lw      t0, NODE_OFF_UPTIME_MS(s0)
    lw      t1, 8(s5)
    sub     s4, t0, t1                  /* rtt_ms */
    li      t1, TIME_MAX_RTT_MS
    bgtu    s4, t1, .Ltsrx_ret1

    la      s3, g_ts_ctx
    lbu     t0, 18(s3)
    bnez    t0, 1f
    la      a1, .Ls_time_server_pub32
    j       2f
1:  addi    a1, s3, 40
2:  addi    a0, s6, 5
    addi    a2, s5, 12
    mv      a3, sp
    call    mc_timesync_verify_token
    li      t0, 1
    bne     a0, t0, .Ltsrx_ret1

    lw      a0, 0(sp)
    lw      a1, 4(sp)
    srli    t0, s4, 1
    add     t1, a0, t0
    sltu    t2, t1, a0
    mv      a0, t1
    add     a1, a1, t2
    mv      a2, s0
    call    _ts_commit_trusted
    beqz    a0, .Ltsrx_ret1
    li      t0, 2; sb t0, 20(s3)
    lbu     t0, 1(s5); sb t0, 21(s3)
    sh      s4, 22(s3)
    j       .Ltsrx_ret2

.Ltsrx_ret2:
    li      a0, 2; j .Ltsrx_out
.Ltsrx_ret1:
    li      a0, 1; j .Ltsrx_out
.Ltsrx_ret0:
    li      a0, 0
.Ltsrx_out:
    lw      ra, 252(sp)
    lw      s0, 248(sp)
    lw      s1, 244(sp)
    lw      s2, 240(sp)
    lw      s3, 236(sp)
    lw      s4, 232(sp)
    lw      s5, 228(sp)
    lw      s6, 224(sp)
    lw      s7, 220(sp)
    addi    sp, sp, 256
    ret
.size mc_timesync_rx_packet, .-mc_timesync_rx_packet

/* u32 mc_timesync_build_req(NodeState *node, Packet *out_pkt) -> 1/0 */
.globl mc_timesync_build_req
.type mc_timesync_build_req, @function
mc_timesync_build_req:
    addi    sp, sp, -176
    sw      ra, 172(sp)
    sw      s0, 168(sp)
    sw      s1, 164(sp)
    sw      s2, 160(sp)
    sw      s3, 156(sp)
    sw      s4, 152(sp)
    sw      s5, 148(sp)
    sw      s6, 144(sp)
    sw      s7, 140(sp)

    beqz    a0, .Ltsreq_fail
    beqz    a1, .Ltsreq_fail
    mv      s0, a0
    mv      s1, a1

    la      s2, g_ts_ctx
    lbu     s3, 31(s2)
    beqz    s3, .Ltsreq_fail

    la      s4, g_ts_gateways
    li      s5, 0
.Ltsreq_res:
    bgeu    s5, s3, .Ltsreq_pick
    lbu     t0, 6(s4)
    bnez    t0, 2f
    la      t0, mc_companion_find_pub_by_prefix6
    beqz    t0, 2f
    mv      a0, s4
    addi    a1, s4, 8
    jalr    ra, t0, 0
    beqz    a0, 2f
    li      t0, 1; sb t0, 6(s4)
2:  addi    s4, s4, TS_GW_STRIDE
    addi    s5, s5, 1; j .Ltsreq_res

.Ltsreq_pick:
    la      s4, g_ts_gateways
    li      s5, 0                       /* best_ptr */
    li      s6, 255                     /* best_hops */
    li      s7, 0
.Ltsreq_plp:
    bgeu    s7, s3, .Ltsreq_picked
    lbu     t0, 6(s4); beqz t0, .Ltsreq_pnxt
    lbu     t0, 7(s4); beqz t0, .Ltsreq_pnxt
    lbu     t1, 40(s4); andi t1, t1, MC_PATH_HASH_COUNT_MASK
    bltu    t1, s6, .Ltsreq_pwin
    bne     t1, s6, .Ltsreq_pnxt
    beqz    s5, .Ltsreq_pwin
    lw      t2, 108(s4); lw t3, 108(s5)
    bleu    t2, t3, .Ltsreq_pnxt
.Ltsreq_pwin:
    mv      s5, s4; mv s6, t1
.Ltsreq_pnxt:
    addi    s4, s4, TS_GW_STRIDE
    addi    s7, s7, 1; j .Ltsreq_plp

.Ltsreq_picked:
    beqz    s5, .Ltsreq_fail
    la      s4, g_ts_pending
    addi    a0, s0, NODE_OFF_PRV_KEY
    addi    a1, s5, 8
    addi    a2, s4, 52
    call    mc_ed25519_key_exchange
    beqz    a0, .Ltsreq_fail

    la      t0, hal_rng_fill
    beqz    t0, .Ltsreq_prng
    mv      a0, sp
    li      a1, 12
    jalr    ra, t0, 0
    j       .Ltsreq_have_rng
.Ltsreq_prng:
    lw      t0, 84(s4); addi t0, t0, 1; sw t0, 84(s4)
    addi    t1, sp, 32
    sw      t0, 0(t1)
    lw      t0, NODE_OFF_UPTIME_MS(s0); sw t0, 4(t1)
    addi    t2, s0, NODE_OFF_PUB_KEY
    li      t3, 0; li t4, 32
1:  add     t5, t2, t3; lbu t5, 0(t5); addi t6, t1, 8; add t6, t6, t3; sb t5, 0(t6)
    addi    t3, t3, 1; bltu t3, t4, 1b
    mv      a0, t1; li a1, 40; mv a2, sp
    call    mc_sha256

.Ltsreq_have_rng:
    addi    s2, sp, 32                  /* plain */
    lw      t0, 0(sp)
    bnez    t0, 1f; li t0, 1
1:  sw      t0, 4(s4)
    sb      t0, 0(s2)
    srli    t1, t0, 8;  sb t1, 1(s2)
    srli    t1, t0, 16; sb t1, 2(s2)
    srli    t1, t0, 24; sb t1, 3(s2)
    li      t0, ANON_REQ_TYPE_TIME; sb t0, 4(s2)

    lbu     s3, 40(s5)                  /* reply_path_len */
    sb      s3, 5(s2)
    srli    s7, s3, 6; addi s7, s7, 1   /* hash_size */
    andi    s6, s3, MC_PATH_HASH_COUNT_MASK /* hops */
    mul     t2, s6, s7
    li      t3, MC_MAX_PATH_SIZE
    bleu    t2, t3, 2f; mv t2, t3
2:  addi    t3, s5, 41
    addi    t4, s2, 6
    li      t0, 0
3:  bgeu    t0, t2, 4f
    add     t1, t3, t0; lbu t1, 0(t1)
    add     t5, t4, t0; sb  t1, 0(t5)
    addi    t0, t0, 1; j 3b
4:  add     t4, t4, t2
    li      t0, 0; li t5, 8
5:  addi    t1, sp, 4; add t1, t1, t0; lbu t1, 0(t1)
    add     t6, t4, t0; sb t1, 0(t6)
    addi    t6, s4, 12; add t6, t6, t0; sb t1, 0(t6)
    addi    t0, t0, 1; bltu t0, t5, 5b

    addi    a3, t2, 14
    sw      zero, 0(s1); sw zero, 4(s1); sw zero, 8(s1)
    addi    a0, s4, 52
    addi    a1, s1, (PKT_OFF_PAYLOAD + 33)
    mv      a2, s2
    call    mc_encrypt_then_mac
    beqz    a0, .Ltsreq_fail

    addi    a0, a0, 33
    sh      a0, PKT_OFF_PAYLOAD_LEN(s1)
    li      t0, ((MC_PT_ANON_REQ << 2) | MC_ROUTE_DIRECT)
    sb      t0, PKT_OFF_HEADER(s1)

    lbu     t0, 8(s5); sb t0, PKT_OFF_PAYLOAD(s1)
    addi    t1, s0, NODE_OFF_PUB_KEY
    addi    t2, s1, (PKT_OFF_PAYLOAD + 1)
    li      t3, 0; li t4, 32
6:  add     t5, t1, t3; lbu t5, 0(t5); add t6, t2, t3; sb t5, 0(t6)
    addi    t3, t3, 1; bltu t3, t4, 6b

    bnez    s6, .Ltsreq_rev
    sb      zero, PKT_OFF_PATH_LEN(s1)
    j       .Ltsreq_arm
.Ltsreq_rev:
    sb      s3, PKT_OFF_PATH_LEN(s1)
    addi    t1, s1, PKT_OFF_PATH
    addi    t2, s5, 41
    li      t0, 0
.Ltsreq_rev_lp:
    bgeu    t0, s6, .Ltsreq_arm
    addi    t3, s6, -1
    sub     t3, t3, t0
    mul     t3, t3, s7
    add     t3, t2, t3
    li      t4, 0
7:  add     t5, t3, t4; lbu t5, 0(t5); add t6, t1, t4; sb t5, 0(t6)
    addi    t4, t4, 1; bltu t4, s7, 7b
    add     t1, t1, s7
    addi    t0, t0, 1; j .Ltsreq_rev_lp

.Ltsreq_arm:
    addi    t1, s5, 8; addi t2, s4, 20; li t3, 0; li t4, 32
8:  add     t5, t1, t3; lbu t5, 0(t5); add t6, t2, t3; sb t5, 0(t6)
    addi    t3, t3, 1; bltu t3, t4, 8b
    lw      t0, NODE_OFF_UPTIME_MS(s0); sw t0, 8(s4)
    sb      s6, 1(s4)
    li      t0, 1; sb t0, 0(s4)
    la      t1, g_ts_ctx; sb zero, 19(t1)
    li      a0, 1
    j       .Ltsreq_out

.Ltsreq_fail:
    li      a0, 0
.Ltsreq_out:
    lw      ra, 172(sp)
    lw      s0, 168(sp)
    lw      s1, 164(sp)
    lw      s2, 160(sp)
    lw      s3, 156(sp)
    lw      s4, 152(sp)
    lw      s5, 148(sp)
    lw      s6, 144(sp)
    lw      s7, 140(sp)
    addi    sp, sp, 176
    ret
.size mc_timesync_build_req, .-mc_timesync_build_req

/* u32 mc_timesync_poll(NodeState *node, Packet *out_pkt) -> 1/0 */
.globl mc_timesync_poll
.type mc_timesync_poll, @function
mc_timesync_poll:
    addi    sp, sp, -16
    sw      ra, 12(sp)
    sw      s0, 8(sp)
    sw      s1, 4(sp)
    mv      s0, a0
    mv      s1, a1
    la      t0, g_ts_pending
    lbu     t1, 0(t0)
    beqz    t1, 1f
    lw      t2, NODE_OFF_UPTIME_MS(s0)
    lw      t3, 8(t0)
    sub     t2, t2, t3
    li      t3, TIME_MAX_RTT_MS
    bleu    t2, t3, 2f
    sb      zero, 0(t0)
1:  la      t0, g_ts_ctx
    lbu     t1, 19(t0)
    beqz    t1, 2f
    call    mc_timesync_get_mode
    li      t0, TIME_MODE_AUTO
    bne     a0, t0, 2f
    mv      a0, s0
    mv      a1, s1
    lw      ra, 12(sp)
    lw      s0, 8(sp)
    lw      s1, 4(sp)
    addi    sp, sp, 16
    j       mc_timesync_build_req
2:  li      a0, 0
    lw      ra, 12(sp)
    lw      s0, 8(sp)
    lw      s1, 4(sp)
    addi    sp, sp, 16
    ret
.size mc_timesync_poll, .-mc_timesync_poll
