/* ============================================================================
 * MeshCore Pure Assembly — Xtensa LX7 (ESP32-S3, Windowed ABI) Signed Time Gateway
 * ZERO muluh / mulsh / quou / remu instructions (dc232b + ESP32-S3 compatible).
 * Implements meshcore-rs TimeServe (timeserve.rs) wire parity:
 *   - #time GRP_DATA (0xFF01) signed beacon builder & periodic scheduler
 *   - Immediate manual beacon trigger ("time beacon")
 *   - Remote ANON_REQ (0x1E) async handler & RESPONSE (0x01) reply builder
 *   - Gateway CLI ("time beacon", "get/set time.{serve,beacon,server}")
 * ============================================================================ */

#undef BOARD_HELTEC_V4
#undef BOARD_HELTEC_V3
#undef BOARD_HELTEC_PAPER
#undef BOARD_T3S3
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

/* Internal: u32 xt_tsrv_u64_div1000(a2=lo, a3=hi) -> a2=secs */
    .align 4
    .literal_position
    .type xt_tsrv_u64_div1000, @function
xt_tsrv_u64_div1000:
    entry   sp, 16
    movi    a4, 0
    movi    a5, 1000
    movi    a6, 64
1:  srli    a7, a2, 31
    slli    a2, a2, 1
    srli    a8, a3, 31
    slli    a3, a3, 1
    or      a3, a3, a7
    slli    a4, a4, 1
    or      a4, a4, a8
    bltu    a4, a5, 2f
    sub     a4, a4, a5
    addi    a2, a2, 1
2:  addi    a6, a6, -1
    bnez    a6, 1b
    retw.n

/* Internal: u32 xt_tsrv_period_ms(a2=beacons) -> a2 */
    .align 4
    .literal_position
    .type xt_tsrv_period_ms, @function
xt_tsrv_period_ms:
    entry   sp, 16
    movi    a8, 1
    bgeu    a2, a8, 1f
    movi    a2, 1
1:  movi    a8, 24
    bgeu    a8, a2, 2f
    movi    a2, 24
2:  movi    a9, .Ls_tsrv_periods
    slli    a2, a2, 2
    add     a9, a9, a2
    l32i    a2, a9, 0
    retw.n

/* Internal: u32 xt_tsrv_spread_ms(a2=node) -> a2 */
    .align 4
    .literal_position
    .type xt_tsrv_spread_ms, @function
xt_tsrv_spread_ms:
    entry   sp, 16
    beqz    a2, 1f
    l8ui    a8, a2, (NODE_OFF_PUB_KEY + 0)
    l8ui    a9, a2, (NODE_OFF_PUB_KEY + 1)
    slli    a9, a9, 8
    or      a2, a8, a9
    movi    a8, 0x7FFF
    and     a2, a2, a8
    retw.n
1:  movi    a2, 0
    retw.n

/* Internal: void xt_tsrv_ensure_init(a2=node) */
    .align 4
    .literal_position
    .type xt_tsrv_ensure_init, @function
xt_tsrv_ensure_init:
    entry   sp, 32
    movi    a3, g_tserve
    l8ui    a8, a3, TSRV_OFF_INIT
    bnez    a8, 2f
    movi    a8, 1
    s8i     a8, a3, TSRV_OFF_INIT
    movi    a8, 4
    s8i     a8, a3, TSRV_OFF_BEACONS
    movi    a8, .Ls_tsrv_def_srv
    addi    a9, a3, TSRV_OFF_SERVER
1:  l8ui    a10, a8, 0
    s8i     a10, a9, 0
    addi    a8, a8, 1
    addi    a9, a9, 1
    bnez    a10, 1b
    mov     a10, a2
    call8   xt_tsrv_spread_ms
    movi    a8, 0
    beqz    a2, 3f
    l32i    a8, a2, NODE_OFF_UPTIME_MS
3:  movi    a9, TSRV_FIRST_BEACON_MS
    add     a10, a10, a9
    add     a10, a10, a8
    s32i    a10, a3, TSRV_OFF_NEXT_MS
2:  retw.n

    .align 4
    .literal_position
    .globl mc_timeserve_init
    .type mc_timeserve_init, @function
mc_timeserve_init:
    entry   sp, 32
    mov     a10, a2
    call8   xt_tsrv_ensure_init
    retw.n
    .size mc_timeserve_init, . - mc_timeserve_init

    .align 4
    .literal_position
    .globl mc_timeserve_set_enabled
    .type mc_timeserve_set_enabled, @function
mc_timeserve_set_enabled:
    /* a2=node, a3=on */
    entry   sp, 32
    mov     a10, a2
    call8   xt_tsrv_ensure_init
    movi    a4, g_tserve
    l8ui    a5, a4, TSRV_OFF_ENABLED
    movi    a8, 0
    beqz    a3, 1f
    movi    a8, 1
1:  s8i     a8, a4, TSRV_OFF_ENABLED
    beqz    a8, 2f
    bnez    a5, 2f
    mov     a10, a2
    call8   xt_tsrv_spread_ms
    movi    a8, 0
    beqz    a2, 3f
    l32i    a8, a2, NODE_OFF_UPTIME_MS
