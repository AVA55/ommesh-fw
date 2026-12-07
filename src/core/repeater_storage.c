/* ============================================================================
 * MeshCore Core — Repeater MCRS Flash Blob Loader & OTA Policy
 * ============================================================================ */
#include "mc_core.h"

/* Optional cross-module symbols (weak so minimal QEMU suites link cleanly) */
extern i32  mc_storage_load_pair_safe(const FlashOps *fl, u32 a0, u32 a1, u8 *buf, u32 cap) __attribute__((weak));
extern u32  mc_storage_save_pair_safe(const FlashOps *fl, u32 a0, u32 a1, const u8 *buf, u32 len) __attribute__((weak));
extern void mc_repeater_acl_upsert(const u8 *pub32, u8 perm, u32 ts) __attribute__((weak));
extern void mc_timesync_set_mode(u32 mode) __attribute__((weak));
extern void mc_timesync_set_key(const u8 *key32) __attribute__((weak));
extern void mc_timeserve_set_enabled(NodeState *node, u32 en) __attribute__((weak));
extern void mc_timeserve_set_beacons(u32 en) __attribute__((weak));
extern void mc_timeserve_set_server(const u8 *host, u32 len) __attribute__((weak));

extern u8  g_rptr_owner_info[] __attribute__((weak));
extern u32 g_rptr_seen_size    __attribute__((weak));
extern u32 g_rptr_flood_ttl    __attribute__((weak));
extern u32 g_rptr_af           __attribute__((weak));
extern u32 g_rptr_af_set       __attribute__((weak));
extern u8  g_rptr_screen_mode  __attribute__((weak));
extern u8  g_rptr_screen_dirty __attribute__((weak));

OtaPolicy g_rptr_ota_policy;
u8  g_rptr_ota_roots[128];
u8  g_rptr_ota_owners[128];
u8  g_rptr_wifi_ssid[36];
u8  g_rptr_wifi_pwd[68];
u32 g_rptr_wifi_en;
u8  g_rptr_mqtt_iata[16];
u32 g_rptr_mqtt_brokers;

static const u8 *match_pfx(const u8 *line, const char *pfx) {
    while (*pfx) {
        if (*line != (u8)*pfx) {
            return NULL;
        }
        line++;
        pfx++;
    }
    return line;
}

static void copy_cstr(const u8 *src, u8 *dst, u32 max_chars) {
    u32 i = 0u;
    while (i < max_chars && src[i] != 0u) {
        dst[i] = src[i];
        i++;
    }
    dst[i] = 0u;
}

static u32 parse_scaled(const u8 *s, u32 scale) {
    u32 val = 0u;
    while (*s >= '0' && *s <= '9') {
        val = val * 10u + (u32)(*s - '0');
        s++;
    }
    val *= scale;
    if (*s == '.') {
        s++;
        for (;;) {
            scale = mc_udiv32(scale, 10u);
            if (scale == 0u) break;
            u8 c = *s++;
            if (c < '0' || c > '9') break;
            val += (u32)(c - '0') * scale;
        }
    }
    return val;
}

static i32 parse_i32(const u8 *s) {
    bool neg = false;
    if (*s == '-') {
        neg = true;
        s++;
    }
    u32 val = 0u;
    while (*s >= '0' && *s <= '9') {
        val = val * 10u + (u32)(*s - '0');
        s++;
    }
    return neg ? -(i32)val : (i32)val;
}

static i32 hex_nib(u8 c) {
    if (c >= '0' && c <= '9') return (i32)(c - '0');
    c |= 0x20u;
    if (c >= 'a' && c <= 'f') return (i32)(c - 'a' + 10u);
    return -1;
}

