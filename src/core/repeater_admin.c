/* ============================================================================
 * MeshCore Core — Repeater Over-the-Air Admin Login, ACL & Request Dispatch
 * ============================================================================ */
#include "mc_core.h"

extern u32  mc_pass_throttle_check(NodeState *node, u32 now_ms, u32 record_fail) __attribute__((weak));
extern u32  mc_acl_add(const u8 *pub6, u8 perm) __attribute__((weak));
extern u32  mc_mcep_handle_cmd(NodeState *node, const u8 *in, u32 in_len, u8 *out, u32 cap) __attribute__((weak));
extern u32  mc_ota_dispatch_active(u8 req_type, const u8 *data, u32 len, u8 *reply, u32 cap) __attribute__((weak));
extern u32  mc_timeserve_handle_req(NodeState *node, const Packet *pkt, const u8 *secret32,
                                    const u8 *plain, u32 plain_len, Packet *out_reply_pkt) __attribute__((weak));
extern u32  mc_spooler_rx_anon_req(NodeState *node, const Packet *pkt, const u8 secret32[32],
                                   const u8 *plain, u32 dec_len, Packet *out_reply_pkt) __attribute__((weak));
extern u32  mc_fwshare_answer(u8 kind, const u8 *data, u32 data_len, u32 now_sec,
                              u8 *reply_out, u32 reply_cap) __attribute__((weak));
extern u32  hal_sensors_poll_lpp(u8 *buf, u32 cap, u32 cur_len) __attribute__((weak));

/* RAM only; do not change the ACL storage format. Key the path by the full
 * identity as well as the slot so ACL replacement cannot inherit a route. */
typedef struct {
    u8 peer[MC_PUB_KEY_SIZE];
    u8 path[MC_MAX_PATH_SIZE];
    u8 path_len;
    bool valid;
} CliReturnPath;
static CliReturnPath cli_return[16];

static u32 cli_path_bytes(u8 encoded) {
    return ((u32)(encoded >> 6) + 1u) * (encoded & MC_PATH_HASH_COUNT_MASK);
}

u32 mc_repeater_acl_upsert(const u8 *pub32, u8 perm, u32 last_ts) {
    return mc_repeater_acl_upsert_ex(pub32, perm, last_ts, 0u);
}

u32 mc_repeater_acl_upsert_ex(const u8 *pub32, u8 perm, u32 last_ts, u32 shared_login) {
    if (!pub32) return 0u;

    u32 cnt = g_rptr_admin_cnt;
    if (cnt > 16u) cnt = 16u;

    for (u32 i = 0u; i < cnt; i++) {
        AdminAclEntry *e = &g_rptr_admin_acl[i];
        if (memcmp(e->pub32, pub32, MC_PUB_KEY_SIZE) == 0) {
            /* #4014: shared login must not downgrade/overwrite saved entry;
             * H5: never lower last_ts on re-login/upsert (prevents replay window). */
            if (shared_login && e->perm != 0u && e->shared_login == 0u) {
                if (last_ts > e->last_ts) e->last_ts = last_ts;
                return 1u;
            }
            e->perm         = perm;
            e->shared_login = (u8)shared_login;
            if (last_ts > e->last_ts) e->last_ts = last_ts;
            return 1u;
        }
    }

    AdminAclEntry *slot = NULL;
    if (cnt < 16u) {
        slot = &g_rptr_admin_acl[cnt];
        g_rptr_admin_cnt = cnt + 1u;
    } else {
        /* #3950, #4014: evict oldest unsaved first; shared logins never evict saved; never evict admins */
        AdminAclEntry *oldest_unsaved = NULL;
        u32 oldest_unsaved_ts = 0xFFFFFFFFu;
        AdminAclEntry *oldest_non_admin = NULL;
        u32 oldest_non_admin_ts = 0xFFFFFFFFu;

        for (u32 i = 0u; i < 16u; i++) {
            AdminAclEntry *e = &g_rptr_admin_acl[i];
            if ((e->perm & PERM_ACL_ROLE_MASK) == PERM_ACL_ADMIN) {
                continue;
            }
            if (e->perm == 0u || e->shared_login != 0u) {
                if (!oldest_unsaved || e->last_ts < oldest_unsaved_ts) {
                    oldest_unsaved    = e;
                    oldest_unsaved_ts = e->last_ts;
                }
            }
            if (!oldest_non_admin || e->last_ts < oldest_non_admin_ts) {
                oldest_non_admin    = e;
                oldest_non_admin_ts = e->last_ts;
            }
        }

        if (oldest_unsaved) {
            slot = oldest_unsaved;
        } else if (!shared_login && oldest_non_admin) {
            slot = oldest_non_admin;
        } else {
            return 0u;
        }
    }

    cli_return[slot - g_rptr_admin_acl].valid = false;
    memcpy(slot->pub32, pub32, MC_PUB_KEY_SIZE);
    slot->perm         = perm;
    slot->shared_login = (u8)shared_login;
    slot->last_ts      = last_ts;
    return 1u;
}

