/* ============================================================================
 * MeshCore-RS Phase 2 — Xtensa LX7 (ESP32-S3) Signed Network Time Sync
 * Split from arch/xtensa/proto/region_room.S for modular navigation.
 * ============================================================================ */


#undef BOARD_HELTEC_V4
#undef BOARD_HELTEC_V3
#undef BOARD_HELTEC_PAPER
#undef BOARD_T3S3
#include "meshcore_consts.inc"

#include "proto_consts.inc"

    .section .rodata
    .align 4
.Lstr_time_ctx:     .ascii "meshcore-time/1"

    .text

/* ============================================================================
 * 3. SIGNED NETWORK TIME SYNC (timesync.rs)
 * ============================================================================ */

/* ----------------------------------------------------------------------------
 * u32 mc_timesync_verify_token(const u8 *tok85, const u8 *server_pub32,
 *                              const u8 *expected_nonce8_or_null,
 *                              u64 *out_unix_ms)
 *   a2 = tok85, a3 = server_pub32, a4 = expected_nonce8_or_null, a5 = out_unix_ms
 *   Token: [ver(1)=1][unix_ms(8 LE)][nonce(8)][key_id(4)][Ed25519 sig(64)]
 *   Signed message (32B): "meshcore-time/1" (15B) || tok85[0..17] (17B).
 *   key_id == SHA-256(server_pub32)[0..4].
 *   Returns 1 if valid, 0 otherwise.
 *   Stack frame (112B): [0..31] digest32, [32..63] msg32, [80..111] save.
 * ---------------------------------------------------------------------------- */
    .align 4
    .global mc_timesync_verify_token
    .type mc_timesync_verify_token, @function
mc_timesync_verify_token:
    entry   sp, 112

    /* Check version == TIME_TOKEN_VERSION (1) */
    l8ui    a8, a2, 0
    movi    a9, TIME_TOKEN_VERSION
    bne     a8, a9, .Ltsv_fail

    /* If expected_nonce8 != NULL, verify tok85[9..16] == expected_nonce8[0..7] */
    beqz    a4, .Ltsv_chk_kid
    movi    a8, 0
.Ltsv_ncmp:
    addi    a9, a2, 9
    add     a9, a9, a8
    add     a10, a4, a8
    l8ui    a11, a9, 0
    l8ui    a12, a10, 0
    bne     a11, a12, .Ltsv_fail
    addi    a8, a8, 1
    movi    a9, 8
    bltu    a8, a9, .Ltsv_ncmp

.Ltsv_chk_kid:
    /* Compute SHA-256(server_pub32, 32) -> sp[0..31] */
    mov     a10, a3
    movi    a11, MC_PUB_KEY_SIZE
    mov     a12, sp
    call8   mc_sha256

    /* Compare digest[0..3] with tok85[17..20] */
    movi    a8, 0
.Ltsv_kcmp:
    add     a9, sp, a8
    addi    a10, a2, 17
    add     a10, a10, a8
    l8ui    a11, a9, 0
    l8ui    a12, a10, 0
    bne     a11, a12, .Ltsv_fail
    addi    a8, a8, 1
    movi    a9, 4
    bltu    a8, a9, .Ltsv_kcmp

    /* Build signed message at sp+32: "meshcore-time/1" (15B) || tok85[0..17] */
    movi    a8, .Lstr_time_ctx
    addi    a9, sp, 32
    movi    a10, 15
.Ltsv_cpctx:
    l8ui    a11, a8, 0
    s8i     a11, a9, 0
    addi    a8, a8, 1
    addi    a9, a9, 1
    addi    a10, a10, -1
    bnez    a10, .Ltsv_cpctx

    mov     a8, a2
    movi    a10, 17
.Ltsv_cpbody:
    l8ui    a11, a8, 0
    s8i     a11, a9, 0
    addi    a8, a8, 1
    addi    a9, a9, 1
    addi    a10, a10, -1
    bnez    a10, .Ltsv_cpbody

    /* mc_ed25519_verify(server_pub32, sp+32, 32, tok85+21) */
    mov     a10, a3
    addi    a11, sp, 32
    movi    a12, 32
    addi    a13, a2, 21
    call8   mc_ed25519_verify
    beqz    a10, .Ltsv_fail

    /* Copy unix_ms (8B LE from tok85[1..8]) to out_unix_ms if non-NULL */
    beqz    a5, .Ltsv_ok
    movi    a8, 0
.Ltsv_cpms:
    addi    a9, a2, 1
    add     a9, a9, a8
    add     a10, a5, a8
    l8ui    a11, a9, 0
    s8i     a11, a10, 0
    addi    a8, a8, 1
    movi    a9, 8
    bltu    a8, a9, .Ltsv_cpms

.Ltsv_ok:
    movi    a2, 1
    retw.n
.Ltsv_fail:
    movi    a2, 0
    retw.n
    .size mc_timesync_verify_token, .-mc_timesync_verify_token


/* ----------------------------------------------------------------------------
 * u32 mc_timesync_apply(u64 *cur_unix_ms, const u8 *tok85, const u8 *pub32,
 *                       const u8 *expected_nonce8_or_null, u32 rtt_ms)
 *   a2=cur_unix_ms, a3=tok85, a4=pub32, a5=expected_nonce8_or_null, a6=rtt_ms
 *   - Nonce request (a5 != NULL): rejects RTT > TIME_MAX_RTT_MS (30000); sets
 *     *cur_unix_ms = token_ms + (rtt_ms / 2) (can step forward or backward).
 *   - Beacon (a5 == NULL): forward-only! Rejects if token_ms <= *cur_unix_ms
 *     (or step < 250ms). Sets *cur_unix_ms = token_ms.
 *   Returns 1 if clock updated, 0 if rejected.
 * ---------------------------------------------------------------------------- */
    .align 4
    .global mc_timesync_apply
    .type mc_timesync_apply, @function
