/* ============================================================================
 * MeshCore Pure Assembly — ARM Cortex-M4F (Thumb-2) Signed Time Gateway
 * Implements meshcore-rs TimeServe (timeserve.rs) wire parity:
 *   - #time GRP_DATA (0xFF01) signed beacon builder & periodic scheduler
 *   - Immediate manual beacon trigger ("time beacon")
 *   - Remote ANON_REQ (0x1E) async handler & RESPONSE (0x01) reply builder
 *   - Gateway CLI ("time beacon", "get/set time.{serve,beacon,server}")
 * ============================================================================ */

    .syntax unified
    .thumb
    .include "meshcore_consts.inc"

    .weak hal_rng_fill
    .weak mc_wifi_rt_timefetch_online
    .weak mc_wifi_rt_timefetch_start
    .weak mc_wifi_rt_timefetch_take
    .weak mc_timesync_note_set
    .weak g_ts_ctx

/* g_tserve offsets (96 bytes) */
.equ TSRV_OFF_ENABLED,          0
.equ TSRV_OFF_BEACONS,          1
.equ TSRV_OFF_INIT,             2
.equ TSRV_OFF_BEACON_ST,        3   /* 0=idle, 1=manual_queued, 2=fetch_inflight */
.equ TSRV_OFF_NEXT_MS,          4
.equ TSRV_OFF_ASKED_MS,         8
.equ TSRV_OFF_HEARD_MS,         12
.equ TSRV_OFF_SENT_CNT,         16
.equ TSRV_OFF_BNONCE,           20  /* 8 bytes */
.equ TSRV_OFF_SERVER,           28  /* 64 bytes NUL-terminated */
.equ TSRV_STATE_SIZE,           96

/* Waiting slot offsets (128 bytes x 4 slots = 512 bytes) */
.equ TSW_MAX,                   4
.equ TSW_STRIDE,                128
.equ TSW_OFF_ACTIVE,            0   /* 0=free, 1=queued, 2=inflight */
.equ TSW_OFF_PATH_LEN,          1
.equ TSW_OFF_SENDER_HASH,       2
.equ TSW_OFF_TAG,               4
.equ TSW_OFF_UNTIL_MS,          8
.equ TSW_OFF_NONCE,             12  /* 8 bytes */
.equ TSW_OFF_SECRET,            20  /* 32 bytes */
.equ TSW_OFF_PATH,              52  /* 64 bytes */

.equ TSRV_FIRST_BEACON_MS,      300000
.equ TSRV_RETRY_MS,             60000
.equ TSRV_FETCH_WAIT_MS,        10000
.equ TSRV_BUSY_RETRY_SECS,      60

    .section .text.mc_timeserve, "ax", %progbits

/* Internal: u32 _tsrv_u64_div1000(u32 lo=r0, u32 hi=r1) -> r0 = secs */
    .type _tsrv_u64_div1000, %function
    .thumb_func
_tsrv_u64_div1000:
    movs    r2, #0
    movw    r3, #1000
    movs    r12, #64
1:  adds    r0, r0, r0
    adcs    r1, r1, r1
    adcs    r2, r2, r2
    cmp     r2, r3
    blo     2f
    subs    r2, r2, r3
    adds    r0, r0, #1
2:  subs    r12, r12, #1
    bne     1b
    bx      lr

/* Internal: u32 _tsrv_period_ms(u32 beacons) -> r0 */
    .type _tsrv_period_ms, %function
    .thumb_func
