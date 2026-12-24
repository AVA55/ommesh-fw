/* ============================================================================
 * Unified Freestanding C MCSP v2.3 Spooler + MCEP 0x0B Proxy Test Suite
 * Runs identically across ARM Cortex-M4 / RISC-V RV32IMAC / Xtensa LX7 (QEMU):
 *   T01: Normative MCSP v2.3 codec, strict rejections & RFC hex test vectors
 *   T02: Long DM (132/148/164/180B), 2-part FRAG_DATA (fwd & rev) & reboot reset
 *   T03: Snapshot isolation, MCSP_PAGE_ACK & late MCSP resp vs phone STATUS
 *   T04: Unified seq_id, 2-zone HISTORY_GAP (forward + reverse w/ and w/o MAX_AGE)
 *   T05: Power-fail NOR commit (torn write before magic ignored cleanly)
 *   T06: Public ANON_REQ mode, rate-limit & read-only spooler_acl (no admin)
 *   T07: Strict 72h TTL, auto boot_gen, same-boot UTC anchor & skewed clock guard
 *   T08: Partition overlap guard, deferred RX + recent_arch_h8 dedup, CLI & airtime
 *   T09: Spooler prefs persistence (enabled/mode/ttl/epoch/acl) & foreign guard
 *   T10: MCEP v4 feature discovery (SPOOLER:2, SPOOLER_CLIENT:2) & Repeater UI info
 *   T11: Fast RAM-index vs cold header scan (forward + reverse) & 6-item packing
 *   T12: MCSP v2.3 REVERSE + MAX_AGE + INDEX_DATA timestamps + exact snap_rem
 *   T13: FETCH_LIST security (no foreign DM leak), eviction gap & long DM frag
 *   T14: Companion MCEP 0x0B Proxy E2E (SEND_REQ/multi-hop/0xE0 push, DECRYPT_DM
 *        1-shot + 2-chunk 180B, LIVE_HASHES pagination & reboot truncation)
 * ============================================================================ */
#include "test_harness.h"
#include "mc_core.h"
#include "mc_comp.h"
#include "mc_spooler.h"
#include "mc_ui.h"

extern u32  mc_mcep_handle_cmd(NodeState *node, const u8 *in, u32 in_len, u8 *out, u32 out_cap);
extern void mc_ed25519_from_seed(const u8 *seed32, u8 *prv64, u8 *pub32);
extern u32  mc_ed25519_key_exchange(const u8 *prv64, const u8 *pub32, u8 *secret32);
extern u32  mc_encrypt_then_mac(const u8 *secret32, u8 *dst, const u8 *src, u32 src_len);
extern i32  mc_mac_then_decrypt(const u8 *secret32, u8 *dst, const u8 *src, u32 src_len);
extern u32  mc_companion_rx_packet(NodeState *node, const Packet *pkt,
                                   u8 *out_push_frame, Packet *out_ack_pkt);
extern u32  mc_repeater_rx_admin_pkt(NodeState *node, const Packet *pkt,
                                     Packet *out_reply_pkt, Packet *out_ack_pkt);
extern u32  mc_cli_ext(NodeState *node, const u8 *cmd, u32 cmd_len, u8 *resp, u32 resp_cap);
extern u32  mc_radio_airtime_ms(const RadioParams *cfg, u32 pkt_len);
extern void mc_companion_init_channels(void);
extern u32  mc_mesh_route_rx(NodeState *node, Packet *pkt);
extern void cmp_mark_own_pkt(NodeState *node, const Packet *pkt);

/* ============================================================================
 * RAM-backed NOR Flash Mock with Power-Fail Fault Injection (64 KiB = 16x4K)
 * ============================================================================ */
#define MOCK_FLASH_BASE  0x100000u
#define MOCK_FLASH_SIZE  (16u * 4096u)

typedef struct {
    u8  mem[MOCK_FLASH_SIZE];
    u32 fail_write_countdown;
    u32 erase_count;
    u32 read_count;
} MockFlash;

static MockFlash g_mflash;

static u32 mf_read(void *ctx, u32 addr, u8 *out, u32 len) {
    MockFlash *mf = (MockFlash *)ctx;
    if (addr < MOCK_FLASH_BASE || addr + len > MOCK_FLASH_BASE + MOCK_FLASH_SIZE) return 0u;
    mf->read_count++;
    memcpy(out, mf->mem + (addr - MOCK_FLASH_BASE), len);
    return 1u;
}

static u32 mf_write(void *ctx, u32 addr, const u8 *data, u32 len) {
    MockFlash *mf = (MockFlash *)ctx;
    if (addr < MOCK_FLASH_BASE || addr + len > MOCK_FLASH_BASE + MOCK_FLASH_SIZE) return 0u;
    if (mf->fail_write_countdown > 0u) {
        mf->fail_write_countdown--;
        if (mf->fail_write_countdown == 0u) return 0u;
    }
    u32 off = addr - MOCK_FLASH_BASE;
    for (u32 i = 0u; i < len; i++) mf->mem[off + i] &= data[i];
    return 1u;
}

static u32 mf_erase(void *ctx, u32 addr) {
    MockFlash *mf = (MockFlash *)ctx;
    if (addr < MOCK_FLASH_BASE || addr + 4096u > MOCK_FLASH_BASE + MOCK_FLASH_SIZE) return 0u;
    if ((addr & 4095u) != 0u) return 0u;
    memset(mf->mem + (addr - MOCK_FLASH_BASE), 0xFF, 4096u);
    mf->erase_count++;
    return 1u;
}

static void mf_reset(void) {
    memset(g_mflash.mem, 0xFF, sizeof(g_mflash.mem));
    g_mflash.fail_write_countdown = 0u;
    g_mflash.erase_count = 0u;
    g_mflash.read_count = 0u;
}

static SpoolFlashOps mf_ops(void) {
    SpoolFlashOps ops = { mf_read, mf_write, mf_erase, &g_mflash };
    return ops;
}

/* ============================================================================
 * Test Identities & Helpers
 * ============================================================================ */
static NodeState g_alice, g_bob, g_spooler, g_comp;

static void make_node(NodeState *n, u8 seed_byte, u8 role) {
    memset(n, 0, sizeof(*n));
    u8 seed[32];
    for (u32 i = 0u; i < 32u; i++) seed[i] = (u8)(seed_byte + i * 7u);
    mc_ed25519_from_seed(seed, n->prv_key, n->pub_key);
    n->role = role;
    n->max_hops = 16u;
    n->rtc_sec = 1765584000u;
    n->uptime_ms = 50000u;
}

static void reset_companion_state(void) {
    g_msgq_head = 0u;
    g_msgq_count = 0u;
    memset(g_msgq_slots, 0, sizeof(g_msgq_slots));
    g_comp_contact_cnt = 0u;
    memset(g_comp_contacts, 0, sizeof(g_comp_contacts));
    g_comp_app_ver = 3u;
    g_comp_pending_login = 0u;
    g_comp_pending_status = 0u;
    g_comp_pending_telem = 0u;
    g_comp_ch_inited = 0u;
    g_comp.flags &= (u16)~NODE_FLAG_TX_PENDING;
    memset(&g_comp_txq, 0, sizeof(g_comp_txq));
    mc_companion_init_channels();
    mc_mcsp_proxy_init(&g_mcsp_proxy);
}

static void add_contact(const NodeState *peer, const char *name) {
    CompContact *c = &g_comp_contacts[g_comp_contact_cnt++];
    memset(c, 0, sizeof(*c));
    memcpy(c->pub_key, peer->pub_key, 32u);
    u32 nlen = 0u;
    while (name[nlen] && nlen < 31u) { c->name[nlen] = (u8)name[nlen]; nlen++; }
    c->type = peer->role;
    c->out_path_len = OUT_PATH_UNKNOWN;
}

static void build_dm_pkt(const NodeState *sender, const NodeState *receiver,
                         u32 ts, u8 txt_type, u8 attempt,
                         const u8 *text, u32 text_len, Packet *out) {
    u8 secret[32], plain[184];
    mc_ed25519_key_exchange(sender->prv_key, receiver->pub_key, secret);
    mc_wr_le32(plain, ts);
    plain[4] = (u8)((txt_type << 2) | (attempt & 3u));
    memcpy(plain + 5u, text, text_len);
    memset(out, 0, sizeof(*out));
    out->header = (u8)((MC_PT_TXT_MSG << MC_PH_TYPE_SHIFT) | MC_ROUTE_DIRECT);
    out->payload[0] = receiver->pub_key[0];
    out->payload[1] = sender->pub_key[0];
    u32 elen = mc_encrypt_then_mac(secret, out->payload + 2u, plain, 5u + text_len);
    out->payload_len = (u16)(elen + 2u);
}

static void build_grp_pkt(u32 ch_idx, u32 ts, const u8 *text, u32 text_len, Packet *out) {
    const CompChannel *ch = &g_comp_channels[ch_idx];
    u8 plain[184];
    mc_wr_le32(plain, ts);
    plain[4] = 0u;
    memcpy(plain + 5u, text, text_len);
    memset(out, 0, sizeof(*out));
    out->header = (u8)((MC_PT_GRP_TXT << MC_PH_TYPE_SHIFT) | MC_ROUTE_FLOOD);
    out->payload[0] = ch->hash;
    u32 elen = mc_encrypt_then_mac(ch->secret, out->payload + 1u, plain, 5u + text_len);
    out->payload_len = (u16)(elen + 1u);
}

static u32 mount_fresh_spooler(u32 epoch, u16 boot_gen) {
    mf_reset();
    mc_spool_server_init(&g_spool_server);
    SpoolFlashOps ops = mf_ops();
    u32 ok = mc_spool_server_mount(&g_spool_server, &ops, MOCK_FLASH_BASE, MOCK_FLASH_SIZE,
                                   30u, epoch, boot_gen);
    g_spool_server.enabled = 1u;
    mc_spool_acl_add(&g_spool_server, g_comp.pub_key);
    return ok;
}

static u32 test_varint_read(const u8 *src, u32 len, u32 *pos_io, u32 *out_v) {
    u32 pos = *pos_io, val = 0u, shift = 0u;
    for (u32 i = 0u; i < 5u; i++) {
        if (pos >= len) return 0u;
        u8 b = src[pos++];
        val |= ((u32)(b & 0x7Fu)) << shift;
        if ((b & 0x80u) == 0u) { *pos_io = pos; *out_v = val; return 1u; }
        shift += 7u;
    }
    return 0u;
}

static u32 mcep_send_req(NodeState *comp, const u8 peer_pub32[32], u8 tx_flags,
                         const u8 *mcsp_plain, u32 plain_len, u8 *out, u32 out_cap) {
    u8 in[180];
    in[0] = MCEP_OPCODE;
    in[1] = MCEP_SUB_MCSP;
    in[2] = MCEP_MCSP_OP_SEND_REQ;
    memcpy(in + 3u, peer_pub32, 32u);
    in[35] = tx_flags;
    memcpy(in + 36u, mcsp_plain, plain_len);
    return mc_mcep_handle_cmd(comp, in, 36u + plain_len, out, out_cap);
}

/* ============================================================================
 * T01: Normative MCSP v2.3 Codec, Strict Rejections & RFC Hex Test Vectors
 * ============================================================================ */