mc_timesync_apply:
    entry   sp, 48

    beqz    a5, .Ltsa_verify
    movi    a8, TIME_MAX_RTT_MS     /* 30000 ms */
    bltu    a8, a6, .Ltsa_rej

.Ltsa_verify:
    mov     a10, a3
    mov     a11, a4
    mov     a12, a5
    mov     a13, sp                 /* tok_ms u64 at sp[0..7] */
    call8   mc_timesync_verify_token
    beqz    a10, .Ltsa_rej

    l32i    a8, sp, 0               /* tok_lo */
    l32i    a9, sp, 4               /* tok_hi */

    bnez    a5, .Ltsa_nonce_set

    /* Beacon mode: strictly forward-only (tok_ms - cur_ms >= 250) */
    l32i    a10, a2, 0              /* cur_lo */
    l32i    a11, a2, 4              /* cur_hi */
    /* Compare 64-bit unsigned: tok <= cur -> reject */
    bltu    a9, a11, .Ltsa_rej
    bne     a9, a11, .Ltsa_beacon_diff
    bgeu    a10, a8, .Ltsa_rej      /* tok_lo <= cur_lo */
.Ltsa_beacon_diff:
    /* diff = tok - cur; if hi == 0 and lo < 250 -> reject */
    sub     a12, a8, a10            /* diff_lo */
    sub     a13, a9, a11            /* diff_hi */
    bgeu    a8, a10, .Ltsa_nb
    addi    a13, a13, -1
.Ltsa_nb:
    bnez    a13, .Ltsa_store
    movi    a14, 250
    bltu    a12, a14, .Ltsa_rej
    j       .Ltsa_store

.Ltsa_nonce_set:
    /* tok_ms += rtt_ms >> 1 */
    srli    a10, a6, 1
    add     a11, a8, a10
    bgeu    a11, a8, .Ltsa_nc
    addi    a9, a9, 1
.Ltsa_nc:
    mov     a8, a11

.Ltsa_store:
    s32i    a8, a2, 0
    s32i    a9, a2, 4
    movi    a2, 1
    retw.n

.Ltsa_rej:
    movi    a2, 0
    retw.n
    .size mc_timesync_apply, .-mc_timesync_apply


/* ============================================================================
 * 3b. Live Air Network Time Engine (Xtensa LX7 — timesync.rs wire parity)
 *   Windowed ABI, dc232b + ESP32-S3 compatible (ZERO muluh/mulsh/quou/remu!).
 * ============================================================================ */
    .weak mc_companion_find_pub_by_prefix6
    .weak hal_rng_fill


    .section .rodata
    .align 4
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
    .align 8
    .global g_ts_ctx
g_ts_ctx:           .space 72
g_ts_gateways:      .space (TS_GW_MAX * TS_GW_STRIDE)
g_ts_pending:       .space 92

    .text
    .align 4

/* Helper: (a2 = u32 sec) * 1000 -> a2 = lo, a3 = hi (no muluh!) */
    .type xt_u32_mul1000_64, @function
xt_u32_mul1000_64:
    entry   sp, 16
    extui   a8, a2, 0, 16
    srli    a9, a2, 16
    movi    a10, 1000
    mull    a8, a8, a10
    mull    a9, a9, a10
    slli    a11, a9, 16
    srli    a3, a9, 16
    add     a2, a8, a11
    bgeu    a2, a8, 1f
    addi    a3, a3, 1
1:  retw.n
    .size xt_u32_mul1000_64, .-xt_u32_mul1000_64

/* Helper: (a2 = lo, a3 = hi) / 1000 -> a2 = u32 seconds (no quou!) */
    .align 4
    .type xt_u64_div1000, @function
xt_u64_div1000:
    entry   sp, 16
    movi    a8, 0                       /* rem */
    movi    a9, 1000
    movi    a10, 64
1:  srli    a11, a3, 31
    slli    a8, a8, 1
    or      a8, a8, a11
    srli    a12, a2, 31
    slli    a3, a3, 1
    or      a3, a3, a12
    slli    a2, a2, 1
    bltu    a8, a9, 2f
    sub     a8, a8, a9
    addi    a2, a2, 1
2:  addi    a10, a10, -1
    bnez    a10, 1b
    retw.n
    .size xt_u64_div1000, .-xt_u64_div1000

/* Helper: u32 a2 / u32 a3 -> a2 = quot, a3 = rem (no quou!) */
    .align 4
    .type xt_ts_udiv32, @function
xt_ts_udiv32:
    entry   sp, 16
    movi    a8, 0                       /* quot */
    movi    a9, 0                       /* rem */
    beqz    a3, 3f
    movi    a10, 32
1:  srli    a11, a2, 31
    slli    a9, a9, 1
    or      a9, a9, a11
    slli    a2, a2, 1
    slli    a8, a8, 1
    bltu    a9, a3, 2f
    sub     a9, a9, a3
    addi    a8, a8, 1
2:  addi    a10, a10, -1
    bnez    a10, 1b
3:  mov     a2, a8
    mov     a3, a9
    retw.n
    .size xt_ts_udiv32, .-xt_ts_udiv32

/* Sync g_ts_ctx.unix_ms with node->rtc_sec (a2 = node) */
    .align 4
    .type xt_ts_sync_from_node, @function
