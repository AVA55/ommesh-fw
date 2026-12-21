/* ============================================================================
 * MeshCore Shared Freestanding C — Signed Time Gateway (timeserve.rs)
 * Replaces arch/{arm,rv32,xtensa}/proto/timeserve.S
 * ============================================================================ */

#include "mc_types.h"
#include "mc_core.h"

#if MC_HAS_WIFI

/* Weak hooks into optional Wi-Fi TimeFetch & TimeSync modules */
__attribute__((weak)) void hal_rng_fill(u8 *buf, u32 len);
__attribute__((weak)) u32  mc_wifi_rt_timefetch_online(void);
__attribute__((weak)) u32  mc_wifi_rt_timefetch_start(const u8 *nonce8, const char *server);
__attribute__((weak)) i32  mc_wifi_rt_timefetch_take(u8 *out_nonce8, u8 *out_tok85);
__attribute__((weak)) void mc_timesync_note_set(const NodeState *node, u32 clock_state);
__attribute__((weak)) extern u8 g_ts_ctx[72];

extern u32 mc_timesync_verify_token(const u8 *tok85, const u8 *server_pub32,
                                    const u8 *expected_nonce8_or_null, u64 *out_unix_ms);

#define TSW_MAX                 4u
#define TSRV_FIRST_BEACON_MS    300000u
#define TSRV_RETRY_MS           60000u
#define TSRV_FETCH_WAIT_MS      10000u
#define TSRV_BUSY_RETRY_SECS    60u

/* Exported TimeServe state (96B fixed layout) */
typedef struct {
    u8   enabled;        /* +0 */
    u8   beacons;        /* +1 */
    u8   init;           /* +2 */
    u8   beacon_st;      /* +3: 0=idle, 1=manual_queued, 2=fetch_inflight */
    u32  next_ms;        /* +4 */
    u32  asked_ms;       /* +8 */
    u32  heard_ms;       /* +12 */
    u32  sent_cnt;       /* +16 */
    u8   bnonce[8];      /* +20 */
    char server[64];     /* +28 */
    u8   _pad[4];        /* +92 */
} TimeServeState;

_Static_assert(sizeof(TimeServeState) == 96, "TimeServeState must be 96 bytes");

typedef struct {
    u8  active;          /* +0: 0=free, 1=queued, 2=inflight */
    u8  path_len;        /* +1 */
    u8  sender_hash;     /* +2 */
    u8  _pad0;           /* +3 */
    u32 tag;             /* +4 */
    u32 until_ms;        /* +8 */
    u8  nonce[8];        /* +12 */
    u8  secret[32];      /* +20 */
    u8  path[64];        /* +52 */
    u8  _pad1[12];       /* +116 */
} TimeServeWaiter;

_Static_assert(sizeof(TimeServeWaiter) == 128, "TimeServeWaiter must be 128 bytes");

TimeServeState g_tserve;
static TimeServeWaiter g_tserve_wait[TSW_MAX];

/* Period table: 86400000 / n for n = 0..24 */
static const u32 k_tsrv_periods[25] = {
    86400000u, 86400000u, 43200000u, 28800000u, 21600000u, 17280000u,
    14400000u, 12342857u, 10800000u,  9600000u,  8640000u,  7854545u,
     7200000u,  6646153u,  6171428u,  5760000u,  5400000u,  5082352u,
     4800000u,  4547368u,  4320000u,  4114285u,  3927272u,  3756521u,
     3600000u
};

static const u8 k_tsrv_chan_secret32[32] = {
    0x5d, 0x13, 0x04, 0x3d, 0x9a, 0x5e, 0x61, 0xbc,
    0x61, 0xae, 0xb6, 0x32, 0x08, 0xf5, 0xc6, 0x4e,
    0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
};

static const u8 k_tsrv_pub32[32] = {
    0x98, 0xe9, 0x6c, 0x7e, 0x4b, 0xa3, 0x76, 0xea,
    0xa8, 0x19, 0xd9, 0xac, 0xc4, 0x6a, 0xc4, 0x30,
    0x6a, 0xe0, 0xf9, 0xdb, 0x9e, 0xbd, 0x7d, 0x7c,
    0x01, 0x3d, 0xd7, 0xc2, 0xf1, 0xfe, 0x65, 0x80
};

