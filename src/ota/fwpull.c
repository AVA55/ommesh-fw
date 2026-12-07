/* ============================================================================
 * MeshCore Shared Freestanding C — Autonomous Mesh Firmware Puller (`fwpull`)
 * Shared by Companion & Repeater across ARM (nRF52840), RV32 (ESP32-C6), and
 * Xtensa (ESP32-S3). 100% wire-compatible with meshcore-rs fwpull.rs and
 * autoupdate.rs:
 *   - Local FlashFwStore streaming (zero LoRa airtime when Wi-Fi online)
 *   - LoRa direct 0-hop FW_QUERY (0x1C) -> FW_GET (0x1D) pull with adaptive
 *     RTT timeout, PendingTags[6], pause/resume, and multi-neighbor failover
 *   - Verifies Ed25519 root + optional owner key via REQ_TYPE_OTA_MANIFEST
 *     BEFORE downloading the delta patch
 * ============================================================================ */
#include "mc_core.h"
#include "mc_comp.h"
#include "mc_ota.h"

/* Optional weak UI/storage hooks (minimal QEMU suites may omit them) */
extern u32 g_ui_ota_state    __attribute__((weak));
extern u32 g_ui_ota_decision __attribute__((weak));
extern u32 g_ui_ota_done     __attribute__((weak));
extern u32 g_ui_ota_total __attribute__((weak));
extern u8  g_ui_ota_ver[32] __attribute__((weak));
extern u8  g_ui_ota_chk __attribute__((weak));
extern u8  g_comp_ts_dirty __attribute__((weak));
extern u8  g_comp_ota_owners[128] __attribute__((weak));
extern u32 g_comp_contact_cnt __attribute__((weak));
extern CompContact g_comp_contacts[COMP_MAX_CONTACTS] __attribute__((weak));

#define FWP_FIRST_CHECK_MS    (10u * 60000u)
#define FWP_CHECK_EVERY_MS    (12u * 3600000u)
#define FWP_RETRY_LATER_MS    3600000u
#define FWP_RESUME_RETRY_MS   (5u * 60000u)
#define FWP_MAX_RESUME_ROUNDS 24u
#define FWP_ANSWER_WAIT_MS    8000u
#define FWP_MAX_BASE_WAIT_MS  30000u
#define FWP_MAX_RETRY_WAIT_MS 60000u
#define FWP_QUERY_TRIES_RPTR  2u
#define FWP_QUERY_TRIES_COMP  4u
#define FWP_PIECE_TRIES       6u
#define FWP_GAP_COMP_MS       1200u
#define FWP_GAP_RPTR_MS       2500u
#define FWP_INSTALL_WAIT_MS   30000u
#define FWP_MAX_CANDS         4u
#define FWP_PENDING_MAX       6u
#define FWP_HEAD_CAP          1088u

enum {
    FWP_STEP_SLEEP   = 0,
    FWP_STEP_LOAD    = 1, /* streaming pieces from local FlashFwStore */
    FWP_STEP_QUERY   = 2, /* waiting for LoRa 0x1C FW_QUERY reply */
    FWP_STEP_GET     = 3, /* waiting for LoRa 0x1D FW_GET reply */
    FWP_STEP_READY   = 4, /* downloaded & verified, awaiting fw install */
    FWP_STEP_INSTALL = 5, /* waiting for active neighbor serve to finish */
};

enum {
    FWP_HAND_NONE   = 0,
    FWP_HAND_CHECK  = 1,
    FWP_HAND_UPDATE = 2,
};

typedef struct {
    u8   active;
    u8   started;
    u8   channel;
    u8   _pad;
    u32  file_len;
    u32  head_len;
    u32  patch_off;
    u8   head[FWP_HEAD_CAP];
    FwDeltaHeader hdr;
} FwLoader;

typedef struct {
    u8   inited;
    u8   is_repeater;
    u8   step;
    u8   by_hand;
    u8   fresh;
    u8   server_down;
    u8   tries;
    u8   resume_rounds;
    u8   cand_cnt;
    u8   cand_idx;
    u8   pending_len;
    u8   has_resume;

    u32  at_ms;
    u32  wait_ms;
    u32  nonce_ctr;
    u32  file_id;
    u32  file_len;
    u32  get_offset;
    u32  rel_counter;
    u32  owned_session;

    u32  res_file_id;
    u32  res_file_len;
    u32  res_counter;
    u32  res_offset;
    u32  res_session;

    u32  pending_tags[FWP_PENDING_MAX];
    u32  pending_sent[FWP_PENDING_MAX];

    u8   peer_pub[32];
    u8   peer_secret[32];
    u8   cands[FWP_MAX_CANDS][32];

    char rel_ver[32];
    char status_line[96];

    FwLoader loader;
} FwPullState;

static FwPullState g_fwp;

/* ============================================================================
 * Helpers: Status Formatting, PendingTags, Adaptive RTT & Own Query
 * ============================================================================ */
static void fwp_set_status(const char *s) {
    u32 i = 0u;
    while (s && s[i] != '\0' && i < sizeof(g_fwp.status_line) - 1u) {
        g_fwp.status_line[i] = s[i];
        i++;
    }
    g_fwp.status_line[i] = '\0';
}

static void fwp_set_progress_status(const char *pfx, u32 done, u32 total) {
    u32 pos = 0u;
    const u32 cap = sizeof(g_fwp.status_line) - 1u;
    mc_buf_puts((u8 *)g_fwp.status_line, cap, &pos, pfx);
    if (g_fwp.rel_ver[0]) {
        mc_buf_puts((u8 *)g_fwp.status_line, cap, &pos, g_fwp.rel_ver);
        mc_buf_puts((u8 *)g_fwp.status_line, cap, &pos, " #");
        mc_buf_put_u32((u8 *)g_fwp.status_line, cap, &pos, g_fwp.rel_counter);
        mc_buf_putc((u8 *)g_fwp.status_line, cap, &pos, ' ');
    }
    if (total > 0u) {
        u32 pct = mc_udiv32(done * 100u, total);
        if (pct > 100u) pct = 100u;
        mc_buf_put_u32((u8 *)g_fwp.status_line, cap, &pos, pct);
        mc_buf_putc((u8 *)g_fwp.status_line, cap, &pos, '%');
    }
    g_fwp.status_line[pos] = '\0';

    u32 *u_done  = (u32 *)mc_weak_ptr(&g_ui_ota_done);
    u32 *u_total = (u32 *)mc_weak_ptr(&g_ui_ota_total);
    if (u_done)  *u_done  = done;
    if (u_total) *u_total = total;
}

