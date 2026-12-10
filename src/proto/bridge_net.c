/* ============================================================================
 * MeshCore Freestanding C — ESP-NOW Bridge, MQTT 3.1.1, WebSocket & Ed25519 JWT
 * Replaces arch/{arm,rv32,xtensa}/proto/bridge_net.S.
 * ============================================================================ */
#include "mc_core.h"

#define BRIDGE_MAGIC_HI  0xC0u
#define BRIDGE_MAGIC_LO  0x3Eu
#define BRIDGE_MAX_FRAME 250u
#define JWT_LIFETIME_SEC 3600u

static const u8 k_br_def_secret[] = "LVSITANOS";
static const char k_b64url[] = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_";
static const char k_jwt_hdr_b64[] = "eyJhbGciOiJFZDI1NTE5IiwidHlwIjoiSldUIn0";

/* ---- Fletcher-16 ---- */
u16 mc_fletcher16(const u8 *data, u32 len) {
    u32 a = 0, b = 0;
    for (u32 i = 0; i < len; i++) {
        a += data[i];
        if (a >= 255u) a -= 255u;
        if (a >= 255u) a -= 255u;
        b += a;
        if (b >= 255u) b -= 255u;
    }
    return (u16)((b << 8) | a);
}
extern u16 mc_bridge_fletcher16(const u8 *data, u32 len)
    __attribute__((alias("mc_fletcher16")));

static void bridge_xor(u8 *data, u32 len, const u8 *sec, u32 slen) {
    if (!sec) { sec = k_br_def_secret; slen = 9u; }
    if (slen == 0u) return;
    u32 j = 0;
    for (u32 i = 0; i < len; i++) {
        data[i] ^= sec[j];
        if (++j >= slen) j = 0u;
    }
}

static i32 bridge_wrap_core(SeenTable *seen, const u8 *sec, u32 slen,
                            const Packet *pkt, u8 *out, u32 cap) {
    if (!pkt || !out) return -1;
    if (seen) {
        u8 h8[8];
        mc_packet_hash(pkt, h8);
        if (mc_seen_check_add(seen, h8)) return -1;
    }
    u8 raw[256];
    i32 rlen = mc_packet_encode(pkt, raw);
    if (rlen < 0) return -1;
    u32 total = (u32)rlen + 4u;
    if (total > BRIDGE_MAX_FRAME || total > cap) return -1;

    u16 f16 = mc_fletcher16(raw, (u32)rlen);
    out[0] = BRIDGE_MAGIC_HI;
    out[1] = BRIDGE_MAGIC_LO;
    out[2] = (u8)(f16 >> 8);
    out[3] = (u8)(f16 & 0xFFu);
    if (rlen > 0) memcpy(out + 4u, raw, (u32)rlen);
    bridge_xor(out + 2u, (u32)rlen + 2u, sec, slen);
    return (i32)total;
}

static u32 bridge_unwrap_core(SeenTable *seen, const u8 *sec, u32 slen,
                              const u8 *frame, u32 flen, Packet *out_pkt) {
    if (!frame || !out_pkt || flen < 4u || flen > BRIDGE_MAX_FRAME) return 0u;
    if (frame[0] != BRIDGE_MAGIC_HI || frame[1] != BRIDGE_MAGIC_LO) return 0u;

    u8 tmp[252];
    u32 blen = flen - 2u;
    memcpy(tmp, frame + 2u, blen);
    bridge_xor(tmp, blen, sec, slen);

    u16 got = mc_fletcher16(tmp + 2u, flen - 4u);
    u16 exp = mc_rd_be16(tmp);
    if (got != exp) return 0u;

    if (mc_packet_parse(tmp + 2u, flen - 4u, out_pkt) != 1u) return 0u;
    if (seen) {
        u8 h8[8];
        mc_packet_hash(out_pkt, h8);
        if (mc_seen_check_add(seen, h8)) return 0u;
    }
    return 1u;
}

#if defined(ARCH_ARM)
i32 mc_bridge_wrap(SeenTable *seen, const u8 *sec, u32 slen,
                   const Packet *pkt, u8 *out250) {
    return bridge_wrap_core(seen, sec, slen, pkt, out250, BRIDGE_MAX_FRAME);
}
u32 mc_bridge_unwrap(SeenTable *seen, const u8 *sec, u32 slen,
                     const u8 *frame, u32 flen, Packet *out_pkt) {
    return bridge_unwrap_core(seen, sec, slen, frame, flen, out_pkt);
}
#else
typedef struct {
    SeenTable seen;
    u32       sec_len;
    u8        secret[32];
} BridgeState;