static bool pass_eq16(const u8 *a, const u8 *b) {
    for (u32 i = 0u; i < 16u; i++) {
        if (a[i] != b[i]) return false;
        if (a[i] == 0u)   return true;
    }
    return true;
}

static u8 direct_or_flood_route(const Packet *in_pkt, u8 *out_path_len) {
    u8 route = in_pkt->header & MC_PH_ROUTE_MASK;
    if (route >= MC_ROUTE_DIRECT && (in_pkt->path_len & MC_PATH_HASH_COUNT_MASK) == 0u) {
        *out_path_len = (u8)(in_pkt->path_len & 0xC0u);
        return MC_ROUTE_DIRECT;
    }
    *out_path_len = 0u;
    return MC_ROUTE_FLOOD;
}

static void send_encrypted_pkt(const NodeState *node, const u8 *secret32, u8 dest_hash,
                               u8 hdr, const u8 *plain, u32 plain_len, Packet *out_pkt) {
    memset(out_pkt, 0, PKT_OFF_PATH);
    u32 enc_len = mc_encrypt_then_mac(secret32, &out_pkt->payload[2], plain, plain_len);
    if (enc_len == 0u) return;
    out_pkt->header      = hdr;
    out_pkt->payload_len = (u16)(enc_len + 2u);
    out_pkt->payload[0]  = dest_hash;
    out_pkt->payload[1]  = node->pub_key[0];
}