3:  movi    a9, TSRV_FIRST_BEACON_MS
    add     a10, a10, a9
    add     a10, a10, a8
    s32i    a10, a4, TSRV_OFF_NEXT_MS
2:  retw.n
    .size mc_timeserve_set_enabled, . - mc_timeserve_set_enabled

    .align 4
    .literal_position
    .globl mc_timeserve_is_serving
    .type mc_timeserve_is_serving, @function
mc_timeserve_is_serving:
    entry   sp, 16
    movi    a8, g_tserve
    l8ui    a2, a8, TSRV_OFF_ENABLED
    retw.n
    .size mc_timeserve_is_serving, . - mc_timeserve_is_serving

    .align 4
    .literal_position
    .globl mc_timeserve_set_beacons
    .type mc_timeserve_set_beacons, @function
mc_timeserve_set_beacons:
    entry   sp, 32
    movi    a10, 0
    call8   xt_tsrv_ensure_init
    movi    a8, 24
    bgeu    a8, a2, 1f
    movi    a2, 24
1:  movi    a8, g_tserve
    s8i     a2, a8, TSRV_OFF_BEACONS
    retw.n
    .size mc_timeserve_set_beacons, . - mc_timeserve_set_beacons

    .align 4
    .literal_position
    .globl mc_timeserve_set_server
    .type mc_timeserve_set_server, @function
mc_timeserve_set_server:
    /* a2=s, a3=len */
    entry   sp, 32
    movi    a10, 0
    call8   xt_tsrv_ensure_init
    beqz    a2, 2f
    beqz    a3, 2f
    movi    a8, 63
    bgeu    a8, a3, 3f
    movi    a3, 63
3:  movi    a8, g_tserve
    addi    a8, a8, TSRV_OFF_SERVER
    movi    a9, 0
1:  bgeu    a9, a3, 4f
    add     a10, a2, a9
    l8ui    a10, a10, 0
    add     a11, a8, a9
    s8i     a10, a11, 0
    addi    a9, a9, 1
    j       1b
4:  add     a11, a8, a9
    movi    a10, 0
    s8i     a10, a11, 0
2:  retw.n
    .size mc_timeserve_set_server, . - mc_timeserve_set_server

    .align 4
    .literal_position
    .globl mc_timeserve_trigger_beacon
    .type mc_timeserve_trigger_beacon, @function
mc_timeserve_trigger_beacon:
    entry   sp, 32
    mov     a10, a2
    call8   xt_tsrv_ensure_init
    movi    a8, mc_wifi_rt_timefetch_online
    beqz    a8, .Ltrb_off
    callx8  a8
    beqz    a10, .Ltrb_off
    movi    a8, g_tserve
    l8ui    a9, a8, TSRV_OFF_BEACON_ST
    beqi    a9, 2, .Ltrb_ok
    movi    a9, 1
    s8i     a9, a8, TSRV_OFF_BEACON_ST
.Ltrb_ok:
    movi    a2, 1
    retw.n
.Ltrb_off:
    movi    a2, 0
    retw.n
    .size mc_timeserve_trigger_beacon, . - mc_timeserve_trigger_beacon

    .align 4
    .literal_position
    .globl mc_timeserve_on_beacon_heard
    .type mc_timeserve_on_beacon_heard, @function
mc_timeserve_on_beacon_heard:
    /* a2=node, a3=gw_prefix6 */
    entry   sp, 32
    beqz    a2, .Lbh_done
    beqz    a3, .Lbh_done
    movi    a8, 0
    movi    a9, 1
1:  addi    a10, a8, NODE_OFF_PUB_KEY
    add     a10, a2, a10
    l8ui    a10, a10, 0
    add     a11, a3, a8
    l8ui    a11, a11, 0
    beq     a10, a11, 2f
    movi    a9, 0
2:  addi    a8, a8, 1
    bltui   a8, 6, 1b
    bnez    a9, .Lbh_done

    movi    a4, g_tserve
    l32i    a5, a2, NODE_OFF_UPTIME_MS
    s32i    a5, a4, TSRV_OFF_HEARD_MS
    l8ui    a8, a4, TSRV_OFF_ENABLED
    beqz    a8, .Lbh_done
    l8ui    a10, a4, TSRV_OFF_BEACONS
    beqz    a10, .Lbh_done
    l8ui    a8, a4, TSRV_OFF_BEACON_ST
    bnez    a8, .Lbh_done
    call8   xt_tsrv_period_ms
    srli    a8, a10, 1
    l32i    a9, a4, TSRV_OFF_NEXT_MS
    sub     a9, a9, a5
    bge     a9, a8, .Lbh_done
    add     a10, a5, a10
    s32i    a10, a4, TSRV_OFF_NEXT_MS
