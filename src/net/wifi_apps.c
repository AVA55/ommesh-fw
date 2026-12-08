/* ============================================================================
 * MeshCore Freestanding C — All 7 MeshCore Wi-Fi Applications
 * Replaces arch/{arm,rv32,xtensa}/net/wifi_apps.S.
 * ============================================================================ */
#include "mc_net.h"

static const char k_wa_hex[] = "0123456789abcdef";
static const char k_wa_ota_html[] =
    "HTTP/1.0 200 OK\r\nContent-Type: text/html\r\nConnection: close\r\n\r\n"
    "<h1>ommesh-fw OTA</h1><form method=POST action=/update>"
    "<input type=file name=f><button>Flash</button></form>\n";
static const char k_wa_http_403[] = "HTTP/1.0 403 Forbidden\r\nConnection: close\r\n\r\nBad code\n";
static const char k_wa_http_200[] = "HTTP/1.0 200 OK\r\nConnection: close\r\n\r\nOK\n";
static const u8   k_wa_bcast[6]   = { 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF };

static i32 wa_find(const u8 *hay, u32 hlen, const char *needle, u32 nlen) {
    if (hlen < nlen) return -1;
    u32 max_i = hlen - nlen;
    for (u32 i = 0; i <= max_i; i++) {
        u32 j = 0;
        while (j < nlen && hay[i + j] == (u8)needle[j]) j++;
        if (j == nlen) return (i32)i;
    }
    return -1;
}

static u32 wa_parse_u32(const u8 *p, u32 len) {
    u32 idx = 0, val = 0;
    while (idx < len && p[idx] == ' ') idx++;
    while (idx < len) {
        u32 d = (u32)p[idx] - (u32)'0';
        if (d >= 10u) break;
        val = val * 10u + d;
        idx++;
    }
    return val;
}

void mc_wapp_init(WifiAppState *app) {
    memset(app, 0, sizeof(*app));
    app->ota_sock         = 0xFFu;
    app->broker0.sock     = 0xFFu;
    app->broker1.sock     = 0xFFu;
    app->tf_sock          = 0xFFu;
    app->fs_sock          = 0xFFu;
    app->comp_listen_sock = 0xFFu;
    app->comp_cli_sock    = 0xFFu;
}

/* --- 1. Wi-Fi OTA HTTP Server --- */
void mc_wapp_ota_start(WifiAppState *app, u32 code, u32 now_ms) {
    app->ota_code        = code;
    app->ota_bad         = 0u;
    app->ota_active      = 1u;
    app->ota_phase       = 0u;
    app->ota_start_ms    = now_ms;
    app->ota_content_len = 0u;
    app->ota_rx_bytes    = 0u;
    app->ota_done_ok     = 0u;
}

u32 mc_wapp_ota_check_code(WifiAppState *app, const u8 *req, u32 req_len) {
    if (app->ota_code == 0u) return 0u;
    i32 pos = wa_find(req, req_len, "code=", 5u);
    if (pos >= 0) {
        u32 off = (u32)pos + 5u;
        if (wa_parse_u32(req + off, req_len - off) == app->ota_code) return 1u;
    }
    app->ota_bad++;
    if (app->ota_bad >= WAPP_OTA_MAX_BAD) app->ota_code = 0u;
    return 0u;
}