xt_ts_sync_from_node:
    entry   sp, 32
    movi    a4, g_ts_ctx
    l32i    a5, a2, NODE_OFF_RTC_SEC
    l32i    a6, a4, 8                   /* last_rtc_sec */
    beq     a5, a6, 2f
    beqz    a6, 1f
    addi    a8, a6, 1
    bne     a5, a8, 1f
    s32i    a5, a4, 8
    l32i    a8, a4, 0
    l32i    a9, a4, 4
    addi    a10, a8, 1000
    bgeu    a10, a8, 3f
    addi    a9, a9, 1
3:  s32i    a10, a4, 0
    s32i    a9, a4, 4
    retw.n
1:  s32i    a5, a4, 8
    mov     a10, a5
    call8   xt_u32_mul1000_64
    s32i    a10, a4, 0
    s32i    a11, a4, 4
2:  retw.n
    .size xt_ts_sync_from_node, .-xt_ts_sync_from_node

    .align 4
    .global mc_timesync_get_mode
    .type mc_timesync_get_mode, @function
mc_timesync_get_mode:
    entry   sp, 16
    movi    a8, g_ts_ctx
    l8ui    a2, a8, 16
    beqz    a2, 1f
    addi    a2, a2, -1
    retw.n
1:  movi    a2, TIME_MODE_LISTEN
    retw.n
    .size mc_timesync_get_mode, .-mc_timesync_get_mode

    .align 4
    .global mc_timesync_set_mode
    .type mc_timesync_set_mode, @function
mc_timesync_set_mode:
    entry   sp, 16
    movi    a8, 2
    bgeu    a8, a2, 1f
    movi    a2, TIME_MODE_LISTEN
1:  addi    a2, a2, 1
    movi    a8, g_ts_ctx
    s8i     a2, a8, 16
    movi    a9, 0
    s8i     a9, a8, 19
    retw.n
    .size mc_timesync_set_mode, .-mc_timesync_set_mode

    .align 4
    .global mc_timesync_get_clock_state
    .type mc_timesync_get_clock_state, @function
mc_timesync_get_clock_state:
    entry   sp, 16
    movi    a8, g_ts_ctx
    l8ui    a2, a8, 17
    retw.n
    .size mc_timesync_get_clock_state, .-mc_timesync_get_clock_state

    .align 4
    .global mc_timesync_note_set
    .type mc_timesync_note_set, @function
mc_timesync_note_set:
    entry   sp, 32
    movi    a4, g_ts_ctx
    s8i     a3, a4, 17
    beqz    a2, 1f
    l32i    a5, a2, NODE_OFF_RTC_SEC
    s32i    a5, a4, 8
    mov     a10, a5
    call8   xt_u32_mul1000_64
    s32i    a10, a4, 0
    s32i    a11, a4, 4
    movi    a8, TIME_CLOCK_TRUSTED
    bne     a3, a8, 1f
    l32i    a8, a2, NODE_OFF_UPTIME_MS
    s32i    a8, a4, 12
1:  retw.n
    .size mc_timesync_note_set, .-mc_timesync_note_set

    .align 4
    .global mc_timesync_set_key
    .type mc_timesync_set_key, @function
mc_timesync_set_key:
    entry   sp, 16
    movi    a8, g_ts_ctx
    bnez    a2, 1f
    movi    a9, 0
    s8i     a9, a8, 18
    retw.n
1:  addi    a9, a8, 40
    movi    a10, 0
2:  add     a11, a2, a10; l8ui a11, a11, 0
    add     a12, a9, a10; s8i  a11, a12, 0
    addi    a10, a10, 1
    bnei    a10, 32, 2b
    movi    a9, 1
    s8i     a9, a8, 18
    retw.n
    .size mc_timesync_set_key, .-mc_timesync_set_key

    .align 4
    .global mc_timesync_learn_pub
    .type mc_timesync_learn_pub, @function
mc_timesync_learn_pub:
    entry   sp, 16
    beqz    a2, 4f
    movi    a8, g_ts_ctx
    l8ui    a9, a8, 31
    movi    a10, g_ts_gateways
    movi    a11, 0
1:  bgeu    a11, a9, 4f
    movi    a12, 0
2:  add     a13, a10, a12; l8ui a13, a13, 0
    add     a14, a2, a12;  l8ui a14, a14, 0
    bne     a13, a14, 3f
    addi    a12, a12, 1
    bnei    a12, 6, 2b
    movi    a12, 0
5:  add     a14, a2, a12;  l8ui a14, a14, 0
    addi    a13, a10, 8; add a13, a13, a12; s8i a14, a13, 0
    addi    a12, a12, 1
    bnei    a12, 32, 5b
    movi    a12, 1; s8i a12, a10, 6
    retw.n
3:  addi    a10, a10, TS_GW_STRIDE
    addi    a11, a11, 1
    j       1b
4:  retw.n
    .size mc_timesync_learn_pub, .-mc_timesync_learn_pub

/* Upsert gateway slot & route: a2=node, a3=pkt, a4=prefix6, a5=pub32_or_null */
    .align 4
    .type xt_ts_upsert_gw_route, @function
xt_ts_upsert_gw_route:
    entry   sp, 32
    movi    a6, g_ts_ctx
    l8ui    a7, a6, 31
    movi    a8, g_ts_gateways
    movi    a9, 0
.Lxtug_find:
    bgeu    a9, a7, .Lxtug_alloc
    movi    a10, 0
1:  add     a11, a8, a10; l8ui a11, a11, 0
    add     a12, a4, a10; l8ui a12, a12, 0
    bne     a11, a12, .Lxtug_fnxt
    addi    a10, a10, 1
    bnei    a10, 6, 1b
    mov     a7, a8                      /* slot */
    j       .Lxtug_fill