static void fwp_set_ui_chk(u8 code) {
    u8 *p = (u8 *)mc_weak_ptr(&g_ui_ota_chk);
    u8 *d = (u8 *)mc_weak_ptr(&g_comp_ts_dirty);
    if (p) *p = code;
    if (d) *d = 1u;
}

static void fwp_tags_clear(void) {
    g_fwp.pending_len = 0u;
}

static void fwp_tags_push(u32 tag, u32 now_ms) {
    if (g_fwp.pending_len < FWP_PENDING_MAX) {
        u32 n = g_fwp.pending_len++;
        g_fwp.pending_tags[n] = tag;
        g_fwp.pending_sent[n] = now_ms;
    } else {
        for (u32 i = 0u; i + 1u < FWP_PENDING_MAX; i++) {
            g_fwp.pending_tags[i] = g_fwp.pending_tags[i + 1u];
            g_fwp.pending_sent[i] = g_fwp.pending_sent[i + 1u];
        }
        g_fwp.pending_tags[FWP_PENDING_MAX - 1u] = tag;
        g_fwp.pending_sent[FWP_PENDING_MAX - 1u] = now_ms;
    }
}

static i32 fwp_tags_rtt(u32 tag, u32 now_ms) {
    for (u32 i = 0u; i < g_fwp.pending_len; i++) {
        if (g_fwp.pending_tags[i] == tag) {
            return (i32)(now_ms - g_fwp.pending_sent[i]);
        }
    }
    return -1;
}

static u32 fwp_adapt_wait_ms(u32 current, u32 rtt_ms) {
    u32 base = (current < FWP_ANSWER_WAIT_MS) ? FWP_ANSWER_WAIT_MS : current;
    u32 target = rtt_ms + 4000u;
    if (target < FWP_ANSWER_WAIT_MS) target = FWP_ANSWER_WAIT_MS;
    if (target > FWP_MAX_BASE_WAIT_MS) target = FWP_MAX_BASE_WAIT_MS;
    if (target >= base) return target;
    u32 decayed = (base * 3u) >> 2;
    return (decayed > target) ? decayed : target;
}

static u32 fwp_retry_wait_ms(u32 base_ms, u32 attempt, u32 is_piece) {
    if (!is_piece) return FWP_ANSWER_WAIT_MS;
    u32 w = (base_ms < FWP_ANSWER_WAIT_MS) ? FWP_ANSWER_WAIT_MS : base_ms;
    for (u32 i = 1u; i < attempt; i++) {
        w = (w * 3u) >> 1;
        if (w > FWP_MAX_RETRY_WAIT_MS) {
            w = FWP_MAX_RETRY_WAIT_MS;
            break;
        }
    }
    return w;
}

static u32 fwp_next_tag(const NodeState *node, u32 now_ms) {
    g_fwp.nonce_ctr++;
    u8 seed[40];
    mc_wr_le32(seed + 0u, g_fwp.nonce_ctr);
    mc_wr_le32(seed + 4u, now_ms);
    memcpy(seed + 8u, node->pub_key, 32u);
    u8 h[32];
    mc_sha256(seed, 40u, h);
    u32 tag = mc_rd_le32(h);
    return (tag != 0u) ? tag : 1u;
}

/* Probe own board/role/counter/running image & slot capacity via REQ_TYPE_OTA_INFO */
static u32 fwp_build_own_query(const NodeState *node, void *ota_sess, u32 for_lora, FwQuery *q,
                               u32 *out_roots_cnt, u32 *out_slot_cap) {
    if (!node || !ota_sess || !q) return 0u;
    u8 info[72];
    u32 ilen = mc_ota_handle_req(ota_sess, (u8)REQ_TYPE_OTA_INFO, NULL, 0u, info, sizeof(info));
    if (ilen < 26u || info[0] == 0u) return 0u;

    u32 slot_cap = mc_rd_le32(info + 1u);
    const u8 *tail = info + ilen - 20u;
    u32 run_len  = mc_rd_le32(tail + 0u);
    u8  board    = tail[12];
    u8  role     = tail[13];
    u32 counter  = mc_rd_le32(tail + 14u);
    u32 roots    = tail[18];
    u32 owners   = tail[19];

    if (out_roots_cnt) *out_roots_cnt = roots;
    if (out_slot_cap)  *out_slot_cap  = slot_cap;
    if (run_len == 0u) return 0u;

    memset(q, 0, sizeof(*q));
    q->board    = board;
    q->role     = role;
    q->counter  = counter;
    q->base_len = run_len;
    memcpy(q->base_sha8, tail + 4u, 8u);
    q->channel  = g_cli_prefs.fw_channel ? 1u : 0u;
    q->fresh    = g_fwp.fresh;

    if (owners > 0u) {
        const u8 *own = g_fwp.is_repeater
                            ? (const u8 *)mc_weak_ptr(g_rptr_ota_owners)
                            : (const u8 *)mc_weak_ptr(g_comp_ota_owners);
        if (own) memcpy(q->owner8, own, 8u);
    }

    u32 max_file = slot_cap;
    if (for_lora && g_fwp.by_hand != FWP_HAND_UPDATE && max_file > FWSHARE_MAX_LORA_FILE) {
        max_file = FWSHARE_MAX_LORA_FILE;
    }
    /* On nRF52840 in-place boards, cap below 2/3 of staging if smaller */
#if defined(ARCH_ARM)
    if (node->board_id != BOARD_TECHO) {
        u32 cap23 = mc_udiv32(slot_cap * 2u, 3u);
        if (max_file > cap23) max_file = cap23;
    }
#endif
    q->max_file = max_file;
    return 1u;
}

/* ============================================================================
 * Delta Loader (exact port of fwshare.rs::Loader)
 * ============================================================================ */
static void fwp_loader_reset(u32 file_len, u8 channel) {
    memset(&g_fwp.loader, 0, sizeof(g_fwp.loader));
    g_fwp.loader.active   = 1u;
    g_fwp.loader.channel  = channel;
    g_fwp.loader.file_len = file_len;
}