static u32 tsrv_period_ms(u32 beacons) {
    if (beacons < 1u) beacons = 1u;
    if (beacons > 24u) beacons = 24u;
    return k_tsrv_periods[beacons];
}

static u32 tsrv_spread_ms(const NodeState *node) {
    if (!node) return 0;
    return (u32)(((u32)node->pub_key[0] | ((u32)node->pub_key[1] << 8)) & 0x7FFFu);
}

static void tsrv_ensure_init(const NodeState *node) {
    if (g_tserve.init) return;
    g_tserve.init = 1;
    g_tserve.beacons = 4;
    memcpy(g_tserve.server, "nw.ommesh.ru", 13);
    u32 now = node ? node->uptime_ms : 0u;
    g_tserve.next_ms = now + TSRV_FIRST_BEACON_MS + tsrv_spread_ms(node);
}

void mc_timeserve_init(const NodeState *node) {
    tsrv_ensure_init(node);
}

void mc_timeserve_set_enabled(const NodeState *node, u32 on) {
    tsrv_ensure_init(node);
    u8 prev = g_tserve.enabled;
    u8 next = on ? 1u : 0u;
    g_tserve.enabled = next;
    if (next && !prev) {
        u32 now = node ? node->uptime_ms : 0u;
        g_tserve.next_ms = now + TSRV_FIRST_BEACON_MS + tsrv_spread_ms(node);
    }
}

u32 mc_timeserve_is_serving(void) {
    return (u32)g_tserve.enabled;
}

void mc_timeserve_set_beacons(u32 n) {
    tsrv_ensure_init(NULL);
    if (n > 24u) n = 24u;
    g_tserve.beacons = (u8)n;
}

void mc_timeserve_set_server(const char *s, u32 len) {
    tsrv_ensure_init(NULL);
    if (!s || len == 0) return;
    if (len > 63u) len = 63u;
    memcpy(g_tserve.server, s, len);
    g_tserve.server[len] = '\0';
}

u32 mc_timeserve_trigger_beacon(const NodeState *node) {
    tsrv_ensure_init(node);
    u32 (*online_fn)(void) = (u32 (*)(void))mc_weak_ptr((void *)mc_wifi_rt_timefetch_online);
    if (!online_fn || !online_fn()) return 0;
    if (g_tserve.beacon_st != 2u) {
        g_tserve.beacon_st = 1u;
    }
    return 1;
}

void mc_timeserve_on_beacon_heard(const NodeState *node, const u8 *gw_prefix6) {
    if (!node || !gw_prefix6) return;
    if (memcmp(node->pub_key, gw_prefix6, 6) == 0) return; /* ignore own echo */

    u32 now = node->uptime_ms;
    g_tserve.heard_ms = now;
    if (!g_tserve.enabled || !g_tserve.beacons || g_tserve.beacon_st != 0) return;

    u32 period = tsrv_period_ms(g_tserve.beacons);
    i32 rem = (i32)(g_tserve.next_ms - now);
    if (rem >= (i32)(period >> 1)) return;
    g_tserve.next_ms = now + period;
}

u32 mc_timeserve_build_beacon(const NodeState *node, const u8 *tok85, Packet *out_pkt) {
    u8 plain[TIME_BEACON_PLAIN_LEN];
    if (!node || !tok85 || !out_pkt) return 0;

    plain[0] = 0x01;
    plain[1] = 0xFF;
    plain[2] = TIME_BEACON_PAYLOAD_LEN;
    memcpy(plain + 3, node->pub_key, TIME_GATEWAY_PREFIX);
    memcpy(plain + 9, tok85, TIME_TOKEN_LEN);

    memset(out_pkt, 0, 12);
    out_pkt->header = (u8)((MC_PT_GRP_DATA << MC_PH_TYPE_SHIFT) | MC_ROUTE_FLOOD);
    u32 hm = ((u32)node->flags >> NODE_FLAG_HASH_MODE_SHIFT) & 3u;
    if (hm > 2u) hm = 0u;
    out_pkt->path_len = (u8)(hm << 6);
    out_pkt->payload[0] = TIME_CHAN_HASH;

    u32 enc = mc_encrypt_then_mac(k_tsrv_chan_secret32, out_pkt->payload + 1,
                                  plain, TIME_BEACON_PLAIN_LEN);
    if (enc == 0) return 0;
    out_pkt->payload_len = (u16)(enc + 1u);
    return 1;
}