.Lbh_done:
    retw.n
    .size mc_timeserve_on_beacon_heard, . - mc_timeserve_on_beacon_heard

    .align 4
    .literal_position
    .globl mc_timeserve_build_beacon
    .type mc_timeserve_build_beacon, @function
mc_timeserve_build_beacon:
    /* a2=node, a3=tok85, a4=out_pkt; sp+0..95=plain94, +96..127 save */
    entry   sp, 144
    beqz    a2, .Lbb_fail
    beqz    a3, .Lbb_fail
    beqz    a4, .Lbb_fail

    movi    a8, 0x01
    s8i     a8, sp, 0
    movi    a8, 0xFF
    s8i     a8, sp, 1
    movi    a8, TIME_BEACON_PAYLOAD_LEN
    s8i     a8, sp, 2

    movi    a8, 0
1:  addi    a9, a8, NODE_OFF_PUB_KEY
    add     a9, a2, a9
    l8ui    a9, a9, 0
    addi    a10, a8, 3
    add     a10, sp, a10
    s8i     a9, a10, 0
    addi    a8, a8, 1
    bltui   a8, TIME_GATEWAY_PREFIX, 1b

    movi    a8, 0
    movi    a11, TIME_TOKEN_LEN
2:  add     a9, a3, a8
    l8ui    a9, a9, 0
    addi    a10, a8, 9
    add     a10, sp, a10
    s8i     a9, a10, 0
    addi    a8, a8, 1
    bltu    a8, a11, 2b

    movi    a8, 0
    s32i    a8, a4, 0
    s32i    a8, a4, 4
    s32i    a8, a4, 8
    movi    a8, ((MC_PT_GRP_DATA << MC_PH_TYPE_SHIFT) | MC_ROUTE_FLOOD)
    s8i     a8, a4, PKT_OFF_HEADER
    l16ui   a8, a2, NODE_OFF_FLAGS
    extui   a8, a8, NODE_FLAG_HASH_MODE_SHIFT, 2
    movi    a9, 2
    bgeu    a9, a8, 3f
    movi    a8, 0
3:  slli    a8, a8, 6
    s8i     a8, a4, PKT_OFF_PATH_LEN
    movi    a8, TIME_CHAN_HASH
    s8i     a8, a4, PKT_OFF_PAYLOAD

    movi    a10, .Ls_tsrv_chan_secret32
    addi    a11, a4, (PKT_OFF_PAYLOAD + 1)
    mov     a12, sp
    movi    a13, TIME_BEACON_PLAIN_LEN
    call8   mc_encrypt_then_mac
    beqz    a10, .Lbb_fail
    addi    a10, a10, 1
    s16i    a10, a4, PKT_OFF_PAYLOAD_LEN
    movi    a2, 1
    retw.n
.Lbb_fail:
    movi    a2, 0
    retw.n
    .size mc_timeserve_build_beacon, . - mc_timeserve_build_beacon

/* Internal: u32 xt_tsrv_build_answer(a2=node, a3=slot, a4=status, a5=tok85, a6=out_pkt) */
    .align 4
    .literal_position
    .type xt_tsrv_build_answer, @function
xt_tsrv_build_answer:
    entry   sp, 144
    beqz    a6, .Lba_fail

    l32i    a8, a3, TSW_OFF_TAG
    s8i     a8, sp, 0
    extui   a9, a8, 8, 8;  s8i a9, sp, 1
    extui   a9, a8, 16, 8; s8i a9, sp, 2
    extui   a9, a8, 24, 8; s8i a9, sp, 3
    s8i     a4, sp, 4
    movi    a7, 5

    bnei    a4, TIME_STATUS_READY, 1f
    beqz    a5, .Lba_unav
    movi    a8, 0
    movi    a11, TIME_TOKEN_LEN
2:  add     a9, a5, a8
    l8ui    a9, a9, 0
    addi    a10, a8, 5
    add     a10, sp, a10
    s8i     a9, a10, 0
    addi    a8, a8, 1
    bltu    a8, a11, 2b
    movi    a7, (5 + TIME_TOKEN_LEN)
    j       3f
.Lba_unav:
    movi    a8, TIME_STATUS_UNAVAILABLE
    s8i     a8, sp, 4
    j       3f
1:  bnei    a4, TIME_STATUS_BUSY, 3f
    movi    a8, TSRV_BUSY_RETRY_SECS
    s8i     a8, sp, 5
    movi    a8, 0
    s8i     a8, sp, 6
    movi    a7, 7

3:  movi    a8, 0
    s32i    a8, a6, 0
    s32i    a8, a6, 4
    s32i    a8, a6, 8
    movi    a8, ((MC_PT_RESPONSE << MC_PH_TYPE_SHIFT) | MC_ROUTE_DIRECT)
    s8i     a8, a6, PKT_OFF_HEADER

    l8ui    a8, a3, TSW_OFF_PATH_LEN
    s8i     a8, a6, PKT_OFF_PATH_LEN
    srli    a9, a8, 6
    addi    a9, a9, 1
    extui   a8, a8, 0, 6
    mull    a9, a8, a9
    movi    a10, MC_MAX_PATH_SIZE
    bgeu    a10, a9, 4f
    mov     a9, a10