static u32 handle_anon_req(NodeState *node, const Packet *pkt, Packet *out_reply_pkt) {
    u32 plen = pkt->payload_len;
    if (plen < 51u || plen > MC_MAX_PACKET_PAYLOAD || pkt->payload[0] != node->pub_key[0]) {
        return 0u;
    }
    if (mc_pass_throttle_check && !mc_pass_throttle_check(node, node->uptime_ms, 0u)) {
        return 0u;
    }

    u8 secret[32];
    if (!mc_ed25519_key_exchange(node->prv_key, &pkt->payload[1], secret)) {
        return 0u;
    }

    u8 plain[MC_MAX_PACKET_PAYLOAD + 1u];
    i32 dec_len = mc_mac_then_decrypt(secret, plain, &pkt->payload[33], plen - 33u);
    if (dec_len < 5) {
        return 0u;
    }
    plain[dec_len] = 0u;

    u8 kind = plain[4];
    /* Typed ANON_REQ (1..0x1F) */
    if (kind != 0u && kind < ' ') {
        if (kind == ANON_REQ_TYPE_TIME) {
            if (!mc_timeserve_handle_req) return 0u;
            return mc_timeserve_handle_req(node, pkt, secret, plain, (u32)dec_len, out_reply_pkt) ? 1u : 0u;
        }
        if (kind == ANON_REQ_TYPE_MCSP) {
            if (!mc_spooler_rx_anon_req || !out_reply_pkt) return 0u;
            return mc_spooler_rx_anon_req(node, pkt, secret, plain, (u32)dec_len, out_reply_pkt) ? 1u : 0u;
        }
        u32 is_fw = (kind == ANON_REQ_TYPE_FW_QUERY || kind == ANON_REQ_TYPE_FW_GET) ? 1u : 0u;
        if (!is_fw && (kind < ANON_REQ_TYPE_REGIONS || kind > ANON_REQ_TYPE_BASIC)) {
            return 0u;
        }
        if (is_fw && (!g_cli_prefs.fw_serve || !mc_fwshare_answer)) {
            return 0u;
        }
        /* Direct packets only */
        if ((pkt->header & MC_PH_ROUTE_MASK) < MC_ROUTE_DIRECT || dec_len < 6) {
            return 0u;
        }
        u8 rpath_len = plain[5];
        u32 hsz = (u32)(rpath_len >> 6) + 1u;
        if (hsz > 3u) return 0u;
        u32 rpath_bytes = hsz * (u32)(rpath_len & MC_PATH_HASH_COUNT_MASK);
        if (rpath_bytes > MC_MAX_PATH_SIZE || 6u + rpath_bytes > (u32)dec_len) {
            return 0u;
        }
        if (!out_reply_pkt) return 1u;

        u8 reply[172];
        memcpy(&reply[0], &plain[0], 4u);
        u32 rlen;
        if (is_fw) {
            u32 now_sec = mc_udiv32(node->uptime_ms, 1000u);
            u32 alen = mc_fwshare_answer(kind, &plain[6u + rpath_bytes],
                                         (u32)dec_len - (6u + rpath_bytes),
                                         now_sec, &reply[4], sizeof(reply) - 4u);
            if (alen == 0u) return 0u;
            rlen = 4u + alen;
        } else {
            mc_wr_le32(&reply[4], node->rtc_sec);
            if (kind == ANON_REQ_TYPE_REGIONS) {
                reply[8] = '*';
                rlen = 9u;
            } else if (kind == ANON_REQ_TYPE_OWNER) {
                rlen = 8u;
                mc_buf_puts(reply, 150u, &rlen, (const char *)node->node_name);
                mc_buf_putc(reply, 150u, &rlen, '\n');
                mc_buf_puts(reply, 150u, &rlen, (const char *)g_rptr_owner_info);
            } else {
                reply[8] = (node->flags & 1u) ? 0x00u : 0x80u;
                rlen = 9u;
            }
        }

        send_encrypted_pkt(node, secret, pkt->payload[1],
                           (u8)((MC_PT_RESPONSE << MC_PH_TYPE_SHIFT) | MC_ROUTE_DIRECT),
                           reply, rlen, out_reply_pkt);
        out_reply_pkt->path_len = rpath_len;
        if (rpath_bytes > 0u) {
            memcpy(out_reply_pkt->path, &plain[6], rpath_bytes);
        }
        return 1u;
    }

    /* Password login: saved ACL blank re-login -> admin -> ro (#4014) -> guest
     * (upstream MeshCore / meshcore-rs parity: empty guest_pass allows blank guest login). */
    u32 login_ts = mc_rd_le32(&plain[0]);
    AdminAclEntry *existing = NULL;
    {
        u32 acnt = g_rptr_admin_cnt;
        if (acnt > 16u) acnt = 16u;
        for (u32 i = 0u; i < acnt; i++) {
            if (memcmp(g_rptr_admin_acl[i].pub32, &pkt->payload[1], MC_PUB_KEY_SIZE) == 0) {
                existing = &g_rptr_admin_acl[i];
                break;
            }
        }
    }

    u8 perm = 0u;
    u32 shared_login = 0u;
    if (plain[4] == 0u && existing && existing->perm != 0u && existing->shared_login == 0u) {
        perm = existing->perm;
        shared_login = 1u;
    } else if (node->admin_pass[0] != 0u && pass_eq16(&plain[4], node->admin_pass)) {
        perm = PERM_ACL_ADMIN;
        shared_login = 0u;
    } else if (g_rptr_ro_pass[0] != 0u && pass_eq16(&plain[4], g_rptr_ro_pass)) {
        perm = PERM_ACL_RO;
        shared_login = 1u;
    } else if (pass_eq16(&plain[4], node->guest_pass)) {
        perm = PERM_ACL_GUEST;
        shared_login = 1u;
    } else {
        /* V-B-012: an empty/all-zero password is no guess and is not counted. */
        if (plain[4] != 0u && mc_pass_throttle_check) {
            mc_pass_throttle_check(node, node->uptime_ms, 1u);
        }
        return 0u;
    }

    /* H5: reject replayed login packets (non-increasing timestamp for existing peer) */
    if (existing && existing->last_ts != 0u && login_ts <= existing->last_ts) {
        return 0u;
    }
    bool acl_changed = !shared_login;
    if (existing && existing->perm == perm && existing->shared_login == 0u) {
        acl_changed = false;
    }

    if (!mc_repeater_acl_upsert_ex(&pkt->payload[1], perm, login_ts, shared_login)) {
        return 0u;
    }
    if (!shared_login && mc_acl_add) {
        mc_acl_add(&pkt->payload[1], perm);
    }
    if (acl_changed) {
        g_cli_prefs.acl_dirty = 1u;
    }

    u8 resp_perm = (existing && existing->shared_login == 0u && existing->perm != 0u)
                   ? existing->perm : perm;
    if (out_reply_pkt) {
        u8 reply[13];
        memset(reply, 0, sizeof(reply));
        mc_wr_le32(&reply[0], node->rtc_sec);
        reply[6]  = ((resp_perm & PERM_ACL_ROLE_MASK) == PERM_ACL_ADMIN) ? 1u : 0u;
        reply[7]  = resp_perm;
        reply[12] = 11u;
        u8 r_plen = 0u;
        u8 r_route = direct_or_flood_route(pkt, &r_plen);
        send_encrypted_pkt(node, secret, pkt->payload[1],
                           (u8)((MC_PT_RESPONSE << MC_PH_TYPE_SHIFT) | r_route),
                           reply, sizeof(reply), out_reply_pkt);
        out_reply_pkt->path_len = r_plen;
    }
    return 1u;
}

/* The final relay pops the last forward hop, so DIRECT+zero hops cannot
 * tell the target how the sender reached it. Accept the normal encrypted
 * reciprocal PATH from an existing admin; it neither runs nor grants CLI. */
