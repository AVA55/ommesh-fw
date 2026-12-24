/* ============================================================================
 * MeshCore Freestanding C — MCSP v2.3 Offline Catch-Up / Spooler + Proxy Header
 * Zero-heap, Tri-ISA (ARM / RV32 / Xtensa) implementation:
 *  - Repeater Spooler Server: 2-zone NOR archive, MCSP v2.3 (REVERSE, MAX_AGE,
 *    INDEX_ONLY with timestamps, FETCH_LIST, 2-part FRAG_DATA, dedup ring)
 *  - Companion Thin MCEP Proxy (0x70 0x0B): stateless LoRa crypto relay +
 *    read-only DM decrypt + 512-slot 5-byte live packet hash ring (~2.9 KiB RAM)
 * ============================================================================ */
#ifndef MC_SPOOLER_H
#define MC_SPOOLER_H

#include "mc_core.h"

#define SPOOL_SECTOR_SIZE       4096u
#define SPOOL_ZONE_GRP          0u
#define SPOOL_ZONE_DM           1u
#if MC_HAS_WIFI
#define SPOOL_IDX_CAP           512u  /* ESP32-S3/C6 RAM index (512 * 12B = 6 KiB) */
#else
#define SPOOL_IDX_CAP           256u  /* non-Wi-Fi/QEMU RAM index (256 * 12B = 3 KiB) */
#endif
#define SPOOL_SESS_MAX          8u
#define SPOOL_PENDING_RX_CAP    8u
#define SPOOL_RECENT_ARCH_CAP   32u   /* recent archived pkt_hash8 ring (dedups overheard DIRECT hops) */
#define MCSP_PAGE_MAX_ITEMS     6u
#define MCSP_INDEX_MAX_ITEMS    25u
#define MCSP_REV_INDEX_MAX_ITEMS 23u
#define MCSP_FETCH_MAX_SEQS     16u
#define MCSP_INDEX_HASH_LEN     5u

/* Ultra-thin Companion MCEP 0x0B proxy limits */
#define MCSP_LIVE_HASH_CAP      512u  /* 512 * 5B = 2,560 B live RX + own TX hash prefixes */
#define MCSP_PROXY_TAGS         8u    /* recent MCSP req_tags for response interception */
#define MCSP_LIVE_HASH_PAGE_MAX 32u   /* 32 * 5B + 13B hdr = 173B <= COMP_MAX_FRAME_SIZE(176) */
#define MCSP_MCEP_SEND_TX_ANON  0x01u
#define MCSP_MCEP_SEND_TX_FLOOD 0x02u

/* Unified Flash callbacks (4096 B sectors, 4-byte aligned reads/writes) */
typedef struct {
    u32 (*read)(void *ctx, u32 addr, u8 *out, u32 len);
    u32 (*write)(void *ctx, u32 addr, const u8 *data, u32 len);
    u32 (*erase_sector)(void *ctx, u32 addr);
    void *ctx;
} SpoolFlashOps;

/* Exact 32-byte NOR Flash record header (LE, magic written LAST for commit) */
typedef struct {
    u32 magic;       /* +0  0x5053434D ("MCSP" LE) */
    u32 seq_id;      /* +4  unified monotonic per-epoch seq (>0) */
    u32 rx_ts;       /* +8  Unix sec if clock_qual>=2 else uptime_s */
    u16 boot_gen;    /* +12 monotonic boot counter */
    u8  clock_qual;  /* +14 0=uptime, 1=unverified_rtc, 2=timesync */
    u8  flags;       /* +15 bit0=zone_dm; bits1..7=0 */
    u8  ptype;       /* +16 MC_PT_TXT_MSG(2) | MC_PT_GRP_TXT(5) */
    u8  tag0;        /* +17 dst_hash (DM) | ch_hash (GRP) */
    u8  tag1;        /* +18 src_hash (DM) | 0 */
    u8  payload_len; /* +19 1..184 */
    u8  pkt_hash8[8];/* +20 8-byte packet hash (type + raw_payload) */
    u32 crc32;       /* +28 IEEE CRC-32 over [+4..+27] + raw_payload[0..len-1] */
} SpoolFlashHdr;

_Static_assert(sizeof(SpoolFlashHdr) == MCSP_FLASH_HDR_SIZE, "SpoolFlashHdr must be 32B");

/* Compact 12-byte RAM index entry */
typedef struct {
    u32 seq_id;      /* +0 */
    u32 flash_off;   /* +4 byte address in flash */
    u8  tag0;        /* +8 */
    u8  ptype;       /* +9 */
    u8  payload_len; /* +10 */
    u8  flags;       /* +11 bit0=zone_dm, bits1..2=clock_qual */
} SpoolIdxEntry;

_Static_assert(sizeof(SpoolIdxEntry) == 12u, "SpoolIdxEntry must be 12B");

typedef struct {
    u32 base_addr;
    u32 sector_count;
    u32 wr_sector;
    u32 wr_off;
    u32 max_evicted_seq;
    u32 live_count;
} SpoolZone;