.Lxtug_fnxt:
    addi    a8, a8, TS_GW_STRIDE
    addi    a9, a9, 1
    j       .Lxtug_find

.Lxtug_alloc:
    bgeui   a7, TS_GW_MAX, .Lxtug_evict
    addi    a9, a7, 1
    s8i     a9, a6, 31
    mov     a7, a8
    j       .Lxtug_init
.Lxtug_evict:
    movi    a8, g_ts_gateways
    mov     a7, a8
    l32i    a9, a8, 108
    movi    a10, 1
    addi    a11, a8, TS_GW_STRIDE
2:  bgeui   a10, TS_GW_MAX, .Lxtug_init
    l32i    a12, a11, 108
    bgeu    a12, a9, 3f
    mov     a9, a12; mov a7, a11
3:  addi    a11, a11, TS_GW_STRIDE
    addi    a10, a10, 1
    j       2b

.Lxtug_init:
    movi    a8, 0
    s8i     a8, a7, 6
    s8i     a8, a7, 7
    movi    a9, 0
4:  add     a10, a4, a9; l8ui a10, a10, 0
    add     a11, a7, a9; s8i  a10, a11, 0
    addi    a9, a9, 1
    bnei    a9, 6, 4b

.Lxtug_fill:
    beqz    a5, .Lxtug_try_lookup
    movi    a9, 0
5:  add     a10, a5, a9; l8ui a10, a10, 0
    addi    a11, a7, 8; add a11, a11, a9; s8i a10, a11, 0
    addi    a9, a9, 1
    bnei    a9, 32, 5b
    movi    a8, 1; s8i a8, a7, 6
    j       .Lxtug_route

.Lxtug_try_lookup:
    l8ui    a8, a7, 6
    bnez    a8, .Lxtug_route
    l32i    a8, a2, NODE_OFF_NEIGHBOR_COUNT
    movi    a9, NEIGHBOR_MAX
    bgeu    a9, a8, 6f; mov a8, a9
6:  addi    a9, a2, NODE_OFF_NEIGHBORS
    movi    a10, 0
.Lxtug_nblp:
    bgeu    a10, a8, .Lxtug_try_comp
    movi    a11, 0
7:  add     a12, a9, a11; l8ui a12, a12, 0
    add     a13, a7, a11; l8ui a13, a13, 0
    bne     a12, a13, 8f
    addi    a11, a11, 1
    bnei    a11, 6, 7b
    movi    a11, 0
9:  add     a12, a9, a11; l8ui a12, a12, 0
    addi    a13, a7, 8; add a13, a13, a11; s8i a12, a13, 0
    addi    a11, a11, 1
    bnei    a11, 32, 9b
    movi    a11, 1; s8i a11, a7, 6
    j       .Lxtug_route
8:  addi    a9, a9, NEIGHBOR_STRIDE
    addi    a10, a10, 1
    j       .Lxtug_nblp

.Lxtug_try_comp:
    movi    a8, mc_companion_find_pub_by_prefix6
    beqz    a8, .Lxtug_route
    mov     a10, a7
    addi    a11, a7, 8
    callx8  a8
    beqz    a10, .Lxtug_route
    movi    a8, 1; s8i a8, a7, 6

.Lxtug_route:
    beqz    a3, .Lxtug_done
    l8ui    a8, a3, PKT_OFF_HEADER
    extui   a8, a8, 0, 2
    beqi    a8, MC_ROUTE_FLOOD, .Lxtug_rflood
    beqz    a8, .Lxtug_rflood
    movi    a8, 0; s8i a8, a7, 40
    movi    a8, 1; s8i a8, a7, 7
    j       .Lxtug_stamp
.Lxtug_rflood:
    l8ui    a8, a3, PKT_OFF_PATH_LEN
    s8i     a8, a7, 40
    srli    a9, a8, 6
    beqi    a9, 3, .Lxtug_done
    addi    a9, a9, 1
    extui   a8, a8, 0, 6
    mull    a9, a8, a9
    movi    a10, MC_MAX_PATH_SIZE
    bgeu    a10, a9, 1f; mov a9, a10
1:  addi    a10, a3, PKT_OFF_PATH
    addi    a11, a7, 41
    movi    a12, 0
2:  bgeu    a12, a9, 3f
    add     a13, a10, a12; l8ui a13, a13, 0
    add     a14, a11, a12; s8i  a13, a14, 0
    addi    a12, a12, 1
    j       2b
3:  movi    a8, 1; s8i a8, a7, 7
.Lxtug_stamp:
    l32i    a8, a2, NODE_OFF_UPTIME_MS
    s32i    a8, a7, 108
.Lxtug_done:
    retw.n
    .size xt_ts_upsert_gw_route, .-xt_ts_upsert_gw_route

/* Commit trusted est_ms: a2=est_lo, a3=est_hi, a4=node -> a2 = 1/0 */
    .align 4
    .type xt_ts_commit_trusted, @function
xt_ts_commit_trusted:
    entry   sp, 32
    movi    a5, g_ts_ctx
    l8ui    a8, a5, 17
    bnei    a8, TIME_CLOCK_TRUSTED, .Lxtct_ok

    l32i    a8, a5, 0                   /* cur_lo */
    l32i    a9, a5, 4                   /* cur_hi */
    bltu    a3, a9, .Lxtct_neg
    bne     a3, a9, .Lxtct_pos
    bltu    a2, a8, .Lxtct_neg
.Lxtct_pos:
    sub     a6, a2, a8
    sub     a7, a3, a9
    bgeu    a2, a8, .Lxtct_win
    addi    a7, a7, -1
    j       .Lxtct_win