static u32 handle_cli_return_path(NodeState *node, const Packet *pkt) {
    u32 plen = pkt->payload_len;
    if (plen < 20u || plen > MC_MAX_PACKET_PAYLOAD || pkt->payload[0] != node->pub_key[0]) {
        return 0u;
    }
    u8 secret[32], plain[MC_MAX_PACKET_PAYLOAD];
    for (u32 i = 0u; i < g_rptr_admin_cnt && i < 16u; ++i) {
        const AdminAclEntry *acl = &g_rptr_admin_acl[i];
        if ((acl->perm & PERM_ACL_ROLE_MASK) != PERM_ACL_ADMIN ||
            acl->pub32[0] != pkt->payload[1] ||
            !mc_ed25519_key_exchange(node->prv_key, acl->pub32, secret)) continue;
        i32 len = mc_mac_then_decrypt(secret, plain, pkt->payload + 2u, plen - 2u);
        if (len < 2) continue;
        u8 path_len = plain[0];
        u32 bytes = cli_path_bytes(path_len);
        if ((path_len >> 6) == 3u || bytes > MC_MAX_PATH_SIZE || bytes + 2u > (u32)len) return 0u;
        CliReturnPath *p = &cli_return[i];
        memcpy(p->peer, acl->pub32, MC_PUB_KEY_SIZE);
        if (bytes != 0u) memcpy(p->path, plain + 1u, bytes);
        p->path_len = path_len;
        p->valid = true;
        return 1u;
    }
    return 0u;
}

static void send_cli_reply(const NodeState *node, const Packet *request, const AdminAclEntry *acl,
                           const u8 *secret, const u8 *reply, u32 len, Packet *out) {
    const CliReturnPath *p = &cli_return[acl - g_rptr_admin_acl];
    bool known = (request->header & MC_PH_ROUTE_MASK) >= MC_ROUTE_DIRECT &&
                 p->valid && memcmp(p->peer, acl->pub32, MC_PUB_KEY_SIZE) == 0;
    u8 route = known ? MC_ROUTE_DIRECT : MC_ROUTE_FLOOD;
    send_encrypted_pkt(node, secret, acl->pub32[0],
                       (u8)((MC_PT_TXT_MSG << MC_PH_TYPE_SHIFT) | route), reply, len, out);
    if (known) {
        out->path_len = p->path_len;
        u32 bytes = cli_path_bytes(p->path_len);
        if (bytes != 0u) memcpy(out->path, p->path, bytes);
    } else {
        /* One encrypted reply, no blind zero-hop return and no command retry. */
        out->path_len = (u8)(request->path_len & 0xC0u);
        if (out->path_len == 0xC0u) out->path_len = 0u;
    }
}

static u32 handle_txt_msg(NodeState *node, const Packet *pkt,
                          Packet *out_reply_pkt, Packet *out_ack_pkt) {
    u32 plen = pkt->payload_len;
    if (plen < 20u || plen > MC_MAX_PACKET_PAYLOAD || pkt->payload[0] != node->pub_key[0]) {
        return 0u;
    }

    u8 src_hash = pkt->payload[1];
    u32 cnt = g_rptr_admin_cnt;
    if (cnt > 16u) cnt = 16u;

    u8 secret[32];
    u8 plain[MC_MAX_PACKET_PAYLOAD];
    AdminAclEntry *acl = NULL;
    i32 dec_len = -1;

    for (u32 i = 0u; i < cnt; i++) {
        AdminAclEntry *e = &g_rptr_admin_acl[i];
        if (e->perm < PERM_ACL_ADMIN || e->pub32[0] != src_hash) continue;
        if (!mc_ed25519_key_exchange(node->prv_key, e->pub32, secret)) continue;
        dec_len = mc_mac_then_decrypt(secret, plain, &pkt->payload[2], plen - 2u);
        if (dec_len >= 6) {
            acl = e;
            break;
        }
    }
    if (!acl) return 0u;

    u8  txt_type      = (u8)(plain[4] >> 2);
    u32 attempt_retry = ((plain[4] & 3u) != 0u) ? 1u : 0u;
    if (txt_type > MC_TXT_TYPE_CLI_COMMAND || txt_type == MC_TXT_TYPE_SIGNED_PLAIN) {
        return 0u;
    }

    u32 sender_ts = mc_rd_le32(&plain[0]);
    if (sender_ts == 0u || sender_ts < acl->last_ts) {
        return 1u; /* replay -> ignore */
    }
    /* A retried frame (same timestamp) must still be ACKed, but its command must not be
     * executed twice: meshcore-rs row 1625-1656 (F-DAQ-001). */
    u32 is_retry        = (sender_ts == acl->last_ts) ? 1u : 0u;
    acl->last_ts        = sender_ts;
    node->last_admin_ts = sender_ts;

    u32 text_len = 0u;
    u32 max_t = (u32)dec_len - 5u;
    while (text_len < max_t && plain[5u + text_len] != 0u) {
        text_len++;
    }

    if (txt_type == MC_TXT_TYPE_PLAIN && out_ack_pkt) {
        u8 sha_ctx[108];
        u8 digest[32];
        mc_sha256_init(sha_ctx);
        mc_sha256_update(sha_ctx, plain, 5u + text_len);
        mc_sha256_update(sha_ctx, acl->pub32, 32u);
        mc_sha256_final(sha_ctx, digest);

        u8 a_plen = 0u;
        /* PR #3260: flood ACK on retried DM (attempt > 0) to survive broken reverse paths */
        u8 a_route = attempt_retry ? MC_ROUTE_FLOOD : direct_or_flood_route(pkt, &a_plen);
        memset(out_ack_pkt, 0, PKT_OFF_PATH);
        out_ack_pkt->header      = (u8)((MC_PT_ACK << MC_PH_TYPE_SHIFT) | a_route);
        out_ack_pkt->path_len    = a_plen;
        out_ack_pkt->payload_len = 4u;
        memcpy(out_ack_pkt->payload, digest, 4u);
    }

    if (is_retry == 0u) {
        u8 reply[160];
        g_rptr_cli_non_serial = 1u;
        g_rptr_cli_sender_ts  = sender_ts;
        u32 rlen = mc_repeater_cli(node, &plain[5], text_len, &reply[5], 135u);
        g_rptr_cli_sender_ts  = 0u;
        g_rptr_cli_non_serial = 0u;

        if (rlen > 0u && out_reply_pkt) {
            u32 rts = node->rtc_sec;
            if (rts == sender_ts) rts++;
            mc_wr_le32(&reply[0], rts);
            reply[4] = (u8)(MC_TXT_TYPE_CLI_DATA << 2);
            send_cli_reply(node, pkt, acl, secret, reply, 5u + rlen, out_reply_pkt);
        }
    }
    return 1u;
}