4:  movi    a8, 0
5:  bgeu    a8, a9, 6f
    addi    a10, a8, TSW_OFF_PATH
    add     a10, a3, a10
    l8ui    a10, a10, 0
    addi    a11, a8, PKT_OFF_PATH
    add     a11, a6, a11
    s8i     a10, a11, 0
    addi    a8, a8, 1
    j       5b

6:  l8ui    a8, a3, TSW_OFF_SENDER_HASH
    s8i     a8, a6, (PKT_OFF_PAYLOAD + 0)
    l8ui    a8, a2, NODE_OFF_PUB_KEY
    s8i     a8, a6, (PKT_OFF_PAYLOAD + 1)

    addi    a10, a3, TSW_OFF_SECRET
    addi    a11, a6, (PKT_OFF_PAYLOAD + 2)
    mov     a12, sp
    mov     a13, a7
    call8   mc_encrypt_then_mac
    beqz    a10, .Lba_fail
    addi    a10, a10, 2
    s16i    a10, a6, PKT_OFF_PAYLOAD_LEN
    movi    a2, 1
    retw.n
.Lba_fail:
    movi    a2, 0
    retw.n

    .align 4
    .literal_position
    .globl mc_timeserve_handle_req
    .type mc_timeserve_handle_req, @function
mc_timeserve_handle_req:
    /* a2=node, a3=req_pkt, a4=secret32, a5=plain, a6=plain_len, a7=out_reply
     * sp+0..127 = tmp_slot(128B), +128..143 pad, +144..175 save */
    entry   sp, 176
    movi    a8, g_tserve
    l8ui    a8, a8, TSRV_OFF_ENABLED
    beqz    a8, .Lhr_ret0
    movi    a8, 14
    bltu    a6, a8, .Lhr_ret0
    l8ui    a8, a5, 4
    movi    a9, ANON_REQ_TYPE_TIME
    bne     a8, a9, .Lhr_ret0

    l8ui    a8, a5, 5               /* rpath_len */
    srli    a9, a8, 6
    addi    a9, a9, 1
    movi    a10, 3
    bltu    a10, a9, .Lhr_ret0
    extui   a10, a8, 0, 6
    mull    a11, a10, a9            /* path_bytes */
    movi    a10, MC_MAX_PATH_SIZE
    bltu    a10, a11, .Lhr_ret0
    addi    a10, a11, 14
    bltu    a6, a10, .Lhr_ret0

    /* Build temp Waiting struct at sp+0..127 */
    movi    a9, 1
    s8i     a9, sp, TSW_OFF_ACTIVE
    s8i     a8, sp, TSW_OFF_PATH_LEN
    l8ui    a9, a3, (PKT_OFF_PAYLOAD + 1)
    s8i     a9, sp, TSW_OFF_SENDER_HASH
    l8ui    a9, a5, 0
    l8ui    a10, a5, 1; slli a10, a10, 8;  or a9, a9, a10
    l8ui    a10, a5, 2; slli a10, a10, 16; or a9, a9, a10
    l8ui    a10, a5, 3; slli a10, a10, 24; or a9, a9, a10
    s32i    a9, sp, TSW_OFF_TAG
    l32i    a9, a2, NODE_OFF_UPTIME_MS
    movi    a10, TSRV_FETCH_WAIT_MS
    add     a9, a9, a10
    s32i    a9, sp, TSW_OFF_UNTIL_MS

    /* nonce[8] from plain + 6 + path_bytes */
    addi    a9, a11, 6
    movi    a8, 0
1:  add     a10, a9, a8
    add     a10, a5, a10
    l8ui    a10, a10, 0
    addi    a12, a8, TSW_OFF_NONCE
    add     a12, sp, a12
    s8i     a10, a12, 0
    addi    a8, a8, 1
    bltui   a8, TIME_NONCE_LEN, 1b

    /* secret[32] */
    movi    a8, 0
    movi    a13, 32
2:  add     a10, a4, a8
    l8ui    a10, a10, 0
    addi    a12, a8, TSW_OFF_SECRET
    add     a12, sp, a12
    s8i     a10, a12, 0
    addi    a8, a8, 1
    bltu    a8, a13, 2b

    /* path[path_bytes] */
    movi    a8, 0
3:  bgeu    a8, a11, 4f
    addi    a10, a8, 6
    add     a10, a5, a10
    l8ui    a10, a10, 0
    addi    a12, a8, TSW_OFF_PATH
    add     a12, sp, a12
    s8i     a10, a12, 0
    addi    a8, a8, 1
    j       3b

4:  movi    a8, mc_wifi_rt_timefetch_online
    beqz    a8, .Lhr_unav
    callx8  a8
    beqz    a10, .Lhr_unav

    movi    a4, g_tserve_wait
    movi    a8, 0
5:  bgeui   a8, TSW_MAX, .Lhr_busy
    l8ui    a9, a4, TSW_OFF_ACTIVE
    beqz    a9, 6f
    addi    a4, a4, TSW_STRIDE
    addi    a8, a8, 1
    j       5b

