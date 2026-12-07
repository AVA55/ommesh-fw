/* ============================================================================
 * MeshCore Core — Repeater Text CLI Parser & Command Handler
 * ============================================================================ */
#include "mc_core.h"

extern u32  mc_wifi_rt_cli(const u8 *cmd, u32 cmd_len, u32 uptime_ms, u8 *resp, u32 cap) __attribute__((weak));
extern u32  mc_mcrs_format_cli(NodeState *node, u8 *out, u32 cap) __attribute__((weak));
extern u32  mc_timeserve_cli(NodeState *node, const u8 *cmd, u32 cmd_len, u8 *resp, u32 cap) __attribute__((weak));
extern void mc_timesync_note_set(NodeState *node, u32 clock_state) __attribute__((weak));
extern u32  mc_timesync_build_req(NodeState *node, Packet *pkt) __attribute__((weak));
extern u32  mc_timesync_get_mode(void) __attribute__((weak));
extern void mc_timesync_set_mode(u32 mode) __attribute__((weak));
extern u32  mc_timesync_get_clock_state(void) __attribute__((weak));
extern u32  hal_sensors_format_scan(u8 *out, u32 cap) __attribute__((weak));
extern u32  hal_sensors_format_readings(NodeState *node, u8 *out, u32 cap) __attribute__((weak));

u8            g_rptr_owner_info[128];
u32           g_rptr_seen_size;
u32           g_rptr_flood_ttl;
u32           g_rptr_af;
u32           g_rptr_af_set;
u32           g_rptr_cli_sender_ts;
Packet        g_rptr_ts_tx_pkt;
u32           g_rptr_ts_tx_ready;
u32           g_rptr_admin_cnt;
AdminAclEntry g_rptr_admin_acl[16];
u8            g_rptr_screen_mode;
u8            g_rptr_screen_dirty;
u8            g_rptr_hash_dirty;

static bool parse_i32_prefix(const u8 *s, u32 len, i32 *out) {
    while (len > 0u && *s == ' ') {
        s++;
        len--;
    }
    if (len == 0u) return false;
    bool neg = false;
    if (*s == '-') {
        neg = true;
        s++;
        len--;
    } else if (*s == '+') {
        s++;
        len--;
    }
    u32 acc = 0u;
    u32 digits = 0u;
    while (len > 0u) {
        u8 c = *s++;
        len--;
        if (c < '0' || c > '9') break;
        acc = acc * 10u + (u32)(c - '0');
        digits++;
    }
    if (digits == 0u) return false;
    *out = neg ? -(i32)acc : (i32)acc;
    return true;
}

static void put_freq_mhz(u8 *out, u32 cap, u32 *pos, u32 freq_hz) {
    u32 rem_hz = 0u;
    u32 mhz = mc_udivmod32(freq_hz, 1000000u, &rem_hz);
    mc_buf_put_u32(out, cap, pos, mhz);
    mc_buf_putc(out, cap, pos, '.');
    mc_buf_put_3dig(out, cap, pos, mc_udiv32(rem_hz, 1000u));
}