static void test_t01_codec_and_vectors(void) {
    static const u8 exp_req[26] = {
        0xA1,0xB2,0xC3,0xD4, 0x0A,0x02,0x03,0x14, 0x42,0x00,0x01,0x00, 0x44,0x33,0x22,0x11,
        0x64,0x00,0x00,0x00, 0x01,0x02,0x00,0x00, 0x11,0x9C
    };
    McspReqPage req;
    memset(&req, 0, sizeof(req));
    req.req_tag   = 0xD4C3B2A1u;
    req.op        = REQ_TYPE_MCSP_PAGE;
    req.ver       = MCSP_PROTO_VER;
    req.flags     = MCSP_FLAG_ZONE_DM | MCSP_FLAG_ZONE_GRP;
    req.max_items = 20u;
    req.sess_id   = 0x0042u;
    req.page_seq  = 1u;
    req.epoch_id  = 0x11223344u;
    req.after_seq = 100u;
    req.sub_ver   = 1u;
    req.ch_cnt    = 2u;
    req.ch_hashes[0] = 0x11u;
    req.ch_hashes[1] = 0x9Cu;

    u8 buf[64];
    memset(buf, 0, sizeof(buf));
    u32 n = mc_mcsp_encode_req(&req, buf, sizeof(buf));
    CHECK_EQ(n, 26u, "t01_req_len");
    CHECK_MEM(buf, exp_req, 26u, "t01_req_vec");

    McspReqPage dec;
    CHECK_EQ(mc_mcsp_decode_req(buf, 32u, &dec), 1u, "t01_req_dec_padded");
    CHECK_EQ(dec.after_seq, 100u, "t01_req_after");
    CHECK_EQ(dec.ch_cnt, 2u, "t01_req_chcnt");

    /* Strict rejection checks */
    buf[30] = 0xFFu;
    CHECK_EQ(mc_mcsp_decode_req(buf, 32u, &dec), 0u, "t01_reject_nonzero_pad");
    buf[30] = 0x00u;
    buf[5] = 3u;
    CHECK_EQ(mc_mcsp_decode_req(buf, 32u, &dec), 0u, "t01_reject_ver");
    buf[5] = 2u;
    buf[6] |= 0x80u; /* reserved bit7 -> reject */
    CHECK_EQ(mc_mcsp_decode_req(buf, 32u, &dec), 0u, "t01_reject_rsv_bit7");
    buf[6] = (u8)(MCSP_FLAG_ZONE_DM | MCSP_FLAG_INDEX_ONLY | MCSP_FLAG_FETCH_LIST);
    CHECK_EQ(mc_mcsp_decode_req(buf, 32u, &dec), 0u, "t01_reject_idx_plus_fetch");
    buf[6] = (u8)(MCSP_FLAG_ZONE_DM | MCSP_FLAG_REVERSE | MCSP_FLAG_FETCH_LIST);
    CHECK_EQ(mc_mcsp_decode_req(buf, 32u, &dec), 0u, "t01_reject_rev_plus_fetch");
    buf[6] = (u8)(MCSP_FLAG_ZONE_DM | MCSP_FLAG_MAX_AGE | MCSP_FLAG_RESUME_FRAG);
    CHECK_EQ(mc_mcsp_decode_req(buf, 32u, &dec), 0u, "t01_reject_age_plus_resume");
    buf[6] = 0x03u;
    buf[7] = 0u;
    CHECK_EQ(mc_mcsp_decode_req(buf, 32u, &dec), 0u, "t01_reject_zero_items");
    buf[7] = 20u;
    buf[21] = 17u;
    CHECK_EQ(mc_mcsp_decode_req(buf, 48u, &dec), 0u, "t01_reject_17_ch");

    /* MCSP v2.3 REVERSE + INDEX_ONLY + MAX_AGE codec round-trip */
    memset(&req, 0, sizeof(req));
    req.req_tag   = 0x11223344u;
    req.op        = REQ_TYPE_MCSP_PAGE;
    req.ver       = MCSP_PROTO_VER;
    req.flags     = MCSP_FLAG_ZONE_DM | MCSP_FLAG_ZONE_GRP | MCSP_FLAG_INDEX_ONLY |
                    MCSP_FLAG_REVERSE | MCSP_FLAG_MAX_AGE;
    req.max_items = 23u;
    req.sess_id   = 0x0099u;
    req.page_seq  = 1u;
    req.epoch_id  = 0u;
    req.after_seq = 0u;
    req.ch_cnt    = 2u;
    req.ch_hashes[0] = 0x11u;
    req.ch_hashes[1] = 0x22u;
    req.max_age_s = 7200u;
    memset(buf, 0, sizeof(buf));
    n = mc_mcsp_encode_req(&req, buf, sizeof(buf));
    CHECK_EQ(n, 30u, "t01_v23_rev_age_len");
    CHECK_EQ(mc_mcsp_decode_req(buf, 32u, &dec), 1u, "t01_v23_rev_age_dec");
    CHECK_EQ(dec.flags, req.flags, "t01_v23_flags");
    CHECK_EQ(dec.max_age_s, 7200u, "t01_v23_max_age");

    /* Vector 2: MCSP_PAGE_ACK (16 B exact) */
    static const u8 exp_ack[16] = {
        0xE5,0xF6,0x07,0x18, 0x0C,0x02,0x01,0x00, 0x42,0x00,0x01,0x00, 0x68,0x00,0x00,0x00
    };
    McspPageAck ack = { 0x1807F6E5u, REQ_TYPE_MCSP_ACK, 2u, MCSP_ACK_FLAG_DONE, 0u, 0x0042u, 1u, 104u };
    CHECK_EQ(mc_mcsp_encode_ack(&ack, buf, sizeof(buf)), 16u, "t01_ack_len");
    CHECK_MEM(buf, exp_ack, 16u, "t01_ack_vec");

    /* Vector 3: Flash Record synthetic CRC-32 = 0xAECC1176 */
    static const u8 flash_vec[28] = {
        0x65,0x00,0x00,0x00, 0x80,0xAC,0x3C,0x69, 0x03,0x00,0x02,0x01,
        0x02,0x7E,0xA1,0x04, 0x01,0x02,0x03,0x04, 0x05,0x06,0x07,0x08,
        0x7E,0xA1,0x12,0x34
    };
    CHECK_EQ(mc_spool_crc32(flash_vec, 28u), 0xAECC1176u, "t01_flash_crc32");
    CHECK_EQ(mc_spool_record_aligned_size(67u), 100u, "t01_align_67b");

    /* FETCH_LIST varint round-trip & strict checks */
    McspReqPage freq;
    memset(&freq, 0, sizeof(freq));
    freq.req_tag = 0xAABBCCDDu; freq.op = REQ_TYPE_MCSP_PAGE; freq.ver = 2u;
    freq.flags = MCSP_FLAG_ZONE_DM | MCSP_FLAG_ZONE_GRP | MCSP_FLAG_FETCH_LIST;
    freq.max_items = 6u; freq.sess_id = 0x42u; freq.page_seq = 5u; freq.epoch_id = 0x11223344u;
    freq.after_seq = 41u; freq.ch_cnt = 1u; freq.ch_hashes[0] = 0x11u;
    freq.fetch_cnt = 3u; freq.fetch_seqs[0] = 42u; freq.fetch_seqs[1] = 87u; freq.fetch_seqs[2] = 500u;
    memset(buf, 0, sizeof(buf));
    CHECK_EQ(mc_mcsp_encode_req(&freq, buf, sizeof(buf)), 30u, "t01_fetch_len");
    CHECK_EQ(mc_mcsp_decode_req(buf, 32u, &dec), 1u, "t01_fetch_dec");
    CHECK_EQ(dec.fetch_cnt, 3u, "t01_fetch_cnt");
    CHECK_EQ(dec.fetch_seqs[2], 500u, "t01_fetch_s2");
    buf[26] = 0u;
    CHECK_EQ(mc_mcsp_decode_req(buf, 32u, &dec), 0u, "t01_fetch_reject_0delta");
    t_pass("T01_codec_v23_strict_and_vectors");
}

/* ============================================================================
 * T02: Long DM (132/148/164/180B), 2-Part FRAG_DATA (Fwd & Rev) & Reboot Reset
 * ============================================================================ */
static void test_t02_long_dm_fragmentation(void) {
    CHECK_EQ(mount_fresh_spooler(0x2000u, 1u), 1u, "t02_mount");
    reset_companion_state();
    add_contact(&g_alice, "Alice");

    const u32 lens[4] = { 120u, 136u, 140u, 156u };
    const u32 exp_raw[4] = { 132u, 148u, 164u, 180u };
    u8 txt[160];
    Packet dms[4];
    for (u32 k = 0u; k < 4u; k++) {
        for (u32 i = 0u; i < lens[k]; i++) txt[i] = (u8)('A' + ((i + k) & 15u));
        build_dm_pkt(&g_alice, &g_comp, 1765584100u + k, MC_TXT_TYPE_PLAIN, 0u, txt, lens[k], &dms[k]);
        CHECK_EQ((u32)dms[k].payload_len, exp_raw[k], "t02_dm_raw_len");
        CHECK_EQ(mc_spool_archive_pkt(&g_spool_server, &dms[k], 1765584100u + k, 2u), k + 1u, "t02_arch");
    }

    u8 rqp[64], rsp[MCSP_PLAIN_MAX];
    McspReqPage rq;
    McspRespHdr rh;

    /* 1. Forward 148B exact 176B unfragmented fit (seq=2) */
    memset(&rq, 0, sizeof(rq));
    rq.req_tag = 0x2001u; rq.op = REQ_TYPE_MCSP_PAGE; rq.ver = 2u;
    rq.flags = MCSP_FLAG_ZONE_DM; rq.max_items = 6u; rq.sess_id = 0x20u;
    rq.page_seq = 1u; rq.epoch_id = 0x2000u; rq.after_seq = 1u;
    u32 rql = mc_mcsp_encode_req(&rq, rqp, sizeof(rqp));
    u32 rsl = mc_spool_handle_req_plain(&g_spool_server, g_comp.pub_key, rqp, rql, 1765584200u, 2u, 1000u, rsp, sizeof(rsp));
    CHECK_EQ(rsl, 176u, "t02_148_exact_176");
    CHECK_EQ(rsp[6] & MCSP_STATUS_TYPE_MASK, MCSP_STATUS_OK_DATA, "t02_148_ok");

    /* 2. REVERSE 180B (seq=4) -> FRAG 1 (146B) + RESUME_FRAG (34B) with exact snap_rem! */
    memset(&rq, 0, sizeof(rq));
    rq.req_tag = 0x2002u; rq.op = REQ_TYPE_MCSP_PAGE; rq.ver = 2u;
    rq.flags = MCSP_FLAG_ZONE_DM | MCSP_FLAG_REVERSE; rq.max_items = 6u; rq.sess_id = 0x21u;
    rq.page_seq = 1u; rq.epoch_id = 0x2000u; rq.after_seq = 0u;
    rql = mc_mcsp_encode_req(&rq, rqp, sizeof(rqp));
    rsl = mc_spool_handle_req_plain(&g_spool_server, g_comp.pub_key, rqp, rql, 1765584200u, 2u, 2000u, rsp, sizeof(rsp));
    CHECK_EQ(mc_mcsp_decode_resp_hdr(rsp, rsl, &rh), 1u, "t02_rev_frag1_hdr");
    CHECK_EQ(rh.status & MCSP_STATUS_TYPE_MASK, MCSP_STATUS_FRAG_DATA, "t02_rev_180_frag1");
    CHECK_EQ(rsl, 176u, "t02_rev_frag1_176");
    CHECK_EQ(mc_rd_le32(rsp + 22u), 4u, "t02_rev_frag1_seq4");
    CHECK_EQ(rsp[27], 180u, "t02_rev_frag1_total180");
    CHECK_EQ(rsp[28], 0u, "t02_rev_frag1_off0");
    CHECK_EQ(rsp[29], 146u, "t02_rev_frag1_len146");
    CHECK_EQ(rh.snap_rem, 4u, "t02_rev_frag1_rem4");

    u8 reasm[184];
    memcpy(reasm, rsp + 30u, 146u);

    /* Request part 2 (RESUME_FRAG, frag_want=146) -> delivers remaining 34B & snap_rem=3! */
    rq.req_tag = 0x2003u; rq.flags = MCSP_FLAG_ZONE_DM | MCSP_FLAG_RESUME_FRAG;
    rq.page_seq = 2u; rq.frag_want = 146u;
    rql = mc_mcsp_encode_req(&rq, rqp, sizeof(rqp));
    rsl = mc_spool_handle_req_plain(&g_spool_server, g_comp.pub_key, rqp, rql, 1765584200u, 2u, 2500u, rsp, sizeof(rsp));
    CHECK_EQ(mc_mcsp_decode_resp_hdr(rsp, rsl, &rh), 1u, "t02_rev_frag2_hdr");
    CHECK_EQ(rh.status & MCSP_STATUS_TYPE_MASK, MCSP_STATUS_FRAG_DATA, "t02_rev_180_frag2");
    CHECK_EQ(rsp[28], 146u, "t02_rev_frag2_off146");
    CHECK_EQ(rsp[29], 34u, "t02_rev_frag2_len34");
    CHECK_EQ(rh.scan_end_seq, 4u, "t02_rev_frag2_scan_end4");
    CHECK_EQ(rh.snap_rem, 3u, "t02_rev_frag2_rem3");
    memcpy(reasm + 146u, rsp + 30u, 34u);
    CHECK_MEM(reasm, dms[3].payload, 180u, "t02_rev_180_exact_match");

    /* Idempotent retry of dropped FRAG 2 still succeeds; reboot (wiped sessions) returns STALE_EPOCH! */
    rq.req_tag = 0x2004u;
    rql = mc_mcsp_encode_req(&rq, rqp, sizeof(rqp));
    rsl = mc_spool_handle_req_plain(&g_spool_server, g_comp.pub_key, rqp, rql, 1765584200u, 2u, 2600u, rsp, sizeof(rsp));
    CHECK_EQ(rsp[6] & MCSP_STATUS_TYPE_MASK, MCSP_STATUS_FRAG_DATA, "t02_retry_frag2_ok");

    memset(g_spool_server.sessions, 0, sizeof(g_spool_server.sessions));
    rq.req_tag = 0x2005u;
    rql = mc_mcsp_encode_req(&rq, rqp, sizeof(rqp));
    rsl = mc_spool_handle_req_plain(&g_spool_server, g_comp.pub_key, rqp, rql, 1765584200u, 2u, 3000u, rsp, sizeof(rsp));
    CHECK_EQ(rsp[6] & MCSP_STATUS_TYPE_MASK, MCSP_STATUS_STALE_EPOCH, "t02_reboot_rejects_resume");
    t_pass("T02_long_dm_fragmentation_fwd_rev_and_reboot");
}

/* ============================================================================
 * T03: Snapshot Isolation, MCSP_PAGE_ACK & Late MCSP Resp vs Phone STATUS
 * ============================================================================ */
