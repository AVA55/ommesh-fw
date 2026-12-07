/* ============================================================================
 * MeshCore Pure Assembly — RISC-V RV32IMAC (ILP32) Signed Time Gateway
 * Implements meshcore-rs TimeServe (timeserve.rs) wire parity:
 *   - #time GRP_DATA (0xFF01) signed beacon builder & periodic scheduler
 *   - Immediate manual beacon trigger ("time beacon")
 *   - Remote ANON_REQ (0x1E) async handler & RESPONSE (0x01) reply builder
 *   - Gateway CLI ("time beacon", "get/set time.{serve,beacon,server}")
 * ============================================================================ */

#include "meshcore_consts.inc"

    .weak hal_rng_fill
    .weak mc_wifi_rt_timefetch_online
    .weak mc_wifi_rt_timefetch_start
    .weak mc_wifi_rt_timefetch_take
    .weak mc_timesync_note_set
    .weak g_ts_ctx

.equ TSRV_OFF_ENABLED,          0
.equ TSRV_OFF_BEACONS,          1
.equ TSRV_OFF_INIT,             2
.equ TSRV_OFF_BEACON_ST,        3
.equ TSRV_OFF_NEXT_MS,          4
.equ TSRV_OFF_ASKED_MS,         8
.equ TSRV_OFF_HEARD_MS,         12
.equ TSRV_OFF_SENT_CNT,         16
.equ TSRV_OFF_BNONCE,           20
.equ TSRV_OFF_SERVER,           28
.equ TSRV_STATE_SIZE,           96

.equ TSW_MAX,                   4
.equ TSW_STRIDE,                128
.equ TSW_OFF_ACTIVE,            0
.equ TSW_OFF_PATH_LEN,          1
.equ TSW_OFF_SENDER_HASH,       2
.equ TSW_OFF_TAG,               4
.equ TSW_OFF_UNTIL_MS,          8
.equ TSW_OFF_NONCE,             12
.equ TSW_OFF_SECRET,            20
.equ TSW_OFF_PATH,              52

.equ TSRV_FIRST_BEACON_MS,      300000
.equ TSRV_RETRY_MS,             60000
.equ TSRV_FETCH_WAIT_MS,        10000
.equ TSRV_BUSY_RETRY_SECS,      60

    .section .text.mc_timeserve, "ax", @progbits

/* Internal: u32 _tsrv_u64_div1000(a0=lo, a1=hi) -> a0=secs */
    .type _tsrv_u64_div1000, @function
_tsrv_u64_div1000:
    li      t0, 0
    li      t1, 1000
    li      t2, 64
1:  srli    t3, a0, 31
    slli    a0, a0, 1
    srli    t4, a1, 31
    slli    a1, a1, 1
    or      a1, a1, t3
    slli    t0, t0, 1
    or      t0, t0, t4
    bltu    t0, t1, 2f
    sub     t0, t0, t1
    addi    a0, a0, 1
2:  addi    t2, t2, -1
    bnez    t2, 1b
    ret

/* Internal: u32 _tsrv_period_ms(a0=beacons) -> a0 */
    .type _tsrv_period_ms, @function
_tsrv_period_ms:
    li      t0, 1
    bgeu    a0, t0, 1f
    li      a0, 1
1:  li      t0, 24
    bleu    a0, t0, 2f
    li      a0, 24
2:  la      t1, .Ls_tsrv_periods
    slli    a0, a0, 2
    add     t1, t1, a0
    lw      a0, 0(t1)
    ret

/* Internal: u32 _tsrv_spread_ms(a0=node) -> a0 */
    .type _tsrv_spread_ms, @function
_tsrv_spread_ms:
    beqz    a0, 1f
    lbu     t0, (NODE_OFF_PUB_KEY + 0)(a0)
    lbu     t1, (NODE_OFF_PUB_KEY + 1)(a0)
    slli    t1, t1, 8
    or      a0, t0, t1
    li      t0, 0x7FFF
    and     a0, a0, t0
    ret
1:  li      a0, 0
    ret

/* Internal: void _tsrv_ensure_init(a0=node) */
    .type _tsrv_ensure_init, @function
_tsrv_ensure_init:
    addi    sp, sp, -16
    sw      ra, 12(sp)
    sw      s0, 8(sp)
    sw      s1, 4(sp)
    mv      s0, a0
    la      s1, g_tserve
    lbu     t0, TSRV_OFF_INIT(s1)
    bnez    t0, 2f
    li      t0, 1
    sb      t0, TSRV_OFF_INIT(s1)
    li      t0, 4
    sb      t0, TSRV_OFF_BEACONS(s1)
    la      t1, .Ls_tsrv_def_srv
    addi    t2, s1, TSRV_OFF_SERVER
1:  lbu     t0, 0(t1)
    sb      t0, 0(t2)
    addi    t1, t1, 1
    addi    t2, t2, 1
    bnez    t0, 1b
    mv      a0, s0
    call    _tsrv_spread_ms
    li      t1, 0
    beqz    s0, 3f
    lw      t1, NODE_OFF_UPTIME_MS(s0)
3:  li      t2, TSRV_FIRST_BEACON_MS
    add     a0, a0, t2
    add     a0, a0, t1
    sw      a0, TSRV_OFF_NEXT_MS(s1)
2:  lw      s1, 4(sp)
    lw      s0, 8(sp)
    lw      ra, 12(sp)
    addi    sp, sp, 16
    ret

    .globl mc_timeserve_init
    .type mc_timeserve_init, @function
mc_timeserve_init:
    j       _tsrv_ensure_init
    .size mc_timeserve_init, . - mc_timeserve_init

    .globl mc_timeserve_set_enabled
    .type mc_timeserve_set_enabled, @function