.Lxtct_neg:
    sub     a6, a8, a2
    sub     a7, a9, a3
    bgeu    a8, a2, .Lxtct_win
    addi    a7, a7, -1
.Lxtct_win:
    bnez    a7, .Lxtct_rej
    l32i    a8, a4, NODE_OFF_UPTIME_MS
    l32i    a9, a5, 12
    sub     a10, a8, a9
    movi    a11, 200
    call8   xt_ts_udiv32
    movi    a8, 30000
    add     a8, a10, a8
    bltu    a8, a6, .Lxtct_rej

.Lxtct_ok:
    s32i    a2, a5, 0
    s32i    a3, a5, 4
    mov     a10, a2
    mov     a11, a3
    call8   xt_u64_div1000
    s32i    a10, a4, NODE_OFF_RTC_SEC
    s32i    a10, a5, 8
    movi    a8, TIME_CLOCK_TRUSTED
    s8i     a8, a5, 17
    l32i    a8, a4, NODE_OFF_UPTIME_MS
    s32i    a8, a5, 12
    movi    a8, 0
    s8i     a8, a5, 19
    movi    a2, 1
    retw.n
.Lxtct_rej:
    movi    a2, 0
    retw.n
    .size xt_ts_commit_trusted, .-xt_ts_commit_trusted

/* u32 mc_timesync_rx_packet(NodeState *node=a2, const Packet *pkt=a3) -> 0/1/2 */
    .align 4
    .global mc_timesync_rx_packet
    .type mc_timesync_rx_packet, @function
mc_timesync_rx_packet:
    entry   sp, 256                     /* 0..7 tok_ms, 16..207 plain_buf */
    beqz    a2, .Lxtsrx_ret0
    beqz    a3, .Lxtsrx_ret0

    mov     a10, a2
    call8   xt_ts_sync_from_node
    call8   mc_timesync_get_mode
    mov     a4, a10                     /* a4 = mode */

    l8ui    a5, a3, PKT_OFF_HEADER
    extui   a5, a5, MC_PH_TYPE_SHIFT, 4 /* a5 = payload_type */

    beqi    a5, MC_PT_GRP_DATA, .Lxtsrx_grp
    beqi    a5, MC_PT_ADVERT,   .Lxtsrx_adv
    beqi    a5, MC_PT_RESPONSE, .Lxtsrx_resp
    beqi    a5, MC_PT_PATH,     .Lxtsrx_resp
    j       .Lxtsrx_ret0

.Lxtsrx_adv:
    beqi    a4, TIME_MODE_OFF, .Lxtsrx_ret0
    l16ui   a8, a3, PKT_OFF_PAYLOAD_LEN
    movi    a9, 103
    bltu    a8, a9, .Lxtsrx_ret0
    addi    a8, a8, -100
    addi    a9, a3, (PKT_OFF_PAYLOAD + 100)
    l8ui    a10, a9, 0
    bbci    a10, 5, .Lxtsrx_ret0        /* MC_ADV_FEAT1_MASK = 0x20 (bit 5) */
    movi    a11, 1
    bbci    a10, 4, 1f                  /* MC_ADV_LATLON_MASK = 0x10 (bit 4) */
    addi    a11, a11, 8
1:  addi    a12, a11, 2
    bltu    a8, a12, .Lxtsrx_ret0
    add     a12, a9, a11
    l8ui    a13, a12, 0
    l8ui    a14, a12, 1
    slli    a14, a14, 8
    or      a13, a13, a14
    bbci    a13, 14, .Lxtsrx_ret0       /* FEAT1_TIME_SERVER = 0x4000 (bit 14) */
    mov     a10, a2
    mov     a11, a3
    addi    a12, a3, PKT_OFF_PAYLOAD
    mov     a13, a12
    call8   xt_ts_upsert_gw_route
    j       .Lxtsrx_ret0

.Lxtsrx_grp:
    l16ui   a6, a3, PKT_OFF_PAYLOAD_LEN
    movi    a8, TIME_BEACON_MIN_RAW_LEN
    bltu    a6, a8, .Lxtsrx_ret0
    movi    a8, MC_MAX_PACKET_PAYLOAD
    bltu    a8, a6, .Lxtsrx_ret0
    l8ui    a8, a3, PKT_OFF_PAYLOAD
    movi    a9, TIME_CHAN_HASH
    bne     a8, a9, .Lxtsrx_ret0

    movi    a10, .Ls_time_chan_secret32
    addi    a11, sp, 16
    addi    a12, a3, (PKT_OFF_PAYLOAD + 1)
    addi    a13, a6, -1
    call8   mc_mac_then_decrypt
    movi    a8, TIME_BEACON_PLAIN_LEN
    blt     a10, a8, .Lxtsrx_ret0

    l8ui    a8, sp, 16
    l8ui    a9, sp, 17; slli a9, a9, 8; or a8, a8, a9
    movi    a9, TIME_BEACON_DATA_TYPE
    bne     a8, a9, .Lxtsrx_ret0
    l8ui    a8, sp, 18
    movi    a9, TIME_BEACON_PAYLOAD_LEN
    bne     a8, a9, .Lxtsrx_ret0

    movi    a7, g_ts_ctx
    l8ui    a8, a7, 18
    bnez    a8, 1f
    movi    a11, .Ls_time_server_pub32
    j       2f
1:  addi    a11, a7, 40
2:  addi    a10, sp, 25
    movi    a12, 0
    mov     a13, sp
    call8   mc_timesync_verify_token
    bnei    a10, 1, .Lxtsrx_ret0

    .weak mc_timeserve_on_beacon_heard
    movi    a8, 1; s8i a8, a7, 30
    l32i    a8, a2, NODE_OFF_UPTIME_MS; s32i a8, a7, 32
    movi    a8, mc_timeserve_on_beacon_heard
    beqz    a8, 1f
    mov     a10, a2
    addi    a11, sp, 19
    callx8  a8