static void test_t03_snapshot_ack_and_late_resp(void) {
    CHECK_EQ(mount_fresh_spooler(0x3000u, 1u), 1u, "t03_mount");
    reset_companion_state();
    add_contact(&g_alice, "Alice");
    add_contact(&g_spooler, "Spooler");

    Packet dm;
    build_dm_pkt(&g_alice, &g_comp, 1765584300u, MC_TXT_TYPE_PLAIN, 0u, (const u8 *)"msg1", 4u, &dm);
    mc_spool_archive_pkt(&g_spool_server, &dm, 1765584300u, 2u);

    McspReqPage rq;
    memset(&rq, 0, sizeof(rq));
    rq.req_tag = 0xAAAA0001u; rq.op = REQ_TYPE_MCSP_PAGE; rq.ver = 2u;
    rq.flags = MCSP_FLAG_ZONE_DM; rq.max_items = 6u; rq.sess_id = 0x77u;
    rq.page_seq = 1u; rq.epoch_id = 0x3000u; rq.after_seq = 0u;
    u8 req_a[64], req_b[64], resp_a[MCSP_PLAIN_MAX], resp_b[MCSP_PLAIN_MAX], mcep_out[32];
    u32 len_a = mc_mcsp_encode_req(&rq, req_a, sizeof(req_a));
    /* Register req_tag in Companion proxy via MCEP SEND_REQ */
    CHECK_EQ(mcep_send_req(&g_comp, g_spooler.pub_key, 0u, req_a, len_a, mcep_out, sizeof(mcep_out)), 9u, "t03_proxy_send_a");
    g_comp.flags &= (u16)~NODE_FLAG_TX_PENDING;

    u32 rlen_a = mc_spool_handle_req_plain(&g_spool_server, g_comp.pub_key, req_a, len_a, 1765584310u, 2u, 1000u, resp_a, sizeof(resp_a));
    /* Archive msg2 AFTER snapshot started */
    build_dm_pkt(&g_alice, &g_comp, 1765584320u, MC_TXT_TYPE_PLAIN, 0u, (const u8 *)"msg2_post_snap", 14u, &dm);
    mc_spool_archive_pkt(&g_spool_server, &dm, 1765584320u, 2u);

    /* Retry B keeps snapshot_head=1 */
    rq.req_tag = 0xBBBB0002u;
    u32 len_b = mc_mcsp_encode_req(&rq, req_b, sizeof(req_b));
    u32 rlen_b = mc_spool_handle_req_plain(&g_spool_server, g_comp.pub_key, req_b, len_b, 1765584325u, 2u, 1500u, resp_b, sizeof(resp_b));
    McspRespHdr hb;
    CHECK_EQ(mc_mcsp_decode_resp_hdr(resp_b, rlen_b, &hb), 1u, "t03_dec_b");
    CHECK_EQ(hb.scan_end_seq, 1u, "t03_snapshot_preserved");
    CHECK_EQ(hb.snap_rem, 0u, "t03_snap_done");

    /* Send DONE ACK -> frees server session */
    McspPageAck ack = { 0xCCCC0003u, REQ_TYPE_MCSP_ACK, 2u, MCSP_ACK_FLAG_DONE, 0u, 0x77u, 1u, 1u };
    u8 ack_p[16];
    mc_mcsp_encode_ack(&ack, ack_p, sizeof(ack_p));
    CHECK_EQ(mc_spool_handle_req_plain(&g_spool_server, g_comp.pub_key, ack_p, 16u, 1765584326u, 2u, 1600u, resp_b, sizeof(resp_b)), 0u, "t03_ack_no_reply");

    /* Phone sends STATUS to SAME spooler -> delayed MCSP resp A MUST route to 0xE0 0x0B, NOT STATUS! */
    g_comp_pending_status = mc_rd_le32(g_spooler.pub_key);
    u8 sec[32];
    mc_ed25519_key_exchange(g_spooler.prv_key, g_comp.pub_key, sec);
    Packet late_pkt;
    memset(&late_pkt, 0, sizeof(late_pkt));
    late_pkt.header = (u8)((MC_PT_RESPONSE << MC_PH_TYPE_SHIFT) | MC_ROUTE_DIRECT);
    late_pkt.payload[0] = g_comp.pub_key[0];
    late_pkt.payload[1] = g_spooler.pub_key[0];
    u32 elen = mc_encrypt_then_mac(sec, late_pkt.payload + 2u, resp_a, rlen_a);
    late_pkt.payload_len = (u16)(elen + 2u);

    u8 push[264];
    Packet ack_out;
    u32 pushed = mc_companion_rx_packet(&g_comp, &late_pkt, push, &ack_out);
    CHECK(pushed > 6u, "t03_late_resp_pushed_as_mcep");
    CHECK_EQ(push[3], MCEP_PUSH_OPCODE, "t03_push_is_0xE0");
    CHECK_EQ(push[4], MCEP_SUB_MCSP, "t03_push_is_sub_mcsp");
    CHECK_EQ(g_comp_pending_status, mc_rd_le32(g_spooler.pub_key), "t03_phone_status_preserved");
    CHECK_EQ(g_msgq_count, 0u, "t03_zero_msgq_used");
    t_pass("T03_snapshot_ack_and_late_resp_isolation");
}

/* ============================================================================
 * T04: Unified seq_id & Independent 2-Zone HISTORY_GAP (Fwd + Reverse)
 * ============================================================================ */
static void test_t04_two_zone_history_gap(void) {
    CHECK_EQ(mount_fresh_spooler(0x4000u, 1u), 1u, "t04_mount");
    reset_companion_state();
    add_contact(&g_alice, "Alice");

    Packet dm, grp;
    build_dm_pkt(&g_alice, &g_comp, 1765584400u, MC_TXT_TYPE_PLAIN, 0u, (const u8 *)"dm_seq1", 7u, &dm);
    CHECK_EQ(mc_spool_archive_pkt(&g_spool_server, &dm, 1765584400u, 2u), 1u, "t04_dm1");

    u8 ch_text[72];
    memset(ch_text, 'X', sizeof(ch_text));
    /* Flood GRP zone across 430 msgs spaced 60s apart (total ~7.1h) so oldest GRP sectors evict */
    for (u32 i = 0u; i < 430u; i++) {
        ch_text[0] = (u8)('A' + (i & 15u));
        ch_text[1] = (u8)('a' + ((i >> 4) & 15u));
        build_grp_pkt(0u, 1765584460u + i * 60u, ch_text, 64u, &grp);
        mc_spool_archive_pkt(&g_spool_server, &grp, 1765584460u + i * 60u, 2u);
    }
    CHECK_EQ(g_spool_server.zones[SPOOL_ZONE_DM].max_evicted_seq, 0u, "t04_dm_not_evicted");
    CHECK(g_spool_server.zones[SPOOL_ZONE_GRP].max_evicted_seq > 0u, "t04_grp_evicted");

    u32 now_ts = 1765584460u + 430u * 60u;
    u8 req_p[64], resp_p[MCSP_PLAIN_MAX];
    McspReqPage rq;
    memset(&rq, 0, sizeof(rq));
    rq.req_tag = 0x55551111u; rq.op = REQ_TYPE_MCSP_PAGE; rq.ver = 2u;
    rq.flags = MCSP_FLAG_ZONE_GRP; rq.max_items = 10u; rq.sess_id = 9u; rq.page_seq = 1u;
    rq.epoch_id = 0x4000u; rq.after_seq = 0u; rq.ch_cnt = 1u; rq.ch_hashes[0] = 0xFEu;
    u32 rql = mc_mcsp_encode_req(&rq, req_p, sizeof(req_p));
    u32 rsl = mc_spool_handle_req_plain(&g_spool_server, g_comp.pub_key, req_p, rql, now_ts, 2u, 1000u, resp_p, sizeof(resp_p));
    CHECK_EQ(rsl, 22u, "t04_empty_gap_len");
    CHECK_EQ(resp_p[6], (u8)(MCSP_STATUS_EMPTY | MCSP_STATUS_HISTORY_GAP), "t04_fwd_empty_has_gap");

    /* DM-only zone -> NO HISTORY_GAP */
    rq.flags = MCSP_FLAG_ZONE_DM; rq.ch_cnt = 0u; rq.sess_id = 10u;
    rql = mc_mcsp_encode_req(&rq, req_p, sizeof(req_p));
    mc_spool_handle_req_plain(&g_spool_server, g_comp.pub_key, req_p, rql, now_ts, 2u, 2000u, resp_p, sizeof(resp_p));
    CHECK_EQ(resp_p[6], MCSP_STATUS_OK_DATA, "t04_dm_clean_no_gap");

    /* REVERSE + MAX_AGE(600s = last 10m): stops at expired records -> NO false HISTORY_GAP! */
    rq.flags = MCSP_FLAG_ZONE_GRP | MCSP_FLAG_INDEX_ONLY | MCSP_FLAG_REVERSE | MCSP_FLAG_MAX_AGE;
    rq.max_items = 23u; rq.sess_id = 11u; rq.ch_cnt = 1u; rq.ch_hashes[0] = g_comp_channels[0].hash;
    rq.max_age_s = 600u;
    rql = mc_mcsp_encode_req(&rq, req_p, sizeof(req_p));
    rsl = mc_spool_handle_req_plain(&g_spool_server, g_comp.pub_key, req_p, rql, now_ts, 2u, 3000u, resp_p, sizeof(resp_p));
    McspRespHdr rh;
    CHECK_EQ(mc_mcsp_decode_resp_hdr(resp_p, rsl, &rh), 1u, "t04_rev_10m_hdr");
    CHECK_EQ(rh.status, MCSP_STATUS_INDEX_DATA, "t04_rev_10m_no_false_gap");
    CHECK(rh.item_cnt >= 9u && rh.item_cnt <= 11u, "t04_rev_10m_only_10_items");
    CHECK_EQ(rh.snap_rem, 0u, "t04_rev_10m_done_in_1_page");
    t_pass("T04_two_zone_history_gap_fwd_and_rev");
}

/* ============================================================================
 * T05: Power-Fail Torn Write Before Magic Commit
 * ============================================================================ */
static void test_t05_power_fail_commit(void) {
    CHECK_EQ(mount_fresh_spooler(0x6000u, 1u), 1u, "t05_mount");
    reset_companion_state();
    add_contact(&g_alice, "Alice");

    Packet dm1, dm2;
    build_dm_pkt(&g_alice, &g_comp, 1765588000u, MC_TXT_TYPE_PLAIN, 0u, (const u8 *)"safe1", 5u, &dm1);
    build_dm_pkt(&g_alice, &g_comp, 1765588001u, MC_TXT_TYPE_PLAIN, 0u, (const u8 *)"torn2", 5u, &dm2);
    CHECK_EQ(mc_spool_archive_pkt(&g_spool_server, &dm1, 1765588000u, 2u), 1u, "t05_write1");

    g_mflash.fail_write_countdown = 3u;
    CHECK_EQ(mc_spool_archive_pkt(&g_spool_server, &dm2, 1765588001u, 2u), 0u, "t05_torn_write_fails");

    SpoolServer remount;
    mc_spool_server_init(&remount);
    SpoolFlashOps ops = mf_ops();
    CHECK_EQ(mc_spool_server_mount(&remount, &ops, MOCK_FLASH_BASE, MOCK_FLASH_SIZE, 30u, 0x6000u, 2u), 1u, "t05_remount");
    CHECK_EQ(remount.zones[SPOOL_ZONE_DM].live_count, 1u, "t05_only_safe1_survived");
    CHECK_EQ(remount.next_seq, 2u, "t05_next_seq_2");
    t_pass("T05_power_fail_atomic_commit");
}

/* ============================================================================
 * T06: Public ANON_REQ Mode, Rate-Limit & Read-Only spooler_acl (No Admin)
 * ============================================================================ */