_tsrv_period_ms:
    cmp     r0, #1
    it      lo
    movlo   r0, #1
    cmp     r0, #24
    it      hi
    movhi   r0, #24
    ldr     r1, =.Ls_tsrv_periods
    ldr     r0, [r1, r0, lsl #2]
    bx      lr

/* Internal: u32 _tsrv_spread_ms(const NodeState *node) -> r0 (0..32767 ms) */
    .type _tsrv_spread_ms, %function
    .thumb_func
_tsrv_spread_ms:
    cbz     r0, 1f
    ldrb    r1, [r0, #(NODE_OFF_PUB_KEY + 0)]
    ldrb    r2, [r0, #(NODE_OFF_PUB_KEY + 1)]
    orr     r0, r1, r2, lsl #8
    movw    r1, #0x7FFF
    ands    r0, r0, r1
    bx      lr
1:  movs    r0, #0
    bx      lr

/* Internal: void _tsrv_ensure_init(const NodeState *node) */
    .type _tsrv_ensure_init, %function
    .thumb_func
_tsrv_ensure_init:
    push    {r4-r5, lr}
    mov     r4, r0
    ldr     r5, =g_tserve
    ldrb    r0, [r5, #TSRV_OFF_INIT]
    cbnz    r0, 2f
    movs    r0, #1
    strb    r0, [r5, #TSRV_OFF_INIT]
    movs    r0, #4
    strb    r0, [r5, #TSRV_OFF_BEACONS]
    /* Copy default "nw.ommesh.ru" into server */
    ldr     r1, =.Ls_tsrv_def_srv
    adds    r2, r5, #TSRV_OFF_SERVER
1:  ldrb    r0, [r1], #1
    strb    r0, [r2], #1
    cmp     r0, #0
    bne     1b
    /* next_beacon_ms = now_ms + FIRST_BEACON_MS + spread */
    movs    r1, #0
    cbz     r4, 3f
    ldr     r1, [r4, #NODE_OFF_UPTIME_MS]
3:  mov     r0, r4
    bl      _tsrv_spread_ms
    ldr     r2, =TSRV_FIRST_BEACON_MS
    adds    r0, r0, r2
    adds    r0, r0, r1
    str     r0, [r5, #TSRV_OFF_NEXT_MS]
2:  pop     {r4-r5, pc}

/* void mc_timeserve_init(const NodeState *node) */
    .global mc_timeserve_init
    .type mc_timeserve_init, %function
    .thumb_func
mc_timeserve_init:
    b       _tsrv_ensure_init
    .size mc_timeserve_init, . - mc_timeserve_init

/* void mc_timeserve_set_enabled(const NodeState *node, u32 on) */
    .global mc_timeserve_set_enabled
    .type mc_timeserve_set_enabled, %function
    .thumb_func
mc_timeserve_set_enabled:
    push    {r4-r6, lr}
    mov     r4, r0
    mov     r5, r1
    bl      _tsrv_ensure_init
    ldr     r6, =g_tserve
    ldrb    r2, [r6, #TSRV_OFF_ENABLED]
    movs    r0, #0
    cmp     r5, #0
    it      ne
    movne   r0, #1
    strb    r0, [r6, #TSRV_OFF_ENABLED]
    /* If turned from 0 -> 1, schedule first beacon in FIRST_BEACON_MS + spread */
    cbz     r0, 1f
    cbnz    r2, 1f
    movs    r1, #0
    cbz     r4, 2f
    ldr     r1, [r4, #NODE_OFF_UPTIME_MS]
2:  mov     r0, r4
    bl      _tsrv_spread_ms
    ldr     r2, =TSRV_FIRST_BEACON_MS
    adds    r0, r0, r2
    adds    r0, r0, r1
    str     r0, [r6, #TSRV_OFF_NEXT_MS]
1:  pop     {r4-r6, pc}
    .size mc_timeserve_set_enabled, . - mc_timeserve_set_enabled

/* u32 mc_timeserve_is_serving(void) */
    .global mc_timeserve_is_serving
    .type mc_timeserve_is_serving, %function
    .thumb_func
mc_timeserve_is_serving:
    ldr     r0, =g_tserve
    ldrb    r0, [r0, #TSRV_OFF_ENABLED]
    bx      lr
    .size mc_timeserve_is_serving, . - mc_timeserve_is_serving

/* void mc_timeserve_set_beacons(u32 n) */
    .global mc_timeserve_set_beacons
    .type mc_timeserve_set_beacons, %function
    .thumb_func
mc_timeserve_set_beacons:
    push    {r4, lr}
    mov     r4, r0
    movs    r0, #0
    bl      _tsrv_ensure_init
    cmp     r4, #24
    it      hi
    movhi   r4, #24
    ldr     r0, =g_tserve
    strb    r4, [r0, #TSRV_OFF_BEACONS]
    pop     {r4, pc}
    .size mc_timeserve_set_beacons, . - mc_timeserve_set_beacons

/* void mc_timeserve_set_server(const char *s, u32 len) */
    .global mc_timeserve_set_server
    .type mc_timeserve_set_server, %function
    .thumb_func
mc_timeserve_set_server:
    push    {r4-r5, lr}
    mov     r4, r0
    mov     r5, r1
    movs    r0, #0
    bl      _tsrv_ensure_init
    cbz     r4, 2f
    cbz     r5, 2f
    cmp     r5, #63
    it      hi
    movhi   r5, #63
    ldr     r0, =g_tserve
    adds    r0, r0, #TSRV_OFF_SERVER
    movs    r1, #0
1:  cmp     r1, r5
    bhs     3f
    ldrb    r2, [r4, r1]
    strb    r2, [r0, r1]
    adds    r1, r1, #1
    b       1b
3:  movs    r2, #0
    strb    r2, [r0, r1]
2:  pop     {r4-r5, pc}
    .size mc_timeserve_set_server, . - mc_timeserve_set_server

/* u32 mc_timeserve_trigger_beacon(const NodeState *node)
 * Returns 1 if queued/inflight, 0 if Wi-Fi/DNS timefetch not online. */
    .global mc_timeserve_trigger_beacon
    .type mc_timeserve_trigger_beacon, %function
    .thumb_func
mc_timeserve_trigger_beacon:
    push    {r4, lr}
    bl      _tsrv_ensure_init
    ldr     r12, =mc_wifi_rt_timefetch_online
    cmp     r12, #0
    beq     .Ltrb_off
    blx     r12
    cbz     r0, .Ltrb_off
    ldr     r4, =g_tserve
    ldrb    r0, [r4, #TSRV_OFF_BEACON_ST]
    cmp     r0, #2
    beq     .Ltrb_ok
    movs    r0, #1
    strb    r0, [r4, #TSRV_OFF_BEACON_ST]
.Ltrb_ok:
    movs    r0, #1
    pop     {r4, pc}
.Ltrb_off:
    movs    r0, #0
    pop     {r4, pc}
    .size mc_timeserve_trigger_beacon, . - mc_timeserve_trigger_beacon

/* void mc_timeserve_on_beacon_heard(const NodeState *node, const u8 *gw_prefix6) */
    .global mc_timeserve_on_beacon_heard
    .type mc_timeserve_on_beacon_heard, %function
    .thumb_func
mc_timeserve_on_beacon_heard:
    push    {r4-r6, lr}
    cbz     r0, .Lbh_done
    cbz     r1, .Lbh_done
    mov     r4, r0
    mov     r5, r1
    /* Ignore our own echoed beacon */
    movs    r2, #0
    movs    r3, #1
1:  adds    r6, r2, #NODE_OFF_PUB_KEY
    ldrb    r6, [r4, r6]
    ldrb    r12, [r5, r2]
    cmp     r6, r12
    it      ne
    movne   r3, #0
    adds    r2, r2, #1
    cmp     r2, #6
    blo     1b
    cbnz    r3, .Lbh_done

    ldr     r6, =g_tserve
    ldr     r5, [r4, #NODE_OFF_UPTIME_MS]
    str     r5, [r6, #TSRV_OFF_HEARD_MS]
    ldrb    r0, [r6, #TSRV_OFF_ENABLED]
    cbz     r0, .Lbh_done
    ldrb    r0, [r6, #TSRV_OFF_BEACONS]
    cbz     r0, .Lbh_done
    ldrb    r1, [r6, #TSRV_OFF_BEACON_ST]
    cbnz    r1, .Lbh_done
    bl      _tsrv_period_ms         /* r0 = period_ms */
    lsrs    r1, r0, #1              /* half = period_ms / 2 */
    ldr     r2, [r6, #TSRV_OFF_NEXT_MS]
    subs    r2, r2, r5              /* rem = next - now */
    cmp     r2, r1
    bge     .Lbh_done               /* signed >= half -> keep schedule */
    adds    r0, r5, r0
    str     r0, [r6, #TSRV_OFF_NEXT_MS]
.Lbh_done:
    pop     {r4-r6, pc}
    .size mc_timeserve_on_beacon_heard, . - mc_timeserve_on_beacon_heard

/* u32 mc_timeserve_build_beacon(const NodeState *node, const u8 *tok85, Packet *out_pkt)
 * Builds #time GRP_DATA flood beacon (payload_len = 99). Returns 1 on ok, 0 on err. */
    .global mc_timeserve_build_beacon
    .type mc_timeserve_build_beacon, %function
    .thumb_func
mc_timeserve_build_beacon:
    push    {r4-r6, lr}
    sub     sp, sp, #104            /* 16+104=120 (8B aligned): sp+0..93 plain94 */
    cmp     r0, #0
    beq     .Lbb_fail
    cmp     r1, #0
    beq     .Lbb_fail
    cmp     r2, #0
    beq     .Lbb_fail
    mov     r4, r0                  /* node */
    mov     r5, r1                  /* tok85 */
    mov     r6, r2                  /* out_pkt */

    /* Plaintext[94]: [0x01, 0xFF, 91, pub[0..5], tok85[0..84]] */
    movs    r0, #0x01
    strb    r0, [sp, #0]
    movs    r0, #0xFF
    strb    r0, [sp, #1]
    movs    r0, #TIME_BEACON_PAYLOAD_LEN
    strb    r0, [sp, #2]

    movs    r0, #0
1:  adds    r1, r0, #NODE_OFF_PUB_KEY
    ldrb    r2, [r4, r1]
    adds    r1, r0, #3
    strb    r2, [sp, r1]
    adds    r0, r0, #1
    cmp     r0, #TIME_GATEWAY_PREFIX
    blo     1b

    movs    r0, #0
2:  ldrb    r2, [r5, r0]
    adds    r1, r0, #9
    strb    r2, [sp, r1]
    adds    r0, r0, #1
    cmp     r0, #TIME_TOKEN_LEN
    blo     2b

    /* Zero out_pkt meta (+0..11) */
    movs    r0, #0
    str     r0, [r6, #0]
    str     r0, [r6, #4]
    str     r0, [r6, #8]
    movs    r0, #((MC_PT_GRP_DATA << MC_PH_TYPE_SHIFT) | MC_ROUTE_FLOOD)
    strb    r0, [r6, #PKT_OFF_HEADER]
    ldrh    r0, [r4, #NODE_OFF_FLAGS]
    ubfx    r0, r0, #NODE_FLAG_HASH_MODE_SHIFT, #2
    cmp     r0, #2
    it      hi
    movhi   r0, #0
    lsls    r0, r0, #6
    strb    r0, [r6, #PKT_OFF_PATH_LEN]
    movs    r0, #TIME_CHAN_HASH
    strb    r0, [r6, #PKT_OFF_PAYLOAD]

    ldr     r0, =.Ls_tsrv_chan_secret32
    add     r1, r6, #(PKT_OFF_PAYLOAD + 1)
    mov     r2, sp
    movs    r3, #TIME_BEACON_PLAIN_LEN
    bl      mc_encrypt_then_mac
    cbz     r0, .Lbb_fail
    adds    r0, r0, #1
    strh    r0, [r6, #PKT_OFF_PAYLOAD_LEN]
    movs    r0, #1
    add     sp, sp, #104
    pop     {r4-r6, pc}
.Lbb_fail:
    movs    r0, #0
    add     sp, sp, #104
    pop     {r4-r6, pc}
    .size mc_timeserve_build_beacon, . - mc_timeserve_build_beacon

/* Internal: u32 _tsrv_build_answer(const NodeState *node=r0, const Waiting *slot=r1,
 *                                  u32 status=r2, const u8 *tok85=r3, Packet *out=[sp+0]) */
    .type _tsrv_build_answer, %function
    .thumb_func
_tsrv_build_answer:
    push    {r4-r8, lr}             /* 24B -> out_pkt at [sp, #24] */
    sub     sp, sp, #96             /* 24+96=120 (8B aligned): sp+0..95 reply_plain */
    mov     r4, r0                  /* node */
    mov     r5, r1                  /* slot */
    mov     r6, r2                  /* status */
    mov     r7, r3                  /* tok85 */
    ldr     r8, [sp, #120]          /* out_pkt (24 + 96) */
    cmp     r8, #0
    beq     .Lba_fail

    /* reply_plain[0..3] = tag LE, [4] = status */
    ldr     r0, [r5, #TSW_OFF_TAG]
    strb    r0, [sp, #0]
    lsrs    r1, r0, #8;  strb r1, [sp, #1]
    lsrs    r1, r0, #16; strb r1, [sp, #2]
    lsrs    r1, r0, #24; strb r1, [sp, #3]
    strb    r6, [sp, #4]
    movs    r3, #5                  /* plain_len */

    cmp     r6, #TIME_STATUS_READY
    bne     1f
    cbz     r7, .Lba_unav
    movs    r0, #0
2:  ldrb    r1, [r7, r0]
    adds    r2, r0, #5
    strb    r1, [sp, r2]
    adds    r0, r0, #1
    cmp     r0, #TIME_TOKEN_LEN
    blo     2b
    movs    r3, #(5 + TIME_TOKEN_LEN)
    b       3f
.Lba_unav:
    movs    r6, #TIME_STATUS_UNAVAILABLE
    strb    r6, [sp, #4]
    b       3f
1:  cmp     r6, #TIME_STATUS_BUSY
    bne     3f
    movs    r0, #TSRV_BUSY_RETRY_SECS
    strb    r0, [sp, #5]
    movs    r0, #0
    strb    r0, [sp, #6]
    movs    r3, #7

3:  movs    r0, #0
    str     r0, [r8, #0]
    str     r0, [r8, #4]
    str     r0, [r8, #8]
    movs    r0, #((MC_PT_RESPONSE << MC_PH_TYPE_SHIFT) | MC_ROUTE_DIRECT)
    strb    r0, [r8, #PKT_OFF_HEADER]

    /* Copy encoded reply path */
    ldrb    r0, [r5, #TSW_OFF_PATH_LEN]
    strb    r0, [r8, #PKT_OFF_PATH_LEN]
    lsrs    r1, r0, #6
    adds    r1, r1, #1
    ands    r0, r0, #0x3F
    muls    r1, r0, r1              /* path_bytes */
    cmp     r1, #MC_MAX_PATH_SIZE
    it      hi
    movhi   r1, #MC_MAX_PATH_SIZE
    movs    r0, #0
4:  cmp     r0, r1
    bhs     5f
    adds    r2, r0, #TSW_OFF_PATH
    ldrb    r2, [r5, r2]
    adds    r12, r0, #PKT_OFF_PATH
    strb    r2, [r8, r12]
    adds    r0, r0, #1
    b       4b

5:  ldrb    r0, [r5, #TSW_OFF_SENDER_HASH]
    strb    r0, [r8, #(PKT_OFF_PAYLOAD + 0)]
    ldrb    r0, [r4, #NODE_OFF_PUB_KEY]
    strb    r0, [r8, #(PKT_OFF_PAYLOAD + 1)]

    adds    r0, r5, #TSW_OFF_SECRET
    add     r1, r8, #(PKT_OFF_PAYLOAD + 2)
    mov     r2, sp
    /* r3 = plain_len */
    bl      mc_encrypt_then_mac
    cbz     r0, .Lba_fail
    adds    r0, r0, #2
    strh    r0, [r8, #PKT_OFF_PAYLOAD_LEN]
    movs    r0, #1
    add     sp, sp, #96
    pop     {r4-r8, pc}
.Lba_fail:
    movs    r0, #0
    add     sp, sp, #96
    pop     {r4-r8, pc}

/* u32 mc_timeserve_handle_req(const NodeState *node=r0, const Packet *req=r1,
 *                             const u8 *secret32=r2, const u8 *plain=r3,
 *                             u32 plain_len=[sp+0], Packet *out_reply=[sp+4])
 * Returns 1 if handled (sync BUSY/UNAVAIL in out_reply, or queued async), 0 if ignored. */
    .global mc_timeserve_handle_req
    .type mc_timeserve_handle_req, %function
    .thumb_func
mc_timeserve_handle_req:
    push    {r4-r11, lr}            /* 36B -> plain_len@[sp+36], out_reply@[sp+40] */
    sub     sp, sp, #140            /* 36+140=176 (8B aligned): sp+0=arg5, sp+8..135=tmp_slot(128B) */
    mov     r4, r0                  /* node */
    mov     r5, r1                  /* req_pkt */
    mov     r6, r2                  /* secret32 */
    mov     r7, r3                  /* plain */
    ldr     r8, [sp, #176]          /* plain_len */
    ldr     r9, [sp, #180]          /* out_reply */

    ldr     r0, =g_tserve
    ldrb    r0, [r0, #TSRV_OFF_ENABLED]
    cmp     r0, #0
    beq     .Lhr_ret0
    cmp     r8, #14
    blo     .Lhr_ret0
    ldrb    r0, [r7, #4]
    cmp     r0, #ANON_REQ_TYPE_TIME
    bne     .Lhr_ret0

    /* Parse & validate reply path */
    ldrb    r10, [r7, #5]           /* rpath_len */
    lsrs    r1, r10, #6
    adds    r1, r1, #1              /* hash_sz = 1..4 */
    cmp     r1, #3
    bhi     .Lhr_ret0
    ands    r2, r10, #0x3F          /* hops */
    mul     r11, r2, r1             /* path_bytes */
    cmp     r11, #MC_MAX_PATH_SIZE
    bhi     .Lhr_ret0
    adds    r0, r11, #14
    cmp     r8, r0
    blo     .Lhr_ret0

    /* Build temp Waiting struct at sp+8 */
    add     r1, sp, #8
    movs    r0, #1
    strb    r0, [r1, #TSW_OFF_ACTIVE]
    strb    r10, [r1, #TSW_OFF_PATH_LEN]
    ldrb    r0, [r5, #(PKT_OFF_PAYLOAD + 1)]
    strb    r0, [r1, #TSW_OFF_SENDER_HASH]
    /* tag LE from plain[0..3] */
    ldrb    r0, [r7, #0]
    ldrb    r2, [r7, #1]; orr r0, r0, r2, lsl #8
    ldrb    r2, [r7, #2]; orr r0, r0, r2, lsl #16
    ldrb    r2, [r7, #3]; orr r0, r0, r2, lsl #24
    str     r0, [r1, #TSW_OFF_TAG]
    ldr     r0, [r4, #NODE_OFF_UPTIME_MS]
    ldr     r2, =TSRV_FETCH_WAIT_MS
    adds    r0, r0, r2
    str     r0, [r1, #TSW_OFF_UNTIL_MS]

    /* Copy nonce[8] from plain + 6 + path_bytes */
    adds    r2, r11, #6
    movs    r0, #0
1:  adds    r3, r2, r0
    ldrb    r3, [r7, r3]
    adds    r12, r0, #TSW_OFF_NONCE
    strb    r3, [r1, r12]
    adds    r0, r0, #1
    cmp     r0, #TIME_NONCE_LEN
    blo     1b

    /* Copy secret[32] */
    movs    r0, #0
2:  ldrb    r3, [r6, r0]
    adds    r12, r0, #TSW_OFF_SECRET
    strb    r3, [r1, r12]
    adds    r0, r0, #1
    cmp     r0, #32
    blo     2b

    /* Copy reply_path[path_bytes] */
    movs    r0, #0
3:  cmp     r0, r11
    bhs     4f
    adds    r3, r0, #6
    ldrb    r3, [r7, r3]
    adds    r12, r0, #TSW_OFF_PATH
    strb    r3, [r1, r12]
    adds    r0, r0, #1
    b       3b

4:  /* Check if Wi-Fi timefetch is online */
    ldr     r12, =mc_wifi_rt_timefetch_online
    cmp     r12, #0
    beq     .Lhr_unav
    blx     r12
    cbz     r0, .Lhr_unav

    /* Find free slot in g_tserve_wait[0..3] */
    ldr     r6, =g_tserve_wait
    movs    r0, #0
5:  cmp     r0, #TSW_MAX
    bhs     .Lhr_busy
    ldrb    r2, [r6, #TSW_OFF_ACTIVE]
    cbz     r2, 6f
    adds    r6, r6, #TSW_STRIDE
    adds    r0, r0, #1
    b       5b

6:  /* Copy 128B tmp_slot -> r6 */
    add     r1, sp, #8
    movs    r0, #0
7:  ldr     r2, [r1, r0]
    str     r2, [r6, r0]
    adds    r0, r0, #4
    cmp     r0, #TSW_STRIDE
    blo     7b

    /* Try immediate HTTP TimeFetch start */
    ldr     r12, =mc_wifi_rt_timefetch_start
    cmp     r12, #0
    beq     .Lhr_ret1
    adds    r0, r6, #TSW_OFF_NONCE
    ldr     r1, =g_tserve
    adds    r1, r1, #TSRV_OFF_SERVER
    blx     r12
    cbz     r0, .Lhr_ret1
    movs    r0, #2
    strb    r0, [r6, #TSW_OFF_ACTIVE]
    b       .Lhr_ret1

.Lhr_unav:
    str     r9, [sp, #0]
    mov     r0, r4
    add     r1, sp, #8
    movs    r2, #TIME_STATUS_UNAVAILABLE
    movs    r3, #0
    bl      _tsrv_build_answer
    b       .Lhr_ret1

.Lhr_busy:
    str     r9, [sp, #0]
    mov     r0, r4
    add     r1, sp, #8
    movs    r2, #TIME_STATUS_BUSY
    movs    r3, #0
    bl      _tsrv_build_answer
.Lhr_ret1:
    movs    r0, #1
    add     sp, sp, #140
    pop     {r4-r11, pc}
.Lhr_ret0:
    movs    r0, #0
    add     sp, sp, #140
    pop     {r4-r11, pc}
    .size mc_timeserve_handle_req, . - mc_timeserve_handle_req

/* u32 mc_timeserve_poll(NodeState *node=r0, Packet *out_pkt=r1)
 * Returns 1 if out_pkt is populated for LoRa TX, else 0. */
    .global mc_timeserve_poll
    .type mc_timeserve_poll, %function
    .thumb_func
mc_timeserve_poll:
    push    {r4-r8, lr}             /* 24B */
    sub     sp, sp, #112            /* 24+112=136 (8B aligned): sp+0=arg5, sp+8..15=nonce8, sp+16..100=tok85, sp+104..111=tok_ms */
    cmp     r0, #0
    beq     .Lpl_ret0
    cmp     r1, #0
    beq     .Lpl_ret0
    mov     r4, r0                  /* node */
    mov     r5, r1                  /* out_pkt */
    bl      _tsrv_ensure_init
    ldr     r6, =g_tserve
    ldr     r7, [r4, #NODE_OFF_UPTIME_MS]

    /* 1. Poll completed HTTP TimeFetch result */
    ldr     r12, =mc_wifi_rt_timefetch_take
    cmp     r12, #0
    beq     .Lpl_chk_exp
    add     r0, sp, #8
    add     r1, sp, #16
    blx     r12
    cmp     r0, #0
    beq     .Lpl_chk_exp
    mov     r8, r0                  /* rc: 1=ok, -1=err */

    /* Check if matches in-flight beacon */
    ldrb    r0, [r6, #TSRV_OFF_BEACON_ST]
    cmp     r0, #2
    bne     .Lpl_match_wait
    movs    r0, #0
1:  adds    r1, r0, #TSRV_OFF_BNONCE
    ldrb    r1, [r6, r1]
    adds    r2, r0, #8
    ldrb    r2, [sp, r2]
    cmp     r1, r2
    bne     .Lpl_match_wait
    adds    r0, r0, #1
    cmp     r0, #TIME_NONCE_LEN
    blo     1b

    /* Matched beacon fetch! */
    movs    r0, #0
    strb    r0, [r6, #TSRV_OFF_BEACON_ST]
    cmp     r8, #1
    bne     .Lpl_b_retry

    /* Verify server Ed25519 signature (custom key or built-in) */
    ldr     r1, =.Ls_tsrv_pub32
    ldr     r2, =g_ts_ctx
    cmp     r2, #0
    beq     2f
    ldrb    r3, [r2, #18]
    cbz     r3, 2f
    adds    r1, r2, #40
2:  add     r0, sp, #16             /* tok85 */
    adds    r2, r6, #TSRV_OFF_BNONCE
    add     r3, sp, #104            /* &tok_ms */
    bl      mc_timesync_verify_token
    cmp     r0, #1
    bne     .Lpl_b_retry

    /* Update own RTC from verified server token */
    ldr     r0, [sp, #104]
    ldr     r1, [sp, #108]
    bl      _tsrv_u64_div1000
    ldr     r1, =1715806200
    cmp     r0, r1
    bls     3f
    str     r0, [r4, #NODE_OFF_RTC_SEC]
    ldr     r12, =mc_timesync_note_set
    cmp     r12, #0
    beq     3f
    mov     r0, r4
    movs    r1, #TIME_CLOCK_TRUSTED
    blx     r12
3:  /* Schedule next periodic beacon */
    ldrb    r0, [r6, #TSRV_OFF_BEACONS]
    cbz     r0, 4f
    bl      _tsrv_period_ms
    adds    r0, r7, r0
    str     r0, [r6, #TSRV_OFF_NEXT_MS]
4:  ldr     r0, [r6, #TSRV_OFF_SENT_CNT]
    adds    r0, r0, #1
    str     r0, [r6, #TSRV_OFF_SENT_CNT]
    mov     r0, r4
    add     r1, sp, #16
    mov     r2, r5
    bl      mc_timeserve_build_beacon
    b       .Lpl_exit

.Lpl_b_retry:
    ldr     r0, =TSRV_RETRY_MS
    adds    r0, r7, r0
    str     r0, [r6, #TSRV_OFF_NEXT_MS]
    b       .Lpl_chk_exp

.Lpl_match_wait:
    ldr     r2, =g_tserve_wait
    movs    r3, #0
5:  cmp     r3, #TSW_MAX
    bhs     .Lpl_chk_exp
    ldrb    r0, [r2, #TSW_OFF_ACTIVE]
    cmp     r0, #2
    bne     6f
    movs    r0, #0
7:  adds    r1, r0, #TSW_OFF_NONCE
    ldrb    r1, [r2, r1]
    adds    r12, r0, #8
    ldrb    r12, [sp, r12]
    cmp     r1, r12
    bne     6f
    adds    r0, r0, #1
    cmp     r0, #TIME_NONCE_LEN
    blo     7b
    /* Found matching waiter in r2 */
    movs    r0, #0
    strb    r0, [r2, #TSW_OFF_ACTIVE]
    str     r5, [sp, #0]
    mov     r0, r4
    mov     r1, r2
    cmp     r8, #1
    beq     8f
    movs    r2, #TIME_STATUS_UNAVAILABLE
    movs    r3, #0
    b       9f
8:  movs    r2, #TIME_STATUS_READY
    add     r3, sp, #16
9:  bl      _tsrv_build_answer
    b       .Lpl_exit
6:  adds    r2, r2, #TSW_STRIDE
    adds    r3, r3, #1
    b       5b

.Lpl_chk_exp:
    /* 2. Expire timed-out waiters */
    ldr     r2, =g_tserve_wait
    movs    r3, #0
10: cmp     r3, #TSW_MAX
    bhs     .Lpl_chk_bto
    ldrb    r0, [r2, #TSW_OFF_ACTIVE]
    cbz     r0, 11f
    ldr     r0, [r2, #TSW_OFF_UNTIL_MS]
    subs    r0, r7, r0
    bmi     11f                     /* now < until */
    movs    r0, #0
    strb    r0, [r2, #TSW_OFF_ACTIVE]
    str     r5, [sp, #0]
    mov     r0, r4
    mov     r1, r2
    movs    r2, #TIME_STATUS_UNAVAILABLE
    movs    r3, #0
    bl      _tsrv_build_answer
    b       .Lpl_exit
11: adds    r2, r2, #TSW_STRIDE
    adds    r3, r3, #1
    b       10b

.Lpl_chk_bto:
    /* 3. Expire hung beacon fetch */
    ldrb    r0, [r6, #TSRV_OFF_BEACON_ST]
    cmp     r0, #2
    bne     .Lpl_start
    ldr     r0, [r6, #TSRV_OFF_ASKED_MS]
    subs    r0, r7, r0
    ldr     r1, =TSRV_FETCH_WAIT_MS
    cmp     r0, r1
    blo     .Lpl_ret0
    movs    r0, #0
    strb    r0, [r6, #TSRV_OFF_BEACON_ST]
    ldr     r0, =TSRV_RETRY_MS
    adds    r0, r7, r0
    str     r0, [r6, #TSRV_OFF_NEXT_MS]

.Lpl_start:
    /* 4. Start pending waiter or periodic/manual beacon if online */
    ldr     r12, =mc_wifi_rt_timefetch_online
    cmp     r12, #0
    beq     .Lpl_ret0
    blx     r12
    cmp     r0, #0
    beq     .Lpl_ret0
    ldr     r8, =mc_wifi_rt_timefetch_start
    cmp     r8, #0
    beq     .Lpl_ret0

    /* 4a. Queued remote waiter first */
    ldr     r2, =g_tserve_wait
    movs    r3, #0
12: cmp     r3, #TSW_MAX
    bhs     .Lpl_chk_bstart
    ldrb    r0, [r2, #TSW_OFF_ACTIVE]
    cmp     r0, #1
    bne     13f
    adds    r0, r2, #TSW_OFF_NONCE
    adds    r1, r6, #TSRV_OFF_SERVER
    push    {r2-r3}
    blx     r8
    pop     {r2-r3}
    cmp     r0, #0
    beq     .Lpl_ret0
    movs    r0, #2
    strb    r0, [r2, #TSW_OFF_ACTIVE]
    b       .Lpl_ret0
13: adds    r2, r2, #TSW_STRIDE
    adds    r3, r3, #1
    b       12b

.Lpl_chk_bstart:
    ldrb    r0, [r6, #TSRV_OFF_BEACON_ST]
    cmp     r0, #1
    beq     .Lpl_do_bstart          /* manual "time beacon" */
    cmp     r0, #0
    bne     .Lpl_ret0               /* already inflight */
    ldrb    r0, [r6, #TSRV_OFF_ENABLED]
    cmp     r0, #0
    beq     .Lpl_ret0
    ldrb    r0, [r6, #TSRV_OFF_BEACONS]
    cmp     r0, #0
    beq     .Lpl_ret0
    ldr     r0, [r6, #TSRV_OFF_NEXT_MS]
    subs    r0, r7, r0
    bmi     .Lpl_ret0               /* now < next_beacon_ms */

.Lpl_do_bstart:
    /* Generate 8-byte nonce */
    adds    r0, r6, #TSRV_OFF_BNONCE
    ldr     r12, =hal_rng_fill
    cmp     r12, #0
    beq     14f
    movs    r1, #TIME_NONCE_LEN
    blx     r12
    b       15f
14: /* Fallback PRNG nonce for minimal QEMU without hal_rng_fill */
    ldr     r1, [r4, #NODE_OFF_RTC_SEC]
    eor     r1, r1, r7
    str     r1, [r6, #TSRV_OFF_BNONCE]
    ldr     r2, [r6, #TSRV_OFF_SENT_CNT]
    adds    r2, r2, #1
    ldr     r3, [r4, #NODE_OFF_PUB_KEY]
    eor     r2, r2, r3
    str     r2, [r6, #(TSRV_OFF_BNONCE + 4)]
15: adds    r0, r6, #TSRV_OFF_BNONCE
    adds    r1, r6, #TSRV_OFF_SERVER
    blx     r8
    cbz     r0, .Lpl_bstart_busy
    movs    r0, #2
    strb    r0, [r6, #TSRV_OFF_BEACON_ST]
    str     r7, [r6, #TSRV_OFF_ASKED_MS]
    b       .Lpl_ret0
.Lpl_bstart_busy:
    ldrb    r0, [r6, #TSRV_OFF_BEACON_ST]
    cbnz    r0, .Lpl_ret0           /* keep manual queued */
    ldr     r0, =TSRV_RETRY_MS
    adds    r0, r7, r0
    str     r0, [r6, #TSRV_OFF_NEXT_MS]

.Lpl_ret0:
    movs    r0, #0
.Lpl_exit:
    add     sp, sp, #112
    pop     {r4-r8, pc}
    .size mc_timeserve_poll, . - mc_timeserve_poll

/* ============================================================================
 * Gateway CLI: "time beacon", "get/set time.serve", "get/set time.beacon",
 *              "get/set time.server"
 * u32 mc_timeserve_cli(NodeState *node=r0, const u8 *cmd=r1, u32 cmd_len=r2,
 *                      u8 *resp=r3, u32 resp_cap=[sp+0]) -> u32 resp_len
 * ============================================================================ */
    .type _tscli_eq, %function
    .thumb_func
_tscli_eq:
    /* r0=cmd, r1=len, r2=cstr -> 1 eq else 0 */
    movs    r3, #0
1:  ldrb    r12, [r2, r3]
    cmp     r12, #0
    beq     2f
    cmp     r3, r1
    bhs     3f
    ldrb    r12, [r0, r3]
    push    {r4}
    ldrb    r4, [r2, r3]
    cmp     r12, r4
    pop     {r4}
    bne     3f
    adds    r3, r3, #1
    b       1b
2:  cmp     r3, r1
    bne     3f
    movs    r0, #1
    bx      lr
3:  movs    r0, #0
    bx      lr

    .type _tscli_pfx, %function
    .thumb_func
_tscli_pfx:
    /* r0=cmd, r1=len, r2=cstr -> pfx_len if matched else 0 */
    movs    r3, #0
1:  ldrb    r12, [r2, r3]
    cmp     r12, #0
    beq     2f
    cmp     r3, r1
    bhs     3f
    ldrb    r12, [r0, r3]
    push    {r4}
    ldrb    r4, [r2, r3]
    cmp     r12, r4
    pop     {r4}
    bne     3f
    adds    r3, r3, #1
    b       1b
2:  mov     r0, r3
    bx      lr
3:  movs    r0, #0
    bx      lr

    .type _tscli_puts, %function
    .thumb_func
_tscli_puts:
    /* r0=resp, r1=cap, r2=pos, r3=cstr -> r0=new_pos */
1:  ldrb    r12, [r3], #1
    cmp     r12, #0
    beq     2f
    cmp     r2, r1
    bhs     2f
    strb    r12, [r0, r2]
    adds    r2, r2, #1
    b       1b
2:  mov     r0, r2
    bx      lr

    .type _tscli_put_u32, %function
    .thumb_func
_tscli_put_u32:
    /* r0=resp, r1=cap, r2=pos, r3=val -> r0=new_pos */
    push    {r4-r6, lr}
    sub     sp, sp, #16
    mov     r4, r0
    mov     r5, r1
    mov     r6, r2
    movs    r2, #0
    cbnz    r3, 1f
    movs    r0, #'0'
    strb    r0, [sp, #0]
    movs    r2, #1
    b       2f
1:  cbz     r3, 2f
    movs    r0, #10
    udiv    r1, r3, r0
    mls     r0, r1, r0, r3
    adds    r0, r0, #'0'
    strb    r0, [sp, r2]
    adds    r2, r2, #1
    mov     r3, r1
    b       1b
2:  cbz     r2, 3f
    subs    r2, r2, #1
    cmp     r6, r5
    bhs     3f
    ldrb    r0, [sp, r2]
    strb    r0, [r4, r6]
    adds    r6, r6, #1
    b       2b
3:  mov     r0, r6
    add     sp, sp, #16
    pop     {r4-r6, pc}

    .global mc_timeserve_cli
    .type mc_timeserve_cli, %function
    .thumb_func
mc_timeserve_cli:
    push    {r4-r10, lr}            /* 32B (8B aligned) -> resp_cap at [sp, #32] */
    mov     r4, r0                  /* node */
    mov     r5, r1                  /* cmd */
    mov     r6, r2                  /* cmd_len */
    mov     r7, r3                  /* resp */
    ldr     r8, [sp, #32]           /* resp_cap */
    bl      _tsrv_ensure_init
    ldr     r9, =g_tserve

    /* 1. "time beacon" */
    mov     r0, r5; mov r1, r6; ldr r2, =.Ls_tscli_tbeacon
    bl      _tscli_eq
    cbz     r0, .Ltsc_gserve
    mov     r0, r4
    bl      mc_timeserve_trigger_beacon
    cbz     r0, 1f
    ldr     r3, =.Ls_tscli_bfetch
    b       .Ltsc_ret_cstr
1:  ldr     r3, =.Ls_tscli_boff
    b       .Ltsc_ret_cstr

.Ltsc_gserve:
    /* 2. "get time.serve" */
    mov     r0, r5; mov r1, r6; ldr r2, =.Ls_tscli_gserve
    bl      _tscli_eq
    cbz     r0, .Ltsc_sserve
    ldrb    r0, [r9, #TSRV_OFF_ENABLED]
    cbnz    r0, 1f
    ldr     r3, =.Ls_tscli_gt_off
    b       .Ltsc_ret_cstr
1:  mov     r0, r7; mov r1, r8; movs r2, #0; ldr r3, =.Ls_tscli_gt_on
    bl      _tscli_puts
    mov     r2, r0; mov r0, r7; mov r1, r8; ldrb r3, [r9, #TSRV_OFF_BEACONS]
    bl      _tscli_put_u32
    mov     r2, r0; mov r0, r7; mov r1, r8; ldr r3, =.Ls_tscli_day_from
    bl      _tscli_puts
    mov     r2, r0; mov r0, r7; mov r1, r8; adds r3, r9, #TSRV_OFF_SERVER
    bl      _tscli_puts
    b       .Ltsc_ret

.Ltsc_sserve:
    /* 3. "set time.serve " */
    mov     r0, r5; mov r1, r6; ldr r2, =.Ls_tscli_sserve
    bl      _tscli_pfx
    cbz     r0, .Ltsc_gbeacon
    adds    r1, r5, r0
    subs    r2, r6, r0
    cbz     r2, .Ltsc_err_onoff
    ldrb    r3, [r1, #0]
    cmp     r3, #'1'; beq .Ltsc_sv_on
    cmp     r3, #'0'; beq .Ltsc_sv_off
    cmp     r3, #'o'; bne .Ltsc_err_onoff
    cmp     r2, #2; bne 1f
    ldrb    r3, [r1, #1]; cmp r3, #'n'; beq .Ltsc_sv_on
    b       .Ltsc_err_onoff
1:  cmp     r2, #3; bne .Ltsc_err_onoff
    ldrb    r3, [r1, #1]; cmp r3, #'f'; bne .Ltsc_err_onoff
    ldrb    r3, [r1, #2]; cmp r3, #'f'; beq .Ltsc_sv_off
.Ltsc_err_onoff:
    ldr     r3, =.Ls_tscli_err_onoff
    b       .Ltsc_ret_cstr
.Ltsc_sv_on:
    mov     r0, r4; movs r1, #1; bl mc_timeserve_set_enabled
    ldr     r3, =.Ls_tscli_ok_on
    b       .Ltsc_ret_cstr
.Ltsc_sv_off:
    mov     r0, r4; movs r1, #0; bl mc_timeserve_set_enabled
    ldr     r3, =.Ls_tscli_ok_off
    b       .Ltsc_ret_cstr

.Ltsc_gbeacon:
    /* 4. "get time.beacon" */
    mov     r0, r5; mov r1, r6; ldr r2, =.Ls_tscli_gbeacon
    bl      _tscli_eq
    cbz     r0, .Ltsc_sbeacon
    mov     r0, r7; mov r1, r8; movs r2, #0; ldr r3, =.Ls_tscli_gt
    bl      _tscli_puts
    mov     r2, r0; mov r0, r7; mov r1, r8; ldrb r3, [r9, #TSRV_OFF_BEACONS]
    bl      _tscli_put_u32
    b       .Ltsc_ret

.Ltsc_sbeacon:
    /* 5. "set time.beacon " */
    mov     r0, r5; mov r1, r6; ldr r2, =.Ls_tscli_sbeacon
    bl      _tscli_pfx
    cbz     r0, .Ltsc_gserver
    adds    r1, r5, r0
    subs    r2, r6, r0
    cbz     r2, .Ltsc_err_bcn
    movs    r0, #0
    movs    r3, #0
1:  cmp     r3, r2
    bhs     2f
    ldrb    r12, [r1, r3]
    subs    r12, r12, #'0'
    cmp     r12, #9
    bhi     .Ltsc_err_bcn
    add     r0, r0, r0, lsl #2
    lsls    r0, r0, #1
    adds    r0, r0, r12
    adds    r3, r3, #1
    b       1b
2:  cmp     r0, #24
    bhi     .Ltsc_err_bcn
    bl      mc_timeserve_set_beacons
    ldr     r3, =.Ls_tscli_ok
    b       .Ltsc_ret_cstr
.Ltsc_err_bcn:
    ldr     r3, =.Ls_tscli_err_bcn
    b       .Ltsc_ret_cstr

.Ltsc_gserver:
    /* 6. "get time.server" */
    mov     r0, r5; mov r1, r6; ldr r2, =.Ls_tscli_gserver
    bl      _tscli_eq
    cbz     r0, .Ltsc_sserver
    mov     r0, r7; mov r1, r8; movs r2, #0; ldr r3, =.Ls_tscli_gt
    bl      _tscli_puts
    mov     r2, r0; mov r0, r7; mov r1, r8; adds r3, r9, #TSRV_OFF_SERVER
    bl      _tscli_puts
    b       .Ltsc_ret

.Ltsc_sserver:
    /* 7. "set time.server " */
    mov     r0, r5; mov r1, r6; ldr r2, =.Ls_tscli_sserver
    bl      _tscli_pfx
    cbz     r0, .Ltsc_nomatch
    adds    r1, r5, r0
    subs    r2, r6, r0
    cbz     r2, .Ltsc_err_srv
    cmp     r2, #63
    bhi     .Ltsc_err_srv
    movs    r3, #0
1:  cmp     r3, r2
    bhs     2f
    ldrb    r12, [r1, r3]
    cmp     r12, #' '
    bls     .Ltsc_err_srv
    adds    r3, r3, #1
    b       1b
2:  mov     r0, r1
    mov     r1, r2
    bl      mc_timeserve_set_server
    ldr     r3, =.Ls_tscli_ok
    b       .Ltsc_ret_cstr
.Ltsc_err_srv:
    ldr     r3, =.Ls_tscli_err_srv
.Ltsc_ret_cstr:
    mov     r0, r7; mov r1, r8; movs r2, #0
    bl      _tscli_puts
.Ltsc_ret:
    pop     {r4-r10, pc}
.Ltsc_nomatch:
    movs    r0, #0
    pop     {r4-r10, pc}
    .size mc_timeserve_cli, . - mc_timeserve_cli

    .section .rodata.timeserve, "a", %progbits
    .balign 4
/* Period table: 86400000 / n for n = 0..24 (index 0 unused -> 86400000) */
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

    .section .bss.timeserve, "aw", %nobits
    .balign 4
    .global g_tserve
g_tserve:               .space TSRV_STATE_SIZE
g_tserve_wait:          .space (TSW_MAX * TSW_STRIDE)