typedef struct {
    u8  pub32[32];
    u8  used;
    u8  _pad[3];
} SpoolAclEntry;

typedef struct {
    u8  used;
    u8  snapshot_clock_qual;
    u16 sess_id;
    u8  client_pub32[32];
    u32 snapshot_head_seq;
    u32 snapshot_ts;
    u16 last_page_seq;
    u16 last_frag_rem;
    u32 last_after_seq;
    u32 last_scan_end_seq;
    u32 last_frag_seq;
    u32 last_act_ms;
    u8  ret_path_valid;
    u8  ret_path_len;
    u8  ret_was_flood;
    u8  last_frag_rev;
    u8  ret_path[MC_MAX_PATH_SIZE];
} SpoolSession;

typedef struct {
    u8  used;
    u8  ptype;
    u8  payload_len;
    u8  clock_qual;
    u32 rx_ts;
    u8  pkt_hash8[8];
    u8  payload[MC_MAX_PACKET_PAYLOAD];
} SpoolPendingRx;

typedef struct {
    SpoolFlashOps fl;
    u8  partition_valid;
    u8  needs_format;
    u8  enabled;
    u8  allow_grp;
    u8  strict_ttl;
    u8  public_mode; /* 1=open via ANON_REQ (default), 0=acl-only */
    u16 boot_gen;
    u16 max_flash_boot_gen;
    u8  sync_anchored;
    u8  last_reply_was_spool;
    u8  _pad_sync[2];
    u32 sync_utc_s;
    u32 sync_uptime_s;
    u32 last_anon_ms;
    u32 pending_base;
    u32 pending_size;
    u32 pending_dm_pct;
    u32 epoch_id;
    u32 next_seq;
    u32 ttl_secs;
    u32 stat_archived;
    u32 stat_served;
    u32 stat_rejected;
    u32 stat_rx_dropped;
    SpoolZone      zones[2]; /* 0=GRP, 1=DM */
    SpoolAclEntry  acl[MCSP_ACL_MAX];
    SpoolSession   sessions[SPOOL_SESS_MAX];
    u32            public_new_since_ms;  /* window of new public clients */
    u32            public_new_cnt;
    u32            idx_head;
    u32            idx_count;
    u32            idx_floor_seq;
    SpoolIdxEntry  idx[SPOOL_IDX_CAP];
    u32            pend_head;
    u32            pend_count;
    SpoolPendingRx pend_rx[SPOOL_PENDING_RX_CAP];
    u32            recent_arch_pos;
    u32            recent_arch_cnt;
    u8             recent_arch_h8[SPOOL_RECENT_ARCH_CAP][8];
} SpoolServer;

/* Decoded MCSP v2.3 wire structs */
typedef struct {
    u32 req_tag;
    u8  op;
    u8  ver;
    u8  flags;
    u8  max_items;
    u16 sess_id;
    u16 page_seq;
    u32 epoch_id;
    u32 after_seq;   /* REVERSE=0: strictly > after_seq; REVERSE=1: before_seq (0 = from snap_head) */
    u8  sub_ver;
    u8  ch_cnt;
    u16 frag_want;
    u8  ch_hashes[MCSP_MAX_CHANNELS];
    u32 max_age_s;   /* valid when flags & MCSP_FLAG_MAX_AGE (0 = server default TTL) */
    u8  fetch_cnt;
    u8  _pad_fetch[3];
    u32 fetch_seqs[MCSP_FETCH_MAX_SEQS];
} McspReqPage;

typedef struct {
    u32 req_tag;
    u8  op;
    u8  ver;
    u8  flags;
    u8  reason;
    u16 sess_id;
    u16 page_seq;
    u32 acked_seq;
} McspPageAck;

typedef struct {
    u32 req_tag;
    u8  op;
    u8  ver;
    u8  status;       /* bit7 = MCSP_STATUS_HISTORY_GAP, bits0..6 = type */
    u8  item_cnt;
    u16 sess_id;
    u16 page_seq;
    u32 epoch_id;
    u32 scan_end_seq;
    u16 snap_rem;
} McspRespHdr;

/* Ultra-thin Companion MCEP 0x0B proxy state (~2.9 KiB total, zero Flash writes) */
typedef struct {
    u8  live_h5[MCSP_LIVE_HASH_CAP][MCSP_INDEX_HASH_LEN];
    u32 live_seq;                       /* monotonic count of live RX + own TX packets */
    u32 recent_tags[MCSP_PROXY_TAGS];
    u8  recent_pub0[MCSP_PROXY_TAGS];
    u32 recent_pos;
    u8  peer_pub32[32];
    u8  peer_pub_valid;
    u8  peer_path_valid;
    u8  peer_path_len;
    u8  _pad_peer;
    u8  peer_path[MC_MAX_PATH_SIZE];
    u8  dm_stage[MC_MAX_PACKET_PAYLOAD];
    u8  dm_stage_total;
    u8  dm_stage_have;
    u8  _pad_dm[2];
} McspProxy;