mc_timeserve_set_enabled:
    addi    sp, sp, -32
    sw      ra, 28(sp)
    sw      s0, 24(sp)
    sw      s1, 20(sp)
    sw      s2, 16(sp)
    mv      s0, a0
    mv      s1, a1
    call    _tsrv_ensure_init
    la      s2, g_tserve
    lbu     t0, TSRV_OFF_ENABLED(s2)
    snez    t1, s1
    sb      t1, TSRV_OFF_ENABLED(s2)
    beqz    t1, 1f
    bnez    t0, 1f
    mv      a0, s0
    call    _tsrv_spread_ms
    li      t1, 0
    beqz    s0, 2f
    lw      t1, NODE_OFF_UPTIME_MS(s0)
2:  li      t2, TSRV_FIRST_BEACON_MS
    add     a0, a0, t2
    add     a0, a0, t1
    sw      a0, TSRV_OFF_NEXT_MS(s2)
1:  lw      s2, 16(sp)
    lw      s1, 20(sp)
    lw      s0, 24(sp)
    lw      ra, 28(sp)
    addi    sp, sp, 32
    ret
    .size mc_timeserve_set_enabled, . - mc_timeserve_set_enabled

    .globl mc_timeserve_is_serving
    .type mc_timeserve_is_serving, @function
mc_timeserve_is_serving:
    la      t0, g_tserve
    lbu     a0, TSRV_OFF_ENABLED(t0)
    ret
    .size mc_timeserve_is_serving, . - mc_timeserve_is_serving

    .globl mc_timeserve_set_beacons
    .type mc_timeserve_set_beacons, @function
mc_timeserve_set_beacons:
    addi    sp, sp, -16
    sw      ra, 12(sp)
    sw      s0, 8(sp)
    mv      s0, a0
    li      a0, 0
    call    _tsrv_ensure_init
    li      t0, 24
    bleu    s0, t0, 1f
    li      s0, 24
1:  la      t0, g_tserve
    sb      s0, TSRV_OFF_BEACONS(t0)
    lw      s0, 8(sp)
    lw      ra, 12(sp)
    addi    sp, sp, 16
    ret
    .size mc_timeserve_set_beacons, . - mc_timeserve_set_beacons

    .globl mc_timeserve_set_server
    .type mc_timeserve_set_server, @function
mc_timeserve_set_server:
    addi    sp, sp, -16
    sw      ra, 12(sp)
    sw      s0, 8(sp)
    sw      s1, 4(sp)
    mv      s0, a0
    mv      s1, a1
    li      a0, 0
    call    _tsrv_ensure_init
    beqz    s0, 2f
    beqz    s1, 2f
    li      t0, 63
    bleu    s1, t0, 3f
    li      s1, 63
3:  la      t1, g_tserve
    addi    t1, t1, TSRV_OFF_SERVER
    li      t2, 0
1:  bgeu    t2, s1, 4f
    add     t3, s0, t2
    lbu     t3, 0(t3)
    add     t4, t1, t2
    sb      t3, 0(t4)
    addi    t2, t2, 1
    j       1b
4:  add     t4, t1, t2
    sb      zero, 0(t4)
2:  lw      s1, 4(sp)
    lw      s0, 8(sp)
    lw      ra, 12(sp)
    addi    sp, sp, 16
    ret
    .size mc_timeserve_set_server, . - mc_timeserve_set_server

    .globl mc_timeserve_trigger_beacon
    .type mc_timeserve_trigger_beacon, @function
mc_timeserve_trigger_beacon:
    addi    sp, sp, -16
    sw      ra, 12(sp)
    call    _tsrv_ensure_init
    la      t0, mc_wifi_rt_timefetch_online
    beqz    t0, .Ltrb_off
    jalr    ra, t0, 0
    beqz    a0, .Ltrb_off
    la      t0, g_tserve
    lbu     t1, TSRV_OFF_BEACON_ST(t0)
    li      t2, 2
    beq     t1, t2, .Ltrb_ok
    li      t1, 1
    sb      t1, TSRV_OFF_BEACON_ST(t0)
.Ltrb_ok:
    li      a0, 1
    j       .Ltrb_ret
.Ltrb_off:
    li      a0, 0
.Ltrb_ret:
    lw      ra, 12(sp)
    addi    sp, sp, 16
    ret
    .size mc_timeserve_trigger_beacon, . - mc_timeserve_trigger_beacon

    .globl mc_timeserve_on_beacon_heard
    .type mc_timeserve_on_beacon_heard, @function
mc_timeserve_on_beacon_heard:
    addi    sp, sp, -32
    sw      ra, 28(sp)
    sw      s0, 24(sp)
    sw      s1, 20(sp)
    sw      s2, 16(sp)
    beqz    a0, .Lbh_done
    beqz    a1, .Lbh_done
    mv      s0, a0
    mv      s1, a1
    li      t0, 0
    li      t1, 1
1:  addi    t2, t0, NODE_OFF_PUB_KEY
    add     t2, s0, t2
    lbu     t2, 0(t2)
    add     t3, s1, t0
    lbu     t3, 0(t3)
    beq     t2, t3, 2f
    li      t1, 0
2:  addi    t0, t0, 1
    li      t4, 6
    bltu    t0, t4, 1b
    bnez    t1, .Lbh_done

    la      s2, g_tserve
    lw      s1, NODE_OFF_UPTIME_MS(s0)
    sw      s1, TSRV_OFF_HEARD_MS(s2)
    lbu     t0, TSRV_OFF_ENABLED(s2)
    beqz    t0, .Lbh_done
    lbu     a0, TSRV_OFF_BEACONS(s2)
    beqz    a0, .Lbh_done
    lbu     t0, TSRV_OFF_BEACON_ST(s2)
    bnez    t0, .Lbh_done
    call    _tsrv_period_ms
    srli    t0, a0, 1
    lw      t1, TSRV_OFF_NEXT_MS(s2)
    sub     t1, t1, s1
    bge     t1, t0, .Lbh_done
    add     a0, s1, a0
    sw      a0, TSRV_OFF_NEXT_MS(s2)