1:
    beqi    a4, TIME_MODE_OFF, .Lxtsrx_ret1

    mov     a10, a2
    mov     a11, a3
    addi    a12, sp, 19
    movi    a13, 0
    call8   xt_ts_upsert_gw_route

    l8ui    a8, a3, PKT_OFF_HEADER
    extui   a9, a8, 0, 2
    movi    a5, 0                       /* hops */
    movi    a12, 2
    beqz    a9, 1f
    bnei    a9, MC_ROUTE_TRANSPORT_DIRECT, 2f
1:  addi    a12, a12, 4
2:  l8ui    a13, a3, PKT_OFF_PATH_LEN
    srli    a14, a13, 6; addi a14, a14, 1
    extui   a13, a13, 0, 6
    mull    a14, a13, a14
    beqi    a9, MC_ROUTE_FLOOD, 3f
    bnez    a9, 4f
3:  mov     a5, a13
4:  add     a11, a12, a14
    add     a11, a11, a6
    addi    a10, a2, NODE_OFF_RADIO
    call8   mc_radio_airtime_ms

    addi    a8, a5, 1
    movi    a9, TIME_MAX_CORRECTED_HOPS
    bgeu    a9, a8, 5f; mov a8, a9
5:  mull    a8, a10, a8                 /* lag_ms */

    l32i    a10, sp, 0
    l32i    a11, sp, 4
    add     a12, a10, a8
    bgeu    a12, a10, 6f
    addi    a11, a11, 1
6:  /* a11:a12 = est_hi:est_lo */
    l32i    a8, a7, 0                   /* cur_lo */
    l32i    a9, a7, 4                   /* cur_hi */
    sub     a13, a8, a12
    s32i    a13, a7, 36

    addi    a13, a8, TIME_MIN_STEP_MS
    mov     a14, a9
    bgeu    a13, a8, 7f
    addi    a14, a14, 1
7:  bltu    a11, a14, .Lxtsrx_b_behind
    bne     a11, a14, .Lxtsrx_b_step
    bltu    a12, a13, .Lxtsrx_b_behind

.Lxtsrx_b_step:
    mov     a10, a12
    /* a11 already est_hi */
    mov     a12, a2
    call8   xt_ts_commit_trusted
    beqz    a10, .Lxtsrx_ret1
    movi    a8, 1; s8i a8, a7, 20
    s8i     a5, a7, 21
    movi    a8, 0; s16i a8, a7, 22
    j       .Lxtsrx_ret2

.Lxtsrx_b_behind:
    movi    a13, TIME_AHEAD_MS
    add     a13, a12, a13
    mov     a14, a11
    bgeu    a13, a12, 8f
    addi    a14, a14, 1
8:  bltu    a9, a14, .Lxtsrx_b_approx
    bne     a9, a14, .Lxtsrx_b_ahead
    bgeu    a13, a8, .Lxtsrx_b_approx
.Lxtsrx_b_ahead:
    bnei    a4, TIME_MODE_AUTO, .Lxtsrx_ret1
    movi    a8, 1; s8i a8, a7, 19
    j       .Lxtsrx_ret1

.Lxtsrx_b_approx:
    l8ui    a8, a7, 17
    bnez    a8, .Lxtsrx_ret1
    movi    a8, TIME_CLOCK_APPROX; s8i a8, a7, 17
    j       .Lxtsrx_ret1

.Lxtsrx_resp:
    movi    a7, g_ts_pending
    l8ui    a8, a7, 0
    beqz    a8, .Lxtsrx_ret0
    l16ui   a6, a3, PKT_OFF_PAYLOAD_LEN
    movi    a8, 20; bltu a6, a8, .Lxtsrx_ret0
    movi    a8, MC_MAX_PACKET_PAYLOAD; bltu a8, a6, .Lxtsrx_ret0

    l8ui    a8, a3, PKT_OFF_PAYLOAD
    l8ui    a9, a2, NODE_OFF_PUB_KEY
    bne     a8, a9, .Lxtsrx_ret0
    l8ui    a8, a3, (PKT_OFF_PAYLOAD + 1)
    l8ui    a9, a7, 20
    bne     a8, a9, .Lxtsrx_ret0

    addi    a10, a7, 52
    addi    a11, sp, 16
    addi    a12, a3, (PKT_OFF_PAYLOAD + 2)
    addi    a13, a6, -2
    call8   mc_mac_then_decrypt
    blti    a10, 5, .Lxtsrx_ret0

    addi    a4, sp, 16                  /* data */
    mov     a6, a10                     /* len */
    bnei    a5, MC_PT_PATH, .Lxtsrx_chk_ans

    l8ui    a8, a4, 0
    srli    a9, a8, 6
    beqi    a9, 3, .Lxtsrx_ret0
    addi    a9, a9, 1
    extui   a8, a8, 0, 6
    mull    a9, a8, a9
    movi    a10, MC_MAX_PATH_SIZE; bltu a10, a9, .Lxtsrx_ret0
    addi    a9, a9, 1
    bgeu    a9, a6, .Lxtsrx_ret0
    add     a10, a4, a9; l8ui a8, a10, 0; extui a8, a8, 0, 4
    bnei    a8, MC_PT_RESPONSE, .Lxtsrx_ret0
    addi    a9, a9, 1
    add     a4, a4, a9
    sub     a6, a6, a9
    blti    a6, 5, .Lxtsrx_ret0