static u32 fwp_loader_want(u32 offset) {
    if (offset >= g_fwp.loader.file_len) return 0u;
    u32 rem = g_fwp.loader.file_len - offset;
    return (rem < FWSHARE_PIECE_LEN) ? rem : FWSHARE_PIECE_LEN;
}

/* Returns: >0 = next offset to fetch, 0 = download complete (ready for COMMIT), -1 = error */
static i32 fwp_loader_feed(void *ota_sess, u32 offset, const u8 *piece, u32 piece_len) {
    FwLoader *ld = &g_fwp.loader;
    u32 want = fwp_loader_want(offset);
    if (want == 0u || piece_len < want) {
        fwp_set_status("short piece");
        return -1;
    }

    u32 next = offset + want;
    if (!ld->started) {
        if (ld->head_len + want > sizeof(ld->head)) {
            fwp_set_status("header too large");
            return -1;
        }
        memcpy(ld->head + ld->head_len, piece, want);
        ld->head_len += want;

        i32 need = mc_fwshare_delta_header_size(ld->head, ld->head_len);
        if (need < 0) {
            fwp_set_status("not a delta file");
            return -1;
        }
        if (need == 0 || ld->head_len < (u32)need) {
            return (next < ld->file_len) ? (i32)next : -1;
        }

        if (!mc_fwshare_parse_delta_header(ld->head, ld->head_len, &ld->hdr)) {
            fwp_set_status("bad delta header");
            return -1;
        }
        const ReleaseManifest *m = &ld->hdr.manifest;
        u8 is_dev = (m->flags & 1u) ? 1u : 0u;
        if (is_dev && ld->channel == 0u) {
            fwp_set_status("dev release refused on stable");
            return -1;
        }

        /* 1. Feed envelope via REQ_TYPE_OTA_MANIFEST in 128B pieces */
        u32 env_len = ld->hdr.envelope_len;
        u8 req[140];
        u8 rsp[16];
        for (u32 off = 0u; off < env_len; off += 128u) {
            u32 plen = env_len - off;
            if (plen > 128u) plen = 128u;
            mc_wr_le16(req + 0u, (u16)off);
            mc_wr_le16(req + 2u, (u16)env_len);
            req[4] = (u8)plen;
            memcpy(req + 5u, ld->head + off, plen);
            u32 rlen = mc_ota_handle_req(ota_sess, (u8)REQ_TYPE_OTA_MANIFEST, req, 5u + plen, rsp, sizeof(rsp));
            if (rlen < 1u || rsp[0] != (u8)OTA_ERR_OK) {
                fwp_set_status("release refused");
                return -1;
            }
        }

        /* 2. Open delta session via REQ_TYPE_OTA_BEGIN (flags = ZLIB|DELTA = 0x03).
         * Autonomous pull is already authorized by fw.auto / user trigger, so bypass push-OTA prompt. */
        u32 *dec_p = (u32 *)mc_weak_ptr(&g_ui_ota_decision);
        if (dec_p) *dec_p = OTA_DECISION_ACCEPT;
        u32 patch_off = env_len + 36u;
        if (patch_off >= ld->file_len) {
            fwp_set_status("truncated delta");
            return -1;
        }
        u32 patch_len = ld->file_len - patch_off;
        mc_wr_le32(req + 0u, patch_len);
        memcpy(req + 4u, m->image_sha256, 32u);
        mc_wr_le16(req + 36u, (u16)FWSHARE_PIECE_LEN);
        req[38] = 0x03u; /* ZLIB | DELTA */
        mc_wr_le32(req + 39u, m->image_len);
        mc_wr_le32(req + 43u, ld->hdr.base_len);
        memcpy(req + 47u, ld->hdr.base_sha256, 32u);
        u32 rlen = mc_ota_handle_req(ota_sess, (u8)REQ_TYPE_OTA_BEGIN, req, 79u, rsp, sizeof(rsp));
        if (rlen < 1u || rsp[0] != (u8)OTA_ERR_OK) {
            fwp_set_status("begin refused");
            return -1;
        }

        g_fwp.owned_session = mc_ota_claim_owner(ota_sess);
        ld->patch_off = patch_off;
        ld->started   = 1u;
        next = patch_off;
    } else {
        if (offset < ld->patch_off) {
            fwp_set_status("piece out of order");
            return -1;
        }
        u32 idx = mc_udiv32(offset - ld->patch_off, FWSHARE_PIECE_LEN);
        u8 req[2u + FWSHARE_PIECE_LEN];
        u8 rsp[8];
        mc_wr_le16(req, (u16)idx);
        memcpy(req + 2u, piece, want);
        mc_ota_handle_req(ota_sess, (u8)REQ_TYPE_OTA_DATA, req, 2u + want, rsp, sizeof(rsp));
    }

    if (next < ld->file_len) {
        return (i32)next;
    }

    /* Verify all chunks received via REQ_TYPE_OTA_STATUS */
    u8 sreq[2] = { 0u, 0u };
    u8 srsp[32];
    u32 slen = mc_ota_handle_req(ota_sess, (u8)REQ_TYPE_OTA_STATUS, sreq, 2u, srsp, sizeof(srsp));
    if (slen >= 5u && srsp[0] == (u8)OTA_ERR_OK &&
        mc_rd_le16(srsp + 1u) == mc_rd_le16(srsp + 3u)) {
        return 0;
    }
    fwp_set_status("missing pieces");
    return -1;
}

/* ============================================================================
 * Candidate Repeater Selection & LoRa ANON_REQ Packet Building
 * ============================================================================ */