.Lbh_done:
    lw      s2, 16(sp)
    lw      s1, 20(sp)
    lw      s0, 24(sp)
    lw      ra, 28(sp)
    addi    sp, sp, 32
    ret
    .size mc_timeserve_on_beacon_heard, . - mc_timeserve_on_beacon_heard

    .globl mc_timeserve_build_beacon
    .type mc_timeserve_build_beacon, @function
mc_timeserve_build_beacon:
    /* a0=node, a1=tok85, a2=out_pkt -> 1 ok, 0 err */
    addi    sp, sp, -128
    sw      ra, 124(sp)
    sw      s0, 120(sp)
    sw      s1, 116(sp)
    sw      s2, 112(sp)
    beqz    a0, .Lbb_fail
    beqz    a1, .Lbb_fail
    beqz    a2, .Lbb_fail
    mv      s0, a0
    mv      s1, a1
    mv      s2, a2

    li      t0, 0x01
    sb      t0, 0(sp)
    li      t0, 0xFF
    sb      t0, 1(sp)
    li      t0, TIME_BEACON_PAYLOAD_LEN
    sb      t0, 2(sp)

    li      t0, 0
    li      t1, TIME_GATEWAY_PREFIX
1:  addi    t2, t0, NODE_OFF_PUB_KEY
    add     t2, s0, t2
    lbu     t2, 0(t2)
    addi    t3, t0, 3
    add     t3, sp, t3
    sb      t2, 0(t3)
    addi    t0, t0, 1
    bltu    t0, t1, 1b

    li      t0, 0
    li      t1, TIME_TOKEN_LEN
2:  add     t2, s1, t0
    lbu     t2, 0(t2)
    addi    t3, t0, 9
    add     t3, sp, t3
    sb      t2, 0(t3)
    addi    t0, t0, 1
    bltu    t0, t1, 2b

    sw      zero, 0(s2)
    sw      zero, 4(s2)
    sw      zero, 8(s2)
    li      t0, ((MC_PT_GRP_DATA << MC_PH_TYPE_SHIFT) | MC_ROUTE_FLOOD)
    sb      t0, PKT_OFF_HEADER(s2)
    lhu     t0, NODE_OFF_FLAGS(s0)
    srli    t0, t0, NODE_FLAG_HASH_MODE_SHIFT
    andi    t0, t0, 3
    li      t1, 2
    bleu    t0, t1, 3f
    li      t0, 0
3:  slli    t0, t0, 6
    sb      t0, PKT_OFF_PATH_LEN(s2)
    li      t0, TIME_CHAN_HASH
    sb      t0, PKT_OFF_PAYLOAD(s2)

    la      a0, .Ls_tsrv_chan_secret32
    addi    a1, s2, (PKT_OFF_PAYLOAD + 1)
    mv      a2, sp
    li      a3, TIME_BEACON_PLAIN_LEN
    call    mc_encrypt_then_mac
    beqz    a0, .Lbb_fail
    addi    a0, a0, 1
    sh      a0, PKT_OFF_PAYLOAD_LEN(s2)
    li      a0, 1
    j       .Lbb_ret
.Lbb_fail:
    li      a0, 0
.Lbb_ret:
    lw      s2, 112(sp)
    lw      s1, 116(sp)
    lw      s0, 120(sp)
    lw      ra, 124(sp)
    addi    sp, sp, 128
    ret
    .size mc_timeserve_build_beacon, . - mc_timeserve_build_beacon

/* Internal: u32 _tsrv_build_answer(a0=node, a1=slot, a2=status, a3=tok85, a4=out_pkt) */
    .type _tsrv_build_answer, @function
_tsrv_build_answer:
    addi    sp, sp, -128
    sw      ra, 124(sp)
    sw      s0, 120(sp)
    sw      s1, 116(sp)
    sw      s2, 112(sp)
    sw      s3, 108(sp)
    sw      s4, 104(sp)
    beqz    a4, .Lba_fail
    mv      s0, a0
    mv      s1, a1
    mv      s2, a2
    mv      s3, a3
    mv      s4, a4

    lw      t0, TSW_OFF_TAG(s1)
    sb      t0, 0(sp)
    srli    t1, t0, 8;  sb t1, 1(sp)
    srli    t1, t0, 16; sb t1, 2(sp)
    srli    t1, t0, 24; sb t1, 3(sp)
    sb      s2, 4(sp)
    li      a3, 5

    li      t0, TIME_STATUS_READY
    bne     s2, t0, 1f
    beqz    s3, .Lba_unav
    li      t0, 0
    li      t1, TIME_TOKEN_LEN
2:  add     t2, s3, t0
    lbu     t2, 0(t2)
    addi    t3, t0, 5
    add     t3, sp, t3
    sb      t2, 0(t3)
    addi    t0, t0, 1
    bltu    t0, t1, 2b
    li      a3, (5 + TIME_TOKEN_LEN)
    j       3f
.Lba_unav:
    li      t0, TIME_STATUS_UNAVAILABLE
    sb      t0, 4(sp)
    j       3f
1:  li      t0, TIME_STATUS_BUSY
    bne     s2, t0, 3f
    li      t0, TSRV_BUSY_RETRY_SECS
    sb      t0, 5(sp)
    sb      zero, 6(sp)
    li      a3, 7

3:  sw      zero, 0(s4)
    sw      zero, 4(s4)
    sw      zero, 8(s4)
    li      t0, ((MC_PT_RESPONSE << MC_PH_TYPE_SHIFT) | MC_ROUTE_DIRECT)
    sb      t0, PKT_OFF_HEADER(s4)

    lbu     t0, TSW_OFF_PATH_LEN(s1)
    sb      t0, PKT_OFF_PATH_LEN(s4)
    srli    t1, t0, 6
    addi    t1, t1, 1
    andi    t0, t0, 0x3F
    mul     t1, t0, t1
    li      t2, MC_MAX_PATH_SIZE
    bleu    t1, t2, 4f
    mv      t1, t2