static void test_t06_public_anon_and_acl_mode(void) {
    CHECK_EQ(mount_fresh_spooler(0xA000u, 1u), 1u, "t06_mount");
    memset(g_spool_server.acl, 0, sizeof(g_spool_server.acl));
    CHECK_EQ(g_spool_server.public_mode, 1u, "t06_default_public");
    g_spooler.uptime_ms = 5000u;
    g_spooler.rtc_sec   = 1765592000u;

    Packet dm_for_bob;
    build_dm_pkt(&g_alice, &g_bob, 1765592000u, MC_TXT_TYPE_PLAIN, 0u, (const u8 *)"public_ok", 9u, &dm_for_bob);
    CHECK_EQ(mc_spool_archive_pkt(&g_spool_server, &dm_for_bob, 1765592000u, 2u), 1u, "t06_arch_bob");

    reset_companion_state();
    McspReqPage rq;
    memset(&rq, 0, sizeof(rq));
    rq.req_tag = 0xA001u; rq.op = REQ_TYPE_MCSP_PAGE; rq.ver = 2u;
    rq.flags = MCSP_FLAG_ZONE_DM | MCSP_FLAG_REVERSE; rq.max_items = 6u;
    rq.sess_id = 0x0A01u; rq.page_seq = 1u;
    u8 rqp[64], mout[32];
    u32 rql = mc_mcsp_encode_req(&rq, rqp, sizeof(rqp));

    /* Bob sends ANON_REQ via MCEP proxy -> accepted with ZERO ACL! */
    g_bob.flags &= (u16)~NODE_FLAG_TX_PENDING;
    CHECK_EQ(mcep_send_req(&g_bob, g_spooler.pub_key, MCSP_MCEP_SEND_TX_ANON, rqp, rql, mout, sizeof(mout)), 9u, "t06_bob_mcep_anon");
    CHECK_EQ((g_comp_tx_pkt.header >> MC_PH_TYPE_SHIFT) & MC_PH_TYPE_MASK, MC_PT_ANON_REQ, "t06_is_anon_req");

    Packet rx_rep, rx_ack;
    CHECK_EQ(mc_repeater_rx_admin_pkt(&g_spooler, &g_comp_tx_pkt, &rx_rep, &rx_ack), 1u, "t06_public_accepts_anon");

    /* Immediate burst within 50ms from non-ACL peer is rate-limited */
    u32 rej_before = g_spool_server.stat_rejected;
    g_spooler.uptime_ms = 5050u;
    CHECK_EQ(mc_repeater_rx_admin_pkt(&g_spooler, &g_comp_tx_pkt, &rx_ack, &rx_ack), 0u, "t06_rate_limited");
    CHECK(g_spool_server.stat_rejected > rej_before, "t06_reject_counted");

    /* Ephemeral public session MUST block admin REQ_TYPE_GET_ACCESS_LIST! */
    u8 sec[32];
    mc_ed25519_key_exchange(g_bob.prv_key, g_spooler.pub_key, sec);
    Packet adm_pkt;
    memset(&adm_pkt, 0, sizeof(adm_pkt));
    adm_pkt.header = (u8)((MC_PT_REQ << MC_PH_TYPE_SHIFT) | MC_ROUTE_DIRECT);
    adm_pkt.payload[0] = g_spooler.pub_key[0];
    adm_pkt.payload[1] = g_bob.pub_key[0];
    u8 adm_p[7] = { 1,2,3,4, REQ_TYPE_GET_ACCESS_LIST, 0, 0 };
    u32 elen = mc_encrypt_then_mac(sec, adm_pkt.payload + 2u, adm_p, 7u);
    adm_pkt.payload_len = (u16)(elen + 2u);
    CHECK_EQ(mc_repeater_rx_admin_pkt(&g_spooler, &adm_pkt, &rx_rep, &rx_ack), 0u, "t06_public_blocks_admin");

    /* ACL-only mode rejects Bob, allows Comp (in ACL), and still blocks Comp from admin */
    u8 resp[64];
    CHECK_EQ(mc_cli_ext(&g_spooler, (const u8 *)"set spooler mode acl", 20u, resp, sizeof(resp)) > 0u, 1u, "t06_acl_mode");
    g_spooler.uptime_ms = 8000u;
    CHECK_EQ(mc_repeater_rx_admin_pkt(&g_spooler, &g_comp_tx_pkt, &rx_rep, &rx_ack), 0u, "t06_acl_blocks_bob");

    mc_spool_acl_add(&g_spool_server, g_comp.pub_key);
    g_comp.flags &= (u16)~NODE_FLAG_TX_PENDING;
    CHECK_EQ(mcep_send_req(&g_comp, g_spooler.pub_key, 0u, rqp, rql, mout, sizeof(mout)), 9u, "t06_comp_send_req");
    CHECK_EQ(mc_repeater_rx_admin_pkt(&g_spooler, &g_comp_tx_pkt, &rx_rep, &rx_ack), 1u, "t06_acl_allows_comp");

    mc_ed25519_key_exchange(g_comp.prv_key, g_spooler.pub_key, sec);
    adm_pkt.payload[1] = g_comp.pub_key[0];
    elen = mc_encrypt_then_mac(sec, adm_pkt.payload + 2u, adm_p, 7u);
    adm_pkt.payload_len = (u16)(elen + 2u);
    CHECK_EQ(mc_repeater_rx_admin_pkt(&g_spooler, &adm_pkt, &rx_rep, &rx_ack), 0u, "t06_acl_blocks_admin");
    t_pass("T06_public_anon_rate_limit_and_acl");
}

/* ============================================================================
 * T07: Strict 72h TTL, Auto boot_gen, Same-Boot UTC Anchor & Skewed Clock
 * ============================================================================ */
static void test_t07_ttl_boot_gen_and_clock_anchor(void) {
    CHECK_EQ(mount_fresh_spooler(0xD000u, 0u), 1u, "t07_mount_bootgen0");
    CHECK_EQ(g_spool_server.boot_gen, 1u, "t07_auto_bootgen_1");
    g_spool_server.ttl_secs = 300u;
    g_spool_server.strict_ttl = 1u;

    Packet dm_pre;
    build_dm_pkt(&g_alice, &g_comp, 1770000100u, MC_TXT_TYPE_PLAIN, 0u, (const u8 *)"PreSync", 7u, &dm_pre);
    CHECK_EQ(mc_spool_archive_pkt(&g_spool_server, &dm_pre, 100u, 0u), 1u, "t07_arch_presync");

    u8 cq = 99u;
    g_spooler.rtc_sec = 1770000200u;
    mc_timesync_note_set(&g_spooler, TIME_CLOCK_UNKNOWN);
    CHECK_EQ(mc_spool_clock_sample(&g_spool_server, &g_spooler, 150000u, &cq), 150u, "t07_unsynced_uptime");
    CHECK_EQ(cq, 0u, "t07_unsynced_cq0");
    mc_timesync_note_set(&g_spooler, TIME_CLOCK_TRUSTED);
    CHECK_EQ(mc_spool_clock_sample(&g_spool_server, &g_spooler, 200000u, &cq), 1770000200u, "t07_anchor_ts");
    CHECK_EQ(cq, 2u, "t07_anchor_cq2");
    CHECK_EQ(g_spool_server.sync_anchored, 1u, "t07_sync_anchored");

    McspReqPage req;
    memset(&req, 0, sizeof(req));
    req.req_tag = 0x1301u; req.op = REQ_TYPE_MCSP_PAGE; req.ver = 2u;
    req.flags = MCSP_FLAG_ZONE_DM; req.max_items = 4u; req.sess_id = 0x13u;
    req.page_seq = 1u; req.epoch_id = 0xD000u;
    u8 req_p[64], resp_p[256];
    u32 rlen = mc_mcsp_encode_req(&req, req_p, sizeof(req_p));
    u32 olen = mc_spool_handle_req_plain(&g_spool_server, g_comp.pub_key, req_p, rlen,
                                         1770000300u, 2u, 300000u, resp_p, sizeof(resp_p));
    McspRespHdr rh;
    CHECK_EQ(mc_mcsp_decode_resp_hdr(resp_p, olen, &rh), 1u, "t07_vis_dec");
    CHECK_EQ(rh.status & MCSP_STATUS_TYPE_MASK, MCSP_STATUS_OK_DATA, "t07_vis_ok");

    req.req_tag = 0x1302u; req.sess_id = 0x14u;
    rlen = mc_mcsp_encode_req(&req, req_p, sizeof(req_p));
    olen = mc_spool_handle_req_plain(&g_spool_server, g_comp.pub_key, req_p, rlen,
                                     1770000450u, 2u, 450000u, resp_p, sizeof(resp_p));
    CHECK_EQ(mc_mcsp_decode_resp_hdr(resp_p, olen, &rh), 1u, "t07_exp_dec");
    CHECK_EQ(rh.status & MCSP_STATUS_TYPE_MASK, MCSP_STATUS_EMPTY, "t07_exp_empty");

    /* Lagging clock under strict_ttl -> BUSY in both forward AND reverse! */
    Packet dm_future;
    build_dm_pkt(&g_alice, &g_comp, 1770005000u, MC_TXT_TYPE_PLAIN, 0u, (const u8 *)"FutureTs", 8u, &dm_future);
    CHECK_EQ(mc_spool_archive_pkt(&g_spool_server, &dm_future, 1770005000u, 2u), 2u, "t07_arch_future");

    req.req_tag = 0x1303u; req.sess_id = 0x15u; req.flags = MCSP_FLAG_ZONE_DM | MCSP_FLAG_REVERSE;
    rlen = mc_mcsp_encode_req(&req, req_p, sizeof(req_p));
    olen = mc_spool_handle_req_plain(&g_spool_server, g_comp.pub_key, req_p, rlen,
                                     1770004000u, 2u, 500000u, resp_p, sizeof(resp_p));
    CHECK_EQ(resp_p[6] & MCSP_STATUS_TYPE_MASK, MCSP_STATUS_BUSY, "t07_rev_skew_busy");

    /* Remount with boot_gen=0 increments to boot_gen=2 */
    SpoolFlashOps fops = mf_ops();
    mc_spool_server_init(&g_spool_server);
    CHECK_EQ(mc_spool_server_mount(&g_spool_server, &fops, MOCK_FLASH_BASE, MOCK_FLASH_SIZE, 30u, 0xD000u, 0u), 1u, "t07_remount");
    CHECK_EQ(g_spool_server.boot_gen, 2u, "t07_auto_bootgen_2");
    t_pass("T07_strict_ttl_bootgen_anchor_and_skew");
}

/* ============================================================================
 * T08: Partition Guard, Deferred RX + recent_arch_h8 Dedup, CLI & Airtime
 * ============================================================================ */
static void test_t08_partition_dedup_cli_and_airtime(void) {
    mc_spool_server_init(&g_spool_server);
    u8 resp[128];
    u32 n = mc_cli_ext(&g_spooler, (const u8 *)"set spooler on", 14u, resp, sizeof(resp));
    CHECK_EQ(n > 0u && resp[0] == 'E', 1u, "t08_refuse_unmounted");

    SpoolFlashOps ops = mf_ops();
    SpoolServer sp_ov;
    mc_spool_server_init(&sp_ov);
    CHECK_EQ(mc_spool_esp_mount_safe(&sp_ov, &ops,
                                     0x700000u, 0x100000u, 0x010000u, 0x370000u,
                                     0x390000u, 0x400000u, 0x380000u, 0x010000u, 1u, 1u),
             0u, "t08_reject_ota_overlap");

    mf_reset();
    g_mflash.mem[0] = 'M'; g_mflash.mem[1] = 'C'; g_mflash.mem[2] = 'R'; g_mflash.mem[3] = 'S';
    mc_spool_server_init(&g_spool_server);
    g_spool_server.fl = ops;
    g_spool_server.pending_base = MOCK_FLASH_BASE;
    g_spool_server.pending_size = MOCK_FLASH_SIZE;
    g_spool_server.pending_dm_pct = 30u;
    g_spool_server.needs_format = 1u;
    n = mc_cli_ext(&g_spooler, (const u8 *)"spooler format", 14u, resp, sizeof(resp));
    CHECK_MEM(resp, "OK", 2u, "t08_format_ok");
    n = mc_cli_ext(&g_spooler, (const u8 *)"set spooler on", 14u, resp, sizeof(resp));
    CHECK_MEM(resp, "OK", 2u, "t08_enable_ok");

    /* Deferred RX enqueue + flush + post-flush recent_arch_h8 dedup (multi-hop DIRECT fix!) */
    Packet dm_hop;
    build_dm_pkt(&g_alice, &g_comp, 1765591000u, MC_TXT_TYPE_PLAIN, 0u, (const u8 *)"direct_hop", 10u, &dm_hop);
    CHECK_EQ(mc_spool_enqueue_rx(&g_spool_server, &dm_hop, 1765591000u, 2u), 1u, "t08_enq1");
    CHECK_EQ(mc_spool_enqueue_rx(&g_spool_server, &dm_hop, 1765591000u, 2u), 0u, "t08_enq_pend_dedup");
    CHECK_EQ(mc_spool_poll_flush(&g_spool_server), 1u, "t08_flush1");
    /* Same packet overheard again on next DIRECT hop AFTER flush -> STILL deduplicated! */
    CHECK_EQ(mc_spool_enqueue_rx(&g_spool_server, &dm_hop, 1765591001u, 2u), 0u, "t08_post_flush_hop_dedup");
    CHECK_EQ(g_spool_server.zones[SPOOL_ZONE_DM].live_count, 1u, "t08_archived_once");

    /* Semtech SX1262 airtime parity */
    RadioParams rcfg;
    memset(&rcfg, 0, sizeof(rcfg));
    rcfg.freq_hz = 869618000u; rcfg.bw_hz = 62500u; rcfg.sf = 8u; rcfg.cr = 5u; rcfg.preamble_len = 32u;
    CHECK_EQ(mc_radio_airtime_ms(&rcfg, 22u),  304u,  "t08_air_22b");
    CHECK_EQ(mc_radio_airtime_ms(&rcfg, 38u),  386u,  "t08_air_38b");
    CHECK_EQ(mc_radio_airtime_ms(&rcfg, 182u), 1123u, "t08_air_182b");
    t_pass("T08_partition_hop_dedup_cli_and_airtime");
}

static u32 t09_foreign_read(void *ctx, u32 addr, u8 *out, u32 len) {
    (void)ctx;
    if (addr == 0x780000u && len >= 4u) {
        out[0] = 'M'; out[1] = 'C'; out[2] = 'R'; out[3] = 'S';
        return 1u;
    }
    memset(out, 0xFF, len);
    return 1u;
}

/* ============================================================================
 * T09: Spooler Prefs Persistence & Foreign-Data Protection
 * ============================================================================ */