static u32 handle_control(NodeState *node, const Packet *pkt, Packet *out_reply_pkt) {
    if (pkt->payload_len < 6u) return 0u;
    /* Node discovery request/response are strictly zero-hop */
    if ((pkt->path_len & MC_PATH_HASH_COUNT_MASK) != 0u) return 0u;
    u8 p0 = pkt->payload[0];
    u8 ctype = (u8)(p0 & 0xF0u);

    if (ctype == CTL_TYPE_NODE_DISCOVER_REQ) {
        if (!out_reply_pkt) return 0u;
        if ((pkt->payload[1] & (1u << MC_ADV_TYPE_REPEATER)) == 0u) return 0u;

        u32 klen = (p0 & 1u) ? 8u : 32u;
        memset(out_reply_pkt, 0, PKT_OFF_PATH);
        out_reply_pkt->header      = (u8)((MC_PT_CONTROL << MC_PH_TYPE_SHIFT) | MC_ROUTE_DIRECT);
        out_reply_pkt->payload_len = (u16)(6u + klen);
        out_reply_pkt->payload[0]  = (u8)(CTL_TYPE_NODE_DISCOVER_RESP | MC_ADV_TYPE_REPEATER);
        out_reply_pkt->payload[1]  = (u8)pkt->snr;
        memcpy(&out_reply_pkt->payload[2], &pkt->payload[2], 4u);
        memcpy(&out_reply_pkt->payload[6], node->pub_key, klen);
        return 1u;
    }

    if (ctype == CTL_TYPE_NODE_DISCOVER_RESP) {
        u8 adv_type = (u8)(p0 & 0x0Fu);
        if (adv_type != MC_ADV_TYPE_REPEATER) return 0u;
        if (pkt->payload_len < 6u + MC_PUB_KEY_SIZE) return 0u;
        u32 resp_tag = mc_rd_le32(&pkt->payload[2]);
        if (g_cli_prefs.discover_tag != 0u && resp_tag != g_cli_prefs.discover_tag) {
            return 0u;
        }
        mc_mesh_upsert_neighbor(node, &pkt->payload[6], pkt->snr, pkt->rssi, adv_type);
        if (out_reply_pkt) out_reply_pkt->payload_len = 0u;
        return 1u;
    }

    return 0u;
}

extern u32 mc_spooler_rx_req(NodeState *node, const Packet *pkt, Packet *out_reply_pkt) __attribute__((weak));