6:  movi    a8, 0
    movi    a9, TSW_STRIDE
7:  add     a10, sp, a8
    l32i    a11, a10, 0
    add     a10, a4, a8
    s32i    a11, a10, 0
    addi    a8, a8, 4
    bltu    a8, a9, 7b

    movi    a8, mc_wifi_rt_timefetch_start
    beqz    a8, .Lhr_ret1
    addi    a10, a4, TSW_OFF_NONCE
    movi    a11, g_tserve
    addi    a11, a11, TSRV_OFF_SERVER
    callx8  a8
    beqz    a10, .Lhr_ret1
    movi    a8, 2
    s8i     a8, a4, TSW_OFF_ACTIVE
    j       .Lhr_ret1

.Lhr_unav:
    mov     a10, a2
    mov     a11, sp
    movi    a12, TIME_STATUS_UNAVAILABLE
    movi    a13, 0
    mov     a14, a7
    call8   xt_tsrv_build_answer
    j       .Lhr_ret1

.Lhr_busy:
    mov     a10, a2
    mov     a11, sp
    movi    a12, TIME_STATUS_BUSY
    movi    a13, 0
    mov     a14, a7
    call8   xt_tsrv_build_answer
.Lhr_ret1:
    movi    a2, 1
    retw.n
.Lhr_ret0:
    movi    a2, 0
    retw.n
    .size mc_timeserve_handle_req, . - mc_timeserve_handle_req

    .align 4
    .literal_position
    .globl mc_timeserve_poll
    .type mc_timeserve_poll, @function
mc_timeserve_poll:
    /* a2=node, a3=out_pkt; sp+0..7=nonce8, +8..92=tok85, +96..103=tok_ms */
    entry   sp, 144
    beqz    a2, .Lpl_ret0
    beqz    a3, .Lpl_ret0
    mov     a10, a2
    call8   xt_tsrv_ensure_init
    movi    a4, g_tserve
    l32i    a5, a2, NODE_OFF_UPTIME_MS

    /* 1. Poll completed HTTP TimeFetch */
    movi    a8, mc_wifi_rt_timefetch_take
    beqz    a8, .Lpl_chk_exp
    mov     a10, sp
    addi    a11, sp, 8
    callx8  a8
    beqz    a10, .Lpl_chk_exp
    mov     a6, a10                 /* rc */

    l8ui    a8, a4, TSRV_OFF_BEACON_ST
    bnei    a8, 2, .Lpl_match_wait
    movi    a8, 0
1:  addi    a9, a8, TSRV_OFF_BNONCE
    add     a9, a4, a9
    l8ui    a9, a9, 0
    add     a10, sp, a8
    l8ui    a10, a10, 0
    bne     a9, a10, .Lpl_match_wait
    addi    a8, a8, 1
    bltui   a8, TIME_NONCE_LEN, 1b

    movi    a8, 0
    s8i     a8, a4, TSRV_OFF_BEACON_ST
    bnei    a6, 1, .Lpl_b_retry

    movi    a11, .Ls_tsrv_pub32
    movi    a8, g_ts_ctx
    beqz    a8, 2f
    l8ui    a9, a8, 18
    beqz    a9, 2f
    addi    a11, a8, 40
2:  addi    a10, sp, 8
    addi    a12, a4, TSRV_OFF_BNONCE
    addi    a13, sp, 96
    call8   mc_timesync_verify_token
    bnei    a10, 1, .Lpl_b_retry

    l32i    a10, sp, 96
    l32i    a11, sp, 100
    call8   xt_tsrv_u64_div1000
    movi    a8, 1715806200
    bgeu    a8, a10, 3f
    s32i    a10, a2, NODE_OFF_RTC_SEC
    movi    a8, mc_timesync_note_set
    beqz    a8, 3f
    mov     a10, a2
    movi    a11, TIME_CLOCK_TRUSTED
    callx8  a8
3:  l8ui    a10, a4, TSRV_OFF_BEACONS
    beqz    a10, 4f
    call8   xt_tsrv_period_ms
    add     a10, a5, a10
    s32i    a10, a4, TSRV_OFF_NEXT_MS
4:  l32i    a8, a4, TSRV_OFF_SENT_CNT
    addi    a8, a8, 1
    s32i    a8, a4, TSRV_OFF_SENT_CNT
    mov     a10, a2
    addi    a11, sp, 8
    mov     a12, a3
    call8   mc_timeserve_build_beacon
    mov     a2, a10
    retw.n

.Lpl_b_retry:
    movi    a8, TSRV_RETRY_MS
    add     a8, a5, a8
    s32i    a8, a4, TSRV_OFF_NEXT_MS
    j       .Lpl_chk_exp

.Lpl_match_wait:
    movi    a7, g_tserve_wait
    movi    a12, 0
5:  bgeui   a12, TSW_MAX, .Lpl_chk_exp
    l8ui    a8, a7, TSW_OFF_ACTIVE
    bnei    a8, 2, 6f
    movi    a8, 0