4:  li      t0, 0
5:  bgeu    t0, t1, 6f
    addi    t2, t0, TSW_OFF_PATH
    add     t2, s1, t2
    lbu     t2, 0(t2)
    addi    t3, t0, PKT_OFF_PATH
    add     t3, s4, t3
    sb      t2, 0(t3)
    addi    t0, t0, 1
    j       5b

6:  lbu     t0, TSW_OFF_SENDER_HASH(s1)
    sb      t0, (PKT_OFF_PAYLOAD + 0)(s4)
    lbu     t0, NODE_OFF_PUB_KEY(s0)
    sb      t0, (PKT_OFF_PAYLOAD + 1)(s4)

    addi    a0, s1, TSW_OFF_SECRET
    addi    a1, s4, (PKT_OFF_PAYLOAD + 2)
    mv      a2, sp
    /* a3 already plain_len */
    call    mc_encrypt_then_mac
    beqz    a0, .Lba_fail
    addi    a0, a0, 2
    sh      a0, PKT_OFF_PAYLOAD_LEN(s4)
    li      a0, 1
    j       .Lba_ret
.Lba_fail:
    li      a0, 0
.Lba_ret:
    lw      s4, 104(sp)
    lw      s3, 108(sp)
    lw      s2, 112(sp)
    lw      s1, 116(sp)
    lw      s0, 120(sp)
    lw      ra, 124(sp)
    addi    sp, sp, 128
    ret

    .globl mc_timeserve_handle_req
    .type mc_timeserve_handle_req, @function
mc_timeserve_handle_req:
    /* a0=node, a1=req_pkt, a2=secret32, a3=plain, a4=plain_len, a5=out_reply -> 1/0 */
    addi    sp, sp, -176
    sw      ra, 172(sp)
    sw      s0, 168(sp)
    sw      s1, 164(sp)
    sw      s2, 160(sp)
    sw      s3, 156(sp)
    sw      s4, 152(sp)
    sw      s5, 148(sp)
    sw      s6, 144(sp)
    mv      s0, a0
    mv      s1, a1
    mv      s2, a2
    mv      s3, a3
    mv      s4, a4
    mv      s5, a5

    la      t0, g_tserve
    lbu     t0, TSRV_OFF_ENABLED(t0)
    beqz    t0, .Lhr_ret0
    li      t0, 14
    bltu    s4, t0, .Lhr_ret0
    lbu     t0, 4(s3)
    li      t1, ANON_REQ_TYPE_TIME
    bne     t0, t1, .Lhr_ret0

    lbu     t0, 5(s3)               /* rpath_len */
    srli    t1, t0, 6
    addi    t1, t1, 1               /* hash_sz */
    li      t2, 3
    bgtu    t1, t2, .Lhr_ret0
    andi    t2, t0, 0x3F            /* hops */
    mul     s6, t2, t1              /* path_bytes */
    li      t2, MC_MAX_PATH_SIZE
    bgtu    s6, t2, .Lhr_ret0
    addi    t2, s6, 14
    bltu    s4, t2, .Lhr_ret0

    /* Build temp Waiting struct at sp+0..127 */
    li      t1, 1
    sb      t1, TSW_OFF_ACTIVE(sp)
    sb      t0, TSW_OFF_PATH_LEN(sp)
    lbu     t1, (PKT_OFF_PAYLOAD + 1)(s1)
    sb      t1, TSW_OFF_SENDER_HASH(sp)
    lbu     t1, 0(s3)
    lbu     t2, 1(s3); slli t2, t2, 8;  or t1, t1, t2
    lbu     t2, 2(s3); slli t2, t2, 16; or t1, t1, t2
    lbu     t2, 3(s3); slli t2, t2, 24; or t1, t1, t2
    sw      t1, TSW_OFF_TAG(sp)
    lw      t1, NODE_OFF_UPTIME_MS(s0)
    li      t2, TSRV_FETCH_WAIT_MS
    add     t1, t1, t2
    sw      t1, TSW_OFF_UNTIL_MS(sp)

    /* nonce[8] from plain + 6 + path_bytes */
    addi    t1, s6, 6
    li      t0, 0
    li      t4, TIME_NONCE_LEN
1:  add     t2, t1, t0
    add     t2, s3, t2
    lbu     t2, 0(t2)
    addi    t3, t0, TSW_OFF_NONCE
    add     t3, sp, t3
    sb      t2, 0(t3)
    addi    t0, t0, 1
    bltu    t0, t4, 1b

    /* secret[32] */
    li      t0, 0
    li      t4, 32
2:  add     t2, s2, t0
    lbu     t2, 0(t2)
    addi    t3, t0, TSW_OFF_SECRET
    add     t3, sp, t3
    sb      t2, 0(t3)
    addi    t0, t0, 1
    bltu    t0, t4, 2b

    /* path[path_bytes] */
    li      t0, 0
3:  bgeu    t0, s6, 4f
    addi    t2, t0, 6
    add     t2, s3, t2
    lbu     t2, 0(t2)
    addi    t3, t0, TSW_OFF_PATH
    add     t3, sp, t3
    sb      t2, 0(t3)
    addi    t0, t0, 1
    j       3b

4:  la      t0, mc_wifi_rt_timefetch_online
    beqz    t0, .Lhr_unav
    jalr    ra, t0, 0
    beqz    a0, .Lhr_unav

    la      s2, g_tserve_wait
    li      t0, 0
    li      t1, TSW_MAX
5:  bgeu    t0, t1, .Lhr_busy
    lbu     t2, TSW_OFF_ACTIVE(s2)
    beqz    t2, 6f
    addi    s2, s2, TSW_STRIDE
    addi    t0, t0, 1
    j       5b

6:  li      t0, 0
    li      t1, TSW_STRIDE