void mc_bridge_init(BridgeState *b, const u8 *sec, u32 slen) {
    if (!b) return;
    memset(b, 0, sizeof(*b));
    if (!sec) { sec = k_br_def_secret; slen = 9u; }
    if (slen > 32u) slen = 32u;
    b->sec_len = slen;
    if (slen > 0u) memcpy(b->secret, sec, slen);
}

#if defined(ARCH_RV32)
i32 mc_bridge_wrap(BridgeState *b, const Packet *pkt, u8 *out, u32 cap) {
    if (!b) return -1;
    const u8 *sec = b->sec_len ? b->secret : 0;
    return bridge_wrap_core(&b->seen, sec, b->sec_len, pkt, out, cap);
}
#else /* ARCH_XTENSA: returns 0 on drop */
u32 mc_bridge_wrap(BridgeState *b, const Packet *pkt, u8 *out, u32 cap) {
    if (!b) return 0u;
    const u8 *sec = b->sec_len ? b->secret : 0;
    i32 r = bridge_wrap_core(&b->seen, sec, b->sec_len, pkt, out, cap);
    return (r < 0) ? 0u : (u32)r;
}
#endif

u32 mc_bridge_unwrap(BridgeState *b, const u8 *frame, u32 flen, Packet *out_pkt) {
    if (!b) return 0u;
    const u8 *sec = b->sec_len ? b->secret : 0;
    return bridge_unwrap_core(&b->seen, sec, b->sec_len, frame, flen, out_pkt);
}
#endif

/* ---- MQTT 3.1.1 ---- */
#if !defined(ARCH_RV32)
static u32 c_strlen(const u8 *s) {
    if (!s) return 0u;
    u32 n = 0;
    while (s[n] != 0u) n++;
    return n;
}
#endif

static u32 mqtt_put_remlen(u32 v, u8 *dst) {
    u32 n = 0;
    do {
        u8 b = (u8)(v & 0x7Fu);
        v >>= 7;
        if (v) b |= 0x80u;
        dst[n++] = b;
    } while (v);
    return n;
}

static u8 *mqtt_put_str(u8 *dst, const u8 *s, u32 len) {
    *dst++ = (u8)(len >> 8);
    *dst++ = (u8)(len & 0xFFu);
    if (len > 0u && s) { memcpy(dst, s, len); dst += len; }
    return dst;
}

static u32 mqtt_connect_core(const u8 *cid, u32 clen,
                             const u8 *user, u32 ulen,
                             const u8 *pass, u32 plen,
                             const u8 *wtopic, u32 wtlen,
                             const u8 *wpay, u32 wplen,
                             u8 wqos, u8 wret, u16 keepalive,
                             u8 *out, u32 cap) {
    u32 body = 10u + (2u + clen) + (2u + ulen) + (2u + plen);
    u8 flags = 0xC2u;
    if (wtopic) {
        body += (2u + wtlen) + (2u + wplen);
        flags |= (u8)(0x04u | ((wqos & 3u) << 3) | (wret ? 0x20u : 0u));
    }
    u8 rl[4];
    u32 rlsz = mqtt_put_remlen(body, rl);
    u32 total = 1u + rlsz + body;
    if (total > cap) return 0u;

    out[0] = 0x10u;
    memcpy(out + 1u, rl, rlsz);
    u8 *p = out + 1u + rlsz;
    p = mqtt_put_str(p, (const u8 *)"MQTT", 4u);
    *p++ = 0x04u;
    *p++ = flags;
    *p++ = (u8)(keepalive >> 8);
    *p++ = (u8)(keepalive & 0xFFu);
    p = mqtt_put_str(p, cid, clen);
    if (wtopic) {
        p = mqtt_put_str(p, wtopic, wtlen);
        p = mqtt_put_str(p, wpay, wplen);
    }
    p = mqtt_put_str(p, user, ulen);
    p = mqtt_put_str(p, pass, plen);
    return total;
}