static u32 parse_fps(const u8 *s, u8 *dst_4x32) {
    u32 cnt = 0u;
    while (cnt < 4u) {
        u8 *out = dst_4x32 + cnt * 32u;
        for (u32 i = 0u; i < 32u; i++) {
            i32 hi = hex_nib(s[0]);
            if (hi < 0) return cnt;
            i32 lo = hex_nib(s[1]);
            if (lo < 0) return cnt;
            out[i] = (u8)((hi << 4) | lo);
            s += 2;
        }
        cnt++;
        if (*s != ',') break;
        s++;
    }
    return cnt;
}

u32 mc_repeater_load_mcrs_flash(NodeState *node, const FlashOps *fl, u32 data_base, u8 *scratch_4k) {
    u32 got_id = 0u;

    memset(&g_rptr_ota_policy, 0, sizeof(g_rptr_ota_policy));
    g_rptr_ota_policy.roots   = g_rptr_ota_roots;
    g_rptr_ota_policy.owners  = g_rptr_ota_owners;
#if defined(ARCH_RV32)
    g_rptr_ota_policy.board_id = MCRS_BOARD_XIAO_C6;
#else
    g_rptr_ota_policy.board_id = 0u;
#endif
    g_rptr_ota_policy.role_id = MCRS_ROLE_REPEATER;

    if (!mc_storage_load_pair_safe) {
        return 0u;
    }

    /* 1. Blob::Identity (+0x0000 / +0x1000): prv[64] || pub[32] */
    if (mc_storage_load_pair_safe(fl, data_base, data_base + 0x1000u, scratch_4k, 128u) == 96) {
        memcpy(node->prv_key, &scratch_4k[0], 64u);
        memcpy(node->pub_key, &scratch_4k[64], 32u);
        got_id = 1u;
    }

    /* 2. Blob::Clock (+0x6000 / +0x7000) + 8-byte journal scan */
    i32 clk_len = mc_storage_load_pair_safe(fl, data_base + 0x6000u, data_base + 0x7000u, scratch_4k, 32u);
    if (clk_len >= 4) {
        u32 best_ts = mc_rd_le32(scratch_4k);
        if (clk_len == 8) {
            u32 active_pg = data_base + 0x6000u;
            u32 seq0 = 0u;
            fl->read(fl->ctx, data_base + 0x6000u, scratch_4k, 24u);
            if (mc_rd_le32(&scratch_4k[0]) == 0x5352434Du) {
                seq0 = mc_rd_le32(&scratch_4k[4]);
            }
            fl->read(fl->ctx, data_base + 0x7000u, scratch_4k, 24u);
            if (mc_rd_le32(&scratch_4k[0]) == 0x5352434Du) {
                u32 seq1 = mc_rd_le32(&scratch_4k[4]);
                if (seq0 == 0u || (i32)(seq1 - seq0) > 0) {
                    active_pg = data_base + 0x7000u;
                }
            }
            if (fl->read(fl->ctx, active_pg, scratch_4k, 4096u) == 0) {
                for (u32 off = 24u; off < 4096u; off += 8u) {
                    u32 ts  = mc_rd_le32(&scratch_4k[off]);
                    u32 inv = mc_rd_le32(&scratch_4k[off + 4u]);
                    if (ts == 0xFFFFFFFFu && inv == 0xFFFFFFFFu) {
                        break;
                    }
                    if (inv == ~ts) {
                        best_ts = ts;
                    }
                }
            }
        }
        best_ts += 1u;
        if (best_ts > node->rtc_sec) {
            node->rtc_sec = best_ts;
        }
    }

    /* 3. Blob::Prefs (+0x2000 / +0x3000) */
    g_rptr_wifi_en      = 1u;
    g_rptr_mqtt_brokers = 0x08u;

    i32 prefs_len = mc_storage_load_pair_safe(fl, data_base + 0x2000u, data_base + 0x3000u, scratch_4k, 3072u);
    if (prefs_len > 0) {
        scratch_4k[prefs_len] = 0u;
        u8 *cur = scratch_4k;
        while (*cur) {
            if (*cur == '\r' || *cur == '\n') {
                cur++;
                continue;
            }
            u8 *end = cur;
            while (*end && *end != '\r' && *end != '\n') {
                end++;
            }
            u8 *next = end;
            if (*end) {
                *end = 0u;
                next = end + 1;
            }

            const u8 *v;
            if ((v = match_pfx(cur, "name=")) != NULL) {
                if (*v) copy_cstr(v, node->node_name, 31u);
            } else if ((v = match_pfx(cur, "password=")) != NULL) {
                if (*v) copy_cstr(v, node->admin_pass, 15u);
            } else if ((v = match_pfx(cur, "guest_password=")) != NULL) {
                copy_cstr(v, node->guest_pass, 15u);
            } else if ((v = match_pfx(cur, "owner_info=")) != NULL) {
                if (g_rptr_owner_info) {
#if defined(ARCH_RV32)
                    copy_cstr(v, g_rptr_owner_info, 63u);
#else
                    copy_cstr(v, g_rptr_owner_info, 120u);
#endif
                }
            } else if ((v = match_pfx(cur, "freq=")) != NULL) {
                u32 f = parse_scaled(v, 1000000u);
                if (f >= 150000000u && f <= 2500000000u) node->radio.freq_hz = f;
            } else if ((v = match_pfx(cur, "bw=")) != NULL) {
                u32 bw = parse_scaled(v, 1000u);
                if (bw >= 7000u && bw <= 500000u) node->radio.bw_hz = bw;
            } else if ((v = match_pfx(cur, "sf=")) != NULL) {
                u32 sf = parse_scaled(v, 1u);
                if (sf >= 5u && sf <= 12u) {
                    node->radio.sf = (u8)sf;
                    node->radio.preamble_len = (sf <= 8u) ? 32u : 16u;
                }
            } else if ((v = match_pfx(cur, "cr=")) != NULL) {
                u32 cr = parse_scaled(v, 1u);
                if (cr >= 5u && cr <= 8u) node->radio.cr = (u8)cr;
            } else if ((v = match_pfx(cur, "tx=")) != NULL) {
                i32 tx = parse_i32(v);
                if (tx >= -9 && tx <= 22) node->radio.tx_power = (i8)tx;
            } else if ((v = match_pfx(cur, "rxgain=")) != NULL) {
                u32 rg = parse_scaled(v, 1u);
                if (rg) node->radio.flags |= 1u;
                else    node->radio.flags &= (u8)~1u;
            } else if ((v = match_pfx(cur, "disable_fwd=")) != NULL) {
                u32 df = parse_scaled(v, 1u);
                if (!df) node->flags |= 1u;
                else     node->flags &= (u16)~1u;
            } else if ((v = match_pfx(cur, "af=")) != NULL) {
                u32 af = parse_scaled(v, 1u);
                if (af <= 99u && &g_rptr_af && &g_rptr_af_set) {
                    g_rptr_af     = af;
                    g_rptr_af_set = 1u;
                }
            } else if ((v = match_pfx(cur, "seen_size=")) != NULL) {
                u32 ss = parse_scaled(v, 1u);
                if (ss >= RPTR_SEEN_MIN && ss <= RPTR_SEEN_MAX) {
                    node->seen_size = (u16)ss;
                    if (&g_rptr_seen_size) g_rptr_seen_size = ss;
                }
            } else if ((v = match_pfx(cur, "flood_ttl=")) != NULL) {
                u32 ft = parse_scaled(v, 1u);
                if (ft <= 60u) {
                    node->flood_ttl = (u8)ft;
                    if (&g_rptr_flood_ttl) g_rptr_flood_ttl = ft;
                }
            } else if ((v = match_pfx(cur, "ota_root=")) != NULL) {
                g_rptr_ota_policy.root_cnt = parse_fps(v, g_rptr_ota_roots);
            } else if ((v = match_pfx(cur, "ota_owner=")) != NULL) {
                g_rptr_ota_policy.owner_cnt = parse_fps(v, g_rptr_ota_owners);
            } else if ((v = match_pfx(cur, "wifi_ssid=")) != NULL) {
                copy_cstr(v, g_rptr_wifi_ssid, 32u);
            } else if ((v = match_pfx(cur, "wifi_pwd=")) != NULL) {
                copy_cstr(v, g_rptr_wifi_pwd, 64u);
            } else if ((v = match_pfx(cur, "wifi_enabled=")) != NULL) {
                g_rptr_wifi_en = parse_scaled(v, 1u);
            } else if ((v = match_pfx(cur, "mqtt_iata=")) != NULL) {
                copy_cstr(v, g_rptr_mqtt_iata, 15u);
            } else if ((v = match_pfx(cur, "mqtt_brokers=")) != NULL) {
                g_rptr_mqtt_brokers = parse_scaled(v, 1u);
            } else if ((v = match_pfx(cur, "time_sync=")) != NULL) {
                u32 m = parse_scaled(v, 1u);
                if (mc_timesync_set_mode) mc_timesync_set_mode(m);
            } else if ((v = match_pfx(cur, "time_key=")) != NULL) {
                u8 key[128];
                if (parse_fps(v, key) > 0u && mc_timesync_set_key) {
                    mc_timesync_set_key(key);
                }
            } else if ((v = match_pfx(cur, "time_serve=")) != NULL) {
                u32 en = parse_scaled(v, 1u);
                if (mc_timeserve_set_enabled) mc_timeserve_set_enabled(node, en);
            } else if ((v = match_pfx(cur, "time_beacons=")) != NULL) {
                u32 en = parse_scaled(v, 1u);
                if (mc_timeserve_set_beacons) mc_timeserve_set_beacons(en);
            } else if ((v = match_pfx(cur, "time_server=")) != NULL) {
                u32 len = 0u;
                while (len < 63u && v[len] != 0u) len++;
                if (len > 0u && mc_timeserve_set_server) mc_timeserve_set_server(v, len);
            } else if ((v = match_pfx(cur, "screen=")) != NULL) {
                u32 sm = parse_scaled(v, 1u);
                if (sm > 2u) sm = 0u;
                if (&g_rptr_screen_mode)  g_rptr_screen_mode  = (u8)sm;
                if (&g_rptr_screen_dirty) g_rptr_screen_dirty = 1u;
            } else if ((v = match_pfx(cur, "lat=")) != NULL) {
                bool neg = (*v == '-');
                if (neg) v++;
                u32 mag = parse_scaled(v, 1000000u);
                node->lat_udeg = neg ? -(i32)mag : (i32)mag;
            } else if ((v = match_pfx(cur, "lon=")) != NULL) {
                bool neg = (*v == '-');
                if (neg) v++;
                u32 mag = parse_scaled(v, 1000000u);
                node->lon_udeg = neg ? -(i32)mag : (i32)mag;
            } else if ((v = match_pfx(cur, "adc_mult=")) != NULL) {
                u32 am = parse_scaled(v, 1000u);
                if (am <= 10000u) node->adc_mult_x1000 = (u16)am;
            } else if ((v = match_pfx(cur, "advert_loc_policy=")) != NULL) {
                u32 ap = parse_scaled(v, 1u);
                if (ap <= 2u) node->advert_loc_policy = (u8)ap;
            } else if ((v = match_pfx(cur, "powersaving=")) != NULL) {
                u8 c0 = v[0] | 0x20u;
                if (v[0] == '1' || c0 == 't' || (c0 == 'o' && (v[1] | 0x20u) == 'n')) {
                    node->flags |= NODE_FLAG_POWERSAVING;
                } else if (v[0] == '0' || c0 == 'f' || (c0 == 'o' && (v[1] | 0x20u) == 'f')) {
                    node->flags &= (u16)~NODE_FLAG_POWERSAVING;
                }
            } else if ((v = match_pfx(cur, "hash_mode=")) != NULL) {
                u32 hm = parse_scaled(v, 1u);
                if (hm <= 2u) {
                    node->flags = (u16)((node->flags & ~NODE_FLAG_HASH_MODE_MASK) |
                                        (hm << NODE_FLAG_HASH_MODE_SHIFT));
                }
            }

            cur = next;
        }
    }

    /* 4. Blob::Acl (+0x4000 / +0x5000): 136B records -> neighbors & ACL */
    i32 acl_len = mc_storage_load_pair_safe(fl, data_base + 0x4000u, data_base + 0x5000u, scratch_4k, 3584u);
    if (acl_len >= 136) {
        u32 nbr_cnt = 0u;
        for (u32 off = 0u; off + 136u <= (u32)acl_len && nbr_cnt < NEIGHBOR_MAX; off += 136u) {
            const u8 *rec = &scratch_4k[off];
            u8 perm = rec[32];
            if (perm == 0u) continue;
            Neighbor *nb = &node->neighbors[nbr_cnt];
            memset(nb, 0, sizeof(*nb));
            memcpy(nb->pub_key, rec, 32u);
            nb->flags = perm;
            if (mc_repeater_acl_upsert) {
                mc_repeater_acl_upsert(nb->pub_key, perm, 0u);
            }
            nbr_cnt++;
        }
        node->neighbor_count = nbr_cnt;
    }

    return got_id;
}