7:  add     t2, sp, t0
    lw      t3, 0(t2)
    add     t2, s2, t0
    sw      t3, 0(t2)
    addi    t0, t0, 4
    bltu    t0, t1, 7b

    la      t0, mc_wifi_rt_timefetch_start
    beqz    t0, .Lhr_ret1
    addi    a0, s2, TSW_OFF_NONCE
    la      a1, g_tserve
    addi    a1, a1, TSRV_OFF_SERVER
    jalr    ra, t0, 0
    beqz    a0, .Lhr_ret1
    li      t0, 2
    sb      t0, TSW_OFF_ACTIVE(s2)
    j       .Lhr_ret1

.Lhr_unav:
    mv      a0, s0
    mv      a1, sp
    li      a2, TIME_STATUS_UNAVAILABLE
    li      a3, 0
    mv      a4, s5
    call    _tsrv_build_answer
    j       .Lhr_ret1

.Lhr_busy:
    mv      a0, s0
    mv      a1, sp
    li      a2, TIME_STATUS_BUSY
    li      a3, 0
    mv      a4, s5
    call    _tsrv_build_answer
.Lhr_ret1:
    li      a0, 1
    j       .Lhr_exit
.Lhr_ret0:
    li      a0, 0
.Lhr_exit:
    lw      s6, 144(sp)
    lw      s5, 148(sp)
    lw      s4, 152(sp)
    lw      s3, 156(sp)
    lw      s2, 160(sp)
    lw      s1, 164(sp)
    lw      s0, 168(sp)
    lw      ra, 172(sp)
    addi    sp, sp, 176
    ret
    .size mc_timeserve_handle_req, . - mc_timeserve_handle_req

    .globl mc_timeserve_poll
    .type mc_timeserve_poll, @function
mc_timeserve_poll:
    /* a0=node, a1=out_pkt -> 1 if out_pkt ready, 0 otherwise */
    /* sp+0..7=nonce8, sp+8..92=tok85, sp+96..103=tok_ms */
    addi    sp, sp, -144
    sw      ra, 140(sp)
    sw      s0, 136(sp)
    sw      s1, 132(sp)
    sw      s2, 128(sp)
    sw      s3, 124(sp)
    sw      s4, 120(sp)
    sw      s5, 116(sp)
    beqz    a0, .Lpl_ret0
    beqz    a1, .Lpl_ret0
    mv      s0, a0
    mv      s1, a1
    call    _tsrv_ensure_init
    la      s2, g_tserve
    lw      s3, NODE_OFF_UPTIME_MS(s0)

    /* 1. Poll completed HTTP TimeFetch */
    la      t0, mc_wifi_rt_timefetch_take
    beqz    t0, .Lpl_chk_exp
    mv      a0, sp
    addi    a1, sp, 8
    jalr    ra, t0, 0
    beqz    a0, .Lpl_chk_exp
    mv      s4, a0                  /* rc: 1=ok, -1=err */

    lbu     t0, TSRV_OFF_BEACON_ST(s2)
    li      t1, 2
    bne     t0, t1, .Lpl_match_wait
    li      t0, 0
    li      t1, TIME_NONCE_LEN
1:  addi    t2, t0, TSRV_OFF_BNONCE
    add     t2, s2, t2
    lbu     t2, 0(t2)
    add     t3, sp, t0
    lbu     t3, 0(t3)
    bne     t2, t3, .Lpl_match_wait
    addi    t0, t0, 1
    bltu    t0, t1, 1b

    sb      zero, TSRV_OFF_BEACON_ST(s2)
    li      t0, 1
    bne     s4, t0, .Lpl_b_retry

    la      a1, .Ls_tsrv_pub32
    la      t0, g_ts_ctx
    beqz    t0, 2f
    lbu     t1, 18(t0)
    beqz    t1, 2f
    addi    a1, t0, 40
2:  addi    a0, sp, 8
    addi    a2, s2, TSRV_OFF_BNONCE
    addi    a3, sp, 96
    call    mc_timesync_verify_token
    li      t0, 1
    bne     a0, t0, .Lpl_b_retry

    lw      a0, 96(sp)
    lw      a1, 100(sp)
    call    _tsrv_u64_div1000
    li      t0, 1715806200
    bleu    a0, t0, 3f
    sw      a0, NODE_OFF_RTC_SEC(s0)
    la      t0, mc_timesync_note_set
    beqz    t0, 3f
    mv      a0, s0
    li      a1, TIME_CLOCK_TRUSTED
    jalr    ra, t0, 0
3:  lbu     a0, TSRV_OFF_BEACONS(s2)
    beqz    a0, 4f
    call    _tsrv_period_ms
    add     a0, s3, a0
    sw      a0, TSRV_OFF_NEXT_MS(s2)
4:  lw      t0, TSRV_OFF_SENT_CNT(s2)
    addi    t0, t0, 1
    sw      t0, TSRV_OFF_SENT_CNT(s2)
    mv      a0, s0
    addi    a1, sp, 8
    mv      a2, s1
    call    mc_timeserve_build_beacon
    j       .Lpl_exit

.Lpl_b_retry:
    li      t0, TSRV_RETRY_MS
    add     t0, s3, t0
    sw      t0, TSRV_OFF_NEXT_MS(s2)
    j       .Lpl_chk_exp

.Lpl_match_wait:
    la      s5, g_tserve_wait
    li      t4, 0
    li      t5, TSW_MAX
5:  bgeu    t4, t5, .Lpl_chk_exp
    lbu     t0, TSW_OFF_ACTIVE(s5)
    li      t1, 2
    bne     t0, t1, 6f
    li      t0, 0
    li      t1, TIME_NONCE_LEN
7:  addi    t2, t0, TSW_OFF_NONCE
    add     t2, s5, t2
    lbu     t2, 0(t2)
    add     t3, sp, t0
    lbu     t3, 0(t3)
    bne     t2, t3, 6f
    addi    t0, t0, 1
    bltu    t0, t1, 7b
    sb      zero, TSW_OFF_ACTIVE(s5)
    mv      a0, s0
    mv      a1, s5
    li      t0, 1
    beq     s4, t0, 8f
    li      a2, TIME_STATUS_UNAVAILABLE
    li      a3, 0
    j       9f