static void fwp_collect_candidates(const NodeState *node) {
    g_fwp.cand_cnt = 0u;
    g_fwp.cand_idx = 0u;

    const u8 *src_pfx = g_cli_prefs.fw_source;
    u32 src_len = g_cli_prefs.fw_source_len;

    i32 scores[FWP_MAX_CANDS];
    for (u32 i = 0u; i < FWP_MAX_CANDS; i++) scores[i] = -32768;

    /* 1. Direct 0-hop repeater neighbors in node->neighbors[] */
    u32 ncnt = node->neighbor_count;
    if (ncnt > NEIGHBOR_MAX) ncnt = NEIGHBOR_MAX;
    for (u32 i = 0u; i < ncnt; i++) {
        const Neighbor *nb = &node->neighbors[i];
        if (nb->hops != 0u) continue;
        if (src_len > 0u) {
            if (memcmp(nb->pub_key, src_pfx, src_len) != 0) continue;
        } else {
            if ((nb->flags & 0x0Fu) != MC_ADV_TYPE_REPEATER) continue;
        }
        i32 sc = (i32)nb->snr + 256;
        /* Insert sorted descending by score */
        for (u32 pos = 0u; pos < FWP_MAX_CANDS; pos++) {
            if (pos < g_fwp.cand_cnt && memcmp(g_fwp.cands[pos], nb->pub_key, 32u) == 0) break;
            if (pos >= g_fwp.cand_cnt || sc > scores[pos]) {
                if (g_fwp.cand_cnt < FWP_MAX_CANDS) g_fwp.cand_cnt++;
                for (u32 k = g_fwp.cand_cnt - 1u; k > pos; k--) {
                    memcpy(g_fwp.cands[k], g_fwp.cands[k - 1u], 32u);
                    scores[k] = scores[k - 1u];
                }
                memcpy(g_fwp.cands[pos], nb->pub_key, 32u);
                scores[pos] = sc;
                break;
            }
        }
    }

    /* 2. On Companion (or if contacts linked), also check 0-hop repeater contacts */
    const u32 *ccnt_p = (const u32 *)mc_weak_ptr(&g_comp_contact_cnt);
    const CompContact *carr = (const CompContact *)mc_weak_ptr(g_comp_contacts);
    if (ccnt_p && carr) {
        u32 ccnt = *ccnt_p;
        if (ccnt > COMP_MAX_CONTACTS) ccnt = COMP_MAX_CONTACTS;
        for (u32 i = 0u; i < ccnt; i++) {
            const CompContact *c = &carr[i];
            if (c->type != MC_ADV_TYPE_REPEATER) continue;
            if (src_len > 0u) {
                if (memcmp(c->pub_key, src_pfx, src_len) != 0) continue;
            } else if (c->out_path_len != 0u) {
                continue;
            }
            u32 dup = 0u;
            for (u32 j = 0u; j < g_fwp.cand_cnt; j++) {
                if (memcmp(g_fwp.cands[j], c->pub_key, 32u) == 0) { dup = 1u; break; }
            }
            if (dup) continue;
            if (g_fwp.cand_cnt < FWP_MAX_CANDS) {
                memcpy(g_fwp.cands[g_fwp.cand_cnt], c->pub_key, 32u);
                scores[g_fwp.cand_cnt] = 0;
                g_fwp.cand_cnt++;
            }
        }
    }
}

static u32 fwp_select_next_candidate(const NodeState *node) {
    while (g_fwp.cand_idx < g_fwp.cand_cnt) {
        const u8 *pub = g_fwp.cands[g_fwp.cand_idx++];
        if (mc_ed25519_key_exchange(node->prv_key, pub, g_fwp.peer_secret)) {
            memcpy(g_fwp.peer_pub, pub, 32u);
            return 1u;
        }
    }
    return 0u;
}

static u32 fwp_build_anon_pkt(const NodeState *node, u32 now_ms, u8 kind,
                              const u8 *body, u32 body_len, Packet *out_pkt) {
    if (!out_pkt || body_len > 100u) return 0u;
    u32 tag = fwp_next_tag(node, now_ms);
    u8 plain[120];
    mc_wr_le32(plain + 0u, tag);
    plain[4] = kind;
    plain[5] = 0u; /* reply_path_len = 0 (direct 0-hop) */
    if (body_len > 0u) memcpy(plain + 6u, body, body_len);

    memset(out_pkt, 0, PKT_OFF_PATH);
    out_pkt->header = (u8)((MC_PT_ANON_REQ << MC_PH_TYPE_SHIFT) | MC_ROUTE_DIRECT);
    out_pkt->path_len = 0u;
    out_pkt->payload[0] = g_fwp.peer_pub[0];
    memcpy(out_pkt->payload + 1u, node->pub_key, 32u);
    u32 elen = mc_encrypt_then_mac(g_fwp.peer_secret, out_pkt->payload + 33u, plain, 6u + body_len);
    if (elen == 0u) return 0u;
    out_pkt->payload_len = (u16)(33u + elen);

    fwp_tags_push(tag, now_ms);
    return 1u;
}

/* ============================================================================
 * Session Control: Pause / Reset / Finish / Commit
 * ============================================================================ */
static void fwp_abort_owned(void *ota_sess) {
    if (ota_sess && g_fwp.owned_session != 0u && mc_ota_owns_session(ota_sess, g_fwp.owned_session)) {
        u8 rsp[8];
        mc_ota_handle_req(ota_sess, (u8)REQ_TYPE_OTA_ABORT, NULL, 0u, rsp, sizeof(rsp));
    }
    g_fwp.owned_session = 0u;
    g_fwp.has_resume    = 0u;
}

static void fwp_record_resume(void *ota_sess, u32 offset) {
    if (g_fwp.loader.started && g_fwp.owned_session != 0u &&
        mc_ota_owns_session(ota_sess, g_fwp.owned_session)) {
        g_fwp.has_resume   = 1u;
        g_fwp.res_file_id  = g_fwp.file_id;
        g_fwp.res_file_len = g_fwp.file_len;
        g_fwp.res_counter  = g_fwp.rel_counter;
        g_fwp.res_offset   = offset;
        g_fwp.res_session  = g_fwp.owned_session;
    }
}

static u32 fwp_prepare_loader(void *ota_sess, u32 id, u32 len, u32 counter, u8 channel) {
    if (g_fwp.has_resume &&
        g_fwp.res_file_id == id &&
        g_fwp.res_file_len == len &&
        g_fwp.res_counter == counter &&
        mc_ota_owns_session(ota_sess, g_fwp.res_session)) {
        return g_fwp.res_offset;
    }
    fwp_abort_owned(ota_sess);
    fwp_loader_reset(len, channel);
    return 0u;
}