i32 mc_wapp_ota_handle_http(WifiAppState *app, const u8 *rx, u32 rx_len, u32 now_ms,
                            u8 *http_rsp, u32 *rsp_len_out,
                            u8 *chunk_out, u32 *chunk_len_out) {
    *rsp_len_out   = 0u;
    *chunk_len_out = 0u;

    if ((u32)(now_ms - app->ota_start_ms) >= WAPP_OTA_IDLE_MS_LIMIT) {
        app->ota_active = 0u;
        return -2;
    }

    if (app->ota_phase == 0u) {
        if (wa_find(rx, rx_len, "GET ", 4u) == 0) {
            u32 n = (u32)(sizeof(k_wa_ota_html) - 1u);
            memcpy(http_rsp, k_wa_ota_html, n);
            *rsp_len_out = n;
            return 1;
        }
        if (!mc_wapp_ota_check_code(app, rx, rx_len)) {
            u32 n = (u32)(sizeof(k_wa_http_403) - 1u);
            memcpy(http_rsp, k_wa_http_403, n);
            *rsp_len_out = n;
            return 2;
        }
        i32 cl = wa_find(rx, rx_len, "Content-Length:", 15u);
        if (cl >= 0) {
            u32 off = (u32)cl + 15u;
            app->ota_content_len = wa_parse_u32(rx + off, rx_len - off);
        }
        i32 hend = wa_find(rx, rx_len, "\r\n\r\n", 4u);
        if (hend < 0) return 0;
        u32 skip = (u32)hend + 4u;
        rx     += skip;
        rx_len -= skip;
        app->ota_phase    = 1u;
        app->ota_rx_bytes = 0u;
    }

    if (rx_len > 0u) {
        memcpy(chunk_out, rx, rx_len);
        *chunk_len_out     = rx_len;
        app->ota_rx_bytes += rx_len;
    }

    if (app->ota_content_len != 0u && app->ota_rx_bytes >= app->ota_content_len) {
        u32 n = (u32)(sizeof(k_wa_http_200) - 1u);
        memcpy(http_rsp, k_wa_http_200, n);
        *rsp_len_out     = n;
        app->ota_done_ok = 1u;
        app->ota_phase   = 0u;
        return 4;
    }
    return 3;
}

/* --- 2. HTTP TimeFetch Client --- */
u32 mc_wapp_timefetch_build_req(const u8 *nonce8, const u8 *host, u32 host_len, u8 *out) {
    memcpy(out, "GET /time/", 10u);
    for (u32 i = 0; i < 8u; i++) {
        u8 b = nonce8[i];
        out[10u + i * 2u]     = (u8)k_wa_hex[b >> 4];
        out[10u + i * 2u + 1] = (u8)k_wa_hex[b & 0x0Fu];
    }
    memcpy(out + 26u, " HTTP/1.0\r\nHost: ", 17u);
    memcpy(out + 43u, host, host_len);
    memcpy(out + 43u + host_len, "\r\n\r\n", 4u);
    return host_len + 47u;
}

i32 mc_wapp_timefetch_parse_rsp(const u8 *rsp, u32 rsp_len, u8 *out_tok85) {
    if (wa_find(rsp, rsp_len, " 200 ", 5u) < 0) return -1;
    i32 hend = wa_find(rsp, rsp_len, "\r\n\r\n", 4u);
    if (hend < 0) return -1;
    u32 body = (u32)hend + 4u;
    if (rsp_len - body < 85u) return -1;
    memcpy(out_tok85, rsp + body, 85u);
    return 85;
}

/* --- 3. HTTP FwStream Delta Client --- */
u32 mc_wapp_fwstream_build_req(const u8 *path, u32 path_len,
                               const u8 *host, u32 host_len, u8 *out) {
    memcpy(out, "GET ", 4u);
    memcpy(out + 4u, path, path_len);
    memcpy(out + 4u + path_len, " HTTP/1.0\r\nHost: ", 17u);
    memcpy(out + 21u + path_len, host, host_len);
    memcpy(out + 21u + path_len + host_len, "\r\n\r\n", 4u);
    return path_len + host_len + 25u;
}

i32 mc_wapp_fwstream_feed(WifiAppState *app, const u8 *rx, u32 rx_len, u8 *chunk_out) {
    if (app->fs_hdr_done == 0u) {
        if (wa_find(rx, rx_len, " 200 ", 5u) < 0) return -1;
        i32 cl = wa_find(rx, rx_len, "Content-Length:", 15u);
        if (cl >= 0) {
            u32 off = (u32)cl + 15u;
            app->fs_content_len = wa_parse_u32(rx + off, rx_len - off);
        }
        i32 hend = wa_find(rx, rx_len, "\r\n\r\n", 4u);
        if (hend < 0) return -1;
        u32 skip = (u32)hend + 4u;
        rx     += skip;
        rx_len -= skip;
        app->fs_hdr_done = 1u;
        app->fs_rx_bytes = 0u;
    }
    if (rx_len > 0u) {
        memcpy(chunk_out, rx, rx_len);
        app->fs_rx_bytes += rx_len;
    }
    return (i32)rx_len;
}