static u32 handle_req(NodeState *node, const Packet *pkt, Packet *out_reply_pkt) {
    u32 plen = pkt->payload_len;
    if (!out_reply_pkt || plen < 20u || plen > MC_MAX_PACKET_PAYLOAD ||
        pkt->payload[0] != node->pub_key[0]) {
        return 0u;
    }

    /* MCSP v2.1 read-only spooler_acl hook: runs BEFORE admin ACL, accepts ONLY
     * REQ_TYPE_MCSP_PAGE (0x0A) & REQ_TYPE_MCSP_ACK (0x0C), never grants admin. */
    if (mc_spooler_rx_req && mc_spooler_rx_req(node, pkt, out_reply_pkt)) {
        return 1u;
    }

    u8 src_hash = pkt->payload[1];
    u32 admin_cnt = g_rptr_admin_cnt;
    if (admin_cnt > 16u) admin_cnt = 16u;
    u32 nbr_cnt = node->neighbor_count;
    if (nbr_cnt > NEIGHBOR_MAX) nbr_cnt = NEIGHBOR_MAX;

    u8 secret[32];
    u8 plain[MC_MAX_PACKET_PAYLOAD];
    AdminAclEntry *acl_slot = NULL;
    i32 dec_len = -1;

    /* V-B-006/F-REPCLI-001: admin REQ candidates are ACL entries only (mirrors
     * meshcore-rs search_peers_by_hash); neighbour keys never reach the dispatch below. */
    for (u32 i = 0u; i < admin_cnt; i++) {
        const u8 *cand = g_rptr_admin_acl[i].pub32;
        if (cand[0] != src_hash) continue;
        if (!mc_ed25519_key_exchange(node->prv_key, cand, secret)) continue;
        dec_len = mc_mac_then_decrypt(secret, plain, &pkt->payload[2], plen - 2u);
        if (dec_len >= 5) { acl_slot = &g_rptr_admin_acl[i]; break; }
    }
    if (!acl_slot) return 0u;

    u8 reply[160];
    memset(reply, 0, 64u);
    memcpy(reply, plain, 4u); /* echo sender_ts */
    u32 rlen = 0u;
    u8 req_type = plain[4];

    if (req_type == REQ_TYPE_GET_STATUS) {
        u32 sent_flood  = g_node_stats.sent_flood;
        u32 sent_direct = g_node_stats.sent_direct;
        if (sent_flood == 0u && sent_direct == 0u && node->tx_count != 0u) {
            sent_flood = node->tx_count;
        }
        u32 recv_flood  = g_node_stats.recv_flood;
        u32 recv_direct = g_node_stats.recv_direct;
        if (recv_flood == 0u && recv_direct == 0u && node->rx_count != 0u) {
            recv_flood = node->rx_count;
        }
        u32 direct_dups = g_node_stats.direct_dups;
        u32 flood_dups  = g_node_stats.flood_dups;
        if (direct_dups == 0u && flood_dups == 0u && node->dup_drop_count != 0u) {
            flood_dups = node->dup_drop_count;
        }
        if (direct_dups > 0xFFFFu) direct_dups = 0xFFFFu;
        if (flood_dups  > 0xFFFFu) flood_dups  = 0xFFFFu;

        mc_wr_le16(&reply[4],  node->batt_mv);
        mc_wr_le16(&reply[6],  0u);                                    /* curr_tx_queue_len */
        mc_wr_le16(&reply[8],  (u16)mc_stats_get_noise_floor());       /* noise_floor (i16) */
        mc_wr_le16(&reply[10], (u16)g_node_stats.last_rssi);           /* last_rssi (i16) */
        mc_wr_le32(&reply[12], node->rx_count);                        /* n_packets_recv */
        mc_wr_le32(&reply[16], node->tx_count);                        /* n_packets_sent */
        mc_wr_le32(&reply[20], g_node_stats.tx_air_secs);              /* total_air_time_secs */
        mc_wr_le32(&reply[24], mc_udiv32(node->uptime_ms, 1000u));     /* total_up_time_secs */
        mc_wr_le32(&reply[28], sent_flood);                            /* n_sent_flood */
        mc_wr_le32(&reply[32], sent_direct);                           /* n_sent_direct */
        mc_wr_le32(&reply[36], recv_flood);                            /* n_recv_flood */
        mc_wr_le32(&reply[40], recv_direct);                           /* n_recv_direct */
        mc_wr_le16(&reply[44], g_node_stats.err_events);               /* err_events */
        mc_wr_le16(&reply[46], (u16)g_node_stats.last_snr_x4);         /* last_snr (i16, x4) */
        mc_wr_le16(&reply[48], (u16)direct_dups);                      /* n_direct_dups */
        mc_wr_le16(&reply[50], (u16)flood_dups);                       /* n_flood_dups */
        mc_wr_le32(&reply[52], g_node_stats.rx_air_secs);              /* total_rx_air_time_secs */
        mc_wr_le32(&reply[56], node->err_count);                       /* n_recv_errors */
        rlen = 60u;
    } else if (req_type == REQ_TYPE_GET_TELEMETRY) {
        reply[4] = 1u;
        reply[5] = 116u; /* LPP_VOLTAGE */
        u32 v10 = mc_udiv32((u32)node->batt_mv + 5u, 10u);
        reply[6] = (u8)(v10 >> 8);
        reply[7] = (u8)(v10 & 0xFFu);
        rlen = 8u;
        if (node->temp_valid) {
            reply[8]  = 1u;
            reply[9]  = LPP_TEMPERATURE;
            u16 td = (u16)node->temp_dc;
            reply[10] = (u8)(td >> 8);
            reply[11] = (u8)(td & 0xFFu);
            rlen = 12u;
        }
        if (hal_sensors_poll_lpp) {
            rlen = 4u + hal_sensors_poll_lpp(&reply[4], 140u, rlen - 4u);
        }
    } else if (req_type == REQ_TYPE_GET_ACCESS_LIST) {
        if (!acl_slot || (acl_slot->perm & PERM_ACL_ROLE_MASK) != PERM_ACL_ADMIN ||
            dec_len < 7 || plain[5] != 0u || plain[6] != 0u) {
            return 0u;
        }
        rlen = 4u;
        for (u32 i = 0u; i < admin_cnt; i++) {
            if (g_rptr_admin_acl[i].perm == 0u) continue;
            if (rlen + 7u > 144u) break;
            memcpy(&reply[rlen], g_rptr_admin_acl[i].pub32, 6u);
            reply[rlen + 6u] = g_rptr_admin_acl[i].perm;
            rlen += 7u;
        }
    } else if (req_type == REQ_TYPE_GET_NEIGHBOURS) {
        if (dec_len < 11 || plain[5] != 0u) return 0u;
        u8 req_count  = plain[6];
        u16 offset    = mc_rd_le16(&plain[7]);
        u8 order_by   = plain[9];
        u8 prefix_len = plain[10];
        if (prefix_len > 32u) prefix_len = 32u;

        u8 idx[NEIGHBOR_MAX];
        u32 total = 0u;
        for (u32 i = 0u; i < nbr_cnt; i++) {
            if (node->neighbors[i].last_seen != 0u) {
                idx[total++] = (u8)i;
            }
        }
        for (u32 i = 0u; i + 1u < total; i++) {
            for (u32 j = 0u; j + 1u + i < total; j++) {
                const Neighbor *a = &node->neighbors[idx[j]];
                const Neighbor *b = &node->neighbors[idx[j + 1u]];
                bool swap = false;
                if (order_by == 0u)      swap = (a->last_seen < b->last_seen);
                else if (order_by == 1u) swap = (a->last_seen > b->last_seen);
                else if (order_by == 2u) swap = (a->snr < b->snr);
                else if (order_by == 3u) swap = (a->snr > b->snr);
                if (swap) {
                    u8 t = idx[j];
                    idx[j] = idx[j + 1u];
                    idx[j + 1u] = t;
                }
            }
        }
        mc_wr_le16(&reply[4], (u16)total);
        rlen = 8u;
        u16 results = 0u;
        for (u32 k = offset; k < total && results < req_count; k++) {
            if (rlen + prefix_len + 5u > 138u) break;
            const Neighbor *nb = &node->neighbors[idx[k]];
            if (prefix_len > 0u) {
                memcpy(&reply[rlen], nb->pub_key, prefix_len);
                rlen += prefix_len;
            }
            mc_wr_le32(&reply[rlen], node->rtc_sec - nb->last_seen);
            rlen += 4u;
            reply[rlen++] = (u8)nb->snr;
            results++;
        }
        mc_wr_le16(&reply[6], results);
    } else if (req_type == REQ_TYPE_GET_OWNER_INFO) {
        rlen = 4u;
        mc_buf_puts(reply, 150u, &rlen, OMMESH_FW_VER "\n");
        mc_buf_puts(reply, 150u, &rlen, (const char *)node->node_name);
        mc_buf_putc(reply, 150u, &rlen, '\n');
        mc_buf_puts(reply, 150u, &rlen, (const char *)g_rptr_owner_info);
    } else if (req_type == REQ_TYPE_SUBSCRIBE) {
        u32 n = mc_telem_handle_sub(node, (const u8 *)acl_slot, &plain[5], (u32)dec_len - 5u, &reply[4]);
        if (n == 0u) return 0u;
        rlen = 4u + n;
    } else if (req_type == REQ_TYPE_UNSUBSCRIBE) {
        u32 n = mc_telem_handle_unsub(node, (const u8 *)acl_slot, &reply[4]);
        if (n == 0u) return 0u;
        rlen = 4u + n;
    } else if (req_type == MCEP_OPCODE) {
        if (dec_len < 6) return 0u;
        u8 subcmd = plain[5];
        if (subcmd == MCEP_SUB_INFO) {
            if (!mc_mcep_handle_cmd) return 0u;
            u32 n = mc_mcep_handle_cmd(node, &plain[4], 2u, &reply[4], 120u);
            if (n < 2u || reply[4] != MCEP_OPCODE) return 0u;
            /* Strip leading 0x70 */
            memmove(&reply[4], &reply[5], n - 1u);
            rlen = 4u + (n - 1u);
        } else if (subcmd == MCEP_SUB_ACL_PAGE) {
            if (!acl_slot || (acl_slot->perm & PERM_ACL_ROLE_MASK) != PERM_ACL_ADMIN) {
                return 0u;
            }
            u8 off = (dec_len >= 7) ? plain[6] : 0u;
            u8 total = 0u;
            for (u32 i = 0u; i < admin_cnt; i++) {
                if (g_rptr_admin_acl[i].perm != 0u) total++;
            }
            reply[4] = MCEP_SUB_ACL_PAGE;
            reply[5] = total;
            rlen = 7u;
            u8 returned = 0u;
            u8 active_seen = 0u;
            for (u32 i = 0u; i < admin_cnt; i++) {
                if (g_rptr_admin_acl[i].perm == 0u) continue;
                if (active_seen >= off) {
                    if (rlen + 7u > 144u) break;
                    memcpy(&reply[rlen], g_rptr_admin_acl[i].pub32, 6u);
                    reply[rlen + 6u] = g_rptr_admin_acl[i].perm;
                    rlen += 7u;
                    returned++;
                }
                active_seen++;
            }
            reply[6] = returned;
        } else {
            return 0u;
        }
    } else if (req_type >= REQ_TYPE_OTA_BEGIN && req_type <= REQ_TYPE_OTA_MANIFEST) {
        if (!acl_slot || (acl_slot->perm & PERM_ACL_ROLE_MASK) != PERM_ACL_ADMIN ||
            !mc_ota_dispatch_active) {
            return 0u;
        }
        /* H1/H2: Over LoRa, unsigned OTA is never allowed ("none over LoRa");
         * require a pinned root key before opening or committing an OTA session. */
        if ((req_type == REQ_TYPE_OTA_BEGIN || req_type == REQ_TYPE_OTA_COMMIT) &&
            g_rptr_ota_policy.root_cnt == 0u) {
            reply[4] = (u8)OTA_ERR_UNSIGNED;
            rlen = 5u;
        } else {
            const u8 *ota_in = &plain[5];
            u32 ota_in_len = (u32)dec_len - 5u;
            u8 safe_commit = 0u;
            if (req_type == REQ_TYPE_OTA_COMMIT) {
                /* H1: remote LoRa peers cannot request OTA_COMMIT_ALLOW_NO_ROLLBACK */
                safe_commit = (ota_in_len > 0u) ? (u8)(ota_in[0] & (u8)~OTA_COMMIT_ALLOW_NO_ROLLBACK) : 0u;
                ota_in = &safe_commit;
                ota_in_len = (ota_in_len > 0u) ? 1u : 0u;
            }
            u32 n = mc_ota_dispatch_active(req_type, ota_in, ota_in_len, &reply[4], 140u);
            if (n == 0u) {
                out_reply_pkt->payload_len = 0u;
                return 1u;
            }
            rlen = 4u + n;
        }
    } else {
        return 0u;
    }

    /* If incoming REQ was flood, return MC_PT_PATH + embedded MC_PT_RESPONSE */
    u8 route = pkt->header & MC_PH_ROUTE_MASK;
    if (route <= 1u) {
        u8 pl = pkt->path_len;
        u32 hsz_m1 = (u32)(pl >> 6);
        if (hsz_m1 < 3u) {
            u32 pbytes = (hsz_m1 + 1u) * (u32)(pl & MC_PATH_HASH_COUNT_MASK);
            if (pbytes + rlen + 2u <= 158u) {
                u8 path_plain[160];
                path_plain[0] = pl;
                if (pbytes > 0u) memcpy(&path_plain[1], pkt->path, pbytes);
                path_plain[1u + pbytes] = MC_PT_RESPONSE;
                memcpy(&path_plain[2u + pbytes], reply, rlen);
                send_encrypted_pkt(node, secret, acl_slot->pub32[0],
                                   (u8)((MC_PT_PATH << MC_PH_TYPE_SHIFT) | MC_ROUTE_FLOOD),
                                   path_plain, 2u + pbytes + rlen, out_reply_pkt);
                return 1u;
            }
        }
    }

    u8 r_plen = 0u;
    u8 r_route = direct_or_flood_route(pkt, &r_plen);
    send_encrypted_pkt(node, secret, acl_slot->pub32[0],
                       (u8)((MC_PT_RESPONSE << MC_PH_TYPE_SHIFT) | r_route),
                       reply, rlen, out_reply_pkt);
    out_reply_pkt->path_len = r_plen;
    return 1u;
}

u32 mc_repeater_rx_admin_pkt(NodeState *node, const Packet *pkt,
                             Packet *out_reply_pkt, Packet *out_ack_pkt) {
    if (!node || !pkt) return 0u;
    if (out_reply_pkt) out_reply_pkt->payload_len = 0u;
    if (out_ack_pkt)   out_ack_pkt->payload_len   = 0u;

    u8 ptype = (u8)((pkt->header >> MC_PH_TYPE_SHIFT) & MC_PH_TYPE_MASK);
    switch (ptype) {
        case MC_PT_ANON_REQ: return handle_anon_req(node, pkt, out_reply_pkt);
        case MC_PT_PATH:     return handle_cli_return_path(node, pkt);
        case MC_PT_TXT_MSG:  return handle_txt_msg(node, pkt, out_reply_pkt, out_ack_pkt);
        case MC_PT_REQ:      return handle_req(node, pkt, out_reply_pkt);
        case MC_PT_CONTROL:  return handle_control(node, pkt, out_reply_pkt);
        default:             return 0u;
    }
}