static void fwp_pause(void *ota_sess, u32 now_ms, const char *why) {
    if (g_fwp.step == FWP_STEP_GET && g_fwp.loader.started &&
        g_fwp.resume_rounds < FWP_MAX_RESUME_ROUNDS) {
        fwp_record_resume(ota_sess, g_fwp.get_offset);
        g_fwp.resume_rounds++;
        g_fwp.step  = FWP_STEP_SLEEP;
        g_fwp.at_ms = now_ms + FWP_RESUME_RETRY_MS;
        fwp_set_status(why ? why : "paused");
    } else {
        fwp_abort_owned(ota_sess);
        g_fwp.step    = FWP_STEP_SLEEP;
        g_fwp.by_hand = FWP_HAND_NONE;
        g_fwp.at_ms   = now_ms + FWP_RETRY_LATER_MS;
        fwp_set_status(why ? why : "retry later");
    }
    fwp_tags_clear();
}

static u32 fwp_do_commit(NodeState *node, void *ota_sess, u32 now_ms) {
    if (!ota_sess || g_fwp.owned_session == 0u ||
        !mc_ota_owns_session(ota_sess, g_fwp.owned_session)) {
        fwp_set_status("session taken over");
        g_fwp.step    = FWP_STEP_SLEEP;
        g_fwp.by_hand = FWP_HAND_NONE;
        g_fwp.at_ms   = now_ms + FWP_RETRY_LATER_MS;
        return 0u;
    }
    u8 allow_nrb = 0u;
#if defined(ARCH_ARM)
    if (node && node->board_id != BOARD_TECHO) allow_nrb = 1u;
#else
    (void)node;
#endif
    u8 rsp[8];
    u32 rlen = mc_ota_handle_req(ota_sess, (u8)REQ_TYPE_OTA_COMMIT, &allow_nrb, 1u, rsp, sizeof(rsp));
    if (rlen >= 1u && rsp[0] == (u8)OTA_ERR_OK) {
        g_fwp.owned_session = 0u;
        g_fwp.has_resume    = 0u;
        g_fwp.by_hand       = FWP_HAND_NONE;
        g_fwp.step          = FWP_STEP_SLEEP;
        g_fwp.at_ms         = now_ms + FWP_CHECK_EVERY_MS;
        if (node) node->flags |= (u16)NODE_FLAG_REBOOT;
        fwp_set_status("installing: restarting");
        return 1u;
    }
    fwp_abort_owned(ota_sess);
    g_fwp.step    = FWP_STEP_SLEEP;
    g_fwp.by_hand = FWP_HAND_NONE;
    g_fwp.at_ms   = now_ms + FWP_RETRY_LATER_MS;
    fwp_set_status("commit failed");
    return 0u;
}

static void fwp_on_download_done(NodeState *node, void *ota_sess, u32 now_ms) {
    g_fwp.has_resume = 0u;
    fwp_tags_clear();
    u32 want_install = (g_fwp.by_hand == FWP_HAND_UPDATE || g_cli_prefs.fw_mode == 2u) ? 1u : 0u;
    if (want_install) {
        u32 now_sec = mc_udiv32(now_ms, 1000u);
        if (g_fwp.is_repeater && mc_fwstore_any_active_transfer(now_sec)) {
            g_fwp.step  = FWP_STEP_INSTALL;
            g_fwp.at_ms = now_ms + FWP_INSTALL_WAIT_MS;
            fwp_set_status("ready (waiting for neighbour)");
            return;
        }
        fwp_do_commit(node, ota_sess, now_ms);
    } else {
        g_fwp.step    = FWP_STEP_READY;
        g_fwp.by_hand = FWP_HAND_NONE;
        fwp_set_progress_status("ready: ", g_fwp.file_len, g_fwp.file_len);
        fwp_set_ui_chk(OTA_CHK_AVAILABLE);
    }
}

/* ============================================================================
 * Public API
 * ============================================================================ */
void mc_fwpull_init(u32 now_ms, u8 is_repeater) {
    memset(&g_fwp, 0, sizeof(g_fwp));
    g_fwp.inited      = 1u;
    g_fwp.is_repeater = is_repeater ? 1u : 0u;
    g_fwp.step        = FWP_STEP_SLEEP;
    g_fwp.at_ms       = now_ms + FWP_FIRST_CHECK_MS;
    g_fwp.wait_ms     = FWP_ANSWER_WAIT_MS;
    fwp_set_status("idle");
}

u32 mc_fwpull_trigger(void *node_p, void *ota_sess, u32 now_ms, u32 install_after) {
    NodeState *node = (NodeState *)node_p;
    if (!g_fwp.inited) mc_fwpull_init(now_ms, (node && node->role == MC_ADV_TYPE_REPEATER) ? 1u : 0u);

    u32 roots = 0u, slot_cap = 0u;
    FwQuery q;
    if (!fwp_build_own_query(node, ota_sess, 0u, &q, &roots, &slot_cap) || roots == 0u) {
        fwp_set_ui_chk(OTA_CHK_NO_ROOT);
        fwp_set_status("no root key");
        return 0u;
    }

    if (g_fwp.step == FWP_STEP_READY || g_fwp.step == FWP_STEP_INSTALL) {
        if (install_after) {
            return fwp_do_commit(node, ota_sess, now_ms);
        }
        return 1u;
    }
    if (g_fwp.step != FWP_STEP_SLEEP) {
        if (install_after) g_fwp.by_hand = FWP_HAND_UPDATE;
        return 1u;
    }

    g_fwp.by_hand       = install_after ? FWP_HAND_UPDATE : FWP_HAND_CHECK;
    g_fwp.at_ms         = now_ms;
    g_fwp.resume_rounds = 0u;
    g_fwp.fresh         = 1u;
    g_fwp.server_down   = 0u;
    if (mc_fwstore_is_ready()) {
        mc_fwstore_refresh(&q, mc_udiv32(now_ms, 1000u));
    }
    fwp_set_status("checking");
    fwp_set_ui_chk(OTA_CHK_CHECKING);
    return 1u;
}

u32 mc_fwpull_install_now(void *node_p, void *ota_sess, u8 *resp, u32 cap) {
    NodeState *node = (NodeState *)node_p;
    u32 pos = 0u;
    if (g_fwp.step == FWP_STEP_READY || g_fwp.step == FWP_STEP_INSTALL) {
        if (fwp_do_commit(node, ota_sess, node ? node->uptime_ms : 0u)) {
            mc_buf_puts(resp, cap, &pos, "OK - installing ");
            mc_buf_puts(resp, cap, &pos, g_fwp.rel_ver[0] ? g_fwp.rel_ver : "update");
            mc_buf_puts(resp, cap, &pos, ": restarting");
        } else {
            mc_buf_puts(resp, cap, &pos, "Error: ");
            mc_buf_puts(resp, cap, &pos, g_fwp.status_line);
        }
        return pos;
    }
    if (g_fwp.step == FWP_STEP_LOAD || g_fwp.step == FWP_STEP_GET) {
        mc_buf_puts(resp, cap, &pos, "Error: not downloaded yet: ");
        mc_buf_puts(resp, cap, &pos, g_fwp.status_line);
        return pos;
    }
    mc_buf_puts(resp, cap, &pos, "Error: nothing downloaded: fw check first");
    return pos;
}