static u32 mqtt_publish_core(const u8 *topic, u32 tlen,
                             const u8 *pay, u32 plen,
                             u8 qos, u8 retain, u16 pkt_id,
                             u8 *out, u32 cap) {
    u32 body = 2u + tlen + (qos ? 2u : 0u) + plen;
    u8 rl[4];
    u32 rlsz = mqtt_put_remlen(body, rl);
    u32 total = 1u + rlsz + body;
    if (total > cap) return 0u;

    out[0] = (u8)(0x30u | ((qos & 3u) << 1) | (retain ? 1u : 0u));
    memcpy(out + 1u, rl, rlsz);
    u8 *p = out + 1u + rlsz;
    p = mqtt_put_str(p, topic, tlen);
    if (qos) {
        *p++ = (u8)(pkt_id >> 8);
        *p++ = (u8)(pkt_id & 0xFFu);
    }
    if (plen > 0u && pay) memcpy(p, pay, plen);
    return total;
}

#if defined(ARCH_ARM)
u32 mc_mqtt_encode_connect(const u8 *cid, const u8 *user, const u8 *pass,
                           u32 keepalive, u8 *out, u32 cap) {
    return mqtt_connect_core(cid, c_strlen(cid), user, c_strlen(user),
                             pass, c_strlen(pass), 0, 0u, 0, 0u, 0u, 0u,
                             (u16)keepalive, out, cap);
}
u32 mc_mqtt_encode_publish(const u8 *topic, const u8 *pay, u32 plen,
                           u32 flags_id, u8 *out, u32 cap) {
    return mqtt_publish_core(topic, c_strlen(topic), pay, plen,
                             (u8)(flags_id & 3u), (u8)((flags_id >> 2) & 1u),
                             (u16)(flags_id >> 16), out, cap);
}
#elif defined(ARCH_RV32)
u32 mc_mqtt_encode_connect(const u8 *cid, u32 clen, const u8 *user, u32 ulen,
                           const u8 *pass, u32 plen, u32 keepalive, u8 *out, u32 cap) {
    return mqtt_connect_core(cid, clen, user, ulen, pass, plen,
                             0, 0u, 0, 0u, 0u, 0u, (u16)keepalive, out, cap);
}
u32 mc_mqtt_encode_publish(const u8 *topic, u32 tlen, const u8 *pay, u32 plen,
                           u32 flags_id, u8 *out, u32 cap) {
    return mqtt_publish_core(topic, tlen, pay, plen,
                             (u8)((flags_id >> 1) & 3u), (u8)(flags_id & 1u),
                             (u16)(flags_id >> 16), out, cap);
}
#else /* ARCH_XTENSA */
typedef struct {
    const u8 *cid;    u32 cid_len;
    const u8 *user;   u32 user_len;
    const u8 *pass;   u32 pass_len;
    const u8 *wtopic; u32 wtopic_len;
    const u8 *wpay;   u32 wpay_len;
    u16 keepalive;
    u8  wqos;
    u8  wretain;
} MqttConnectOptsXt;

u32 mc_mqtt_encode_connect(const MqttConnectOptsXt *o, u8 *out, u32 cap) {
    if (!o) return 0u;
    return mqtt_connect_core(o->cid, o->cid_len, o->user, o->user_len,
                             o->pass, o->pass_len, o->wtopic, o->wtopic_len,
                             o->wpay, o->wpay_len, o->wqos, o->wretain,
                             o->keepalive, out, cap);
}
u32 mc_mqtt_encode_publish(const u8 *topic, u32 tlen, const u8 *pay, u32 plen,
                           u32 flags_id, u8 *out) {
    u8 qos    = (u8)((flags_id >> 16) & 3u);
    u8 retain = (u8)((flags_id >> 18) & 1u);
    u16 pid   = (u16)(flags_id & 0xFFFFu);
    return mqtt_publish_core(topic, tlen, pay, plen, qos, retain, pid, out, 0x7FFFFFFFu);
}
#endif

/* ---- WebSocket RFC 6455 ---- */
u32 mc_ws_frame_encode(u8 opcode, const u8 *pay, u32 plen,
                       const u8 *mask4, u8 *out, u32 cap) {
    static const u8 k_ws_zero_mask[4] = { 0u, 0u, 0u, 0u };
    if (!mask4) mask4 = k_ws_zero_mask;
    u32 hdr = (plen < 126u) ? 6u : ((plen <= 0xFFFFu) ? 8u : 14u);
    if (hdr + plen > cap) return 0u;

    u8 *p = out;
    *p++ = (u8)(0x80u | (opcode & 0x0Fu));
    if (plen < 126u) {
        *p++ = (u8)(0x80u | plen);
    } else if (plen <= 0xFFFFu) {
        *p++ = 0x80u | 126u;
        *p++ = (u8)(plen >> 8);
        *p++ = (u8)(plen & 0xFFu);
    } else {
        *p++ = 0x80u | 127u;
        *p++ = 0u; *p++ = 0u; *p++ = 0u; *p++ = 0u;
        mc_wr_be32(p, plen);
        p += 4u;
    }
    memcpy(p, mask4, 4u);
    p += 4u;
    for (u32 i = 0; i < plen; i++) *p++ = (u8)(pay[i] ^ mask4[i & 3u]);
    return hdr + plen;
}