static void test_t09_prefs_persistence(void) {
    CHECK_EQ(mount_fresh_spooler(0xC000u, 1u), 1u, "t09_mount");
    u8 resp[128];
    CHECK(mc_cli_ext(&g_spooler, (const u8 *)"set spooler on", 14u, resp, sizeof(resp)) > 0u, "t09_on");
    CHECK(mc_cli_ext(&g_spooler, (const u8 *)"set spooler mode acl", 20u, resp, sizeof(resp)) > 0u, "t09_acl");
    CHECK(mc_cli_ext(&g_spooler, (const u8 *)"spooler ttl 48", 14u, resp, sizeof(resp)) > 0u, "t09_ttl");
    mc_spool_acl_add(&g_spool_server, g_bob.pub_key);

    u8 kv_buf[512];
    u32 kv_pos = 0u;
    mc_spool_prefs_save_kv(kv_buf, sizeof(kv_buf), &kv_pos);
    kv_buf[kv_pos] = 0u;

    mc_spool_server_init(&g_spool_server);
    u32 p = 0u;
    while (p < kv_pos) {
        u32 start = p;
        while (p < kv_pos && kv_buf[p] != '\n') p++;
        kv_buf[p] = 0u;
        mc_spool_prefs_load_kv(kv_buf + start);
        p++;
    }
    CHECK_EQ(g_spool_server.enabled, 1u, "t09_reloaded_en");
    CHECK_EQ(g_spool_server.public_mode, 0u, "t09_reloaded_mode");
    CHECK_EQ(g_spool_server.ttl_secs, 48u * 3600u, "t09_reloaded_ttl");
    CHECK_EQ(g_spool_server.epoch_id, 0xC000u, "t09_reloaded_epoch");

    SpoolFlashOps fops = { t09_foreign_read, mf_write, mf_erase, &g_mflash };
    CHECK_EQ(mc_spool_esp_mount_safe(&g_spool_server, &fops,
                                     0x700000u, 0x100000u, 0x10000u, 0x370000u,
                                     0x390000u, 0x370000u, 0x380000u, 0x10000u, 1u, 1u),
             0u, "t09_foreign_blocks_mount");
    CHECK_EQ(g_spool_server.needs_format, 1u, "t09_needs_format");
    CHECK_EQ(g_spool_server.enabled, 0u, "t09_disabled");
    t_pass("T09_spooler_prefs_persistence_and_foreign_guard");
}

static u8 mcep_find_feat_ver(const u8 *info, u32 ilen, u8 feat_id) {
    if (ilen < 12u || info[0] != MCEP_OPCODE || info[1] != MCEP_SUB_INFO) return 0u;
    u32 vlen = info[9];
    u32 foff = 10u + vlen;
    if (foff >= ilen) return 0u;
    u32 fcnt = info[foff];
    for (u32 i = 0u; i < fcnt && (foff + 1u + i * 2u + 1u) < ilen; i++) {
        if (info[foff + 1u + i * 2u] == feat_id) return info[foff + 2u + i * 2u];
    }
    return 0u;
}

/* ============================================================================
 * T10: MCEP v4 Feature Versions (SPOOLER:2, SPOOLER_CLIENT:2) & Repeater UI
 * ============================================================================ */
static void test_t10_mcep_features_and_ui(void) {
    u8 req[2] = { MCEP_OPCODE, MCEP_SUB_INFO };
    u8 out[128];

    /* Companion advertises MCEP_FEAT_SPOOLER_CLIENT version 2 (MCEP 0x0B proxy) */
    u32 n = mc_mcep_handle_cmd(&g_comp, req, 2u, out, sizeof(out));
    CHECK(n >= 16u, "t10_comp_info");
    CHECK_EQ(mcep_find_feat_ver(out, n, MCEP_FEAT_SPOOLER_CLIENT), 2u, "t10_comp_spooler_client_v2");
    CHECK_EQ(mcep_find_feat_ver(out, n, MCEP_FEAT_SPOOLER), 0u, "t10_comp_no_server_feat");

    /* Repeater OFF omits MCEP_FEAT_SPOOLER; ON advertises version 2 (MCSP v2.3) */
    mount_fresh_spooler(1u, 1u);
    g_spool_server.enabled = 0u;
    n = mc_mcep_handle_cmd(&g_spooler, req, 2u, out, sizeof(out));
    CHECK_EQ(mcep_find_feat_ver(out, n, MCEP_FEAT_SPOOLER), 0u, "t10_rptr_off_omits");

    g_spool_server.enabled = 1u;
    Packet dm;
    build_dm_pkt(&g_alice, &g_comp, 1770006000u, MC_TXT_TYPE_PLAIN, 0u, (const u8 *)"HelloArchive", 12u, &dm);
    CHECK_EQ(mc_spool_archive_pkt(&g_spool_server, &dm, 1770006000u, 2u), 1u, "t10_arch1");
    n = mc_mcep_handle_cmd(&g_spooler, req, 2u, out, sizeof(out));
    CHECK_EQ(mcep_find_feat_ver(out, n, MCEP_FEAT_SPOOLER), 2u, "t10_rptr_on_spooler_v2");

    UiSpoolInfo si;
    CHECK_EQ(mc_spool_ui_get_server_info(&g_spooler, &si), 1u, "t10_ui_visible");
    CHECK_EQ(si.dm_cnt, 1u, "t10_ui_dm1");
    CHECK_EQ(si.ttl_hours, 72u, "t10_ui_ttl72");
    t_pass("T10_mcep_v2_features_and_repeater_ui");
}

/* ============================================================================
 * T11: Fast RAM-Index vs Cold Header Scan (Forward & Reverse) & 6-Item Packing
 * ============================================================================ */
static void test_t11_fast_index_cold_scan_and_6item_page(void) {
    CHECK_EQ(mount_fresh_spooler(0xE000u, 1u), 1u, "t11_mount");
    reset_companion_state();
    add_contact(&g_alice, "Alice");

    for (u32 i = 0u; i < 36u; i++) {
        Packet noise;
        build_dm_pkt(&g_alice, &g_bob, 1770010000u + i, MC_TXT_TYPE_PLAIN, 0u, (const u8 *)"noise", 5u, &noise);
        CHECK(mc_spool_archive_pkt(&g_spool_server, &noise, 1770010000u + i, 2u) > 0u, "t11_noise");
    }
    for (u32 i = 0u; i < 6u; i++) {
        u8 msg[4] = { 'h', 'i', (u8)('0' + i), '!' };
        Packet dm;
        build_dm_pkt(&g_alice, &g_comp, 1770010100u + i, MC_TXT_TYPE_PLAIN, 0u, msg, 4u, &dm);
        CHECK(mc_spool_archive_pkt(&g_spool_server, &dm, 1770010100u + i, 2u) > 0u, "t11_comp");
    }

    McspReqPage rq;
    memset(&rq, 0, sizeof(rq));
    rq.req_tag = 0x1501u; rq.op = REQ_TYPE_MCSP_PAGE; rq.ver = 2u;
    rq.flags = MCSP_FLAG_ZONE_DM | MCSP_FLAG_REVERSE; rq.max_items = 6u; rq.sess_id = 0x15u;
    rq.page_seq = 1u; rq.epoch_id = 0xE000u; rq.after_seq = 0u;
    u8 rqp[64], rsp[256], rsp2[256];
    u32 rql = mc_mcsp_encode_req(&rq, rqp, sizeof(rqp));

    /* 1. Reverse RAM-index fast path skips all 36 noise DMs (<= 24 flash reads!) */
    g_mflash.read_count = 0u;
    u32 rsl = mc_spool_handle_req_plain(&g_spool_server, g_comp.pub_key, rqp, rql,
                                        1770010200u, 2u, 200000u, rsp, sizeof(rsp));
    u32 fast_reads = g_mflash.read_count;
    McspRespHdr rh;
    CHECK_EQ(mc_mcsp_decode_resp_hdr(rsp, rsl, &rh), 1u, "t11_rev_fast_dec");
    CHECK(rh.item_cnt >= 5u, "t11_rev_fast_packs_5plus");
    CHECK_EQ(mc_rd_le32(rsp + 22u), 42u, "t11_rev_newest_first_seq42");
    CHECK(fast_reads <= 24u, "t11_rev_fast_skips_noise");

    /* 2. Reverse cold single-pass header scan matches fast path byte-for-byte! */
    g_spool_server.idx_floor_seq = 9999u;
    rq.req_tag = 0x1502u; rq.sess_id = 0x16u;
    rql = mc_mcsp_encode_req(&rq, rqp, sizeof(rqp));
    g_mflash.read_count = 0u;
    u32 rsl2 = mc_spool_handle_req_plain(&g_spool_server, g_comp.pub_key, rqp, rql,
                                         1770010200u, 2u, 201000u, rsp2, sizeof(rsp2));
    CHECK_EQ(rsl2, rsl, "t11_rev_cold_same_len");
    CHECK_EQ(rsp2[6], rsp[6], "t11_rev_cold_same_status");
    CHECK_EQ(rsp2[7], rsp[7], "t11_rev_cold_same_cnt");
    CHECK_MEM(rsp + 10u, rsp2 + 10u, rsl - 10u, "t11_rev_cold_matches_fast");
    t_pass("T11_fast_index_vs_cold_scan_reverse");
}

/* ============================================================================
 * T12: MCSP v2.3 REVERSE + MAX_AGE + INDEX_DATA Timestamps + Exact snap_rem
 * ============================================================================ */
static void test_t12_reverse_index_max_age_and_timestamps(void) {
    CHECK_EQ(mount_fresh_spooler(0x1600u, 1u), 1u, "t12_mount");
    reset_companion_state();
    add_contact(&g_alice, "Alice");

    u8 ch_hash = g_comp_channels[0].hash;
    u32 base_ts = 1770100000u;
    u8 exp_h5[60][5];

    /* Archive 60 messages over 60 hours (1 msg/hour): seq 1..60.
     * Old 45 msgs are 16..60h old; newest 15 msgs (seq 46..60) are 0..14h old! */
    for (u32 i = 1u; i <= 60u; i++) {
        Packet pkt;
        u8 txt[24];
        for (u32 k = 0u; k < 20u; k++) txt[k] = (u8)('a' + ((k + i) & 15u));
        u32 ts = base_ts + i * 3600u;
        if ((i & 7u) == 0u) {
            build_dm_pkt(&g_alice, &g_comp, ts, MC_TXT_TYPE_PLAIN, 0u, txt, 20u, &pkt);
            u8 h8[8]; mc_spool_pkt_hash8(MC_PT_TXT_MSG, pkt.payload, pkt.payload_len, h8);
            memcpy(exp_h5[i - 1u], h8, 5u);
        } else {
            build_grp_pkt(0u, ts, txt, 20u, &pkt);
            u8 h8[8]; mc_spool_pkt_hash8(MC_PT_GRP_TXT, pkt.payload, pkt.payload_len, h8);
            memcpy(exp_h5[i - 1u], h8, 5u);
        }
        CHECK_EQ(mc_spool_archive_pkt(&g_spool_server, &pkt, ts, 2u), i, "t12_arch60");
    }
    u32 now_ts = base_ts + 60u * 3600u;

    /* A. App asks for REVERSE + INDEX_ONLY + MAX_AGE(14h = 50400s):
     *    Must skip all 45 older msgs server-side and return ONLY seq 60..46 (15 items) in 1 page! */
    McspReqPage rq;
    memset(&rq, 0, sizeof(rq));
    rq.req_tag   = 0x1201u;
    rq.op        = REQ_TYPE_MCSP_PAGE;
    rq.ver       = 2u;
    rq.flags     = MCSP_FLAG_ZONE_DM | MCSP_FLAG_ZONE_GRP | MCSP_FLAG_INDEX_ONLY |
                   MCSP_FLAG_REVERSE | MCSP_FLAG_MAX_AGE;
    rq.max_items = 23u;
    rq.sess_id   = 0x1201u;
    rq.page_seq  = 1u;
    rq.epoch_id  = 0u;
    rq.after_seq = 0u; /* before_seq = 0 -> start at snap_head = 60 */
    rq.ch_cnt    = 1u;
    rq.ch_hashes[0] = ch_hash;
    rq.max_age_s = 14u * 3600u;

    u8 rqp[64], rsp[MCSP_PLAIN_MAX];
    u32 rql = mc_mcsp_encode_req(&rq, rqp, sizeof(rqp));
    u32 rsl = mc_spool_handle_req_plain(&g_spool_server, g_comp.pub_key, rqp, rql,
                                        now_ts, 2u, 10000u, rsp, sizeof(rsp));
    McspRespHdr rh;
    CHECK_EQ(mc_mcsp_decode_resp_hdr(rsp, rsl, &rh), 1u, "t12_dec_hdr");
    CHECK_EQ(rh.status, MCSP_STATUS_INDEX_DATA, "t12_idx_status");
    CHECK_EQ(rh.item_cnt, 15u, "t12_only_15_in_14h");
    CHECK_EQ(rh.scan_end_seq, 46u, "t12_scan_end_46");
    CHECK_EQ(rh.snap_rem, 0u, "t12_exact_rem_0");

    /* Verify 12-byte reverse subheader: anchor_seq=60, newest_ts=seq60, oldest_ts=seq46 */
    u32 anchor_seq = mc_rd_le32(rsp + 22u);
    u32 newest_ts  = mc_rd_le32(rsp + 26u);
    u32 oldest_ts  = mc_rd_le32(rsp + 30u);
    CHECK_EQ(anchor_seq, 60u, "t12_anchor_60");
    CHECK_EQ(newest_ts, base_ts + 60u * 3600u, "t12_newest_ts");
    CHECK_EQ(oldest_ts, base_ts + 46u * 3600u, "t12_oldest_ts");

    /* Decode all 15 descending varint deltas + 5B hashes */
    u32 pos = 34u;
    u32 prev = anchor_seq;
    for (u32 k = 0u; k < 15u; k++) {
        u32 delta = 0u;
        CHECK_EQ(test_varint_read(rsp, rsl, &pos, &delta), 1u, "t12_varint_ok");
        u32 seq = prev - delta;
        u32 exp_seq = 60u - k;
        CHECK_EQ(seq, exp_seq, "t12_desc_seq");
        CHECK_MEM(rsp + pos, exp_h5[exp_seq - 1u], 5u, "t12_desc_hash5");
        pos += 5u;
        prev = seq;
    }
    CHECK_EQ(pos, rsl, "t12_exact_end");

    /* B. Multi-page REVERSE pagination across all 60 records (max_items=23 -> 23 + 23 + 14 = 60) */
    rq.sess_id = 0x1202u;
    rq.flags = MCSP_FLAG_ZONE_DM | MCSP_FLAG_ZONE_GRP | MCSP_FLAG_INDEX_ONLY | MCSP_FLAG_REVERSE;
    rq.max_age_s = 0u;
    rq.after_seq = 0u;
    u32 total_seen = 0u;
    u32 exp_rem[3] = { 37u, 14u, 0u };
    for (u32 pg = 0u; pg < 3u; pg++) {
        rq.req_tag = 0x1210u + pg;
        rq.page_seq = (u16)(pg + 1u);
        rql = mc_mcsp_encode_req(&rq, rqp, sizeof(rqp));
        rsl = mc_spool_handle_req_plain(&g_spool_server, g_comp.pub_key, rqp, rql,
                                        now_ts, 2u, 11000u + pg * 1000u, rsp, sizeof(rsp));
        CHECK_EQ(mc_mcsp_decode_resp_hdr(rsp, rsl, &rh), 1u, "t12_pg_hdr");
        CHECK_EQ(rh.snap_rem, exp_rem[pg], "t12_pg_exact_rem");
        total_seen += rh.item_cnt;
        rq.after_seq = rh.scan_end_seq;
    }
    CHECK_EQ(total_seen, 60u, "t12_all_60_paginated_reverse");
    CHECK_EQ(rq.after_seq, 1u, "t12_reached_seq1");
    t_pass("T12_reverse_index_max_age_and_timestamps");
}