/* Global instances (Repeater links g_spool_server; Companion links g_mcsp_proxy) */
extern SpoolServer g_spool_server;
extern McspProxy   g_mcsp_proxy;

/* ---- Core CRC & Record Helpers ---- */
u32  mc_spool_crc32(const u8 *buf, u32 len);
u32  mc_spool_record_aligned_size(u8 payload_len);
void mc_spool_pkt_hash8(u8 ptype, const u8 *raw_payload, u32 raw_len, u8 out8[8]);

/* ---- Wire Codec (v2.3, strict validation) ---- */
u32 mc_mcsp_encode_req(const McspReqPage *req, u8 *out_plain, u32 cap);
u32 mc_mcsp_decode_req(const u8 *plain, u32 dec_len, McspReqPage *out);
u32 mc_mcsp_encode_ack(const McspPageAck *ack, u8 *out_plain, u32 cap);
u32 mc_mcsp_decode_ack(const u8 *plain, u32 dec_len, McspPageAck *out);
u32 mc_mcsp_decode_resp_hdr(const u8 *plain, u32 dec_len, McspRespHdr *out);

/* ---- Server Archive & ACL (Repeater) ---- */
void mc_spool_server_init(SpoolServer *srv);
u32  mc_spool_server_mount(SpoolServer *srv, const SpoolFlashOps *fl,
                           u32 base_addr, u32 total_bytes, u32 dm_pct,
                           u32 default_epoch, u16 boot_gen);
u32  mc_spool_esp_mount_safe(SpoolServer *srv, const SpoolFlashOps *fl,
                             u32 comp_base, u32 comp_size,
                             u32 run_base, u32 run_size,
                             u32 tgt_base, u32 tgt_size,
                             u32 mc_base, u32 mc_size,
                             u32 default_epoch, u16 boot_gen);
u32  mc_spool_server_format(SpoolServer *srv);
void mc_spool_server_clear(SpoolServer *srv, u32 new_epoch);
u32  mc_spool_enqueue_rx(SpoolServer *srv, const Packet *pkt, u32 rx_ts, u8 clock_qual);
u32  mc_spool_poll_flush(SpoolServer *srv);
u32  mc_spool_acl_add(SpoolServer *srv, const u8 pub32[32]);
u32  mc_spool_acl_del(SpoolServer *srv, const u8 pub32[32]);
u32  mc_spool_acl_find(const SpoolServer *srv, u8 src_hash, u32 start_idx);
u32  mc_spool_clock_sample(SpoolServer *srv, const NodeState *node,
                           u32 now_ms, u8 *out_clock_qual);
u32  mc_spool_archive_pkt(SpoolServer *srv, const Packet *pkt,
                          u32 rx_ts, u8 clock_qual);
u32  mc_spool_handle_req_plain(SpoolServer *srv, const u8 client_pub32[32],
                               const u8 *plain, u32 dec_len,
                               u32 now_ts, u8 now_clock_qual, u32 now_ms,
                               u8 *out_plain, u32 out_cap);

/* ---- Repeater & CLI Integration Hooks ---- */
u32  mc_spooler_rx_req(NodeState *node, const Packet *pkt, Packet *out_reply_pkt);
u32  mc_spooler_rx_anon_req(NodeState *node, const Packet *pkt, const u8 secret32[32],
                            const u8 *plain, u32 dec_len, Packet *out_reply_pkt);
u32  mc_spooler_cli(NodeState *node, const u8 *cmd, u32 cmd_len, u8 *resp, u32 cap);
void mc_spool_prefs_load_kv(const u8 *line);
void mc_spool_prefs_save_kv(u8 *buf, u32 cap, u32 *pos);

/* ---- Companion Ultra-Thin MCEP 0x0B Proxy (src/proto/mcsp_proxy.c) ---- */
void mc_mcsp_proxy_init(McspProxy *p);
void mc_mcsp_proxy_note_live_pkt(McspProxy *p, u8 ptype, const u8 *raw_payload, u32 raw_len);
u32  mc_mcsp_proxy_handle_mcep(McspProxy *p, NodeState *node,
                               const u8 *in, u32 in_len, u8 *out, u32 out_cap);
u32  mc_mcsp_proxy_handle_resp(McspProxy *p, const u8 peer_pub32[32],
                               const Packet *pkt, const u8 *plain, u32 dlen,
                               u8 *out_push_frame);

/* Read-only Companion DM decryptor (implemented in src/core/comp_rx.c) */
u32  mc_companion_decrypt_dm_ro(const NodeState *node, const u8 *raw, u32 raw_len,
                                u8 out_pub6[6], u8 *out_txt_type, u32 *out_sender_ts,
                                u8 *out_text, u32 text_cap, u32 *out_text_len);

/* MCEP v4 capability discovery helpers (return feature version, 0 = absent) */
u32  mc_spool_mcep_server_active(void);
u32  mc_spool_mcep_client_ready(void);

#endif /* MC_SPOOLER_H */