static u32 tsrv_build_answer(const NodeState *node, const TimeServeWaiter *slot,
                             u32 status, const u8 *tok85, Packet *out_pkt) {
    u8 reply[96];
    if (!out_pkt) return 0;

    mc_wr_le32(reply, slot->tag);
    reply[4] = (u8)status;
    u32 plain_len = 5u;

    if (status == TIME_STATUS_READY) {
        if (tok85) {
            memcpy(reply + 5, tok85, TIME_TOKEN_LEN);
            plain_len = 5u + TIME_TOKEN_LEN;
        } else {
            reply[4] = TIME_STATUS_UNAVAILABLE;
        }
    } else if (status == TIME_STATUS_BUSY) {
        reply[5] = TSRV_BUSY_RETRY_SECS;
        reply[6] = 0;
        plain_len = 7u;
    }

    memset(out_pkt, 0, 12);
    out_pkt->header = (u8)((MC_PT_RESPONSE << MC_PH_TYPE_SHIFT) | MC_ROUTE_DIRECT);
    out_pkt->path_len = slot->path_len;

    u32 hsz = (u32)(slot->path_len >> 6) + 1u;
    u32 pbytes = (u32)(slot->path_len & 0x3Fu) * hsz;
    if (pbytes > MC_MAX_PATH_SIZE) pbytes = MC_MAX_PATH_SIZE;
    memcpy(out_pkt->path, slot->path, pbytes);

    out_pkt->payload[0] = slot->sender_hash;
    out_pkt->payload[1] = node->pub_key[0];

    u32 enc = mc_encrypt_then_mac(slot->secret, out_pkt->payload + 2, reply, plain_len);
    if (enc == 0) return 0;
    out_pkt->payload_len = (u16)(enc + 2u);
    return 1;
}

u32 mc_timeserve_handle_req(const NodeState *node, const Packet *req,
                            const u8 *secret32, const u8 *plain,
                            u32 plain_len, Packet *out_reply) {
    TimeServeWaiter tmp;
    if (!g_tserve.enabled) return 0;
    if (plain_len < 14u || plain[4] != ANON_REQ_TYPE_TIME) return 0;

    u8 rplen = plain[5];
    u32 hsz = (u32)(rplen >> 6) + 1u;
    if (hsz > 3u) return 0;
    u32 pbytes = (u32)(rplen & 0x3Fu) * hsz;
    if (pbytes > MC_MAX_PATH_SIZE) return 0;
    if (plain_len < pbytes + 14u) return 0;

    memset(&tmp, 0, sizeof(tmp));
    tmp.active = 1;
    tmp.path_len = rplen;
    tmp.sender_hash = req->payload[1];
    tmp.tag = mc_rd_le32(plain);
    tmp.until_ms = node->uptime_ms + TSRV_FETCH_WAIT_MS;
    memcpy(tmp.nonce, plain + 6 + pbytes, TIME_NONCE_LEN);
    memcpy(tmp.secret, secret32, 32);
    memcpy(tmp.path, plain + 6, pbytes);

    u32 (*online_fn)(void) = (u32 (*)(void))mc_weak_ptr((void *)mc_wifi_rt_timefetch_online);
    if (!online_fn || !online_fn()) {
        tsrv_build_answer(node, &tmp, TIME_STATUS_UNAVAILABLE, NULL, out_reply);
        return 1;
    }

    TimeServeWaiter *slot = NULL;
    for (u32 i = 0; i < TSW_MAX; i++) {
        if (g_tserve_wait[i].active == 0) {
            slot = &g_tserve_wait[i];
            break;
        }
    }
    if (!slot) {
        tsrv_build_answer(node, &tmp, TIME_STATUS_BUSY, NULL, out_reply);
        return 1;
    }

    memcpy(slot, &tmp, sizeof(tmp));
    u32 (*start_fn)(const u8 *, const char *) =
        (u32 (*)(const u8 *, const char *))mc_weak_ptr((void *)mc_wifi_rt_timefetch_start);
    if (start_fn && start_fn(slot->nonce, g_tserve.server)) {
        slot->active = 2;
    }
    return 1;
}