/* ============================================================================
 * T13: FETCH_LIST Security (No Foreign DM Leak) & Long DM Frag inside FETCH_LIST
 * ============================================================================ */
static void test_t13_fetch_list_security_and_frag(void) {
    CHECK_EQ(mount_fresh_spooler(0x1900u, 1u), 1u, "t13_mount");
    reset_companion_state();
    add_contact(&g_alice, "Alice");

    u8 long_txt[144];
    for (u32 i = 0u; i < 140u; i++) long_txt[i] = (u8)('A' + (i & 15u));

    Packet bob1, comp2_long, bob3;
    build_dm_pkt(&g_alice, &g_bob,  1770400001u, MC_TXT_TYPE_PLAIN, 0u, (const u8 *)"bob_secret1", 11u, &bob1);
    build_dm_pkt(&g_alice, &g_comp, 1770400002u, MC_TXT_TYPE_PLAIN, 0u, long_txt, 140u, &comp2_long);
    build_dm_pkt(&g_alice, &g_bob,  1770400003u, MC_TXT_TYPE_PLAIN, 0u, (const u8 *)"bob_secret3", 11u, &bob3);
    CHECK_EQ(mc_spool_archive_pkt(&g_spool_server, &bob1,       1770400001u, 2u), 1u, "t13_bob1");
    CHECK_EQ(mc_spool_archive_pkt(&g_spool_server, &comp2_long, 1770400002u, 2u), 2u, "t13_comp2");
    CHECK_EQ(mc_spool_archive_pkt(&g_spool_server, &bob3,       1770400003u, 2u), 3u, "t13_bob3");

    /* Comp tries to fetch [1, 2, 3]: Bob's seq 1 MUST be skipped, Comp's 164B seq 2 returns FRAG_DATA! */
    McspReqPage rq;
    memset(&rq, 0, sizeof(rq));
    rq.req_tag = 0x1901u; rq.op = REQ_TYPE_MCSP_PAGE; rq.ver = 2u;
    rq.flags = MCSP_FLAG_ZONE_DM | MCSP_FLAG_FETCH_LIST;
    rq.max_items = 6u; rq.sess_id = 0x19u; rq.page_seq = 1u; rq.epoch_id = 0x1900u;
    rq.after_seq = 0u;
    rq.fetch_cnt = 3u; rq.fetch_seqs[0] = 1u; rq.fetch_seqs[1] = 2u; rq.fetch_seqs[2] = 3u;
    u8 rqp[64], rsp[MCSP_PLAIN_MAX];
    u32 rql = mc_mcsp_encode_req(&rq, rqp, sizeof(rqp));
    u32 rsl = mc_spool_handle_req_plain(&g_spool_server, g_comp.pub_key, rqp, rql,
                                        1770400100u, 2u, 50000u, rsp, sizeof(rsp));
    McspRespHdr rh;
    CHECK_EQ(mc_mcsp_decode_resp_hdr(rsp, rsl, &rh), 1u, "t13_dec");
    CHECK_EQ(rh.status & MCSP_STATUS_TYPE_MASK, MCSP_STATUS_FRAG_DATA, "t13_skips_bob1_frags_comp2");
    CHECK_EQ(mc_rd_le32(rsp + 22u), 2u, "t13_frag_is_seq2_only");

    /* Fetch ONLY Bob's seq 3 -> EMPTY (never leaks Bob's ciphertext!) */
    rq.req_tag = 0x1902u; rq.page_seq = 2u; rq.after_seq = 2u;
    rq.fetch_cnt = 1u; rq.fetch_seqs[0] = 3u;
    rql = mc_mcsp_encode_req(&rq, rqp, sizeof(rqp));
    rsl = mc_spool_handle_req_plain(&g_spool_server, g_comp.pub_key, rqp, rql,
                                    1770400100u, 2u, 51000u, rsp, sizeof(rsp));
    CHECK_EQ(rsp[6] & MCSP_STATUS_TYPE_MASK, MCSP_STATUS_EMPTY, "t13_bob3_refused_empty");
    t_pass("T13_fetch_list_security_and_long_frag");
}

/* ============================================================================
 * T14: Companion Ultra-Thin MCEP 0x0B Proxy E2E
 *      (SEND_REQ multi-hop + 0xE0 0x0B push, DECRYPT_DM 1-shot & 2-chunk 180B,
 *       LIVE_HASHES pagination & reboot truncation — ZERO msgq slots touched!)
 * ============================================================================ */