8:  li      a2, TIME_STATUS_READY
    addi    a3, sp, 8
9:  mv      a4, s1
    call    _tsrv_build_answer
    j       .Lpl_exit
6:  addi    s5, s5, TSW_STRIDE
    addi    t4, t4, 1
    j       5b

.Lpl_chk_exp:
    la      s5, g_tserve_wait
    li      t4, 0
    li      t5, TSW_MAX
10: bgeu    t4, t5, .Lpl_chk_bto
    lbu     t0, TSW_OFF_ACTIVE(s5)
    beqz    t0, 11f
    lw      t0, TSW_OFF_UNTIL_MS(s5)
    sub     t0, s3, t0
    bltz    t0, 11f
    sb      zero, TSW_OFF_ACTIVE(s5)
    mv      a0, s0
    mv      a1, s5
    li      a2, TIME_STATUS_UNAVAILABLE
    li      a3, 0
    mv      a4, s1
    call    _tsrv_build_answer
    j       .Lpl_exit
11: addi    s5, s5, TSW_STRIDE
    addi    t4, t4, 1
    j       10b

.Lpl_chk_bto:
    lbu     t0, TSRV_OFF_BEACON_ST(s2)
    li      t1, 2
    bne     t0, t1, .Lpl_start
    lw      t0, TSRV_OFF_ASKED_MS(s2)
    sub     t0, s3, t0
    li      t1, TSRV_FETCH_WAIT_MS
    bltu    t0, t1, .Lpl_ret0
    sb      zero, TSRV_OFF_BEACON_ST(s2)
    li      t0, TSRV_RETRY_MS
    add     t0, s3, t0
    sw      t0, TSRV_OFF_NEXT_MS(s2)

.Lpl_start:
    la      t0, mc_wifi_rt_timefetch_online
    beqz    t0, .Lpl_ret0
    jalr    ra, t0, 0
    beqz    a0, .Lpl_ret0
    la      s4, mc_wifi_rt_timefetch_start
    beqz    s4, .Lpl_ret0

    la      s5, g_tserve_wait
    li      t4, 0
12: li      t5, TSW_MAX
    bgeu    t4, t5, .Lpl_chk_bstart
    lbu     t0, TSW_OFF_ACTIVE(s5)
    li      t1, 1
    bne     t0, t1, 13f
    addi    a0, s5, TSW_OFF_NONCE
    addi    a1, s2, TSRV_OFF_SERVER
    jalr    ra, s4, 0
    beqz    a0, .Lpl_ret0
    li      t0, 2
    sb      t0, TSW_OFF_ACTIVE(s5)
    j       .Lpl_ret0
13: addi    s5, s5, TSW_STRIDE
    addi    t4, t4, 1
    j       12b

.Lpl_chk_bstart:
    lbu     t0, TSRV_OFF_BEACON_ST(s2)
    li      t1, 1
    beq     t0, t1, .Lpl_do_bstart
    bnez    t0, .Lpl_ret0
    lbu     t0, TSRV_OFF_ENABLED(s2)
    beqz    t0, .Lpl_ret0
    lbu     t0, TSRV_OFF_BEACONS(s2)
    beqz    t0, .Lpl_ret0
    lw      t0, TSRV_OFF_NEXT_MS(s2)
    sub     t0, s3, t0
    bltz    t0, .Lpl_ret0

.Lpl_do_bstart:
    la      t0, hal_rng_fill
    beqz    t0, 14f
    addi    a0, s2, TSRV_OFF_BNONCE
    li      a1, TIME_NONCE_LEN
    jalr    ra, t0, 0
    j       15f
14: lw      t1, NODE_OFF_RTC_SEC(s0)
    xor     t1, t1, s3
    sw      t1, TSRV_OFF_BNONCE(s2)
    lw      t2, TSRV_OFF_SENT_CNT(s2)
    addi    t2, t2, 1
    lw      t3, NODE_OFF_PUB_KEY(s0)
    xor     t2, t2, t3
    sw      t2, (TSRV_OFF_BNONCE + 4)(s2)
15: addi    a0, s2, TSRV_OFF_BNONCE
    addi    a1, s2, TSRV_OFF_SERVER
    jalr    ra, s4, 0
    beqz    a0, .Lpl_bstart_busy
    li      t0, 2
    sb      t0, TSRV_OFF_BEACON_ST(s2)
    sw      s3, TSRV_OFF_ASKED_MS(s2)
    j       .Lpl_ret0
.Lpl_bstart_busy:
    lbu     t0, TSRV_OFF_BEACON_ST(s2)
    bnez    t0, .Lpl_ret0
    li      t0, TSRV_RETRY_MS
    add     t0, s3, t0
    sw      t0, TSRV_OFF_NEXT_MS(s2)

.Lpl_ret0:
    li      a0, 0
.Lpl_exit:
    lw      s5, 116(sp)
    lw      s4, 120(sp)
    lw      s3, 124(sp)
    lw      s2, 128(sp)
    lw      s1, 132(sp)
    lw      s0, 136(sp)
    lw      ra, 140(sp)
    addi    sp, sp, 144
    ret
    .size mc_timeserve_poll, . - mc_timeserve_poll

/* ============================================================================
 * Gateway CLI
 * ============================================================================ */
    .type _tscli_eq, @function
_tscli_eq:
    li      t0, 0
1:  add     t1, a2, t0
    lbu     t1, 0(t1)
    beqz    t1, 2f
    bgeu    t0, a1, 3f
    add     t2, a0, t0
    lbu     t2, 0(t2)
    bne     t1, t2, 3f
    addi    t0, t0, 1
    j       1b
2:  bne     t0, a1, 3f
    li      a0, 1
    ret
3:  li      a0, 0
    ret

    .type _tscli_pfx, @function
_tscli_pfx:
    li      t0, 0
1:  add     t1, a2, t0
    lbu     t1, 0(t1)
    beqz    t1, 2f
    bgeu    t0, a1, 3f
    add     t2, a0, t0
    lbu     t2, 0(t2)
    bne     t1, t2, 3f
    addi    t0, t0, 1
    j       1b