u32 mc_timeserve_poll(NodeState *node, Packet *out_pkt) {
    u8 nonce8[TIME_NONCE_LEN];
    u8 tok85[TIME_TOKEN_LEN];
    u64 tok_ms = 0;

    if (!node || !out_pkt) return 0;
    tsrv_ensure_init(node);
    u32 now = node->uptime_ms;

    /* 1. Poll completed HTTP TimeFetch result */
    i32 (*take_fn)(u8 *, u8 *) =
        (i32 (*)(u8 *, u8 *))mc_weak_ptr((void *)mc_wifi_rt_timefetch_take);
    if (take_fn) {
        i32 rc = take_fn(nonce8, tok85);
        if (rc != 0) {
            if (g_tserve.beacon_st == 2u &&
                memcmp(g_tserve.bnonce, nonce8, TIME_NONCE_LEN) == 0) {
                g_tserve.beacon_st = 0;
                if (rc == 1) {
                    const u8 *pub = k_tsrv_pub32;
                    u8 *ts_ctx = (u8 *)mc_weak_ptr((void *)g_ts_ctx);
                    if (ts_ctx && ts_ctx[18]) {
                        pub = ts_ctx + 40;
                    }
                    if (mc_timesync_verify_token(tok85, pub, g_tserve.bnonce, &tok_ms) == 1) {
                        u32 secs = mc_udiv64_32((u32)(tok_ms >> 32), (u32)tok_ms, 1000u);
                        if (secs > 1715806200u) {
                            node->rtc_sec = secs;
                            void (*note_fn)(const NodeState *, u32) =
                                (void (*)(const NodeState *, u32))mc_weak_ptr((void *)mc_timesync_note_set);
                            if (note_fn) note_fn(node, TIME_CLOCK_TRUSTED);
                        }
                        if (g_tserve.beacons) {
                            g_tserve.next_ms = now + tsrv_period_ms(g_tserve.beacons);
                        }
                        g_tserve.sent_cnt++;
                        return mc_timeserve_build_beacon(node, tok85, out_pkt);
                    }
                }
                g_tserve.next_ms = now + TSRV_RETRY_MS;
            } else {
                for (u32 i = 0; i < TSW_MAX; i++) {
                    if (g_tserve_wait[i].active == 2u &&
                        memcmp(g_tserve_wait[i].nonce, nonce8, TIME_NONCE_LEN) == 0) {
                        g_tserve_wait[i].active = 0;
                        return tsrv_build_answer(node, &g_tserve_wait[i],
                                                 (rc == 1) ? TIME_STATUS_READY : TIME_STATUS_UNAVAILABLE,
                                                 (rc == 1) ? tok85 : NULL, out_pkt);
                    }
                }
            }
        }
    }

    /* 2. Expire timed-out waiters */
    for (u32 i = 0; i < TSW_MAX; i++) {
        if (g_tserve_wait[i].active && (i32)(now - g_tserve_wait[i].until_ms) >= 0) {
            g_tserve_wait[i].active = 0;
            return tsrv_build_answer(node, &g_tserve_wait[i], TIME_STATUS_UNAVAILABLE, NULL, out_pkt);
        }
    }

    /* 3. Expire hung beacon fetch */
    if (g_tserve.beacon_st == 2u) {
        if ((now - g_tserve.asked_ms) < TSRV_FETCH_WAIT_MS) return 0;
        g_tserve.beacon_st = 0;
        g_tserve.next_ms = now + TSRV_RETRY_MS;
    }

    /* 4. Start pending waiter or periodic/manual beacon if online */
    u32 (*online_fn)(void) = (u32 (*)(void))mc_weak_ptr((void *)mc_wifi_rt_timefetch_online);
    u32 (*start_fn)(const u8 *, const char *) =
        (u32 (*)(const u8 *, const char *))mc_weak_ptr((void *)mc_wifi_rt_timefetch_start);
    if (!online_fn || !online_fn() || !start_fn) return 0;

    for (u32 i = 0; i < TSW_MAX; i++) {
        if (g_tserve_wait[i].active == 1u) {
            if (start_fn(g_tserve_wait[i].nonce, g_tserve.server)) {
                g_tserve_wait[i].active = 2;
            }
            return 0;
        }
    }

    if (g_tserve.beacon_st == 0) {
        if (!g_tserve.enabled || !g_tserve.beacons) return 0;
        if ((i32)(now - g_tserve.next_ms) < 0) return 0;
    } else if (g_tserve.beacon_st != 1u) {
        return 0;
    }

    void (*rng_fn)(u8 *, u32) = (void (*)(u8 *, u32))mc_weak_ptr((void *)hal_rng_fill);
    if (rng_fn) {
        rng_fn(g_tserve.bnonce, TIME_NONCE_LEN);
    } else {
        mc_wr_le32(g_tserve.bnonce + 0, node->rtc_sec ^ now);
        mc_wr_le32(g_tserve.bnonce + 4, (g_tserve.sent_cnt + 1u) ^ mc_rd_le32(node->pub_key));
    }

    if (start_fn(g_tserve.bnonce, g_tserve.server)) {
        g_tserve.beacon_st = 2;
        g_tserve.asked_ms = now;
    } else {
        g_tserve.beacon_st = 0;                   /* manual flag must not stick */
        g_tserve.next_ms = now + TSRV_RETRY_MS;
    }
    return 0;
}