/* ---- Base64url & Ed25519 JWT ---- */
u32 mc_base64url_encode(const u8 *src, u32 len, u8 *dst) {
    u32 pos = 0;
    u32 i = 0;
    while (i + 3u <= len) {
        u32 v = ((u32)src[i] << 16) | ((u32)src[i + 1u] << 8) | (u32)src[i + 2u];
        dst[pos++] = (u8)k_b64url[(v >> 18) & 63u];
        dst[pos++] = (u8)k_b64url[(v >> 12) & 63u];
        dst[pos++] = (u8)k_b64url[(v >> 6)  & 63u];
        dst[pos++] = (u8)k_b64url[v & 63u];
        i += 3u;
    }
    u32 rem = len - i;
    if (rem == 1u) {
        u32 v = (u32)src[i];
        dst[pos++] = (u8)k_b64url[v >> 2];
        dst[pos++] = (u8)k_b64url[(v & 3u) << 4];
    } else if (rem == 2u) {
        u32 v = ((u32)src[i] << 8) | (u32)src[i + 1u];
        dst[pos++] = (u8)k_b64url[v >> 10];
        dst[pos++] = (u8)k_b64url[(v >> 4) & 63u];
        dst[pos++] = (u8)k_b64url[(v & 15u) << 2];
    }
    return pos;
}

static u32 jwt_build_core(const u8 *prv64, const u8 *pub32,
                          const u8 *aud, u32 aud_len, u32 iat_sec,
                          u8 *out, u32 out_cap) {
    u8 json[256];
    u32 jpos = 0;
    mc_buf_puts(json, sizeof(json), &jpos, "{\"publicKey\":\"");
    mc_buf_put_hex(json, sizeof(json), &jpos, pub32, MC_PUB_KEY_SIZE);
    mc_buf_puts(json, sizeof(json), &jpos, "\",\"aud\":\"");
    for (u32 i = 0; i < aud_len; i++) mc_buf_putc(json, sizeof(json), &jpos, aud[i]);
    mc_buf_puts(json, sizeof(json), &jpos, "\",\"iat\":");
    mc_buf_put_u32(json, sizeof(json), &jpos, iat_sec);
    mc_buf_puts(json, sizeof(json), &jpos, ",\"exp\":");
    mc_buf_put_u32(json, sizeof(json), &jpos, iat_sec + JWT_LIFETIME_SEC);
    mc_buf_putc(json, sizeof(json), &jpos, '}');

    u32 b64_max = mc_udiv32(jpos + 2u, 3u) * 4u;
    if (40u + b64_max + 129u > out_cap) return 0u;

    memcpy(out, k_jwt_hdr_b64, 39u);
    out[39] = '.';
    u32 b64_len = mc_base64url_encode(json, jpos, out + 40u);
    u32 signed_len = 40u + b64_len;

    u8 sig64[64];
    mc_ed25519_sign(prv64, pub32, out, signed_len, sig64);

    u32 pos = signed_len;
    out[pos++] = '.';
    mc_buf_put_hex(out, out_cap, &pos, sig64, 64u);
    if (pos < out_cap) out[pos] = 0u;
    return pos;
}

#if defined(ARCH_RV32)
u32 mc_jwt_build_ed25519(const u8 *prv64, const u8 *pub32,
                         const u8 *aud, u32 aud_len, u32 iat_sec,
                         u8 *out, u32 out_cap) {
    return jwt_build_core(prv64, pub32, aud, aud_len, iat_sec, out, out_cap);
}
#else
u32 mc_jwt_build_ed25519(const u8 *prv64, const u8 *pub32,
                         const u8 *aud, u32 iat_sec,
                         u8 *out, u32 out_cap) {
    return jwt_build_core(prv64, pub32, aud, c_strlen(aud), iat_sec, out, out_cap);
}
#endif