void mc_fwpull_abort_if_off(void *ota_sess) {
    if (g_cli_prefs.fw_mode == 0u && g_fwp.by_hand == FWP_HAND_NONE &&
        g_fwp.step != FWP_STEP_READY && g_fwp.step != FWP_STEP_INSTALL) {
        fwp_abort_owned(ota_sess);
        g_fwp.step = FWP_STEP_SLEEP;
        fwp_tags_clear();
        fwp_set_status("off");
    }
}

u32 mc_fwpull_format_status(u8 *out, u32 cap) {
    if (!out || cap == 0u) return 0u;
    u32 pos = 0u;
    if (g_fwp.status_line[0]) {
        mc_buf_puts(out, cap, &pos, g_fwp.status_line);
    }
    const char *st = mc_fwstore_status_str();
    if (g_fwp.is_repeater && g_cli_prefs.fw_serve && st && st[0]) {
        if (pos > 0u) mc_buf_puts(out, cap, &pos, " | ");
        mc_buf_puts(out, cap, &pos, st);
    }
    return pos;
}

/* Main poll step: returns 1 if a LoRa packet was written to out_tx_pkt */
u32 mc_fwpull_poll(void *node_p, void *ota_sess, u32 now_ms, void *out_tx_pkt_p) {
    NodeState *node = (NodeState *)node_p;
    Packet *out_pkt = (Packet *)out_tx_pkt_p;
    if (!node || !ota_sess) return 0u;
    if (!g_fwp.inited) mc_fwpull_init(now_ms, (node->role == MC_ADV_TYPE_REPEATER) ? 1u : 0u);

    /* Honour CLI fw check / fw update triggers */
    if (g_cli_prefs.fw_action_req == 1u || g_cli_prefs.fw_action_req == 2u) {
        u32 inst = (g_cli_prefs.fw_action_req == 2u) ? 1u : 0u;
        g_cli_prefs.fw_action_req = 0u;
        mc_fwpull_trigger(node, ota_sess, now_ms, inst);
    }

    if (g_cli_prefs.fw_mode == 0u && g_fwp.by_hand == FWP_HAND_NONE) {
        if (g_fwp.step != FWP_STEP_SLEEP && g_fwp.step != FWP_STEP_READY) {
            mc_fwpull_abort_if_off(ota_sess);
        }
        return 0u;
    }

    if (g_fwp.step == FWP_STEP_READY) return 0u;
    if ((i32)(now_ms - g_fwp.at_ms) < 0) return 0u;

    u32 now_sec = mc_udiv32(now_ms, 1000u);

    /* ---- STEP_INSTALL: deferred commit while serving neighbor ---- */
    if (g_fwp.step == FWP_STEP_INSTALL) {
        if (mc_fwstore_any_active_transfer(now_sec)) {
            g_fwp.at_ms = now_ms + FWP_INSTALL_WAIT_MS;
            return 0u;
        }
        fwp_do_commit(node, ota_sess, now_ms);
        return 0u;
    }

    /* ---- STEP_LOAD: stream up to 8 pieces from local FlashFwStore ---- */
    if (g_fwp.step == FWP_STEP_LOAD) {
        u8 buf[FWSHARE_PIECE_LEN];
        for (u32 k = 0u; k < 8u; k++) {
            u32 want = fwp_loader_want(g_fwp.get_offset);
            if (want == 0u) break;
            i32 got = mc_fwstore_read(g_fwp.file_id, g_fwp.get_offset, buf, want, now_sec);
            if (got <= 0) {
                fwp_abort_owned(ota_sess);
                g_fwp.step  = FWP_STEP_SLEEP;
                g_fwp.at_ms = now_ms + 60000u;
                fwp_set_status("store changed");
                return 0u;
            }
            i32 nxt = fwp_loader_feed(ota_sess, g_fwp.get_offset, buf, (u32)got);
            if (nxt < 0) {
                fwp_abort_owned(ota_sess);
                g_fwp.step    = FWP_STEP_SLEEP;
                g_fwp.by_hand = FWP_HAND_NONE;
                g_fwp.at_ms   = now_ms + FWP_RETRY_LATER_MS;
                return 0u;
            }
            if (nxt == 0) {
                fwp_on_download_done(node, ota_sess, now_ms);
                return 0u;
            }
            g_fwp.get_offset = (u32)nxt;
            fwp_set_progress_status("loading ", g_fwp.get_offset, g_fwp.file_len);
        }
        g_fwp.at_ms = now_ms + 10u;
        return 0u;
    }

    /* ---- STEP_SLEEP: begin a check (local Wi-Fi FwStore first, else LoRa) ---- */
    if (g_fwp.step == FWP_STEP_SLEEP) {
        u32 roots = 0u, slot_cap = 0u;
        FwQuery q;
        if (!fwp_build_own_query(node, ota_sess, 0u, &q, &roots, &slot_cap) || roots == 0u) {
            g_fwp.by_hand = FWP_HAND_NONE;
            g_fwp.at_ms   = now_ms + FWP_CHECK_EVERY_MS;
            fwp_set_status("no root key");
            return 0u;
        }

        /* 1. Try local Wi-Fi FlashFwStore unless fw.source pins a LoRa neighbor */
        if (mc_fwstore_is_ready() && g_cli_prefs.fw_source_len == 0u && !g_fwp.server_down) {
            FwOffer off;
            mc_fwstore_offer(&q, now_sec, &off);
            if (off.status == FWSHARE_ST_READY) {
                g_fwp.fresh = 0u;
                if (off.counter <= q.counter) {
                    g_fwp.by_hand = FWP_HAND_NONE;
                    g_fwp.at_ms   = now_ms + FWP_CHECK_EVERY_MS;
                    fwp_set_status("up to date");
                    fwp_set_ui_chk(OTA_CHK_UP_TO_DATE);
                    return 0u;
                }
                g_fwp.file_id     = off.id;
                g_fwp.file_len    = off.len;
                g_fwp.rel_counter = off.counter;
                memcpy(g_fwp.rel_ver, off.version, sizeof(g_fwp.rel_ver));
                g_fwp.get_offset  = fwp_prepare_loader(ota_sess, off.id, off.len, off.counter, q.channel);
                g_fwp.step        = FWP_STEP_LOAD;
                g_fwp.at_ms       = now_ms;
                fwp_set_progress_status("loading ", g_fwp.get_offset, g_fwp.file_len);
                return 0u;
            }
            if (off.status == FWSHARE_ST_FETCHING) {
                g_fwp.fresh = 0u;
                g_fwp.at_ms = now_ms + 3000u;
                fwp_set_status("fetching from server");
                fwp_set_ui_chk(OTA_CHK_FETCHING);
                return 0u;
            }
            if (off.status == FWSHARE_ST_NONE) {
                g_fwp.fresh   = 0u;
                g_fwp.by_hand = FWP_HAND_NONE;
                g_fwp.at_ms   = now_ms + FWP_CHECK_EVERY_MS;
                fwp_set_status("up to date");
                fwp_set_ui_chk(OTA_CHK_UP_TO_DATE);
                return 0u;
            }
            /* UNAVAILABLE -> fall back to LoRa neighbors */
            g_fwp.server_down = 1u;
        }

        /* 2. LoRa neighbor query */
        fwp_collect_candidates(node);
        if (!fwp_select_next_candidate(node)) {
            g_fwp.by_hand     = FWP_HAND_NONE;
            g_fwp.server_down = 0u;
            g_fwp.at_ms       = now_ms + FWP_RETRY_LATER_MS;
            fwp_set_status("no repeater heard");
            fwp_set_ui_chk(OTA_CHK_NO_RPTR);
            return 0u;
        }
        g_fwp.step  = FWP_STEP_QUERY;
        g_fwp.tries = 0u;
        fwp_tags_clear();
        /* Fall through immediately to transmit first FW_QUERY */
    }

    /* ---- STEP_QUERY: send / retry ANON_REQ_TYPE_FW_QUERY (0x1C) ---- */
    if (g_fwp.step == FWP_STEP_QUERY) {
        u32 max_q = g_fwp.is_repeater ? FWP_QUERY_TRIES_RPTR : FWP_QUERY_TRIES_COMP;
        if (g_fwp.tries >= max_q) {
            if (fwp_select_next_candidate(node)) {
                g_fwp.tries = 0u;
                fwp_tags_clear();
            } else {
                g_fwp.server_down = 0u;
                fwp_pause(ota_sess, now_ms, "no reply");
                fwp_set_ui_chk(OTA_CHK_NO_REPLY);
                return 0u;
            }
        }
        FwQuery q;
        if (!fwp_build_own_query(node, ota_sess, 1u, &q, NULL, NULL)) {
            fwp_pause(ota_sess, now_ms, "no ota info");
            return 0u;
        }
        u8 qbuf[31];
        mc_fwshare_encode_query(&q, qbuf);
        if (!fwp_build_anon_pkt(node, now_ms, (u8)ANON_REQ_TYPE_FW_QUERY, qbuf, 31u, out_pkt)) {
            fwp_pause(ota_sess, now_ms, "tx build err");
            return 0u;
        }
        g_fwp.tries++;
        g_fwp.at_ms = now_ms + fwp_retry_wait_ms(g_fwp.wait_ms, g_fwp.tries, 0u);
        fwp_set_status("asking neighbour");
        return 1u;
    }

    /* ---- STEP_GET: send / retry ANON_REQ_TYPE_FW_GET (0x1D) ---- */
    if (g_fwp.step == FWP_STEP_GET) {
        if (g_fwp.tries >= FWP_PIECE_TRIES) {
            fwp_pause(ota_sess, now_ms, "paused: no reply");
            return 0u;
        }
        u32 want = fwp_loader_want(g_fwp.get_offset);
        if (want == 0u) {
            fwp_on_download_done(node, ota_sess, now_ms);
            return 0u;
        }
        u8 gbuf[9];
        mc_wr_le32(gbuf + 0u, g_fwp.file_id);
        mc_wr_le32(gbuf + 4u, g_fwp.get_offset);
        gbuf[8] = (u8)want;
        if (!fwp_build_anon_pkt(node, now_ms, (u8)ANON_REQ_TYPE_FW_GET, gbuf, 9u, out_pkt)) {
            fwp_pause(ota_sess, now_ms, "tx build err");
            return 0u;
        }
        g_fwp.tries++;
        g_fwp.at_ms = now_ms + fwp_retry_wait_ms(g_fwp.wait_ms, g_fwp.tries, 1u);
        return 1u;
    }

    return 0u;
}