7:  addi    a9, a8, TSW_OFF_NONCE
    add     a9, a7, a9
    l8ui    a9, a9, 0
    add     a10, sp, a8
    l8ui    a10, a10, 0
    bne     a9, a10, 6f
    addi    a8, a8, 1
    bltui   a8, TIME_NONCE_LEN, 7b
    movi    a8, 0
    s8i     a8, a7, TSW_OFF_ACTIVE
    mov     a10, a2
    mov     a11, a7
    beqi    a6, 1, 8f
    movi    a12, TIME_STATUS_UNAVAILABLE
    movi    a13, 0
    j       9f
8:  movi    a12, TIME_STATUS_READY
    addi    a13, sp, 8
9:  mov     a14, a3
    call8   xt_tsrv_build_answer
    mov     a2, a10
    retw.n
6:  addi    a7, a7, TSW_STRIDE
    addi    a12, a12, 1
    j       5b

.Lpl_chk_exp:
    movi    a7, g_tserve_wait
    movi    a12, 0
10: bgeui   a12, TSW_MAX, .Lpl_chk_bto
    l8ui    a8, a7, TSW_OFF_ACTIVE
    beqz    a8, 11f
    l32i    a8, a7, TSW_OFF_UNTIL_MS
    sub     a8, a5, a8
    bltz    a8, 11f
    movi    a8, 0
    s8i     a8, a7, TSW_OFF_ACTIVE
    mov     a10, a2
    mov     a11, a7
    movi    a12, TIME_STATUS_UNAVAILABLE
    movi    a13, 0
    mov     a14, a3
    call8   xt_tsrv_build_answer
    mov     a2, a10
    retw.n
11: addi    a7, a7, TSW_STRIDE
    addi    a12, a12, 1
    j       10b

.Lpl_chk_bto:
    l8ui    a8, a4, TSRV_OFF_BEACON_ST
    bnei    a8, 2, .Lpl_start
    l32i    a8, a4, TSRV_OFF_ASKED_MS
    sub     a8, a5, a8
    movi    a9, TSRV_FETCH_WAIT_MS
    bltu    a8, a9, .Lpl_ret0
    movi    a8, 0
    s8i     a8, a4, TSRV_OFF_BEACON_ST
    movi    a8, TSRV_RETRY_MS
    add     a8, a5, a8
    s32i    a8, a4, TSRV_OFF_NEXT_MS

.Lpl_start:
    movi    a8, mc_wifi_rt_timefetch_online
    beqz    a8, .Lpl_ret0
    callx8  a8
    beqz    a10, .Lpl_ret0
    movi    a6, mc_wifi_rt_timefetch_start
    beqz    a6, .Lpl_ret0

    movi    a7, g_tserve_wait
    movi    a12, 0
12: bgeui   a12, TSW_MAX, .Lpl_chk_bstart
    l8ui    a8, a7, TSW_OFF_ACTIVE
    bnei    a8, 1, 13f
    addi    a10, a7, TSW_OFF_NONCE
    addi    a11, a4, TSRV_OFF_SERVER
    callx8  a6
    beqz    a10, .Lpl_ret0
    movi    a8, 2
    s8i     a8, a7, TSW_OFF_ACTIVE
    j       .Lpl_ret0
13: addi    a7, a7, TSW_STRIDE
    addi    a12, a12, 1
    j       12b

.Lpl_chk_bstart:
    l8ui    a8, a4, TSRV_OFF_BEACON_ST
    beqi    a8, 1, .Lpl_do_bstart
    bnez    a8, .Lpl_ret0
    l8ui    a8, a4, TSRV_OFF_ENABLED
    beqz    a8, .Lpl_ret0
    l8ui    a8, a4, TSRV_OFF_BEACONS
    beqz    a8, .Lpl_ret0
    l32i    a8, a4, TSRV_OFF_NEXT_MS
    sub     a8, a5, a8
    bltz    a8, .Lpl_ret0

.Lpl_do_bstart:
    movi    a8, hal_rng_fill
    beqz    a8, 14f
    addi    a10, a4, TSRV_OFF_BNONCE
    movi    a11, TIME_NONCE_LEN
    callx8  a8
    j       15f
14: l32i    a8, a2, NODE_OFF_RTC_SEC
    xor     a8, a8, a5
    s32i    a8, a4, TSRV_OFF_BNONCE
    l32i    a9, a4, TSRV_OFF_SENT_CNT
    addi    a9, a9, 1
    l32i    a10, a2, NODE_OFF_PUB_KEY
    xor     a9, a9, a10
    s32i    a9, a4, (TSRV_OFF_BNONCE + 4)
15: addi    a10, a4, TSRV_OFF_BNONCE
    addi    a11, a4, TSRV_OFF_SERVER
    callx8  a6
    beqz    a10, .Lpl_bstart_busy
    movi    a8, 2
    s8i     a8, a4, TSRV_OFF_BEACON_ST
    s32i    a5, a4, TSRV_OFF_ASKED_MS
    j       .Lpl_ret0