2:  mv      a0, t0
    ret
3:  li      a0, 0
    ret

    .type _tscli_puts, @function
_tscli_puts:
    /* a0=resp, a1=cap, a2=pos, a3=cstr -> a0=new_pos */
1:  lbu     t0, 0(a3)
    beqz    t0, 2f
    bgeu    a2, a1, 2f
    add     t1, a0, a2
    sb      t0, 0(t1)
    addi    a2, a2, 1
    addi    a3, a3, 1
    j       1b
2:  mv      a0, a2
    ret

    .type _tscli_put_u32, @function
_tscli_put_u32:
    addi    sp, sp, -16
    li      t0, 0
    bnez    a3, 1f
    li      t1, '0'
    sb      t1, 0(sp)
    li      t0, 1
    j       2f
1:  beqz    a3, 2f
    li      t1, 10
    divu    t2, a3, t1
    remu    t3, a3, t1
    addi    t3, t3, '0'
    add     t4, sp, t0
    sb      t3, 0(t4)
    addi    t0, t0, 1
    mv      a3, t2
    j       1b
2:  beqz    t0, 3f
    addi    t0, t0, -1
    bgeu    a2, a1, 3f
    add     t4, sp, t0
    lbu     t1, 0(t4)
    add     t4, a0, a2
    sb      t1, 0(t4)
    addi    a2, a2, 1
    j       2b
3:  mv      a0, a2
    addi    sp, sp, 16
    ret

    .globl mc_timeserve_cli
    .type mc_timeserve_cli, @function
mc_timeserve_cli:
    /* a0=node, a1=cmd, a2=cmd_len, a3=resp, a4=resp_cap -> resp_len */
    addi    sp, sp, -48
    sw      ra, 44(sp)
    sw      s0, 40(sp)
    sw      s1, 36(sp)
    sw      s2, 32(sp)
    sw      s3, 28(sp)
    sw      s4, 24(sp)
    sw      s5, 20(sp)
    mv      s0, a0
    mv      s1, a1
    mv      s2, a2
    mv      s3, a3
    mv      s4, a4
    call    _tsrv_ensure_init
    la      s5, g_tserve

    /* 1. "time beacon" */
    mv      a0, s1; mv a1, s2; la a2, .Ls_tscli_tbeacon
    call    _tscli_eq
    beqz    a0, .Ltsc_gserve
    mv      a0, s0
    call    mc_timeserve_trigger_beacon
    beqz    a0, 1f
    la      a3, .Ls_tscli_bfetch
    j       .Ltsc_ret_cstr
1:  la      a3, .Ls_tscli_boff
    j       .Ltsc_ret_cstr

.Ltsc_gserve:
    mv      a0, s1; mv a1, s2; la a2, .Ls_tscli_gserve
    call    _tscli_eq
    beqz    a0, .Ltsc_sserve
    lbu     t0, TSRV_OFF_ENABLED(s5)
    bnez    t0, 1f
    la      a3, .Ls_tscli_gt_off
    j       .Ltsc_ret_cstr
1:  mv      a0, s3; mv a1, s4; li a2, 0; la a3, .Ls_tscli_gt_on
    call    _tscli_puts
    mv      a2, a0; mv a0, s3; mv a1, s4; lbu a3, TSRV_OFF_BEACONS(s5)
    call    _tscli_put_u32
    mv      a2, a0; mv a0, s3; mv a1, s4; la a3, .Ls_tscli_day_from
    call    _tscli_puts
    mv      a2, a0; mv a0, s3; mv a1, s4; addi a3, s5, TSRV_OFF_SERVER
    call    _tscli_puts
    j       .Ltsc_ret

.Ltsc_sserve:
    mv      a0, s1; mv a1, s2; la a2, .Ls_tscli_sserve
    call    _tscli_pfx
    beqz    a0, .Ltsc_gbeacon
    add     t0, s1, a0
    sub     t1, s2, a0
    beqz    t1, .Ltsc_err_onoff
    lbu     t2, 0(t0)
    li      t3, '1'; beq t2, t3, .Ltsc_sv_on
    li      t3, '0'; beq t2, t3, .Ltsc_sv_off
    li      t3, 'o'; bne t2, t3, .Ltsc_err_onoff
    li      t3, 2; bne t1, t3, 1f
    lbu     t2, 1(t0); li t3, 'n'; beq t2, t3, .Ltsc_sv_on
    j       .Ltsc_err_onoff
1:  li      t3, 3; bne t1, t3, .Ltsc_err_onoff
    lbu     t2, 1(t0); li t3, 'f'; bne t2, t3, .Ltsc_err_onoff
    lbu     t2, 2(t0); li t3, 'f'; beq t2, t3, .Ltsc_sv_off
.Ltsc_err_onoff:
    la      a3, .Ls_tscli_err_onoff
    j       .Ltsc_ret_cstr
.Ltsc_sv_on:
    mv      a0, s0; li a1, 1; call mc_timeserve_set_enabled
    la      a3, .Ls_tscli_ok_on
    j       .Ltsc_ret_cstr
.Ltsc_sv_off:
    mv      a0, s0; li a1, 0; call mc_timeserve_set_enabled
    la      a3, .Ls_tscli_ok_off
    j       .Ltsc_ret_cstr

.Ltsc_gbeacon:
    mv      a0, s1; mv a1, s2; la a2, .Ls_tscli_gbeacon
    call    _tscli_eq
    beqz    a0, .Ltsc_sbeacon
    mv      a0, s3; mv a1, s4; li a2, 0; la a3, .Ls_tscli_gt
    call    _tscli_puts
    mv      a2, a0; mv a0, s3; mv a1, s4; lbu a3, TSRV_OFF_BEACONS(s5)
    call    _tscli_put_u32
    j       .Ltsc_ret