/* ============================================================================
 * Gateway CLI
 * ============================================================================ */

static u32 tscli_eq(const u8 *cmd, u32 len, const char *s) {
    u32 i = 0;
    while (s[i]) {
        if (i >= len || cmd[i] != (u8)s[i]) return 0;
        i++;
    }
    return i == len;
}

static u32 tscli_pfx(const u8 *cmd, u32 len, const char *s) {
    u32 i = 0;
    while (s[i]) {
        if (i >= len || cmd[i] != (u8)s[i]) return 0;
        i++;
    }
    return i;
}

static u32 tscli_puts(u8 *resp, u32 cap, u32 pos, const char *s) {
    while (*s && pos < cap) {
        resp[pos++] = (u8)*s++;
    }
    return pos;
}

static u32 tscli_put_u32(u8 *resp, u32 cap, u32 pos, u32 val) {
    u8 tmp[12];
    u32 n = 0;
    if (val == 0) {
        tmp[n++] = '0';
    } else {
        while (val) {
            u32 rem = 0;
            val = mc_udivmod32(val, 10u, &rem);
            tmp[n++] = (u8)('0' + rem);
        }
    }
    while (n > 0 && pos < cap) {
        resp[pos++] = tmp[--n];
    }
    return pos;
}

u32 mc_timeserve_cli(const NodeState *node, const u8 *cmd, u32 cmd_len,
                     u8 *resp, u32 resp_cap) {
    tsrv_ensure_init(node);

    if (tscli_eq(cmd, cmd_len, "time beacon")) {
        u32 ok = mc_timeserve_trigger_beacon(node);
        return tscli_puts(resp, resp_cap, 0,
                          ok ? "OK - fetching time beacon" : "Error: Wi-Fi/DNS not ready");
    }

    if (tscli_eq(cmd, cmd_len, "get time.serve")) {
        if (!g_tserve.enabled) {
            return tscli_puts(resp, resp_cap, 0, "> off");
        }
        u32 p = tscli_puts(resp, resp_cap, 0, "> on, ");
        p = tscli_put_u32(resp, resp_cap, p, g_tserve.beacons);
        p = tscli_puts(resp, resp_cap, p, "/day from ");
        return tscli_puts(resp, resp_cap, p, g_tserve.server);
    }

    u32 pfx = tscli_pfx(cmd, cmd_len, "set time.serve ");
    if (pfx) {
        const u8 *arg = cmd + pfx;
        u32 alen = cmd_len - pfx;
        if (alen >= 1 && (arg[0] == '1' || (alen == 2 && arg[0] == 'o' && arg[1] == 'n'))) {
            mc_timeserve_set_enabled(node, 1);
            return tscli_puts(resp, resp_cap, 0, "OK - time gateway on");
        }
        if (alen >= 1 && (arg[0] == '0' || (alen == 3 && arg[0] == 'o' && arg[1] == 'f' && arg[2] == 'f'))) {
            mc_timeserve_set_enabled(node, 0);
            return tscli_puts(resp, resp_cap, 0, "OK - time gateway off");
        }
        return tscli_puts(resp, resp_cap, 0, "Error: on or off");
    }

    if (tscli_eq(cmd, cmd_len, "get time.beacon")) {
        u32 p = tscli_puts(resp, resp_cap, 0, "> ");
        return tscli_put_u32(resp, resp_cap, p, g_tserve.beacons);
    }

    pfx = tscli_pfx(cmd, cmd_len, "set time.beacon ");
    if (pfx) {
        const u8 *arg = cmd + pfx;
        u32 alen = cmd_len - pfx;
        if (alen == 0) return tscli_puts(resp, resp_cap, 0, "Error: beacons 0-24");
        u32 v = 0;
        for (u32 i = 0; i < alen; i++) {
            u32 d = (u32)(arg[i] - '0');
            if (d > 9u) return tscli_puts(resp, resp_cap, 0, "Error: beacons 0-24");
            v = v * 10u + d;
        }
        if (v > 24u) return tscli_puts(resp, resp_cap, 0, "Error: beacons 0-24");
        mc_timeserve_set_beacons(v);
        return tscli_puts(resp, resp_cap, 0, "OK");
    }

    if (tscli_eq(cmd, cmd_len, "get time.server")) {
        u32 p = tscli_puts(resp, resp_cap, 0, "> ");
        return tscli_puts(resp, resp_cap, p, g_tserve.server);
    }

    pfx = tscli_pfx(cmd, cmd_len, "set time.server ");
    if (pfx) {
        const u8 *arg = cmd + pfx;
        u32 alen = cmd_len - pfx;
        if (alen == 0 || alen > 63u) return tscli_puts(resp, resp_cap, 0, "Error: bad server");
        for (u32 i = 0; i < alen; i++) {
            if (arg[i] <= ' ') return tscli_puts(resp, resp_cap, 0, "Error: bad server");
        }
        mc_timeserve_set_server((const char *)arg, alen);
        return tscli_puts(resp, resp_cap, 0, "OK");
    }

    return 0;
}