static void test_t14_companion_mcep_proxy_e2e(void) {
    CHECK_EQ(mount_fresh_spooler(0x1400u, 1u), 1u, "t14_mount");
    memset(g_spool_server.acl, 0, sizeof(g_spool_server.acl)); /* public mode */
    g_spooler.uptime_ms = 20000u;
    g_spooler.rtc_sec   = 1770500100u;
    reset_companion_state();
    add_contact(&g_alice, "Alice");
    add_contact(&g_spooler, "Spooler");

    /* 1. LIVE_HASHES: receive live GRP + live DM + send own GRP -> 3 exact 5B hashes! */
    Packet live_grp, live_dm, own_grp, dummy_ack;
    u8 push_f[264];
    build_grp_pkt(0u, 1770500001u, (const u8 *)"Bob: hi", 7u, &live_grp);
    build_dm_pkt(&g_alice, &g_comp, 1770500002u, MC_TXT_TYPE_PLAIN, 0u, (const u8 *)"secret", 6u, &live_dm);
    build_grp_pkt(0u, 1770500003u, (const u8 *)"PKIO: mine", 10u, &own_grp);

    CHECK(mc_companion_rx_packet(&g_comp, &live_grp, push_f, &dummy_ack) > 0u, "t14_live_grp");
    CHECK(mc_companion_rx_packet(&g_comp, &live_dm,  push_f, &dummy_ack) > 0u, "t14_live_dm");
    cmp_mark_own_pkt(&g_comp, &own_grp);
    u32 msgq_before_sync = g_msgq_count;

    u8 lh_req[7] = { MCEP_OPCODE, MCEP_SUB_MCSP, MCEP_MCSP_OP_LIVE_HASHES, 0, 0, 0, 0 };
    u8 mout[200];
    u32 mln = mc_mcep_handle_cmd(&g_comp, lh_req, 7u, mout, sizeof(mout));
    CHECK_EQ(mln, 13u + 3u * 5u, "t14_lh_len");
    CHECK_EQ(mout[3], 0u, "t14_lh_flags_clean");
    CHECK_EQ(mc_rd_le32(mout + 4u), 3u, "t14_lh_head3");
    CHECK_EQ(mc_rd_le32(mout + 8u), 0u, "t14_lh_first0");
    CHECK_EQ(mout[12], 3u, "t14_lh_cnt3");

    /* Verify hash5 matches mc_spool_pkt_hash8 byte-for-byte! */
    u8 h8[8];
    mc_spool_pkt_hash8(MC_PT_GRP_TXT, live_grp.payload, live_grp.payload_len, h8);
    CHECK_MEM(mout + 13u, h8, 5u, "t14_lh_hash0_matches_spooler");
    mc_spool_pkt_hash8(MC_PT_TXT_MSG, live_dm.payload, live_dm.payload_len, h8);
    CHECK_MEM(mout + 18u, h8, 5u, "t14_lh_hash1_matches_spooler");
    mc_spool_pkt_hash8(MC_PT_GRP_TXT, own_grp.payload, own_grp.payload_len, h8);
    CHECK_MEM(mout + 23u, h8, 5u, "t14_lh_hash2_matches_spooler");

    /* Reboot detection: since_seq=999 (> head=3) returns truncated=1 & starts at 0! */
    mc_wr_le32(lh_req + 3u, 999u);
    mln = mc_mcep_handle_cmd(&g_comp, lh_req, 7u, mout, sizeof(mout));
    CHECK_EQ(mout[3] & 1u, 1u, "t14_lh_reboot_truncated");
    CHECK_EQ(mc_rd_le32(mout + 8u), 0u, "t14_lh_reboot_start0");
    CHECK_EQ(mout[12], 3u, "t14_lh_reboot_cnt3");

    /* Pagination when > 32 hashes exist */
    for (u32 k = 0u; k < 40u; k++) {
        u8 raw_dummy[24];
        memset(raw_dummy, (int)k, sizeof(raw_dummy));
        mc_mcsp_proxy_note_live_pkt(&g_mcsp_proxy, MC_PT_GRP_TXT, raw_dummy, sizeof(raw_dummy));
    }
    mc_wr_le32(lh_req + 3u, 0u);
    mln = mc_mcep_handle_cmd(&g_comp, lh_req, 7u, mout, sizeof(mout));
    CHECK_EQ(mout[3] & 2u, 2u, "t14_lh_has_more");
    CHECK_EQ(mout[12], 32u, "t14_lh_page1_32");
    mc_wr_le32(lh_req + 3u, 32u);
    mln = mc_mcep_handle_cmd(&g_comp, lh_req, 7u, mout, sizeof(mout));
    CHECK_EQ(mout[3], 0u, "t14_lh_page2_done");
    CHECK_EQ(mout[12], 11u, "t14_lh_page2_11");

    /* 2. SEND_REQ E2E multi-hop through R1 -> R2 -> Spooler -> direct 0xE0 0x0B push (0 msgq!) */
    NodeState r1, r2;
    make_node(&r1, 0x31u, MC_ADV_TYPE_REPEATER);
    make_node(&r2, 0x32u, MC_ADV_TYPE_REPEATER);
    r1.flags |= 1u; r2.flags |= 1u;

    /* Archive a 180B long DM on spooler (missed by comp) */
    u8 txt156[160];
    for (u32 i = 0u; i < 156u; i++) txt156[i] = (u8)('a' + (i & 15u));
    Packet dm_180;
    build_dm_pkt(&g_alice, &g_comp, 1770500050u, MC_TXT_TYPE_PLAIN, 0u, txt156, 156u, &dm_180);
    CHECK_EQ(dm_180.payload_len, 180u, "t14_dm180_len");
    CHECK_EQ(mc_spool_archive_pkt(&g_spool_server, &dm_180, 1770500050u, 2u), 1u, "t14_arch_dm180");

    /* Security: SEND_REQ refuses non-MCSP opcode (e.g. GET_ACCESS_LIST = 0x05) */
    u8 bad_plain[16];
    memset(bad_plain, 0, sizeof(bad_plain));
    bad_plain[4] = REQ_TYPE_GET_ACCESS_LIST;
    mln = mcep_send_req(&g_comp, g_spooler.pub_key, 0u, bad_plain, 16u, mout, sizeof(mout));
    CHECK_EQ(mout[0], RESP_CODE_ERR, "t14_proxy_rejects_non_mcsp");

    /* Page 1: FLOOD ANON_REQ (REVERSE | INDEX_ONLY) -> R1 -> R2 -> Spooler -> FLOOD resp -> 0xE0 0x0B! */
    McspReqPage rq;
    memset(&rq, 0, sizeof(rq));
    rq.req_tag = 0x14001u; rq.op = REQ_TYPE_MCSP_PAGE; rq.ver = 2u;
    rq.flags = MCSP_FLAG_ZONE_DM | MCSP_FLAG_INDEX_ONLY | MCSP_FLAG_REVERSE;
    rq.max_items = 23u; rq.sess_id = 0x14A0u; rq.page_seq = 1u;
    u8 rqp[64];
    u32 rql = mc_mcsp_encode_req(&rq, rqp, sizeof(rqp));

    g_comp.flags &= (u16)~NODE_FLAG_TX_PENDING;
    mln = mcep_send_req(&g_comp, g_spooler.pub_key, MCSP_MCEP_SEND_TX_ANON, rqp, rql, mout, sizeof(mout));
    CHECK_EQ(mln, 9u, "t14_p1_send_ok");
    CHECK_EQ(mout[3], 0u, "t14_p1_status0");
    CHECK_EQ(mout[4] & 1u, 1u, "t14_p1_is_flood");

    Packet pkt = g_comp_tx_pkt, rep;
    pkt.path_len = 0x40u;
    CHECK_EQ(mc_mesh_route_rx(&r1, &pkt), ROUTE_FORWARD_FLOOD, "t14_p1_r1");
    CHECK_EQ(mc_mesh_route_rx(&r2, &pkt), ROUTE_FORWARD_FLOOD, "t14_p1_r2");
    CHECK_EQ(mc_repeater_rx_admin_pkt(&g_spooler, &pkt, &rep, &dummy_ack), 1u, "t14_p1_spool");
    rep.path_len = 0x40u;
    CHECK_EQ(mc_mesh_route_rx(&r2, &rep), ROUTE_FORWARD_FLOOD, "t14_p1_rep_r2");
    CHECK_EQ(mc_mesh_route_rx(&r1, &rep), ROUTE_FORWARD_FLOOD, "t14_p1_rep_r1");

    u32 push_len = mc_companion_rx_packet(&g_comp, &rep, push_f, &dummy_ack);
    CHECK(push_len > 6u, "t14_p1_push_received");
    CHECK_EQ(push_f[3], MCEP_PUSH_OPCODE, "t14_p1_push_0xE0");
    CHECK_EQ(push_f[4], MCEP_SUB_MCSP, "t14_p1_push_0x0B");
    CHECK_EQ(push_f[5], g_spooler.pub_key[0], "t14_p1_push_pub0");
    CHECK_EQ(g_msgq_count, msgq_before_sync, "t14_p1_zero_msgq_touched");
    CHECK_EQ(g_mcsp_proxy.peer_path_valid, 1u, "t14_proxy_learned_direct_path");

    /* Page 2: next SEND_REQ automatically runs DIRECT [R1, R2] without FLOOD! */
    rq.req_tag = 0x14002u; rq.flags = MCSP_FLAG_ZONE_DM | MCSP_FLAG_FETCH_LIST;
    rq.page_seq = 2u; rq.fetch_cnt = 1u; rq.fetch_seqs[0] = 1u;
    rql = mc_mcsp_encode_req(&rq, rqp, sizeof(rqp));
    g_comp.flags &= (u16)~NODE_FLAG_TX_PENDING;
    mln = mcep_send_req(&g_comp, g_spooler.pub_key, 0u, rqp, rql, mout, sizeof(mout));
    CHECK_EQ(mln, 9u, "t14_p2_send_ok");
    CHECK_EQ(mout[4] & 1u, 0u, "t14_p2_is_direct");
    CHECK_EQ(mout[4] >> 1, 2u, "t14_p2_2hops");

    /* Verify full 176B FRAG_DATA fits in 179B BLE body (<= 182B iOS MTU!) */
    pkt = g_comp_tx_pkt;
    CHECK_EQ(mc_mesh_route_rx(&r1, &pkt), ROUTE_FORWARD_DIRECT, "t14_p2_r1_dir");
    CHECK_EQ(mc_mesh_route_rx(&r2, &pkt), ROUTE_FORWARD_DIRECT, "t14_p2_r2_dir");
    g_spooler.uptime_ms = 21000u;
    CHECK_EQ(mc_repeater_rx_admin_pkt(&g_spooler, &pkt, &rep, &dummy_ack), 1u, "t14_p2_spool");
    CHECK_EQ(mc_mesh_route_rx(&r2, &rep), ROUTE_FORWARD_DIRECT, "t14_p2_rep_r2_dir");
    CHECK_EQ(mc_mesh_route_rx(&r1, &rep), ROUTE_FORWARD_DIRECT, "t14_p2_rep_r1_dir");
    push_len = mc_companion_rx_packet(&g_comp, &rep, push_f, &dummy_ack);
    CHECK_EQ(push_len - 3u, 179u, "t14_p2_176_plain_179_ble_body");
    CHECK_EQ(push_f[6u + 6u] & MCSP_STATUS_TYPE_MASK, MCSP_STATUS_FRAG_DATA, "t14_p2_frag_in_push");

    /* 3. DECRYPT_DM: 1-shot short DM + 2-chunk 180B DM + CLI ignored + foreign tag + NO_KEY */
    u8 dec_in[180];
    /* 3a. 1-shot short DM */
    dec_in[0] = MCEP_OPCODE; dec_in[1] = MCEP_SUB_MCSP; dec_in[2] = MCEP_MCSP_OP_DECRYPT_DM;
    dec_in[3] = 0u; dec_in[4] = (u8)live_dm.payload_len;
    memcpy(dec_in + 5u, live_dm.payload, live_dm.payload_len);
    mln = mc_mcep_handle_cmd(&g_comp, dec_in, 5u + live_dm.payload_len, mout, sizeof(mout));
    CHECK_EQ(mln, 15u + 6u, "t14_dec1_len");
    CHECK_EQ(mout[3], MCSP_INGEST_ACCEPTED, "t14_dec1_ok");
    CHECK_MEM(mout + 4u, g_alice.pub_key, 6u, "t14_dec1_pub6");
    CHECK_EQ(mout[10], MC_TXT_TYPE_PLAIN, "t14_dec1_plain");
    CHECK_EQ(mc_rd_le32(mout + 11u), 1770500002u, "t14_dec1_ts");
    CHECK_MEM(mout + 15u, "secret", 6u, "t14_dec1_text");

    /* 3b. 2-chunk max-length 180B DM (chunk1=160B -> NEED_MORE, chunk2=20B -> ACCEPTED!) */
    dec_in[3] = 0u; dec_in[4] = 180u;
    memcpy(dec_in + 5u, dm_180.payload, 160u);
    mln = mc_mcep_handle_cmd(&g_comp, dec_in, 165u, mout, sizeof(mout));
    CHECK_EQ(mln, 4u, "t14_dec180_c1_len");
    CHECK_EQ(mout[3], MCEP_MCSP_DECRYPT_NEED_MORE, "t14_dec180_need_more");

    dec_in[3] = 160u; dec_in[4] = 180u;
    memcpy(dec_in + 5u, dm_180.payload + 160u, 20u);
    mln = mc_mcep_handle_cmd(&g_comp, dec_in, 25u, mout, sizeof(mout));
    CHECK_EQ(mln, 15u + 156u, "t14_dec180_c2_len");
    CHECK_EQ(mout[3], MCSP_INGEST_ACCEPTED, "t14_dec180_ok");
    CHECK_MEM(mout + 15u, txt156, 156u, "t14_dec180_text_match");

    /* 3c. CLI DM ignored, foreign tag rejected, unknown sender NO_KEY; ZERO msgq mutated! */
    Packet cli_dm, for_dm, bob_dm;
    build_dm_pkt(&g_alice, &g_comp, 1770500060u, MC_TXT_TYPE_CLI_COMMAND, 0u, (const u8 *)"reboot", 6u, &cli_dm);
    build_dm_pkt(&g_alice, &g_bob,  1770500061u, MC_TXT_TYPE_PLAIN, 0u, (const u8 *)"forbob", 6u, &for_dm);
    build_dm_pkt(&g_bob,   &g_comp, 1770500062u, MC_TXT_TYPE_PLAIN, 0u, (const u8 *)"unk", 3u, &bob_dm);

    dec_in[3] = 0u; dec_in[4] = (u8)cli_dm.payload_len;
    memcpy(dec_in + 5u, cli_dm.payload, cli_dm.payload_len);
    mc_mcep_handle_cmd(&g_comp, dec_in, 5u + cli_dm.payload_len, mout, sizeof(mout));
    CHECK_EQ(mout[3], MCSP_INGEST_IGNORED, "t14_dec_cli_ignored");

    dec_in[3] = 0u; dec_in[4] = (u8)for_dm.payload_len;
    memcpy(dec_in + 5u, for_dm.payload, for_dm.payload_len);
    mc_mcep_handle_cmd(&g_comp, dec_in, 5u + for_dm.payload_len, mout, sizeof(mout));
    CHECK_EQ(mout[3], MCSP_INGEST_FOREIGN_TAG, "t14_dec_foreign_tag");

    dec_in[3] = 0u; dec_in[4] = (u8)bob_dm.payload_len;
    memcpy(dec_in + 5u, bob_dm.payload, bob_dm.payload_len);
    mc_mcep_handle_cmd(&g_comp, dec_in, 5u + bob_dm.payload_len, mout, sizeof(mout));
    CHECK_EQ(mout[3], MCSP_INGEST_NO_KEY, "t14_dec_nokey");
    CHECK_EQ(g_msgq_count, msgq_before_sync, "t14_proxy_never_touches_msgq");
    t_pass("T14_companion_mcep_proxy_e2e");
}

/* ============================================================================
 * T15 (H10): Pre-sync records from an earlier boot never block catch-up
 * ============================================================================ */
static void test_t15_presync_records_do_not_hide_newer_ones(void) {
    CHECK_EQ(mount_fresh_spooler(0x1501u, 0u), 1u, "t15_mount");
    Packet p;
    build_dm_pkt(&g_alice, &g_comp, 1765700000u, MC_TXT_TYPE_PLAIN, 0u, (const u8 *)"presync", 7u, &p);
    CHECK_EQ(mc_spool_archive_pkt(&g_spool_server, &p, 40u, 0u), 1u, "t15_arch_presync");

    SpoolFlashOps ops = mf_ops();
    CHECK_EQ(mc_spool_server_mount(&g_spool_server, &ops, MOCK_FLASH_BASE, MOCK_FLASH_SIZE, 30u,
                                   0x1501u, 0u), 1u, "t15_reboot");
    CHECK_EQ(g_spool_server.zones[SPOOL_ZONE_DM].max_evicted_seq, 1u, "t15_presync_marked_gap");

    build_dm_pkt(&g_alice, &g_comp, 1765700100u, MC_TXT_TYPE_PLAIN, 0u, (const u8 *)"after", 5u, &p);
    CHECK_EQ(mc_spool_archive_pkt(&g_spool_server, &p, 1765700100u, 2u), 2u, "t15_arch_after");

    McspReqPage rq;
    McspRespHdr rh;
    u8 rqp[64], resp_p[MCSP_PLAIN_MAX];
    memset(&rq, 0, sizeof(rq));
    rq.req_tag = 0x15001u; rq.op = REQ_TYPE_MCSP_PAGE; rq.ver = 2u;
    rq.flags = MCSP_FLAG_ZONE_DM; rq.max_items = 6u; rq.sess_id = 0x1501u; rq.page_seq = 1u;
    u32 rql = mc_mcsp_encode_req(&rq, rqp, sizeof(rqp));
    u32 rsl = mc_spool_handle_req_plain(&g_spool_server, g_comp.pub_key, rqp, rql,
                                        1765700200u, 2u, 1000u, resp_p, sizeof(resp_p));
    CHECK_EQ(mc_mcsp_decode_resp_hdr(resp_p, rsl, &rh), 1u, "t15_fwd_dec");
    CHECK_EQ(rh.status & MCSP_STATUS_TYPE_MASK, MCSP_STATUS_OK_DATA, "t15_fwd_ok_not_busy");
    CHECK_EQ(rh.status & MCSP_STATUS_HISTORY_GAP, MCSP_STATUS_HISTORY_GAP, "t15_fwd_gap_flag");
    CHECK_EQ(rh.item_cnt, 1u, "t15_fwd_one_newer_item");
    CHECK_EQ(mc_rd_le32(resp_p + 22u), 2u, "t15_fwd_seq_2");

    /* Also check REVERSE mode reports OK_DATA + HISTORY_GAP (not masked as normal expiry) */
    rq.req_tag = 0x15002u; rq.flags = MCSP_FLAG_ZONE_DM | MCSP_FLAG_REVERSE;
    rq.sess_id = 0x1502u; rq.page_seq = 1u;
    rql = mc_mcsp_encode_req(&rq, rqp, sizeof(rqp));
    rsl = mc_spool_handle_req_plain(&g_spool_server, g_comp.pub_key, rqp, rql,
                                    1765700200u, 2u, 2000u, resp_p, sizeof(resp_p));
    CHECK_EQ(mc_mcsp_decode_resp_hdr(resp_p, rsl, &rh), 1u, "t15_rev_dec");
    CHECK_EQ(rh.status & MCSP_STATUS_TYPE_MASK, MCSP_STATUS_OK_DATA, "t15_rev_ok_not_busy");
    CHECK_EQ(rh.status & MCSP_STATUS_HISTORY_GAP, MCSP_STATUS_HISTORY_GAP, "t15_rev_gap_flag");
    CHECK_EQ(rh.item_cnt, 1u, "t15_rev_one_newer_item");
    t_pass("T15_presync_records_do_not_hide_newer_ones");
}

/* ============================================================================
 * T16 (M23): Replaying one recorded packet must not fill the archive
 * ============================================================================ */