/* Handle incoming direct MC_PT_RESPONSE for active LoRa FW_QUERY / FW_GET */
u32 mc_fwpull_rx_response(void *node_p, void *ota_sess, const void *pkt_p, u32 now_ms) {
    NodeState *node   = (NodeState *)node_p;
    const Packet *pkt = (const Packet *)pkt_p;
    if (!node || !ota_sess || !pkt) return 0u;
    if (g_fwp.step != FWP_STEP_QUERY && g_fwp.step != FWP_STEP_GET) return 0u;

    u8 ptype = (u8)((pkt->header >> MC_PH_TYPE_SHIFT) & MC_PH_TYPE_MASK);
    if (ptype != MC_PT_RESPONSE) return 0u;
    u32 plen = pkt->payload_len;
    if (plen < 18u || plen > MC_MAX_PACKET_PAYLOAD) return 0u;
    if (pkt->payload[0] != node->pub_key[0] || pkt->payload[1] != g_fwp.peer_pub[0]) return 0u;

    u8 plain[184];
    i32 dlen = mc_mac_then_decrypt(g_fwp.peer_secret, plain, pkt->payload + 2u, plen - 2u);
    if (dlen < 5) return 0u;

    u32 tag = mc_rd_le32(plain);
    i32 rtt = fwp_tags_rtt(tag, now_ms);
    if (rtt < 0) return 0u;

    g_fwp.wait_ms = fwp_adapt_wait_ms(g_fwp.wait_ms, (u32)rtt);
    u8 st = plain[4];

    /* ---- Response to FW_QUERY (0x1C) ---- */
    if (g_fwp.step == FWP_STEP_QUERY) {
        fwp_tags_clear();
        g_fwp.fresh = 0u;
        if (st == FWSHARE_ST_READY && dlen >= 18) {
            u32 flen = mc_rd_le32(plain + 5u);
            u32 fid  = mc_rd_le32(plain + 9u);
            u32 fctr = mc_rd_le32(plain + 13u);
            u32 vlen = plain[17];
            if (vlen > (u32)(dlen - 18)) vlen = (u32)(dlen - 18);
            if (vlen > 31u) vlen = 31u;
            memcpy(g_fwp.rel_ver, plain + 18u, vlen);
            g_fwp.rel_ver[vlen] = '\0';

            u8 *u_ver = (u8 *)mc_weak_ptr(g_ui_ota_ver);
            if (u_ver) {
                memcpy(u_ver, g_fwp.rel_ver, vlen + 1u);
            }

            FwQuery q;
            if (!fwp_build_own_query(node, ota_sess, 1u, &q, NULL, NULL) || fctr <= q.counter) {
                g_fwp.step    = FWP_STEP_SLEEP;
                g_fwp.by_hand = FWP_HAND_NONE;
                g_fwp.at_ms   = now_ms + FWP_CHECK_EVERY_MS;
                fwp_set_status("up to date");
                fwp_set_ui_chk(OTA_CHK_UP_TO_DATE);
                return 1u;
            }
            if (flen == 0u || flen > q.max_file) {
                g_fwp.step    = FWP_STEP_SLEEP;
                g_fwp.by_hand = FWP_HAND_NONE;
                g_fwp.at_ms   = now_ms + FWP_CHECK_EVERY_MS;
                fwp_set_status("too large for LoRa");
                fwp_set_ui_chk(OTA_CHK_TOO_LARGE);
                return 1u;
            }

            g_fwp.file_id     = fid;
            g_fwp.file_len    = flen;
            g_fwp.rel_counter = fctr;
            g_fwp.get_offset  = fwp_prepare_loader(ota_sess, fid, flen, fctr, q.channel);
            g_fwp.step        = FWP_STEP_GET;
            g_fwp.tries       = 0u;
            g_fwp.at_ms       = now_ms + 300u;
            fwp_set_progress_status("downloading ", g_fwp.get_offset, g_fwp.file_len);
            fwp_set_ui_chk(OTA_CHK_AVAILABLE);
            return 1u;
        }
        if (st == FWSHARE_ST_FETCHING) {
            u32 retry_s = (dlen >= 7) ? mc_rd_le16(plain + 5u) : 30u;
            if (retry_s < 5u) retry_s = 5u;
            if (retry_s > 120u) retry_s = 120u;
            g_fwp.tries = 0u;
            g_fwp.at_ms = now_ms + retry_s * 1000u;
            fwp_set_status("neighbour fetching");
            fwp_set_ui_chk(OTA_CHK_FETCHING);
            return 1u;
        }
        if (st == FWSHARE_ST_NONE) {
            g_fwp.step    = FWP_STEP_SLEEP;
            g_fwp.by_hand = FWP_HAND_NONE;
            g_fwp.at_ms   = now_ms + FWP_CHECK_EVERY_MS;
            fwp_set_status("up to date");
            fwp_set_ui_chk(OTA_CHK_UP_TO_DATE);
            return 1u;
        }
        if (st == FWSHARE_ST_TOO_LARGE) {
            g_fwp.step    = FWP_STEP_SLEEP;
            g_fwp.by_hand = FWP_HAND_NONE;
            g_fwp.at_ms   = now_ms + FWP_CHECK_EVERY_MS;
            fwp_set_status("too large for LoRa");
            fwp_set_ui_chk(OTA_CHK_TOO_LARGE);
            return 1u;
        }
        /* UNAVAILABLE / BAD_REQUEST -> try next candidate */
        if (fwp_select_next_candidate(node)) {
            g_fwp.tries = 0u;
            g_fwp.at_ms = now_ms + 500u;
        } else {
            g_fwp.step    = FWP_STEP_SLEEP;
            g_fwp.by_hand = FWP_HAND_NONE;
            g_fwp.at_ms   = now_ms + FWP_RETRY_LATER_MS;
            fwp_set_status("unavailable");
            fwp_set_ui_chk(OTA_CHK_UNAVAIL);
        }
        return 1u;
    }

    /* ---- Response to FW_GET (0x1D) ---- */
    if (st == FWSHARE_ST_READY && dlen >= 9) {
        u32 off = mc_rd_le32(plain + 5u);
        if (off != g_fwp.get_offset) return 1u; /* stale duplicate */
        u32 avail = (u32)(dlen - 9);
        u32 want  = fwp_loader_want(off);
        if (avail < want) return 1u;

        fwp_tags_clear();
        i32 nxt = fwp_loader_feed(ota_sess, off, plain + 9u, want);
        if (nxt < 0) {
            fwp_abort_owned(ota_sess);
            g_fwp.step    = FWP_STEP_SLEEP;
            g_fwp.by_hand = FWP_HAND_NONE;
            g_fwp.at_ms   = now_ms + FWP_RETRY_LATER_MS;
            return 1u;
        }
        if (nxt == 0) {
            fwp_on_download_done(node, ota_sess, now_ms);
            return 1u;
        }
        g_fwp.get_offset = (u32)nxt;
        g_fwp.tries      = 0u;
        g_fwp.at_ms      = now_ms + (g_fwp.is_repeater ? FWP_GAP_RPTR_MS : FWP_GAP_COMP_MS);
        fwp_set_progress_status("downloading ", g_fwp.get_offset, g_fwp.file_len);
        return 1u;
    }
    if (st == FWSHARE_ST_CHANGED) {
        fwp_abort_owned(ota_sess);
        fwp_tags_clear();
        g_fwp.step  = FWP_STEP_QUERY;
        g_fwp.tries = 0u;
        g_fwp.at_ms = now_ms + 5000u;
        fwp_set_status("neighbour changed file");
        return 1u;
    }

    fwp_pause(ota_sess, now_ms, "get failed");
    return 1u;
}