.Lxtsrx_chk_ans:
    l8ui    a8, a4, 0
    l8ui    a9, a4, 1; slli a9, a9, 8;  or a8, a8, a9
    l8ui    a9, a4, 2; slli a9, a9, 16; or a8, a8, a9
    l8ui    a9, a4, 3; slli a9, a9, 24; or a8, a8, a9
    l32i    a9, a7, 4
    bne     a8, a9, .Lxtsrx_ret0

    movi    a8, 0; s8i a8, a7, 0
    l8ui    a8, a4, 4
    bnez    a8, .Lxtsrx_ret1
    movi    a8, (5 + TIME_TOKEN_LEN)
    bltu    a6, a8, .Lxtsrx_ret1

    l32i    a8, a2, NODE_OFF_UPTIME_MS
    l32i    a9, a7, 8
    sub     a6, a8, a9                  /* rtt_ms */
    movi    a8, TIME_MAX_RTT_MS
    bltu    a8, a6, .Lxtsrx_ret1

    movi    a5, g_ts_ctx
    l8ui    a8, a5, 18
    bnez    a8, 1f
    movi    a11, .Ls_time_server_pub32
    j       2f
1:  addi    a11, a5, 40
2:  addi    a10, a4, 5
    addi    a12, a7, 12
    mov     a13, sp
    call8   mc_timesync_verify_token
    bnei    a10, 1, .Lxtsrx_ret1

    l32i    a10, sp, 0
    l32i    a11, sp, 4
    srli    a8, a6, 1
    add     a12, a10, a8
    bgeu    a12, a10, 3f
    addi    a11, a11, 1
3:  mov     a10, a12
    mov     a12, a2
    call8   xt_ts_commit_trusted
    beqz    a10, .Lxtsrx_ret1
    movi    a8, 2; s8i a8, a5, 20
    l8ui    a8, a7, 1; s8i a8, a5, 21
    s16i    a6, a5, 22
    j       .Lxtsrx_ret2

.Lxtsrx_ret2:
    movi    a2, 2; retw.n
.Lxtsrx_ret1:
    movi    a2, 1; retw.n
.Lxtsrx_ret0:
    movi    a2, 0; retw.n
    .size mc_timesync_rx_packet, .-mc_timesync_rx_packet

/* u32 mc_timesync_build_req(NodeState *node=a2, Packet *out_pkt=a3) -> 1/0 */
    .align 4
    .global mc_timesync_build_req
    .type mc_timesync_build_req, @function
mc_timesync_build_req:
    entry   sp, 176
    beqz    a2, .Lxtsreq_fail
    beqz    a3, .Lxtsreq_fail

    movi    a4, g_ts_ctx
    l8ui    a5, a4, 31
    beqz    a5, .Lxtsreq_fail

    movi    a6, g_ts_gateways
    movi    a7, 0
.Lxtsreq_res:
    bgeu    a7, a5, .Lxtsreq_pick
    l8ui    a8, a6, 6
    bnez    a8, 2f
    movi    a8, mc_companion_find_pub_by_prefix6
    beqz    a8, 2f
    mov     a10, a6
    addi    a11, a6, 8
    callx8  a8
    beqz    a10, 2f
    movi    a8, 1; s8i a8, a6, 6
2:  addi    a6, a6, TS_GW_STRIDE
    addi    a7, a7, 1
    j       .Lxtsreq_res

.Lxtsreq_pick:
    movi    a8, g_ts_gateways
    movi    a6, 0                       /* best_ptr */
    movi    a7, 255                     /* best_hops */
    movi    a9, 0
.Lxtsreq_plp:
    bgeu    a9, a5, .Lxtsreq_picked
    l8ui    a10, a8, 6; beqz a10, .Lxtsreq_pnxt
    l8ui    a10, a8, 7; beqz a10, .Lxtsreq_pnxt
    l8ui    a11, a8, 40; extui a11, a11, 0, 6
    bltu    a11, a7, .Lxtsreq_pwin
    bne     a11, a7, .Lxtsreq_pnxt
    beqz    a6, .Lxtsreq_pwin
    l32i    a12, a8, 108; l32i a13, a6, 108
    bgeu    a13, a12, .Lxtsreq_pnxt
.Lxtsreq_pwin:
    mov     a6, a8; mov a7, a11
.Lxtsreq_pnxt:
    addi    a8, a8, TS_GW_STRIDE
    addi    a9, a9, 1
    j       .Lxtsreq_plp

.Lxtsreq_picked:
    beqz    a6, .Lxtsreq_fail
    movi    a4, g_ts_pending
    addi    a10, a2, NODE_OFF_PRV_KEY
    addi    a11, a6, 8
    addi    a12, a4, 52
    call8   mc_ed25519_key_exchange
    beqz    a10, .Lxtsreq_fail

    movi    a8, hal_rng_fill
    beqz    a8, .Lxtsreq_prng
    mov     a10, sp
    movi    a11, 12
    callx8  a8
    j       .Lxtsreq_have_rng
.Lxtsreq_prng:
    l32i    a8, a4, 84; addi a8, a8, 1; s32i a8, a4, 84
    addi    a9, sp, 32
    s32i    a8, a9, 0
    l32i    a8, a2, NODE_OFF_UPTIME_MS; s32i a8, a9, 4
    addi    a10, a2, NODE_OFF_PUB_KEY
    movi    a11, 0
1:  add     a12, a10, a11; l8ui a12, a12, 0
    addi    a13, a9, 8; add a13, a13, a11; s8i a12, a13, 0
    addi    a11, a11, 1; bnei a11, 32, 1b
    mov     a10, a9; movi a11, 40; mov a12, sp
    call8   mc_sha256