.Ltsc_sbeacon:
    mv      a0, s1; mv a1, s2; la a2, .Ls_tscli_sbeacon
    call    _tscli_pfx
    beqz    a0, .Ltsc_gserver
    add     t0, s1, a0
    sub     t1, s2, a0
    beqz    t1, .Ltsc_err_bcn
    li      a0, 0
    li      t2, 0
    li      t4, 10
1:  bgeu    t2, t1, 2f
    add     t3, t0, t2
    lbu     t3, 0(t3)
    addi    t3, t3, -'0'
    bgeu    t3, t4, .Ltsc_err_bcn
    mul     a0, a0, t4
    add     a0, a0, t3
    addi    t2, t2, 1
    j       1b
2:  li      t4, 24
    bgtu    a0, t4, .Ltsc_err_bcn
    call    mc_timeserve_set_beacons
    la      a3, .Ls_tscli_ok
    j       .Ltsc_ret_cstr
.Ltsc_err_bcn:
    la      a3, .Ls_tscli_err_bcn
    j       .Ltsc_ret_cstr

.Ltsc_gserver:
    mv      a0, s1; mv a1, s2; la a2, .Ls_tscli_gserver
    call    _tscli_eq
    beqz    a0, .Ltsc_sserver
    mv      a0, s3; mv a1, s4; li a2, 0; la a3, .Ls_tscli_gt
    call    _tscli_puts
    mv      a2, a0; mv a0, s3; mv a1, s4; addi a3, s5, TSRV_OFF_SERVER
    call    _tscli_puts
    j       .Ltsc_ret

.Ltsc_sserver:
    mv      a0, s1; mv a1, s2; la a2, .Ls_tscli_sserver
    call    _tscli_pfx
    beqz    a0, .Ltsc_nomatch
    add     t0, s1, a0
    sub     t1, s2, a0
    beqz    t1, .Ltsc_err_srv
    li      t2, 63
    bgtu    t1, t2, .Ltsc_err_srv
    li      t2, 0
    li      t4, ' '
1:  bgeu    t2, t1, 2f
    add     t3, t0, t2
    lbu     t3, 0(t3)
    bleu    t3, t4, .Ltsc_err_srv
    addi    t2, t2, 1
    j       1b
2:  mv      a0, t0
    mv      a1, t1
    call    mc_timeserve_set_server
    la      a3, .Ls_tscli_ok
    j       .Ltsc_ret_cstr
.Ltsc_err_srv:
    la      a3, .Ls_tscli_err_srv
.Ltsc_ret_cstr:
    mv      a0, s3; mv a1, s4; li a2, 0
    call    _tscli_puts
.Ltsc_ret:
    lw      s5, 20(sp)
    lw      s4, 24(sp)
    lw      s3, 28(sp)
    lw      s2, 32(sp)
    lw      s1, 36(sp)
    lw      s0, 40(sp)
    lw      ra, 44(sp)
    addi    sp, sp, 48
    ret
.Ltsc_nomatch:
    li      a0, 0
    j       .Ltsc_ret
    .size mc_timeserve_cli, . - mc_timeserve_cli

    .section .rodata.timeserve, "a", @progbits
    .balign 4
.Ls_tsrv_periods:
    .word 86400000, 86400000, 43200000, 28800000, 21600000, 17280000
    .word 14400000, 12342857, 10800000,  9600000,  8640000,  7854545
    .word  7200000,  6646153,  6171428,  5760000,  5400000,  5082352
    .word  4800000,  4547368,  4320000,  4114285,  3927272,  3756521
    .word  3600000

.Ls_tsrv_chan_secret32:
    .byte 0x5d, 0x13, 0x04, 0x3d, 0x9a, 0x5e, 0x61, 0xbc
    .byte 0x61, 0xae, 0xb6, 0x32, 0x08, 0xf5, 0xc6, 0x4e
    .zero 16

.Ls_tsrv_pub32:
    .byte 0x98, 0xe9, 0x6c, 0x7e, 0x4b, 0xa3, 0x76, 0xea
    .byte 0xa8, 0x19, 0xd9, 0xac, 0xc4, 0x6a, 0xc4, 0x30
    .byte 0x6a, 0xe0, 0xf9, 0xdb, 0x9e, 0xbd, 0x7d, 0x7c
    .byte 0x01, 0x3d, 0xd7, 0xc2, 0xf1, 0xfe, 0x65, 0x80

.Ls_tsrv_def_srv:       .asciz "nw.ommesh.ru"
.Ls_tscli_tbeacon:      .asciz "time beacon"
.Ls_tscli_gserve:       .asciz "get time.serve"
.Ls_tscli_sserve:       .asciz "set time.serve "
.Ls_tscli_gbeacon:      .asciz "get time.beacon"
.Ls_tscli_sbeacon:      .asciz "set time.beacon "
.Ls_tscli_gserver:      .asciz "get time.server"
.Ls_tscli_sserver:      .asciz "set time.server "
.Ls_tscli_gt:           .asciz "> "
.Ls_tscli_gt_off:       .asciz "> off"
.Ls_tscli_gt_on:        .asciz "> on, "
.Ls_tscli_day_from:     .asciz "/day from "
.Ls_tscli_bfetch:       .asciz "OK - fetching time beacon"
.Ls_tscli_boff:         .asciz "Error: Wi-Fi/DNS not ready"
.Ls_tscli_ok:           .asciz "OK"
.Ls_tscli_ok_on:        .asciz "OK - time gateway on"
.Ls_tscli_ok_off:       .asciz "OK - time gateway off"
.Ls_tscli_err_onoff:    .asciz "Error: on or off"
.Ls_tscli_err_bcn:      .asciz "Error: beacons 0-24"
.Ls_tscli_err_srv:      .asciz "Error: bad server"

    .section .bss.timeserve, "aw", @nobits
    .balign 4
    .globl g_tserve
g_tserve:               .space TSRV_STATE_SIZE
g_tserve_wait:          .space (TSW_MAX * TSW_STRIDE)