.Lpl_bstart_busy:
    l8ui    a8, a4, TSRV_OFF_BEACON_ST
    bnez    a8, .Lpl_ret0
    movi    a8, TSRV_RETRY_MS
    add     a8, a5, a8
    s32i    a8, a4, TSRV_OFF_NEXT_MS

.Lpl_ret0:
    movi    a2, 0
    retw.n
    .size mc_timeserve_poll, . - mc_timeserve_poll

/* ============================================================================
 * Gateway CLI (no quou/remu; uses xt_udiv32 + mull)
 * ============================================================================ */
    .align 4
    .type xt_tscli_eq, @function
xt_tscli_eq:
    entry   sp, 16
    movi    a8, 0
1:  add     a9, a4, a8
    l8ui    a9, a9, 0
    beqz    a9, 2f
    bgeu    a8, a3, 3f
    add     a10, a2, a8
    l8ui    a10, a10, 0
    bne     a9, a10, 3f
    addi    a8, a8, 1
    j       1b
2:  bne     a8, a3, 3f
    movi    a2, 1
    retw.n
3:  movi    a2, 0
    retw.n

    .align 4
    .type xt_tscli_pfx, @function
xt_tscli_pfx:
    entry   sp, 16
    movi    a8, 0
1:  add     a9, a4, a8
    l8ui    a9, a9, 0
    beqz    a9, 2f
    bgeu    a8, a3, 3f
    add     a10, a2, a8
    l8ui    a10, a10, 0
    bne     a9, a10, 3f
    addi    a8, a8, 1
    j       1b
2:  mov     a2, a8
    retw.n
3:  movi    a2, 0
    retw.n

    .align 4
    .type xt_tscli_puts, @function
xt_tscli_puts:
    /* a2=resp, a3=cap, a4=pos, a5=cstr -> a2=new_pos */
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

    .align 4
    .literal_position
    .type xt_tscli_put_u32, @function
xt_tscli_put_u32:
    /* a2=resp, a3=cap, a4=pos, a5=val -> a2=new_pos */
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
    movi    a8, 10
    mull    a8, a10, a8
    sub     a8, a5, a8
    addi    a8, a8, '0'
    add     a9, sp, a6
    s8i     a8, a9, 0
    addi    a6, a6, 1
    mov     a5, a10
    j       1b
2:  beqz    a6, 3f
    addi    a6, a6, -1
    bgeu    a4, a3, 3f
    add     a9, sp, a6
    l8ui    a8, a9, 0
    add     a9, a2, a4
    s8i     a8, a9, 0
    addi    a4, a4, 1
    j       2b
3:  mov     a2, a4
    retw.n

    .align 4
    .literal_position
    .globl mc_timeserve_cli
    .type mc_timeserve_cli, @function
mc_timeserve_cli:
    /* a2=node, a3=cmd, a4=cmd_len, a5=resp, a6=resp_cap -> resp_len */
    entry   sp, 32
    mov     a10, a2
    call8   xt_tsrv_ensure_init
    movi    a7, g_tserve

    /* 1. "time beacon" */
    mov     a10, a3; mov a11, a4; movi a12, .Ls_tscli_tbeacon
    call8   xt_tscli_eq
    beqz    a10, .Ltsc_gserve
    mov     a10, a2
    call8   mc_timeserve_trigger_beacon
    beqz    a10, 1f
    movi    a13, .Ls_tscli_bfetch
    j       .Ltsc_ret_cstr
1:  movi    a13, .Ls_tscli_boff
    j       .Ltsc_ret_cstr

.Ltsc_gserve:
    mov     a10, a3; mov a11, a4; movi a12, .Ls_tscli_gserve
    call8   xt_tscli_eq
    beqz    a10, .Ltsc_sserve
    l8ui    a8, a7, TSRV_OFF_ENABLED
    bnez    a8, 1f
    movi    a13, .Ls_tscli_gt_off
    j       .Ltsc_ret_cstr
1:  mov     a10, a5; mov a11, a6; movi a12, 0; movi a13, .Ls_tscli_gt_on
    call8   xt_tscli_puts
    mov     a12, a10; mov a10, a5; mov a11, a6; l8ui a13, a7, TSRV_OFF_BEACONS
    call8   xt_tscli_put_u32
    mov     a12, a10; mov a10, a5; mov a11, a6; movi a13, .Ls_tscli_day_from
    call8   xt_tscli_puts
    mov     a12, a10; mov a10, a5; mov a11, a6; addi a13, a7, TSRV_OFF_SERVER
    call8   xt_tscli_puts
    mov     a2, a10
    retw.n