static u32 repeater_cli_inner(NodeState *node, const u8 *cmd, u32 cmd_len, u8 *resp, u32 cap) {
    while (cmd_len > 0u && cmd[0] == ' ') {
        cmd++;
        cmd_len--;
    }
    while (cmd_len > 0u) {
        u8 c = cmd[cmd_len - 1u];
        if (c == '\r' || c == '\n' || c == ' ') {
            cmd_len--;
        } else {
            break;
        }
    }
    if (cmd_len == 0u) {
        return 0u;
    }

    /* 0. Optional Wi-Fi runtime CLI */
    if (mc_wifi_rt_cli) {
        u32 r = mc_wifi_rt_cli(cmd, cmd_len, node->uptime_ms, resp, cap);
        if (r != 0u) return r;
    }

    u32 pos = 0u;
    u32 pfx;

    /* 1. ver */
    if (mc_str_eq(cmd, cmd_len, "ver")) {
        mc_buf_puts(resp, cap, &pos, "ommesh-fw 1-rs");
        return pos;
    }

    /* 2-3. get/set name */
    if (mc_str_eq(cmd, cmd_len, "get name")) {
        mc_buf_puts(resp, cap, &pos, "> ");
        mc_buf_puts(resp, cap, &pos, (const char *)node->node_name);
        return pos;
    }
    if ((pfx = mc_str_starts(cmd, cmd_len, "set name ")) != 0u) {
        u32 n = cmd_len - pfx;
        if (n > 31u) n = 31u;
        memcpy(node->node_name, cmd + pfx, n);
        node->node_name[n] = 0u;
        mc_buf_puts(resp, cap, &pos, "OK");
        return pos;
    }

    /* 4. get radio */
    if (mc_str_eq(cmd, cmd_len, "get radio")) {
        mc_buf_puts(resp, cap, &pos, "> ");
        put_freq_mhz(resp, cap, &pos, node->radio.freq_hz);
        mc_buf_putc(resp, cap, &pos, ',');
        u32 bw_rem = 0u;
        u32 bw_khz = mc_udivmod32(node->radio.bw_hz, 1000u, &bw_rem);
        mc_buf_put_u32(resp, cap, &pos, bw_khz);
        mc_buf_putc(resp, cap, &pos, '.');
        mc_buf_put_u32(resp, cap, &pos, mc_udiv32(bw_rem, 100u));
        mc_buf_putc(resp, cap, &pos, ',');
        mc_buf_put_u32(resp, cap, &pos, node->radio.sf);
        mc_buf_putc(resp, cap, &pos, ',');
        mc_buf_put_u32(resp, cap, &pos, node->radio.cr);
        return pos;
    }

    /* 5. set/get tx */
    if ((pfx = mc_str_starts(cmd, cmd_len, "set tx ")) != 0u) {
        i32 tx = 0;
        if (!parse_i32_prefix(cmd + pfx, cmd_len - pfx, &tx) || tx < -9 || tx > 22) {
            mc_buf_puts(resp, cap, &pos, "Error: out of range");
            return pos;
        }
        node->radio.tx_power = (i8)tx;
        mc_buf_puts(resp, cap, &pos, "OK");
        return pos;
    }
    if (mc_str_eq(cmd, cmd_len, "get tx")) {
        mc_buf_puts(resp, cap, &pos, "> ");
        mc_buf_put_i32(resp, cap, &pos, (i32)node->radio.tx_power);
        return pos;
    }

    /* 6. get freq */
    if (mc_str_eq(cmd, cmd_len, "get freq")) {
        mc_buf_puts(resp, cap, &pos, "> ");
        put_freq_mhz(resp, cap, &pos, node->radio.freq_hz);
        return pos;
    }

    /* 7. clock sync / clock */
    if (mc_str_starts(cmd, cmd_len, "clock sync") != 0u) {
        if (g_rptr_cli_sender_ts <= node->rtc_sec) {
            mc_buf_puts(resp, cap, &pos, "ERR: clock cannot go backwards");
            return pos;
        }
        node->rtc_sec = g_rptr_cli_sender_ts + 1u;
        node->flags  |= 0x0800u; /* persist clock to flash */
        if (mc_timesync_note_set) {
            mc_timesync_note_set(node, TIME_CLOCK_APPROX);
        }
        mc_buf_puts(resp, cap, &pos, "OK - clock set: ");
        mc_buf_put_u32(resp, cap, &pos, node->rtc_sec);
        return pos;
    }
    if (mc_str_eq(cmd, cmd_len, "clock")) {
        mc_buf_put_u32(resp, cap, &pos, node->rtc_sec);
        return pos;
    }

    /* 8. stats */
    if (mc_str_eq(cmd, cmd_len, "stats")) {
        mc_buf_puts(resp, cap, &pos, "rx=");
        mc_buf_put_u32(resp, cap, &pos, node->rx_count);
        mc_buf_puts(resp, cap, &pos, " tx=");
        mc_buf_put_u32(resp, cap, &pos, node->tx_count);
        mc_buf_puts(resp, cap, &pos, " fwd=");
        mc_buf_put_u32(resp, cap, &pos, node->fwd_count);
        mc_buf_puts(resp, cap, &pos, " dup=");
        mc_buf_put_u32(resp, cap, &pos, node->dup_drop_count);
        mc_buf_puts(resp, cap, &pos, " err=");
        mc_buf_put_u32(resp, cap, &pos, node->err_count);
        return pos;
    }

    /* 9. neighbors */
    if (mc_str_eq(cmd, cmd_len, "neighbors")) {
        u32 cnt = node->neighbor_count;
        if (cnt == 0u) {
            mc_buf_puts(resp, cap, &pos, "none");
            return pos;
        }
        if (cnt > NEIGHBOR_MAX) cnt = NEIGHBOR_MAX;
        for (u32 i = 0u; i < cnt; i++) {
            if (i > 0u) mc_buf_putc(resp, cap, &pos, '\n');
            mc_buf_put_hex(resp, cap, &pos, node->neighbors[i].pub_key, 4u);
            mc_buf_putc(resp, cap, &pos, ':');
            mc_buf_put_i32(resp, cap, &pos, (i32)node->neighbors[i].snr);
        }
        return pos;
    }

    /* 10. advert */
    if (mc_str_eq(cmd, cmd_len, "advert")) {
        node->flags |= 0x0100u;
        mc_buf_puts(resp, cap, &pos, "OK - Advert sent");
        return pos;
    }

    /* 11. get prv.key / get public.key */
    if (mc_str_eq(cmd, cmd_len, "get prv.key")) {
        mc_buf_puts(resp, cap, &pos, "> ");
        mc_buf_put_hex(resp, cap, &pos, node->prv_key, MC_PRV_KEY_SIZE);
        return pos;
    }
    if (mc_str_eq(cmd, cmd_len, "get public.key")) {
        mc_buf_puts(resp, cap, &pos, "> ");
        mc_buf_put_hex(resp, cap, &pos, node->pub_key, MC_PUB_KEY_SIZE);
        return pos;
    }

    /* 12. reboot / clkreboot */
    if (mc_str_eq(cmd, cmd_len, "reboot")) {
        node->flags |= 0x0200u;
        mc_buf_puts(resp, cap, &pos, "OK - rebooting");
        return pos;
    }
    if (mc_str_eq(cmd, cmd_len, "clkreboot")) {
        node->rtc_sec = 1715806200u;
        if (mc_timesync_note_set) {
            mc_timesync_note_set(node, TIME_CLOCK_UNKNOWN);
        }
        node->flags |= 0x0A00u;
        mc_buf_puts(resp, cap, &pos, "OK - rebooting");
        return pos;
    }

    /* 13. mcrs */
    if (mc_str_eq(cmd, cmd_len, "mcrs")) {
        if (mc_mcrs_format_cli) {
            u32 n = mc_mcrs_format_cli(node, resp, cap);
            if (n != 0u) return n;
        }
        return mc_cli_format_mcrs(node, resp, cap);
    }

    /* 14. fw */
    if (mc_str_eq(cmd, cmd_len, "fw")) {
        mc_buf_puts(resp, cap, &pos, "> ommesh-fw 1 (no pending update)");
        return pos;
    }

    /* 15-16. get/set guest.password */
    if (mc_str_eq(cmd, cmd_len, "get guest.password")) {
        mc_buf_puts(resp, cap, &pos, "> ");
        mc_buf_puts(resp, cap, &pos, (const char *)node->guest_pass);
        return pos;
    }
    if (mc_str_eq(cmd, cmd_len, "set guest.password")) {
        node->guest_pass[0] = 0u;
        mc_buf_puts(resp, cap, &pos, "OK");
        return pos;
    }
    if ((pfx = mc_str_starts(cmd, cmd_len, "set guest.password ")) != 0u) {
        const u8 *pw = cmd + pfx;
        u32 n = cmd_len - pfx;
        if (n > 15u) n = 15u;
        if (mc_v119_pw_conflict(node, pw, n, 1u)) {
            mc_buf_puts(resp, cap, &pos, "Error, must differ from admin and ro passwords");
            return pos;
        }
        memcpy(node->guest_pass, pw, n);
        node->guest_pass[n] = 0u;
        mc_buf_puts(resp, cap, &pos, "OK");
        return pos;
    }

    /* 17-18. get/set owner.info */
    if (mc_str_eq(cmd, cmd_len, "get owner.info")) {
        mc_buf_puts(resp, cap, &pos, "> ");
        mc_buf_puts(resp, cap, &pos, (const char *)g_rptr_owner_info);
        return pos;
    }
    if (mc_str_eq(cmd, cmd_len, "set owner.info")) {
        g_rptr_owner_info[0] = 0u;
        mc_buf_puts(resp, cap, &pos, "OK");
        return pos;
    }
    if ((pfx = mc_str_starts(cmd, cmd_len, "set owner.info ")) != 0u) {
        u32 n = cmd_len - pfx;
        if (n > 120u) n = 120u;
        memcpy(g_rptr_owner_info, cmd + pfx, n);
        g_rptr_owner_info[n] = 0u;
        mc_buf_puts(resp, cap, &pos, "OK");
        return pos;
    }

    /* 19-20. get/set seen.size */
    if (mc_str_eq(cmd, cmd_len, "get seen.size")) {
        mc_buf_puts(resp, cap, &pos, "> ");
        u32 ss = g_rptr_seen_size ? g_rptr_seen_size : (node->seen_size ? node->seen_size : RPTR_SEEN_MIN);
        mc_buf_put_u32(resp, cap, &pos, ss);
        return pos;
    }
    if ((pfx = mc_str_starts(cmd, cmd_len, "set seen.size ")) != 0u) {
        i32 ss = 0;
        if (!parse_i32_prefix(cmd + pfx, cmd_len - pfx, &ss) || ss < RPTR_SEEN_MIN || ss > RPTR_SEEN_MAX) {
            mc_buf_puts(resp, cap, &pos, "Error: range is 160-512");
            return pos;
        }
        g_rptr_seen_size = (u32)ss;
        node->seen_size  = (u16)ss;
        mc_buf_puts(resp, cap, &pos, "OK - seen table size ");
        mc_buf_put_u32(resp, cap, &pos, (u32)ss);
        return pos;
    }

    /* 21-22. get/set flood.ttl */
    if (mc_str_eq(cmd, cmd_len, "get flood.ttl")) {
        mc_buf_puts(resp, cap, &pos, "> ");
        mc_buf_put_u32(resp, cap, &pos, g_rptr_flood_ttl);
        return pos;
    }
    if ((pfx = mc_str_starts(cmd, cmd_len, "set flood.ttl ")) != 0u) {
        const u8 *a = cmd + pfx;
        u32 alen = cmd_len - pfx;
        if (mc_str_eq(a, alen, "off")) {
            g_rptr_flood_ttl = 0u;
            node->flood_ttl  = 0u;
            mc_buf_puts(resp, cap, &pos, "OK - flood ttl off");
            return pos;
        }
        i32 ttl = 0;
        if (!parse_i32_prefix(a, alen, &ttl)) {
            mc_buf_puts(resp, cap, &pos, "Error: 0 (off) or 5-60 seconds");
            return pos;
        }
        if (ttl == 0) {
            g_rptr_flood_ttl = 0u;
            node->flood_ttl  = 0u;
            mc_buf_puts(resp, cap, &pos, "OK - flood ttl off");
            return pos;
        }
        if (ttl < 5 || ttl > 60) {
            mc_buf_puts(resp, cap, &pos, "Error: 0 (off) or 5-60 seconds");
            return pos;
        }
        g_rptr_flood_ttl = (u32)ttl;
        node->flood_ttl  = (u8)ttl;
        mc_buf_puts(resp, cap, &pos, "OK - flood ttl ");
        mc_buf_put_u32(resp, cap, &pos, (u32)ttl);
        mc_buf_putc(resp, cap, &pos, 's');
        return pos;
    }

    /* 22b. get/set path.hash.mode */
    if (mc_str_eq(cmd, cmd_len, "get path.hash.mode")) {
        mc_buf_puts(resp, cap, &pos, "> ");
        mc_buf_put_u32(resp, cap, &pos, (node->flags >> NODE_FLAG_HASH_MODE_SHIFT) & 3u);
        return pos;
    }
    if ((pfx = mc_str_starts(cmd, cmd_len, "set path.hash.mode ")) != 0u) {
        i32 hm = 0;
        if (!parse_i32_prefix(cmd + pfx, cmd_len - pfx, &hm) || hm < 0 || hm > 2) {
            mc_buf_puts(resp, cap, &pos, "Error, must be 0,1, or 2");
            return pos;
        }
        node->flags = (u16)((node->flags & ~NODE_FLAG_HASH_MODE_MASK) |
                            ((u32)hm << NODE_FLAG_HASH_MODE_SHIFT));
        g_rptr_hash_dirty = 1u;
        mc_buf_puts(resp, cap, &pos, "OK");
        return pos;
    }

    /* 23. get/set dutycycle */
    if (mc_str_eq(cmd, cmd_len, "get dutycycle")) {
        mc_buf_puts(resp, cap, &pos, "> ");
        u32 af = g_rptr_af_set ? g_rptr_af : 1u;
        mc_buf_put_u32(resp, cap, &pos, mc_udiv32(100u, af + 1u));
        mc_buf_putc(resp, cap, &pos, '%');
        return pos;
    }
    if ((pfx = mc_str_starts(cmd, cmd_len, "set dutycycle ")) != 0u) {
        i32 dc = 0;
        if (!parse_i32_prefix(cmd + pfx, cmd_len - pfx, &dc) || dc < 1 || dc > 100) {
            mc_buf_puts(resp, cap, &pos, "ERROR: dutycycle must be 1-100");
            return pos;
        }
        g_rptr_af     = mc_udiv32(100u, (u32)dc) - 1u;
        g_rptr_af_set = 1u;
        mc_buf_puts(resp, cap, &pos, "OK");
        return pos;
    }

    /* 24. TimeSync / TimeServe CLI */
    if (mc_str_eq(cmd, cmd_len, "time sync")) {
        if (mc_timesync_build_req && mc_timesync_build_req(node, &g_rptr_ts_tx_pkt)) {
            g_rptr_ts_tx_ready = 1u;
            mc_buf_puts(resp, cap, &pos, "OK - asking gateway");
        } else {
            mc_buf_puts(resp, cap, &pos, "Error: no gateway heard yet");
        }
        return pos;
    }
    if (mc_timeserve_cli) {
        u32 r = mc_timeserve_cli(node, cmd, cmd_len, resp, cap);
        if (r != 0u) return r;
    }
    if ((pfx = mc_str_starts(cmd, cmd_len, "time ")) != 0u) {
        i32 secs_i = 0;
        if (!parse_i32_prefix(cmd + pfx, cmd_len - pfx, &secs_i)) {
            mc_buf_puts(resp, cap, &pos, "(ERR: clock cannot go backwards)");
            return pos;
        }
        u32 secs = (u32)secs_i;
        if (secs <= node->rtc_sec && !(g_rptr_cli_sender_ts == 0u && secs > 1715806200u)) {
            mc_buf_puts(resp, cap, &pos, "(ERR: clock cannot go backwards)");
            return pos;
        }
        node->rtc_sec = secs;
        node->flags  |= 0x0800u;
        if (mc_timesync_note_set) {
            mc_timesync_note_set(node, TIME_CLOCK_APPROX);
        }
        mc_buf_puts(resp, cap, &pos, "OK - clock set: ");
        mc_buf_put_u32(resp, cap, &pos, secs);
        return pos;
    }
    if (mc_str_eq(cmd, cmd_len, "get time.sync")) {
        mc_buf_puts(resp, cap, &pos, "> ");
        u32 m = mc_timesync_get_mode ? mc_timesync_get_mode() : TIME_MODE_LISTEN;
        mc_buf_puts(resp, cap, &pos,
                    (m == TIME_MODE_OFF)  ? "off"
                  : (m == TIME_MODE_AUTO) ? "auto"
                                          : "listen");
        return pos;
    }
    if ((pfx = mc_str_starts(cmd, cmd_len, "set time.sync ")) != 0u) {
        const u8 *a = cmd + pfx;
        u32 alen = cmd_len - pfx;
        u32 m = TIME_MODE_LISTEN;
        if (alen > 0u) {
            if (a[0] == '0' || (alen >= 3u && a[0] == 'o' && a[1] == 'f')) m = TIME_MODE_OFF;
            else if (a[0] == '2' || a[0] == 'a') m = TIME_MODE_AUTO;
        }
        if (mc_timesync_set_mode) mc_timesync_set_mode(m);
        mc_buf_puts(resp, cap, &pos, "OK");
        return pos;
    }
    if (mc_str_eq(cmd, cmd_len, "get time.status")) {
        mc_buf_puts(resp, cap, &pos, "> ");
        u32 st = mc_timesync_get_clock_state ? mc_timesync_get_clock_state() : TIME_CLOCK_UNKNOWN;
        mc_buf_puts(resp, cap, &pos,
                    (st == TIME_CLOCK_TRUSTED) ? "trusted "
                  : (st == TIME_CLOCK_APPROX)  ? "approximate "
                                               : "unknown ");
        mc_buf_put_u32(resp, cap, &pos, node->rtc_sec);
        return pos;
    }

    /* get/set screen */
    if (mc_str_eq(cmd, cmd_len, "get screen")) {
        mc_buf_puts(resp, cap, &pos, "> ");
        mc_buf_puts(resp, cap, &pos,
                    (g_rptr_screen_mode == 1u) ? "manual"
                  : (g_rptr_screen_mode == 2u) ? "off"
                                               : "auto");
        return pos;
    }
    if ((pfx = mc_str_starts(cmd, cmd_len, "set screen ")) != 0u) {
        const u8 *a = cmd + pfx;
        u32 alen = cmd_len - pfx;
        if (alen > 0u) {
            i32 mode = -1;
            if (a[0] == 'a' || a[0] == '1') mode = 0;
            else if (a[0] == 'm')           mode = 1;
            else if (a[0] == '0')           mode = 2;
            else if (a[0] == 'o' && alen >= 2u) {
                if (a[1] == 'n')      mode = 0;
                else if (a[1] == 'f') mode = 2;
            }
            if (mode >= 0) {
                g_rptr_screen_mode  = (u8)mode;
                g_rptr_screen_dirty = 1u;
                mc_buf_puts(resp, cap, &pos, "OK");
                return pos;
            }
        }
    }

    /* 25. sensor scan */
    if (mc_str_eq(cmd, cmd_len, "sensor scan")) {
        mc_buf_puts(resp, cap, &pos, "> ");
        if (hal_sensors_format_scan) {
            u32 n = hal_sensors_format_scan(resp + pos, cap - pos);
            if (n != 0u) return pos + n;
        }
        mc_buf_puts(resp, cap, &pos, "no i2c sensors");
        return pos;
    }

    /* 26. sensors / sensor list / telemetry */
    if (mc_str_eq(cmd, cmd_len, "sensors") ||
        mc_str_eq(cmd, cmd_len, "sensor list") ||
        mc_str_eq(cmd, cmd_len, "telemetry")) {
        mc_buf_puts(resp, cap, &pos, "> ");
        if (hal_sensors_format_readings) {
            u32 n = hal_sensors_format_readings(node, resp + pos, cap - pos);
            if (n != 0u) return pos + n;
        }
        mc_buf_puts(resp, cap, &pos, "batt=");
        mc_buf_put_u32(resp, cap, &pos, node->batt_mv);
        mc_buf_puts(resp, cap, &pos, "mV");
        return pos;
    }

    /* Fallback to v1.19 + extended CLI */
    u32 r = mc_v119_cli_ext(node, cmd, cmd_len, resp, cap);
    if (r != 0u) return r;

    mc_buf_puts(resp, cap, &pos, "Unknown command");
    return pos;
}

u32 mc_repeater_cli(NodeState *node, const u8 *cmd, u32 cmd_len, u8 *resp, u32 resp_cap) {
    while (cmd_len > 0u && cmd[0] == ' ') {
        cmd++;
        cmd_len--;
    }
    if (cmd_len >= 5u && cmd[2] == '|' && resp_cap >= 3u) {
        resp[0] = cmd[0];
        resp[1] = cmd[1];
        resp[2] = '|';
        u32 n = repeater_cli_inner(node, cmd + 3u, cmd_len - 3u, resp + 3u, resp_cap - 3u);
        return n ? (n + 3u) : 0u;
    }
    return repeater_cli_inner(node, cmd, cmd_len, resp, resp_cap);
}