u32 mc_repeater_save_powersaving(NodeState *node, const FlashOps *fl, u32 data_base, u8 *scratch_4k) {
    if (!node || !fl || !scratch_4k || !mc_storage_load_pair_safe || !mc_storage_save_pair_safe) {
        return 0u;
    }

    i32 in_len_i = mc_storage_load_pair_safe(fl, data_base + 0x2000u, data_base + 0x3000u, scratch_4k, 2000u);
    u32 in_len = (in_len_i > 0) ? (u32)in_len_i : 0u;
    if (in_len > 2000u) in_len = 2000u;

    u8 *out = scratch_4k + 2048u;
    u32 out_pos = 0u;
    u32 in_pos = 0u;

    while (in_pos < in_len) {
        u32 end = in_pos;
        while (end < in_len && scratch_4k[end] != '\n') {
            end++;
        }
        if (end < in_len) end++; /* include '\n' */

        u32 line_len = end - in_pos;
        const u8 *line = &scratch_4k[in_pos];
        bool drop = (mc_str_starts(line, line_len, "powersaving=") != 0u) ||
                    (mc_str_starts(line, line_len, "hash_mode=") != 0u);
        if (!drop) {
            for (u32 k = 0u; k < line_len && out_pos < 1980u; k++) {
                out[out_pos++] = line[k];
            }
        }
        in_pos = end;
    }

    if (out_pos > 0u && out[out_pos - 1u] != '\n') {
        out[out_pos++] = '\n';
    }

    mc_buf_puts(out, 2048u, &out_pos,
                (node->flags & NODE_FLAG_POWERSAVING) ? "powersaving=on\n" : "powersaving=off\n");
    mc_buf_puts(out, 2048u, &out_pos, "hash_mode=");
    u32 hm = (node->flags >> NODE_FLAG_HASH_MODE_SHIFT) & 3u;
    if (hm > 2u) hm = 0u;
    mc_buf_putc(out, 2048u, &out_pos, (u8)('0' + hm));
    mc_buf_putc(out, 2048u, &out_pos, '\n');

    return mc_storage_save_pair_safe(fl, data_base + 0x2000u, data_base + 0x3000u, out, out_pos);
}

u32 mc_repeater_save_clock(NodeState *node, const FlashOps *fl, u32 data_base) {
    if (!node || !fl || !mc_storage_save_pair_safe) {
        return 0u;
    }
    u32 rtc = node->rtc_sec;
    if (rtc < 1715806200u) {
        return 0u;
    }
    u8 buf[4];
    mc_wr_le32(buf, rtc);
    return mc_storage_save_pair_safe(fl, data_base + 0x6000u, data_base + 0x7000u, buf, 4u);
}