/* --- 4. MQTT Observer Helpers --- */
u32 mc_wapp_mqtt_backoff_ms(u32 failures) {
    u32 ms = WAPP_MQTT_BACKOFF_MIN_MS;
    if (failures > 0u) {
        u32 sh = failures - 1u;
        if (sh > 5u) sh = 5u;
        ms <<= sh;
        if (ms > WAPP_MQTT_BACKOFF_MAX_MS) ms = WAPP_MQTT_BACKOFF_MAX_MS;
    }
    return ms;
}

u32 mc_wapp_mqtt_build_pingreq(u8 *out2) {
    out2[0] = 0xC0u;
    out2[1] = 0x00u;
    return 2u;
}

u32 mc_wapp_mqtt_check_connack(const u8 *rx, u32 rx_len) {
    if (rx_len < 4u) return 0u;
    if (rx[0] != 0x20u || rx[1] != 0x02u || rx[3] != 0x00u) return 0u;
    return 1u;
}

u32 mc_wapp_mqtt_build_connect_jwt(const u8 *prv64, const u8 *pub32,
                                   const u8 *cid, u32 cid_len,
                                   const u8 *host, u32 host_len,
                                   u32 now_sec, u8 *out, u32 out_cap) {
    u8 cid_cstr[64];
    u8 host_cstr[64];
    u8 jwt_cstr[448];

    if (cid_len > 63u) cid_len = 63u;
    memcpy(cid_cstr, cid, cid_len);
    cid_cstr[cid_len] = 0u;

    if (host_len > 63u) host_len = 63u;
    memcpy(host_cstr, host, host_len);
    host_cstr[host_len] = 0u;

    u32 jlen = mc_net_jwt_build(prv64, pub32, host_cstr, host_len, now_sec, jwt_cstr, 444u);
    if (jlen == 0u) return 0u;
    jwt_cstr[jlen] = 0u;

    return mc_net_mqtt_connect(cid_cstr, cid_len, cid_cstr, cid_len,
                               jwt_cstr, jlen, 30u, out, out_cap);
}

/* --- 5. TCP Companion Framing --- */
u32 mc_wapp_comp_wrap_tx(const u8 *frame, u32 frame_len, u8 *out) {
    out[0] = (u8)'>';
    out[1] = (u8)(frame_len & 0xFFu);
    out[2] = (u8)((frame_len >> 8) & 0xFFu);
    memcpy(out + 3u, frame, frame_len);
    return frame_len + 3u;
}

i32 mc_wapp_comp_unwrap_rx(const u8 *rx, u32 rx_len, u8 *out_frame, u32 out_cap) {
    if (rx_len < 3u || rx[0] != (u8)'<') return -1;
    u32 flen = (u32)rx[1] | ((u32)rx[2] << 8);
    if (rx_len < flen + 3u || out_cap < flen) return -1;
    memcpy(out_frame, rx + 3u, flen);
    return (i32)flen;
}

/* --- 6. ESP-NOW Bridge Glue --- */
u32 mc_wapp_espnow_tx_bridge(const u8 *src_mac6, const u8 *pkt_wire, u32 pkt_len, u8 *out80211) {
    return mc_wifi_wrap_espnow(k_wa_bcast, src_mac6, pkt_wire, pkt_len, out80211);
}

i32 mc_wapp_espnow_rx_bridge(const u8 *frame80211, u32 len, u8 *out_src6, u8 *out_wire, u32 cap) {
    return mc_wifi_unwrap_espnow(frame80211, len, out_src6, out_wire, cap);
}