#else /* !MC_HAS_WIFI */

static u32 tscli_eq(const u8 *cmd, u32 len, const char *s) {
    u32 i = 0;
    while (s[i]) {
        if (i >= len || cmd[i] != (u8)s[i]) return 0;
        i++;
    }
    return i == len;
}

static u32 tscli_pfx(const u8 *cmd, u32 len, const char *s) {
    u32 i = 0;
    while (s[i]) {
        if (i >= len || cmd[i] != (u8)s[i]) return 0;
        i++;
    }
    return i;
}

static u32 tscli_puts(u8 *resp, u32 cap, u32 pos, const char *s) {
    while (*s && pos < cap) {
        resp[pos++] = (u8)*s++;
    }
    return pos;
}

u32 mc_timeserve_cli(const NodeState *node, const u8 *cmd, u32 cmd_len,
                     u8 *resp, u32 resp_cap) {
    (void)node;
    if (tscli_eq(cmd, cmd_len, "time beacon")) {
        return tscli_puts(resp, resp_cap, 0, "Error: Wi-Fi required");
    }
    if (tscli_eq(cmd, cmd_len, "get time.serve")) {
        return tscli_puts(resp, resp_cap, 0, "> off (no Wi-Fi)");
    }
    u32 pfx = tscli_pfx(cmd, cmd_len, "set time.serve ");
    if (pfx) {
        const u8 *arg = cmd + pfx;
        u32 alen = cmd_len - pfx;
        if (alen >= 1 && (arg[0] == '0' || (alen == 3 && arg[0] == 'o' && arg[1] == 'f' && arg[2] == 'f'))) {
            return tscli_puts(resp, resp_cap, 0, "OK - time gateway off");
        }
        return tscli_puts(resp, resp_cap, 0, "Error: Wi-Fi required");
    }
    if (tscli_eq(cmd, cmd_len, "get time.beacon")) {
        return tscli_puts(resp, resp_cap, 0, "> 0 (no Wi-Fi)");
    }
    if (tscli_pfx(cmd, cmd_len, "set time.beacon ")) {
        return tscli_puts(resp, resp_cap, 0, "Error: Wi-Fi required");
    }
    if (tscli_eq(cmd, cmd_len, "get time.server")) {
        return tscli_puts(resp, resp_cap, 0, "> none (no Wi-Fi)");
    }
    if (tscli_pfx(cmd, cmd_len, "set time.server ")) {
        return tscli_puts(resp, resp_cap, 0, "Error: Wi-Fi required");
    }
    return 0;
}

#endif /* MC_HAS_WIFI */