.Lxtsreq_have_rng:
    addi    a5, sp, 32                  /* plain */
    l32i    a8, sp, 0
    bnez    a8, 1f; movi a8, 1
1:  s32i    a8, a4, 4
    s8i     a8, a5, 0
    srli    a9, a8, 8;  s8i a9, a5, 1
    srli    a9, a8, 16; s8i a9, a5, 2
    srli    a9, a8, 24; s8i a9, a5, 3
    movi    a8, ANON_REQ_TYPE_TIME; s8i a8, a5, 4

    l8ui    a8, a6, 40                  /* reply_path_len */
    s8i     a8, a5, 5
    srli    a9, a8, 6; addi a9, a9, 1   /* hash_size */
    extui   a7, a8, 0, 6                /* hops */
    mull    a10, a7, a9
    movi    a11, MC_MAX_PATH_SIZE
    bgeu    a11, a10, 2f; mov a10, a11
2:  addi    a11, a6, 41
    addi    a12, a5, 6
    movi    a13, 0
3:  bgeu    a13, a10, 4f
    add     a14, a11, a13; l8ui a14, a14, 0
    add     a15, a12, a13; s8i  a14, a15, 0
    addi    a13, a13, 1; j 3b
4:  add     a12, a12, a10
    movi    a13, 0
5:  addi    a14, sp, 4; add a14, a14, a13; l8ui a14, a14, 0
    add     a15, a12, a13; s8i a14, a15, 0
    addi    a15, a4, 12; add a15, a15, a13; s8i a14, a15, 0
    addi    a13, a13, 1; bnei a13, 8, 5b

    addi    a13, a10, 14
    movi    a8, 0; s32i a8, a3, 0; s32i a8, a3, 4; s32i a8, a3, 8
    addi    a10, a4, 52
    addi    a11, a3, (PKT_OFF_PAYLOAD + 33)
    mov     a12, a5
    call8   mc_encrypt_then_mac
    beqz    a10, .Lxtsreq_fail

    addi    a10, a10, 33
    s16i    a10, a3, PKT_OFF_PAYLOAD_LEN
    movi    a8, ((MC_PT_ANON_REQ << 2) | MC_ROUTE_DIRECT)
    s8i     a8, a3, PKT_OFF_HEADER

    l8ui    a8, a6, 8; s8i a8, a3, PKT_OFF_PAYLOAD
    addi    a9, a2, NODE_OFF_PUB_KEY
    addi    a10, a3, (PKT_OFF_PAYLOAD + 1)
    movi    a11, 0
6:  add     a12, a9, a11;  l8ui a12, a12, 0
    add     a13, a10, a11; s8i  a12, a13, 0
    addi    a11, a11, 1; bnei a11, 32, 6b

    bnez    a7, .Lxtsreq_rev
    movi    a8, 0; s8i a8, a3, PKT_OFF_PATH_LEN
    j       .Lxtsreq_arm
.Lxtsreq_rev:
    l8ui    a8, a6, 40
    s8i     a8, a3, PKT_OFF_PATH_LEN
    srli    a9, a8, 6; addi a9, a9, 1   /* hash_size */
    addi    a10, a3, PKT_OFF_PATH
    addi    a11, a6, 41
    movi    a12, 0
.Lxtsreq_rev_lp:
    bgeu    a12, a7, .Lxtsreq_arm
    addi    a13, a7, -1
    sub     a13, a13, a12
    mull    a13, a13, a9
    add     a13, a11, a13
    movi    a14, 0
7:  add     a15, a13, a14; l8ui a15, a15, 0
    add     a8, a10, a14;  s8i  a15, a8, 0
    addi    a14, a14, 1; bltu a14, a9, 7b
    add     a10, a10, a9
    addi    a12, a12, 1; j .Lxtsreq_rev_lp

.Lxtsreq_arm:
    addi    a9, a6, 8; addi a10, a4, 20; movi a11, 0
8:  add     a12, a9, a11;  l8ui a12, a12, 0
    add     a13, a10, a11; s8i  a12, a13, 0
    addi    a11, a11, 1; bnei a11, 32, 8b
    l32i    a8, a2, NODE_OFF_UPTIME_MS; s32i a8, a4, 8
    s8i     a7, a4, 1
    movi    a8, 1; s8i a8, a4, 0
    movi    a8, g_ts_ctx; movi a9, 0; s8i a9, a8, 19
    movi    a2, 1
    retw.n

.Lxtsreq_fail:
    movi    a2, 0
    retw.n
    .size mc_timesync_build_req, .-mc_timesync_build_req

/* u32 mc_timesync_poll(NodeState *node=a2, Packet *out_pkt=a3) -> 1/0 */
    .align 4
    .global mc_timesync_poll
    .type mc_timesync_poll, @function
mc_timesync_poll:
    entry   sp, 32
    movi    a8, g_ts_pending
    l8ui    a9, a8, 0
    beqz    a9, 1f
    l32i    a10, a2, NODE_OFF_UPTIME_MS
    l32i    a11, a8, 8
    sub     a10, a10, a11
    movi    a11, TIME_MAX_RTT_MS
    bgeu    a11, a10, 2f
    movi    a9, 0; s8i a9, a8, 0
1:  movi    a8, g_ts_ctx
    l8ui    a9, a8, 19
    beqz    a9, 2f
    call8   mc_timesync_get_mode
    bnei    a10, TIME_MODE_AUTO, 2f
    mov     a10, a2
    mov     a11, a3
    call8   mc_timesync_build_req
    mov     a2, a10
    retw.n
2:  movi    a2, 0
    retw.n
    .size mc_timesync_poll, .-mc_timesync_poll