.Ltsc_sserve:
    mov     a10, a3; mov a11, a4; movi a12, .Ls_tscli_sserve
    call8   xt_tscli_pfx
    beqz    a10, .Ltsc_gbeacon
    add     a8, a3, a10
    sub     a9, a4, a10
    beqz    a9, .Ltsc_err_onoff
    l8ui    a10, a8, 0
    movi    a11, '1'; beq a10, a11, .Ltsc_sv_on
    movi    a11, '0'; beq a10, a11, .Ltsc_sv_off
    movi    a11, 'o'; bne a10, a11, .Ltsc_err_onoff
    bnei    a9, 2, 1f
    l8ui    a10, a8, 1; movi a11, 'n'; beq a10, a11, .Ltsc_sv_on
    j       .Ltsc_err_onoff
1:  bnei    a9, 3, .Ltsc_err_onoff
    l8ui    a10, a8, 1; movi a11, 'f'; bne a10, a11, .Ltsc_err_onoff
    l8ui    a10, a8, 2; movi a11, 'f'; beq a10, a11, .Ltsc_sv_off
.Ltsc_err_onoff:
    movi    a13, .Ls_tscli_err_onoff
    j       .Ltsc_ret_cstr
.Ltsc_sv_on:
    mov     a10, a2; movi a11, 1; call8 mc_timeserve_set_enabled
    movi    a13, .Ls_tscli_ok_on
    j       .Ltsc_ret_cstr
.Ltsc_sv_off:
    mov     a10, a2; movi a11, 0; call8 mc_timeserve_set_enabled
    movi    a13, .Ls_tscli_ok_off
    j       .Ltsc_ret_cstr

.Ltsc_gbeacon:
    mov     a10, a3; mov a11, a4; movi a12, .Ls_tscli_gbeacon
    call8   xt_tscli_eq
    beqz    a10, .Ltsc_sbeacon
    mov     a10, a5; mov a11, a6; movi a12, 0; movi a13, .Ls_tscli_gt
    call8   xt_tscli_puts
    mov     a12, a10; mov a10, a5; mov a11, a6; l8ui a13, a7, TSRV_OFF_BEACONS
    call8   xt_tscli_put_u32
    mov     a2, a10
    retw.n

.Ltsc_sbeacon:
    mov     a10, a3; mov a11, a4; movi a12, .Ls_tscli_sbeacon
    call8   xt_tscli_pfx
    beqz    a10, .Ltsc_gserver
    add     a8, a3, a10
    sub     a9, a4, a10
    beqz    a9, .Ltsc_err_bcn
    movi    a10, 0
    movi    a11, 0
    movi    a13, 10
1:  bgeu    a11, a9, 2f
    add     a12, a8, a11
    l8ui    a12, a12, 0
    addi    a12, a12, -'0'
    bgeu    a12, a13, .Ltsc_err_bcn
    mull    a10, a10, a13
    add     a10, a10, a12
    addi    a11, a11, 1
    j       1b
2:  movi    a13, 24
    bltu    a13, a10, .Ltsc_err_bcn
    call8   mc_timeserve_set_beacons
    movi    a13, .Ls_tscli_ok
    j       .Ltsc_ret_cstr
.Ltsc_err_bcn:
    movi    a13, .Ls_tscli_err_bcn
    j       .Ltsc_ret_cstr

.Ltsc_gserver:
    mov     a10, a3; mov a11, a4; movi a12, .Ls_tscli_gserver
    call8   xt_tscli_eq
    beqz    a10, .Ltsc_sserver
    mov     a10, a5; mov a11, a6; movi a12, 0; movi a13, .Ls_tscli_gt
    call8   xt_tscli_puts
    mov     a12, a10; mov a10, a5; mov a11, a6; addi a13, a7, TSRV_OFF_SERVER
    call8   xt_tscli_puts
    mov     a2, a10
    retw.n

.Ltsc_sserver:
    mov     a10, a3; mov a11, a4; movi a12, .Ls_tscli_sserver
    call8   xt_tscli_pfx
    beqz    a10, .Ltsc_nomatch
    add     a8, a3, a10
    sub     a9, a4, a10
    beqz    a9, .Ltsc_err_srv
    movi    a11, 63
    bltu    a11, a9, .Ltsc_err_srv
    movi    a11, 0
    movi    a13, ' '
1:  bgeu    a11, a9, 2f
    add     a12, a8, a11
    l8ui    a12, a12, 0
    bgeu    a13, a12, .Ltsc_err_srv
    addi    a11, a11, 1
    j       1b
2:  mov     a10, a8
    mov     a11, a9
    call8   mc_timeserve_set_server
    movi    a13, .Ls_tscli_ok
    j       .Ltsc_ret_cstr
.Ltsc_err_srv:
    movi    a13, .Ls_tscli_err_srv
.Ltsc_ret_cstr:
    mov     a10, a5; mov a11, a6; movi a12, 0
    call8   xt_tscli_puts
    mov     a2, a10
    retw.n
.Ltsc_nomatch:
    movi    a2, 0
    retw.n
    .size mc_timeserve_cli, . - mc_timeserve_cli

    .section .rodata.timeserve, "a", @progbits
    .align 4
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
    .align 4
    .globl g_tserve
g_tserve:               .space TSRV_STATE_SIZE
g_tserve_wait:          .space (TSW_MAX * TSW_STRIDE)