static void test_t16_replay_does_not_fill_archive(void) {
    CHECK_EQ(mount_fresh_spooler(0x2300u, 1u), 1u, "m23_mount");
    Packet p, q;
    build_dm_pkt(&g_alice, &g_comp, 1765800000u, MC_TXT_TYPE_PLAIN, 0u, (const u8 *)"first", 5u, &p);
    build_dm_pkt(&g_alice, &g_comp, 1765800001u, MC_TXT_TYPE_PLAIN, 0u, (const u8 *)"other", 5u, &q);
    CHECK_EQ(mc_spool_archive_pkt(&g_spool_server, &p, 1765800000u, 2u), 1u, "m23_first");
    for (u32 i = 0u; i < 100u; i++) {
        CHECK_EQ(mc_spool_archive_pkt(&g_spool_server, &p, 1765800010u + i, 2u), 0u, "m23_replay_skipped");
    }
    CHECK_EQ(g_spool_server.zones[SPOOL_ZONE_DM].live_count, 1u, "m23_one_record");
    CHECK_EQ(mc_spool_archive_pkt(&g_spool_server, &q, 1765800200u, 2u), 2u, "m23_other_same_size_kept");
    SpoolFlashOps ops = mf_ops();
    CHECK_EQ(mc_spool_server_mount(&g_spool_server, &ops, MOCK_FLASH_BASE, MOCK_FLASH_SIZE, 30u,
                                   0x2300u, 2u), 1u, "m23_remount");
    CHECK_EQ(mc_spool_archive_pkt(&g_spool_server, &p, 1765800300u, 2u), 0u, "m23_replay_after_reboot");
    t_pass("T16_replay_does_not_fill_archive");
}

/* ============================================================================
 * T17 (M24): Never write over a record cut off by a power loss
 * ============================================================================ */
static void test_t17_write_after_torn_record(void) {
    CHECK_EQ(mount_fresh_spooler(0x2400u, 1u), 1u, "m24_mount");
    Packet p;
    build_dm_pkt(&g_alice, &g_comp, 1765900000u, MC_TXT_TYPE_PLAIN, 0u, (const u8 *)"rec-0", 5u, &p);
    CHECK_EQ(mc_spool_archive_pkt(&g_spool_server, &p, 1765900000u, 2u), 1u, "m24_rec0");
    build_dm_pkt(&g_alice, &g_comp, 1765900001u, MC_TXT_TYPE_PLAIN, 0u, (const u8 *)"torn!", 5u, &p);
    g_mflash.fail_write_countdown = 3u;     /* header and payload written, magic lost */
    CHECK_EQ(mc_spool_archive_pkt(&g_spool_server, &p, 1765900001u, 2u), 0u, "m24_torn");
    SpoolFlashOps ops = mf_ops();
    CHECK_EQ(mc_spool_server_mount(&g_spool_server, &ops, MOCK_FLASH_BASE, MOCK_FLASH_SIZE, 30u,
                                   0x2400u, 2u), 1u, "m24_power_back");
    for (u32 i = 0u; i < 5u; i++) {
        u8 txt[5] = { 'n', 'e', 'w', '-', (u8)('0' + i) };
        build_dm_pkt(&g_alice, &g_comp, 1765900010u + i, MC_TXT_TYPE_PLAIN, 0u, txt, 5u, &p);
        CHECK_EQ(mc_spool_archive_pkt(&g_spool_server, &p, 1765900010u + i, 2u), 2u + i, "m24_new");
    }
    CHECK_EQ(mc_spool_server_mount(&g_spool_server, &ops, MOCK_FLASH_BASE, MOCK_FLASH_SIZE, 30u,
                                   0x2400u, 3u), 1u, "m24_remount");
    CHECK_EQ(g_spool_server.zones[SPOOL_ZONE_DM].live_count, 6u, "m24_all_good_records_live");
    CHECK_EQ(g_spool_server.next_seq, 7u, "m24_next_seq");
    t_pass("T17_write_after_torn_record");
}

/* ============================================================================
 * T18: Eviction gap survives reboot and power loss behind freshly erased sector
 * ============================================================================ */
static void test_t18_gap_survives_reboot(void) {
    CHECK_EQ(mount_fresh_spooler(0x2700u, 1u), 1u, "gap_mount");
    Packet p;
    SpoolFlashOps ops = mf_ops();
    u32 n = 0u;
    for (; n < 5u; n++) {
        build_dm_pkt(&g_alice, &g_comp, 1766000000u + n, MC_TXT_TYPE_PLAIN, 0u, (const u8 *)"gap", 3u, &p);
        CHECK(mc_spool_archive_pkt(&g_spool_server, &p, 1766000000u + n, 2u) != 0u, "gap_few");
    }
    CHECK_EQ(mc_spool_server_mount(&g_spool_server, &ops, MOCK_FLASH_BASE, MOCK_FLASH_SIZE, 30u, 0x2700u, 2u), 1u, "gap_re1");
    CHECK_EQ(g_spool_server.zones[SPOOL_ZONE_DM].max_evicted_seq, 0u, "gap_none_before_wrap");
    while (g_spool_server.zones[SPOOL_ZONE_DM].max_evicted_seq == 0u && n < 4000u) {
        build_dm_pkt(&g_alice, &g_comp, 1766000000u + n, MC_TXT_TYPE_PLAIN, 0u, (const u8 *)"gap", 3u, &p);
        CHECK(mc_spool_archive_pkt(&g_spool_server, &p, 1766000000u + n, 2u) != 0u, "gap_fill");
        n++;
    }
    u32 evicted = g_spool_server.zones[SPOOL_ZONE_DM].max_evicted_seq;
    CHECK(evicted != 0u, "gap_evicted");
    CHECK_EQ(mc_spool_server_mount(&g_spool_server, &ops, MOCK_FLASH_BASE, MOCK_FLASH_SIZE, 30u, 0x2700u, 3u), 1u, "gap_re2");
    CHECK_EQ(g_spool_server.zones[SPOOL_ZONE_DM].max_evicted_seq, evicted, "gap_kept_after_reboot");
    /* Power lost after the next sector was erased and before its first record was written */
    {
        const SpoolZone *z = &g_spool_server.zones[SPOOL_ZONE_DM];
        u32 nxt = z->wr_sector + 1u;
        CHECK(nxt + 1u < z->sector_count, "gap_erase_inside_zone");
        CHECK_EQ(ops.erase_sector(ops.ctx, z->base_addr + nxt * 4096u), 1u, "gap_erase_next");
        CHECK_EQ(mc_spool_server_mount(&g_spool_server, &ops, MOCK_FLASH_BASE, MOCK_FLASH_SIZE, 30u, 0x2700u, 4u), 1u, "gap_re3");
        CHECK(g_spool_server.zones[SPOOL_ZONE_DM].max_evicted_seq > evicted, "gap_seen_behind_erased_sector");
    }
    t_pass("T18_gap_survives_reboot");
}

/* ============================================================================
 * T19 (M25 + TTL bounds): Limit new public clients, allow returning/ACL, cap TTL
 * ============================================================================ */
static void test_t19_public_clients_limited_and_ttl(void) {
    static NodeState st;
    CHECK_EQ(mount_fresh_spooler(0x2500u, 1u), 1u, "m25_mount");
    memset(g_spool_server.acl, 0, sizeof(g_spool_server.acl));
    g_spool_server.public_mode = 1u;
    u32 served = 0u, first_ok = 0u;
    Packet tx, rep, ack;
    McspReqPage rq;
    u8 rqp[64], mout[32];

    for (u32 i = 0u; i < 40u; i++) {
        make_node(&st, (u8)(0x90u + i), MC_ADV_TYPE_CHAT);
        reset_companion_state();
        memset(&rq, 0, sizeof(rq));
        rq.req_tag = 0x25000u + i; rq.op = REQ_TYPE_MCSP_PAGE; rq.ver = 2u;
        rq.flags = MCSP_FLAG_ZONE_DM; rq.max_items = 4u;
        rq.sess_id = (u16)(0x2500u + i); rq.page_seq = 1u;
        u32 rql = mc_mcsp_encode_req(&rq, rqp, sizeof(rqp));
        st.flags &= (u16)~NODE_FLAG_TX_PENDING;
        CHECK_EQ(mcep_send_req(&st, g_spooler.pub_key, MCSP_MCEP_SEND_TX_ANON, rqp, rql, mout, sizeof(mout)), 9u, "m25_req");
        tx = g_comp_tx_pkt;
        g_spooler.uptime_ms = 9000000u + i * 1000u;
        u32 ok = mc_repeater_rx_admin_pkt(&g_spooler, &tx, &rep, &ack);
        served += ok;
        if (i == 0u) first_ok = ok;
    }
    CHECK_EQ(first_ok, 1u, "m25_first_client_served");
    CHECK_EQ(served, 16u, "m25_sixteen_new_clients_per_window");
    /* One of the sixteen comes back after its session has ended */
    memset(g_spool_server.sessions, 0, sizeof(g_spool_server.sessions));
    {
        static NodeState again;
        make_node(&again, 0x93u, MC_ADV_TYPE_CHAT);
        reset_companion_state();
        memset(&rq, 0, sizeof(rq));
        rq.req_tag = 0x26001u; rq.op = REQ_TYPE_MCSP_PAGE; rq.ver = 2u;
        rq.flags = MCSP_FLAG_ZONE_DM; rq.max_items = 4u;
        rq.sess_id = 0x2601u; rq.page_seq = 1u;
        u32 rql = mc_mcsp_encode_req(&rq, rqp, sizeof(rqp));
        again.flags &= (u16)~NODE_FLAG_TX_PENDING;
        CHECK_EQ(mcep_send_req(&again, g_spooler.pub_key, MCSP_MCEP_SEND_TX_ANON, rqp, rql, mout, sizeof(mout)), 9u, "m25_again_req");
        g_spooler.uptime_ms += 1000u;
        CHECK_EQ(mc_repeater_rx_admin_pkt(&g_spooler, &g_comp_tx_pkt, &rep, &ack), 1u, "m25_returning_client_served");
    }
    /* After the window the door opens again */
    g_spooler.uptime_ms = 9000000u + 600000u;
    CHECK_EQ(mc_repeater_rx_admin_pkt(&g_spooler, &tx, &rep, &ack), 1u, "m25_next_window");
    /* A client in the ACL is never limited */
    g_spool_server.public_new_cnt = 1000u;
    g_spool_server.public_new_since_ms = g_spooler.uptime_ms;
    mc_spool_acl_add(&g_spool_server, g_comp.pub_key);
    reset_companion_state();
    memset(&rq, 0, sizeof(rq));
    rq.req_tag = 0x25FFFu; rq.op = REQ_TYPE_MCSP_PAGE; rq.ver = 2u;
    rq.flags = MCSP_FLAG_ZONE_DM; rq.max_items = 4u;
    rq.sess_id = 0x25FFu; rq.page_seq = 1u;
    {
        u32 rql = mc_mcsp_encode_req(&rq, rqp, sizeof(rqp));
        g_comp.flags &= (u16)~NODE_FLAG_TX_PENDING;
        CHECK_EQ(mcep_send_req(&g_comp, g_spooler.pub_key, MCSP_MCEP_SEND_TX_ANON, rqp, rql, mout, sizeof(mout)), 9u, "m25_acl_req");
        g_spooler.uptime_ms += 1000u;
        CHECK_EQ(mc_repeater_rx_admin_pkt(&g_spooler, &g_comp_tx_pkt, &rep, &ack), 1u, "m25_acl_client_served");
    }
    /* TTL bounds (1-720 hours) */
    {
        u8 resp[64];
        u32 n = mc_cli_ext(&g_spooler, (const u8 *)"spooler ttl 0", 13u, resp, sizeof(resp));
        CHECK(n > 3u && memcmp(resp, "ERR", 3u) == 0, "ttl_zero_rejected");
        n = mc_cli_ext(&g_spooler, (const u8 *)"spooler ttl 9999999", 19u, resp, sizeof(resp));
        CHECK(n > 3u && memcmp(resp, "ERR", 3u) == 0, "ttl_overflow_rejected");
        n = mc_cli_ext(&g_spooler, (const u8 *)"spooler ttl 720", 15u, resp, sizeof(resp));
        CHECK(n >= 2u && memcmp(resp, "OK", 2u) == 0, "ttl_720_accepted");
    }
    t_pass("T19_public_clients_limited_and_ttl");
}

int test_main(void) {
    t_puts("=== MCSP v2.3 Spooler + MCEP 0x0B Proxy Suite ===\n");
    make_node(&g_alice,   0x11u, MC_ADV_TYPE_CHAT);
    make_node(&g_bob,     0x22u, MC_ADV_TYPE_CHAT);
    make_node(&g_spooler, 0x55u, MC_ADV_TYPE_REPEATER);
    make_node(&g_comp,    0x77u, MC_ADV_TYPE_CHAT);

    test_t01_codec_and_vectors();
    test_t02_long_dm_fragmentation();
    test_t03_snapshot_ack_and_late_resp();
    test_t04_two_zone_history_gap();
    test_t05_power_fail_commit();
    test_t06_public_anon_and_acl_mode();
    test_t07_ttl_boot_gen_and_clock_anchor();
    test_t08_partition_dedup_cli_and_airtime();
    test_t09_prefs_persistence();
    test_t10_mcep_features_and_ui();
    test_t11_fast_index_cold_scan_and_6item_page();
    test_t12_reverse_index_max_age_and_timestamps();
    test_t13_fetch_list_security_and_frag();
    test_t14_companion_mcep_proxy_e2e();
    test_t15_presync_records_do_not_hide_newer_ones();
    test_t16_replay_does_not_fill_archive();
    test_t17_write_after_torn_record();
    test_t18_gap_survives_reboot();
    test_t19_public_clients_limited_and_ttl();

    t_puts("=== ALL MCSP v2.3 SPOOLER + MCEP 0x0B TESTS PASSED ===\n");
    return 0;
}
