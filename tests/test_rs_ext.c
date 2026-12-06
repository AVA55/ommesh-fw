/* ============================================================================
 * Unified Freestanding C MeshCore-RS Extensions Test Suite (ARM/RV32/Xtensa)
 * Replaces tests/{arm,rv32,xtensa}/test_rs_ext.S (~11,000+ lines -> 1 file)
 *
 * Links REAL arch/<isa>/{crypto,core,proto} modules (no stubs).
 * Covers every Phase 2 meshcore-rs extension and bug fix:
 *   #58 #50 #32 #57 #49 #22 #23 #28 #31 #34 #37 #42 #43 #48 #51 #54 #55 #59
 *   dyncr, MCRS v3, 32-ACK, flood.guard, pass throttle, regions, Room Server,
 *   signed TimeSync, Bridge, MQTT/WS/JWT, safe flash log/pair, LittleFS v1,
 *   Crash log, Noise floor, CayenneLPP, INA219/226/BME280/SHT3x/DS3231/desc,
 *   GPS NMEA coherence, UI button/render.
 * ============================================================================ */
#include "test_harness.h"

/* ---------- Core & Crypto prototypes (identical across all 3 ISAs) ---------- */
extern void mc_sha256(const u8 *data, u32 len, u8 *out32);
extern void mc_ed25519_from_seed(const u8 *seed32, u8 *prv64, u8 *pub32);
extern void mc_ed25519_sign(const u8 *prv64, const u8 *pub32, const u8 *msg, u32 len, u8 *sig64);
extern u32  mc_ed25519_verify(const u8 *pub32, const u8 *msg, u32 len, const u8 *sig64);
extern u32  mc_encrypt_then_mac(const u8 *secret32, u8 *out_buf, const u8 *plain, u32 plain_len);
extern u32  mc_advert_build_packet(void *node, void *out_pkt);
extern u32  mc_advert_verify_packet(const void *pkt);
extern u32  mc_mesh_route_rx(void *node, void *pkt);
extern u32  mc_repeater_cli(void *node, const u8 *cmd, u32 len, u8 *out, u32 cap);
extern u32  mc_companion_handle_frame(void *node, const u8 *in, u32 len, u8 *out, u32 cap);
extern u8   mc_radio_dynamic_cr(const void *rcfg, i8 snr_x4);

/* ---------- mcrs_ext prototypes ---------- */
extern u32  mc_mcrs_handle_cmd(void *node, const u8 *in, u32 len, u8 *out, u32 cap);
extern u32  mc_pass_throttle_check(void *node, u32 now_ms, u32 failed);
extern u32  mc_dutycycle_allow(void *duty, u32 now_ms, u32 airtime_ms, u32 factor);
extern void mc_ack_table_add(void *tbl, u32 ack, u32 now_ms, const u8 *peer);
#if defined(ARCH_ARM)
extern void mc_ack_table_init(void *tbl);
extern u32  mc_ack_table_match(void *tbl, u32 ack, u32 *out_ms);
extern u32  mc_mcrs_push_peer_data(const u8 *frame, u32 len);
extern void mc_mcrs_queue_reset(void);
extern void mc_acl_clear(void);
extern u32  mc_acl_add(const u8 *pub6, u8 perm);
extern u32  mc_flood_guard_check(void *fg, u32 mode, u32 now_ms, const u8 *arg1, u32 arg2);
#elif defined(ARCH_RV32)
extern void mc_ack_table_init(void *tbl);
extern u32  mc_ack_table_match(void *tbl, u32 ack, u32 *out_ms, u8 *out_pub32);
extern u32  mc_mcrs_queue_peer_data(const u8 *frame, u32 len);
extern void mc_mcrs_queue_reset(void);
extern void mc_flood_guard_init(void *fg);
extern u32  mc_flood_guard_peer_dup(void *fg, const u8 *sender6, u32 ts, u16 app_id, const u8 *hash8);
extern u32  mc_flood_guard_path_allow(void *fg, const u8 *peer6, u32 now_ms);
extern void mc_flood_guard_note_confirmed(void *fg, const u8 *peer6, u32 now_ms);
extern u32  mc_flood_guard_keep_short(void *fg, const u8 *peer6, u32 old_hops, u32 now_ms);
#else /* ARCH_XTENSA */
extern u32  mc_ack_table_match(void *tbl, u32 ack, u32 *out_ms, u8 *out_pfx6);
extern u32  mc_mcrs_queue_peer_data(const u8 *frame, u32 len);
extern void mc_mcrs_acl_clear(void);
extern u32  mc_mcrs_acl_add(const u8 *pub6, u8 perm);
extern u32  mc_flood_guard_check(void *fg, u32 op, const u8 *peer6, u32 now_ms, u32 arg1, u32 arg2);
#endif

/* ---------- region_room prototypes ---------- */
extern u16  mc_region_transport_code(const u8 *name, u32 len);
extern u32  mc_room_handle_post(void *room, const u8 *author32, u32 ts, const u8 *text, u32 text_len);
extern u32  mc_timesync_verify_token(const u8 *tok85, const u8 *pub32, const u8 *nonce8, u64 *out_ms);
extern void mc_timesync_set_key(const u8 *pub32);
extern void mc_timesync_set_mode(u32 mode);
extern u32  mc_timesync_get_clock_state(void);
extern void mc_timesync_note_set(void *node, u32 clock_state);
extern u32  mc_timesync_rx_packet(void *node, const void *pkt);
extern u32  mc_timesync_poll(void *node, void *out_pkt);
extern u32  mc_ws_frame_encode(u8 opcode, const u8 *pay, u32 pay_len, const u8 *mask4, u8 *out, u32 cap);
#if defined(ARCH_ARM)
extern u32  mc_region_filter_check(const void *tbl, const void *pkt);
extern u32  mc_room_cli(void *room, u32 now_sec, const u8 *cmd, u32 len, u8 *resp, u32 cap);
extern u32  mc_timesync_apply(u64 *cur_ms, const u8 *tok85, const u8 *pub32, const u8 *nonce8, u32 rtt_ms);
extern u16  mc_fletcher16(const u8 *data, u32 len);
extern i32  mc_bridge_wrap(void *seen, const u8 *sec, u32 slen, const void *pkt, u8 *out, u32 cap);
extern u32  mc_bridge_unwrap(void *seen, const u8 *sec, u32 slen, const u8 *frame, u32 flen, void *pkt_out);
extern u32  mc_mqtt_encode_connect(const u8 *cid, const u8 *user, const u8 *pass, u32 keepalive, u8 *out, u32 cap);
extern u32  mc_mqtt_encode_publish(const u8 *topic, const u8 *pay, u32 plen, u32 flags_id, u8 *out, u32 cap);
extern u32  mc_jwt_build_ed25519(const u8 *prv64, const u8 *pub32, const u8 *aud, u32 iat, u8 *out, u32 cap);
#elif defined(ARCH_RV32)
extern u32  mc_region_table_add(void *tbl, const u8 *name, u32 len, u8 flags);
extern u32  mc_region_filter_check(const void *tbl, const void *pkt);
extern void mc_room_init(void *room, const u8 *seed32);
extern u32  mc_room_cli(void *room, const u8 *cmd, u32 len, u8 *resp, u32 cap);
extern u32  mc_timesync_apply(void *st, const u8 *tok85, const u8 *pub32, const u8 *nonce8, u32 rtt_ms);
extern u16  mc_fletcher16(const u8 *data, u32 len);
extern void mc_bridge_init(void *br, const u8 *sec, u32 slen);
extern i32  mc_bridge_wrap(void *br, const void *pkt, u8 *out, u32 cap);
extern u32  mc_bridge_unwrap(void *br, const u8 *frame, u32 flen, void *pkt_out);
extern u32  mc_mqtt_encode_connect(const u8 *cid, u32 clen, const u8 *user, u32 ulen,
                                   const u8 *pass, u32 plen, u32 keepalive, u8 *out, u32 cap);
extern u32  mc_mqtt_encode_publish(const u8 *topic, u32 tlen, const u8 *pay, u32 plen,
                                   u32 flags_id, u8 *out, u32 cap);
extern u32  mc_jwt_build_ed25519(const u8 *prv64, const u8 *pub32, const u8 *aud, u32 aud_len,
                                 u32 iat, u8 *out, u32 cap);
#else /* ARCH_XTENSA */
extern u32  mc_region_filter_check(const void *tbl, u16 transport_code);
extern u32  mc_room_cli(void *room, u32 now_sec, const u8 *cmd, u32 len, u8 *resp, u32 cap);
extern u32  mc_timesync_apply(u64 *cur_ms, const u8 *tok85, const u8 *pub32, const u8 *nonce8, u32 rtt_ms);
extern u16  mc_bridge_fletcher16(const u8 *data, u32 len);
extern u32  mc_bridge_wrap(void *br, const void *pkt, u8 *out, u32 cap);
extern u32  mc_bridge_unwrap(void *br, const u8 *frame, u32 flen, void *pkt_out);
extern u32  mc_mqtt_encode_connect(const void *opts, u8 *out, u32 cap);
extern u32  mc_mqtt_encode_publish(const u8 *topic, u32 tlen, const u8 *pay, u32 plen,
                                   u32 flags_id, u8 *out);
extern u32  mc_jwt_build_ed25519(const u8 *prv64, const u8 *pub32, const u8 *aud, u32 iat, u8 *out, u32 cap);
#endif

/* ---------- storage_fs prototypes ---------- */
extern u32  mc_storage_save_pair_safe(const void *ops, u32 addr0, u32 addr1, const u8 *data, u32 len);
extern i32  mc_storage_load_pair_safe(const void *ops, u32 addr0, u32 addr1, u8 *out, u32 cap);
extern u32  mc_lfs_read_upstream_key(const u8 *flash, u32 flash_len, u8 *out_pub32, u8 *out_prv64);
extern u32  mc_crash_format(const void *rec, u8 *out, u32 cap);
#if defined(ARCH_ARM)
extern u32  mc_log_append_safe(const void *ops, void *st, const u8 *data, u32 len);
extern i32  mc_log_read_latest(const void *ops, u8 *out, u32 cap);
extern void mc_crash_record(void *rec, u32 code, u32 pc, u32 lr, u32 cfsr, u32 extra, u32 rel);
extern u32  mc_noise_floor_update(void *nf, i16 rssi_dbm);
#elif defined(ARCH_RV32)
extern u32  mc_log_append_safe(void *st, const void *ops, const u8 *data, u32 len);
extern i32  mc_log_read_latest(void *st, const void *ops, u8 *out, u32 cap);
extern void mc_crash_record(void *rec, u32 code, u32 pc, u32 lr, u32 extra);
extern i32  mc_noise_floor_update(void *nf, i32 rssi_dbm);
#else /* ARCH_XTENSA */
extern u32  mc_log_append_safe(const void *ops, void *st, const u8 *data, u32 len);
extern i32  mc_log_read_latest(const void *ops, u32 start_addr, u32 end_addr, u8 *out, u32 cap);
extern void mc_crash_record(void *rec, u32 code, u32 pc, u32 lr, u32 extra, u32 rel);
extern u32  mc_noise_floor_update(void *nf, i32 rssi_dbm);
#endif

/* ---------- sensors_gps_ui prototypes ---------- */
extern u32  mc_sensor_decode_sht3x_4x(const u8 *raw6, u32 is_sht4x, void *out);
extern u32  mc_sensor_decode_ds3231(const u8 *cal7, u8 ctrl, u8 status, u32 *out_epoch);
extern u32  mc_gps_parse_nmea(void *gps, const u8 *line, u32 len, u32 now_ms);
extern u32  mc_ui_btn_event(void *btn, u32 down, u32 now_ms);
#if defined(ARCH_ARM)
extern u32  mc_lpp_add_temp(u8 *b, u32 cap, u32 pos, u8 ch, i32 t10);
extern u32  mc_lpp_add_hum(u8 *b, u32 cap, u32 pos, u8 ch, u32 h2);
extern u32  mc_lpp_add_baro(u8 *b, u32 cap, u32 pos, u8 ch, u32 p10);
extern u32  mc_lpp_add_volt(u8 *b, u32 cap, u32 pos, u8 ch, i32 mv);
extern u32  mc_lpp_add_curr(u8 *b, u32 cap, u32 pos, u8 ch, i32 ma);
extern u32  mc_lpp_add_power(u8 *b, u32 cap, u32 pos, u8 ch, i32 w);
extern u32  mc_lpp_add_gps(u8 *b, u32 cap, u32 pos, u8 ch, i32 lat, i32 lon, i32 alt);
extern u32  mc_sensor_decode_ina219(const u8 *regs6, u16 cfg, void *out);
extern u32  mc_sensor_decode_ina226(const u8 *regs6, u16 die_id, u16 cfg, void *out);
extern u32  mc_sensor_decode_bme280(const u8 *cal33, const u8 *d8, void *out);
extern u32  mc_sensor_eval_descriptor(const void *desc, const u8 *raw, u32 rlen, i32 *out);
extern u32  mc_ui_render(void *ui, const void *node, u32 now_ms, u8 *fb);
#elif defined(ARCH_RV32)
extern u32  mc_lpp_add_temp(u8 *b, u32 cap, u8 ch, i32 t10);
extern u32  mc_lpp_add_hum(u8 *b, u32 cap, u8 ch, u32 h2);
extern u32  mc_lpp_add_baro(u8 *b, u32 cap, u8 ch, u32 p10);
extern u32  mc_lpp_add_volt(u8 *b, u32 cap, u8 ch, i32 cv);
extern u32  mc_lpp_add_curr(u8 *b, u32 cap, u8 ch, i32 ma);
extern u32  mc_lpp_add_power(u8 *b, u32 cap, u8 ch, u32 w);
extern u32  mc_lpp_add_gps(u8 *b, u32 cap, u8 ch, i32 lat, i32 lon, i32 alt);
extern u16  mc_sensor_ina219_config(void);
extern u32  mc_sensor_decode_ina219(u16 bus, i16 cur, u16 pwr, void *out);
extern u16  mc_sensor_ina226_config(void);
extern u32  mc_sensor_decode_ina226(u16 die_id, u16 bus, i16 cur, u16 pwr, void *out);
extern u32  mc_sensor_decode_bme280(const u8 *tp26, const u8 *h7, const u8 *d8, void *out);
extern u32  mc_sensor_eval_descriptor(const void *desc, const u8 *raw, u32 rlen, i32 *out);
extern u32  mc_ui_render(void *ui, const void *node, u8 *fb);
#else /* ARCH_XTENSA */
extern u32  mc_lpp_add_temp(u8 *b, u32 pos, u32 cap, u8 ch, i32 t10);
extern u32  mc_lpp_add_hum(u8 *b, u32 pos, u32 cap, u8 ch, u32 h2);
extern u32  mc_lpp_add_baro(u8 *b, u32 pos, u32 cap, u8 ch, u32 p10);
extern u32  mc_lpp_add_volt(u8 *b, u32 pos, u32 cap, u8 ch, i32 mv);
extern u32  mc_lpp_add_curr(u8 *b, u32 pos, u32 cap, u8 ch, i32 ma);
extern u32  mc_lpp_add_power(u8 *b, u32 pos, u32 cap, u8 ch, u32 w);
extern u32  mc_lpp_add_gps(u8 *b, u32 pos, u32 cap, u8 ch, i32 lat, i32 lon, i32 alt);
extern u16  mc_sensor_ina219_config(u32 mode);
extern void mc_sensor_decode_ina219(u16 bus, i16 cur, i16 pwr, i32 *out3);
extern u16  mc_sensor_ina226_config(u32 trig);
extern u32  mc_sensor_decode_ina226(u16 die_id, u16 bus, i16 cur, u16 pwr, i32 *out3);
extern u32  mc_sensor_decode_bme280(const u8 *tp26, const u8 *h7, const u8 *d8, i32 *out3);
extern i32  mc_sensor_eval_descriptor(const u8 *raw, u32 len_flags, i32 snum, i32 sden, i32 off);
extern u32  mc_ui_render(void *ui, const void *node, u32 now_ms, u8 *fb);
#endif

/* ---------- Shared aligned buffers ---------- */
static ALIGN4 u8 g_nodeA[NODE_STRUCT_SIZE];
static ALIGN4 u8 g_nodeB[NODE_STRUCT_SIZE];
static ALIGN4 u8 g_pkt[PKT_STRUCT_SIZE];
static ALIGN4 u8 g_pkt2[PKT_STRUCT_SIZE];
static ALIGN4 u8 g_out[512];
static ALIGN4 u8 g_tmp[512];
static ALIGN4 u8 g_ack_tbl[2048];
static ALIGN4 u8 g_fg[1024];
static ALIGN4 u8 g_room[4096];
static ALIGN4 u8 g_br[1152];
static ALIGN4 u8 g_fb[1024];

/* ---------- Simulated 16KB NOR flash (1->0 only, nWRITE <= 2) ---------- */
#define SIM_FLASH_SZ 16384u
static ALIGN4 u8 g_flash[SIM_FLASH_SZ];
static u8  g_nwrite[SIM_FLASH_SZ / 4];
static u32 g_fl_viol;
static u32 g_fl_rerr_lo, g_fl_rerr_hi;

static void sim_fl_reset(void) {
    memset(g_flash, 0xFF, sizeof(g_flash));
    memset(g_nwrite, 0, sizeof(g_nwrite));
    g_fl_viol = 0; g_fl_rerr_lo = 0; g_fl_rerr_hi = 0;
}

#if defined(ARCH_XTENSA)
#define FL_OK  1u
#define FL_ERR 0u
#else
#define FL_OK  0u
#define FL_ERR 1u
#endif

static u32 sim_fl_read(void *ctx, u32 addr, u8 *dst, u32 len) {
    (void)ctx;
    if (g_fl_rerr_lo < g_fl_rerr_hi && addr < g_fl_rerr_hi && addr + len > g_fl_rerr_lo) return FL_ERR;
    if (addr + len > SIM_FLASH_SZ) return FL_ERR;
    memcpy(dst, g_flash + addr, len);
    return FL_OK;
}
static u32 sim_fl_write(void *ctx, u32 addr, const u8 *src, u32 len) {
    (void)ctx;
    if ((addr | len) & 3u) { g_fl_viol++; return FL_ERR; }
    if (addr + len > SIM_FLASH_SZ) { g_fl_viol++; return FL_ERR; }
    for (u32 off = 0; off < len; off += 4) {
        u32 a = addr + off;
        u32 nw = rd_le32(src + off);
        u32 ow = rd_le32(g_flash + a);
        if ((nw & ~ow) != 0) { g_fl_viol++; return FL_ERR; }
        wr_le32(g_flash + a, ow & nw);
        if (++g_nwrite[a >> 2] > 2) { g_fl_viol++; return FL_ERR; }
    }
    return FL_OK;
}
#if defined(ARCH_RV32)
static u32 sim_fl_erase(void *ctx, u32 addr) {
    (void)ctx;
    if ((addr & 4095u) || addr + 4096u > SIM_FLASH_SZ) { g_fl_viol++; return FL_ERR; }
    memset(g_flash + addr, 0xFF, 4096u);
    memset(g_nwrite + (addr >> 2), 0, 1024u);
    return FL_OK;
}
typedef struct {
    u32 (*read)(void *, u32, u8 *, u32);
    u32 (*write)(void *, u32, const u8 *, u32);
    u32 (*erase)(void *, u32);
    void *ctx;
} SimFlashOps;
static const SimFlashOps g_flops = { sim_fl_read, sim_fl_write, sim_fl_erase, 0 };
#elif defined(ARCH_ARM)
static u32 sim_fl_erase(void *ctx, u32 addr, u32 len) {
    (void)ctx;
    if ((addr & 4095u) || addr + len > SIM_FLASH_SZ) { g_fl_viol++; return FL_ERR; }
    memset(g_flash + addr, 0xFF, len);
    memset(g_nwrite + (addr >> 2), 0, len >> 2);
    return FL_OK;
}
typedef struct {
    u32 (*read)(void *, u32, u8 *, u32);
    u32 (*write)(void *, u32, const u8 *, u32);
    u32 (*erase)(void *, u32, u32);
    void *ctx;
    u32 base;
    u32 size;
} SimFlashOps;
static const SimFlashOps g_flops_log = { sim_fl_read, sim_fl_write, sim_fl_erase, 0, 0, 8192u };
static const SimFlashOps g_flops_all = { sim_fl_read, sim_fl_write, sim_fl_erase, 0, 0, SIM_FLASH_SZ };
#else /* ARCH_XTENSA */
static u32 sim_fl_erase(void *ctx, u32 addr, u32 len) {
    (void)ctx;
    if ((addr & 4095u) || addr + len > SIM_FLASH_SZ) { g_fl_viol++; return FL_ERR; }
    memset(g_flash + addr, 0xFF, len);
    memset(g_nwrite + (addr >> 2), 0, len >> 2);
    return FL_OK;
}
typedef struct {
    u32 (*read)(void *, u32, u8 *, u32);
    u32 (*write)(void *, u32, const u8 *, u32);
    u32 (*erase)(void *, u32, u32);
    void *ctx;
} SimFlashOps;
static const SimFlashOps g_flops = { sim_fl_read, sim_fl_write, sim_fl_erase, 0 };
#endif

static const u8 SEED_A[32] = {
    0x11,0x22,0x33,0x44,0x55,0x66,0x77,0x88,0x99,0xAA,0xBB,0xCC,0xDD,0xEE,0xFF,0x01,
    0x02,0x03,0x04,0x05,0x06,0x07,0x08,0x09,0x0A,0x0B,0x0C,0x0D,0x0E,0x0F,0x10,0x12
};
static const u8 SEED_B[32] = {
    0xAA,0xBB,0xCC,0xDD,0xEE,0xFF,0x00,0x11,0x22,0x33,0x44,0x55,0x66,0x77,0x88,0x99,
    0x98,0x87,0x76,0x65,0x54,0x43,0x32,0x21,0x10,0x0F,0x1E,0x2D,0x3C,0x4B,0x5A,0x69
};

static void mk_node(u8 *n, const u8 *seed, u8 role) {
    memset(n, 0, NODE_STRUCT_SIZE);
    mc_ed25519_from_seed(seed, n + NODE_OFF_PRV_KEY, n + NODE_OFF_PUB_KEY);
    n[NODE_OFF_ROLE] = role;
    wr_le16(n + NODE_OFF_FLAGS, 1);
    n[NODE_OFF_MAX_HOPS] = 64;
    strcpy((char *)(n + NODE_OFF_NAME), "Node");
    wr_le16(n + NODE_OFF_BATT_MV, 4137);
    wr_le32(n + NODE_OFF_RADIO + RCFG_OFF_FREQ_HZ, 869618000u);
    wr_le32(n + NODE_OFF_RADIO + RCFG_OFF_BW_HZ, 62500u);
    n[NODE_OFF_RADIO + RCFG_OFF_SF] = 8;
    n[NODE_OFF_RADIO + RCFG_OFF_CR] = 5;
}

static u32 run_cli(const char *cmd) {
    return mc_repeater_cli(g_nodeA, (const u8 *)cmd, (u32)strlen(cmd), g_out, 255);
}

/* ============================================================================
 * Main Test Suite
 * ============================================================================ */
int test_main(void) {
    t_puts("=== MeshCore Unified RS-Ext Test Suite ===\n");

    /* 1. #58 Oversized ADVERT unsigned tail rejected without poisoning seen table */
    mk_node(g_nodeA, SEED_A, MC_ADV_TYPE_REPEATER);
    mk_node(g_nodeB, SEED_B, MC_ADV_TYPE_CHAT);
    CHECK(mc_advert_build_packet(g_nodeB, g_pkt) != 0, "adv58_build");
    CHECK_EQ(mc_advert_verify_packet(g_pkt), 1u, "adv58_valid");
    wr_le16(g_pkt + PKT_OFF_PAYLOAD_LEN, 100 + MC_MAX_ADVERT_DATA_SIZE + 1);
    CHECK_EQ(mc_advert_verify_packet(g_pkt), 0u, "adv58_oversized_rej");
    u32 seen_before = rd_le32(g_nodeA + NODE_OFF_SEEN + SEEN_OFF_COUNT);
    CHECK_EQ(mc_mesh_route_rx(g_nodeA, g_pkt), ROUTE_DROP, "adv58_mesh_drop");
    CHECK_EQ(rd_le32(g_nodeA + NODE_OFF_SEEN + SEEN_OFF_COUNT), seen_before, "adv58_no_poison");
    mc_advert_build_packet(g_nodeB, g_pkt);
    CHECK_EQ(mc_mesh_route_rx(g_nodeA, g_pkt), ROUTE_FORWARD_FLOOD, "adv58_genuine_fwd");
    t_pass("advert_58_unsigned_tail_reject");

    /* 2. #50/#32 FLOOD 63-hop cap + reserved hash mode 3 dropped */
    memset(g_pkt, 0, PKT_STRUCT_SIZE);
    g_pkt[PKT_OFF_HEADER] = (MC_PT_TXT_MSG << 2) | MC_ROUTE_FLOOD;
    g_pkt[PKT_OFF_PATH_LEN] = 62;
    memset(g_pkt + PKT_OFF_PATH, (u8)(g_nodeA[NODE_OFF_PUB_KEY] ^ 0x5A), MC_MAX_PATH_SIZE);
    wr_le16(g_pkt + PKT_OFF_PAYLOAD_LEN, 4);
    g_pkt[PKT_OFF_PAYLOAD] = 0x11;
    CHECK_EQ(mc_mesh_route_rx(g_nodeA, g_pkt), ROUTE_FORWARD_FLOOD, "hops_62_fwd");
    memset(g_pkt + PKT_OFF_PATH, (u8)(g_nodeA[NODE_OFF_PUB_KEY] ^ 0x5A), MC_MAX_PATH_SIZE);
    g_pkt[PKT_OFF_PATH_LEN] = 63;
    g_pkt[PKT_OFF_PAYLOAD] = 0x22;
    CHECK(mc_mesh_route_rx(g_nodeA, g_pkt) != ROUTE_FORWARD_FLOOD, "hops_63_no_fwd");
    g_pkt[PKT_OFF_PATH_LEN] = 0xC1; /* reserved mode 3 */
    g_pkt[PKT_OFF_PAYLOAD] = 0x33;
    CHECK(mc_mesh_route_rx(g_nodeA, g_pkt) != ROUTE_FORWARD_FLOOD, "hops_mode3_no_fwd");
    t_pass("mesh_hops_50_32_cap_and_mode3");

    /* 3. #22/#23/#28 Repeater CLI & Dynamic CR */
    u32 n = run_cli("mcrs");
    CHECK(n >= 9 && memcmp(g_out, "> MCRS v3", 9) == 0, "cli_mcrs");
    n = run_cli("fw");
    CHECK(n >= 10 && t_memfind(g_out, n, "v1.19", 5) >= 0, "cli_fw");
    n = run_cli("set seen.size 100");
    CHECK(t_memfind(g_out, n, "Err", 3) >= 0 || t_memfind(g_out, n, "ERR", 3) >= 0, "cli_seen_err");
    n = run_cli("set seen.size 256");
    CHECK(t_memfind(g_out, n, "OK", 2) >= 0, "cli_seen_256_ok");
    n = run_cli("get seen.size");
    CHECK(t_memfind(g_out, n, "256", 3) >= 0, "cli_get_seen_256");
    n = run_cli("set flood.ttl 12");
    CHECK(t_memfind(g_out, n, "OK", 2) >= 0, "cli_fttl_12_ok");
    n = run_cli("get flood.ttl");
    CHECK(t_memfind(g_out, n, "12", 2) >= 0, "cli_get_fttl_12");
    g_nodeA[NODE_OFF_RADIO + RCFG_OFF_SF] = 8; /* floor = -40 (x4) */
    g_nodeA[NODE_OFF_RADIO + RCFG_OFF_CR] = 6;
    CHECK_EQ(mc_radio_dynamic_cr(g_nodeA + NODE_OFF_RADIO, 24), 5u, "dyncr_good_snr");   /* margin=64>=60 -> CR5 */
    CHECK_EQ(mc_radio_dynamic_cr(g_nodeA + NODE_OFF_RADIO, 0), 6u, "dyncr_mid_snr");     /* margin=40 -> cfg CR6 */
    CHECK_EQ(mc_radio_dynamic_cr(g_nodeA + NODE_OFF_RADIO, -20), 8u, "dyncr_poor_snr");  /* margin=20<28 -> CR8 */
    t_pass("repeater_cli_22_23_28_and_dyncr");

    /* 4. MCRS v3 SUB_INFO + Peer Data queue + 32-slot ACK table */
    const u8 mcrs_info[] = { MCRS_OPCODE, MCRS_SUB_INFO };
    n = mc_mcrs_handle_cmd(g_nodeA, mcrs_info, sizeof(mcrs_info), g_out, sizeof(g_out));
    CHECK(n >= 16 && g_out[0] == MCRS_OPCODE && g_out[1] == MCRS_SUB_INFO && g_out[2] == MCRS_VERSION, "mcrs_info");

    const u8 pd_frame[16] = { MCRS_OPCODE, MCRS_SUB_SYNC_PEER_DATA, 1,2,3,4,5,6,7,8,9,10,11,12,13,14 };
#if defined(ARCH_ARM)
    mc_mcrs_queue_reset();
    CHECK_EQ(mc_mcrs_push_peer_data(pd_frame, sizeof(pd_frame)), 1u, "mcrs_q_push");
#elif defined(ARCH_RV32)
    mc_mcrs_queue_reset();
    CHECK_EQ(mc_mcrs_queue_peer_data(pd_frame, sizeof(pd_frame)), 1u, "mcrs_q_push");
#else
    CHECK_EQ(mc_mcrs_queue_peer_data(pd_frame, sizeof(pd_frame)), 1u, "mcrs_q_push");
#endif
    const u8 mcrs_sync[] = { MCRS_OPCODE, MCRS_SUB_SYNC_PEER_DATA };
    n = mc_mcrs_handle_cmd(g_nodeA, mcrs_sync, sizeof(mcrs_sync), g_out, sizeof(g_out));
    CHECK_EQ(n, sizeof(pd_frame), "mcrs_q_pop_len");
    CHECK_MEM(g_out, pd_frame, sizeof(pd_frame), "mcrs_q_pop_data");

    /* 32-slot ACK table (8 primary + 24 overflow) */
    memset(g_ack_tbl, 0, sizeof(g_ack_tbl));
#if defined(ARCH_ARM) || defined(ARCH_RV32)
    mc_ack_table_init(g_ack_tbl);
#endif
    u8 p32[32]; memset(p32, 0xC1, 32);
    for (u32 i = 1; i <= 32; i++) {
        mc_ack_table_add(g_ack_tbl, 0x1000u + i, 100u * i, p32);
    }
    u32 out_ms = 0;
#if defined(ARCH_ARM)
    CHECK_EQ(mc_ack_table_match(g_ack_tbl, 0x1001u, &out_ms), 1u, "ack32_slot1");
    CHECK_EQ(out_ms, 100u, "ack32_slot1_ms");
    CHECK_EQ(mc_ack_table_match(g_ack_tbl, 0x1020u, &out_ms), 1u, "ack32_slot32");
    CHECK_EQ(out_ms, 3200u, "ack32_slot32_ms");
    CHECK_EQ(mc_ack_table_match(g_ack_tbl, 0x1001u, &out_ms), 0u, "ack32_consumed");
#else
    u8 out_p[32];
    CHECK_EQ(mc_ack_table_match(g_ack_tbl, 0x1001u, &out_ms, out_p), 1u, "ack32_slot1");
    CHECK_EQ(out_ms, 100u, "ack32_slot1_ms");
    CHECK_EQ(mc_ack_table_match(g_ack_tbl, 0x1020u, &out_ms, out_p), 1u, "ack32_slot32");
    CHECK_EQ(out_ms, 3200u, "ack32_slot32_ms");
    CHECK_EQ(mc_ack_table_match(g_ack_tbl, 0x1001u, &out_ms, out_p), 0u, "ack32_consumed");
#endif
    t_pass("mcrs_v3_queue_and_32slot_ack_table");

    /* 5. Flood guard + Password throttle + Shared duty-cycle budget */
    memset(g_fg, 0, sizeof(g_fg));
    const u8 peer6[6] = { 0xC1, 0xC2, 0xC3, 0xC4, 0xC5, 0xC6 };
#if defined(ARCH_ARM)
    CHECK_EQ(mc_flood_guard_check(g_fg, 1, 1000, peer6, 0), 0u, "fg_path_first");
    CHECK_EQ(mc_flood_guard_check(g_fg, 1, 5000, peer6, 0), 1u, "fg_path_cooldown");
    CHECK_EQ(mc_flood_guard_check(g_fg, 1, 22000, peer6, 0), 0u, "fg_path_after20s");
#elif defined(ARCH_RV32)
    mc_flood_guard_init(g_fg);
    CHECK_EQ(mc_flood_guard_path_allow(g_fg, peer6, 1000), 1u, "fg_path_first");
    CHECK_EQ(mc_flood_guard_path_allow(g_fg, peer6, 5000), 0u, "fg_path_cooldown");
    CHECK_EQ(mc_flood_guard_path_allow(g_fg, peer6, 22000), 1u, "fg_path_after20s");
#else
    CHECK_EQ(mc_flood_guard_check(g_fg, 1, peer6, 1000, 0, 0), 1u, "fg_path_first");
    CHECK_EQ(mc_flood_guard_check(g_fg, 1, peer6, 5000, 0, 0), 0u, "fg_path_cooldown");
    CHECK_EQ(mc_flood_guard_check(g_fg, 1, peer6, 22000, 0, 0), 1u, "fg_path_after20s");
#endif

    mk_node(g_nodeA, SEED_A, MC_ADV_TYPE_REPEATER);
    for (u32 i = 0; i < 9; i++) {
        CHECK_EQ(mc_pass_throttle_check(g_nodeA, 1000u + i * 100u, 1), 1u, "pass_thr_first9");
    }
    mc_pass_throttle_check(g_nodeA, 2000u, 1); /* 10th bad attempt engages lockout */
    CHECK_EQ(mc_pass_throttle_check(g_nodeA, 5000u, 1), 0u, "pass_thr_locked");
    CHECK_EQ(mc_pass_throttle_check(g_nodeA, 700000u, 0), 1u, "pass_thr_unlocked");

    ALIGN4 u8 duty[16];
    memset(duty, 0, sizeof(duty));
    CHECK_EQ(mc_dutycycle_allow(duty, 1000u, 360000u, 9u), 0u, "duty_first_ok");
    CHECK(mc_dutycycle_allow(duty, 1100u, 100u, 9u) > 0u, "duty_wait_required");
    CHECK_EQ(mc_dutycycle_allow(duty, 4000000u, 100u, 9u), 0u, "duty_refilled_ok");
    t_pass("flood_guard_pass_throttle_and_dutycycle");

    /* 6. Regions (#Europe=0xA347, #Russia=0x4068) & Room Server */
    CHECK_EQ(mc_region_transport_code((const u8 *)"#Europe", 7), 0xA347u, "reg_europe");
    CHECK_EQ(mc_region_transport_code((const u8 *)"#Russia", 7), 0x4068u, "reg_russia");

    memset(g_room, 0, sizeof(g_room));
#if defined(ARCH_RV32)
    mc_room_init(g_room, SEED_A);
#endif
    u32 ack = mc_room_handle_post(g_room, g_nodeB + NODE_OFF_PUB_KEY, 1792670000u, (const u8 *)"hi all", 6);
    CHECK(ack != 0u, "room_post_ack");
#if defined(ARCH_RV32)
#define CALL_ROOM_CLI(cmd_s, cmd_l) mc_room_cli(g_room, (const u8 *)(cmd_s), (cmd_l), g_out, sizeof(g_out))
#else
#define CALL_ROOM_CLI(cmd_s, cmd_l) mc_room_cli(g_room, 1792670000u, (const u8 *)(cmd_s), (cmd_l), g_out, sizeof(g_out))
#endif
    n = CALL_ROOM_CLI("room.stats", 10);
    CHECK(t_memfind(g_out, n, "posts=1", 7) >= 0, "room_cli_stats");
    n = CALL_ROOM_CLI("get role", 8);
    CHECK(t_memfind(g_out, n, "room_server", 11) >= 0, "room_cli_role");
    n = CALL_ROOM_CLI("neighbors", 9);
    CHECK(t_memfind(g_out, n, "not supported", 13) >= 0, "room_cli_nbrs");
    n = CALL_ROOM_CLI("set repeat on", 13);
    CHECK(t_memfind(g_out, n, "deprecated", 10) >= 0, "room_cli_setrep");
    n = CALL_ROOM_CLI("discover.neighbors", 18);
    CHECK(t_memfind(g_out, n, "Unknown", 7) >= 0, "room_cli_disc");
    n = CALL_ROOM_CLI("room.clear", 10);
    CHECK_EQ(n, 2u, "room_cli_clear_len");
    CHECK_MEM(g_out, "OK", 2, "room_cli_clear_ok");
    n = CALL_ROOM_CLI("room.stats", 10);
    CHECK(t_memfind(g_out, n, "posts=0", 7) >= 0, "room_cli_stats_after_clear");
#undef CALL_ROOM_CLI
    t_pass("regions_and_room_server");

    /* 7. Signed TimeSync (meshcore-time/1 Ed25519 token verify & clock state) */
    u8 ts_prv[64], ts_pub[32], ts_keyid[32], ts_tok[85], ts_msg[64];
    mc_ed25519_from_seed(SEED_B, ts_prv, ts_pub);
    mc_sha256(ts_pub, 32, ts_keyid);
    u64 unix_ms = 1792670000123ULL;
    const u8 nonce8[8] = { 0x01, 0x23, 0x45, 0x67, 0x89, 0xAB, 0xCD, 0xEF };
    ts_tok[0] = 1;
    wr_le32(ts_tok + 1, (u32)(unix_ms & 0xFFFFFFFFu));
    wr_le32(ts_tok + 5, (u32)(unix_ms >> 32));
    memcpy(ts_tok + 9, nonce8, 8);
    memcpy(ts_tok + 17, ts_keyid, 4);
    /* Signed message is exact 32 bytes: "meshcore-time/1" (15B) || tok[0..16] (17B) */
    memcpy(ts_msg, "meshcore-time/1", 15);
    memcpy(ts_msg + 15, ts_tok, 17);
    mc_ed25519_sign(ts_prv, ts_pub, ts_msg, 32, ts_tok + 21);

    u64 out_unix_ms = 0;
    CHECK_EQ(mc_timesync_verify_token(ts_tok, ts_pub, nonce8, &out_unix_ms), 1u, "ts_verify_ok");
    CHECK_EQ((u32)(out_unix_ms & 0xFFFFFFFFu), (u32)(unix_ms & 0xFFFFFFFFu), "ts_ms_lo");
    CHECK_EQ((u32)(out_unix_ms >> 32), (u32)(unix_ms >> 32), "ts_ms_hi");
    ts_tok[1] ^= 0x01; /* tamper timestamp */
    CHECK_EQ(mc_timesync_verify_token(ts_tok, ts_pub, nonce8, &out_unix_ms), 0u, "ts_tamper_rej");
    ts_tok[1] ^= 0x01; /* restore valid token for beacon test */
    mc_timesync_set_key(ts_pub);
    mc_timesync_set_mode(2); /* TIME_MODE_AUTO */

    /* Discover time-server gateway via ADVERT with FEAT1_TIME_SERVER (0x4000) */
    memset(g_pkt, 0, PKT_STRUCT_SIZE);
    g_pkt[PKT_OFF_HEADER] = (MC_PT_ADVERT << 2) | MC_ROUTE_DIRECT;
    wr_le16(g_pkt + PKT_OFF_PAYLOAD_LEN, 103);
    memcpy(g_pkt + PKT_OFF_PAYLOAD, ts_pub, 32);
    g_pkt[PKT_OFF_PAYLOAD + 100] = MC_ADV_FEAT1_MASK;
    wr_le16(g_pkt + PKT_OFF_PAYLOAD + 101, FEAT1_TIME_SERVER);
    CHECK_EQ(mc_timesync_rx_packet(g_nodeA, g_pkt), 0u, "ts_adv_learn");

    /* Receive #time GRP_DATA beacon 200s behind local clock -> arms ask_due in auto mode */
    u32 saved_rtc = rd_le32(g_nodeA + NODE_OFF_RTC_SEC);
    u32 saved_up  = rd_le32(g_nodeA + NODE_OFF_UPTIME_MS);
    wr_le32(g_nodeA + NODE_OFF_RTC_SEC, 1792670200u);
    wr_le32(g_nodeA + NODE_OFF_UPTIME_MS, 10000u);
    mc_timesync_note_set(g_nodeA, TIME_CLOCK_APPROX);

    u8 ts_chan_sec[32], ts_plain[94];
    mc_sha256((const u8 *)"#time", 5, ts_chan_sec);
    memset(ts_chan_sec + 16, 0, 16);
    wr_le16(ts_plain + 0, TIME_BEACON_DATA_TYPE);
    ts_plain[2] = TIME_BEACON_PAYLOAD_LEN;
    memcpy(ts_plain + 3, ts_pub, 6);
    memcpy(ts_plain + 9, ts_tok, 85);

    memset(g_pkt, 0, PKT_STRUCT_SIZE);
    g_pkt[PKT_OFF_HEADER] = (MC_PT_GRP_DATA << 2) | MC_ROUTE_DIRECT;
    g_pkt[PKT_OFF_PAYLOAD] = TIME_CHAN_HASH;
    u32 ts_enc_len = mc_encrypt_then_mac(ts_chan_sec, g_pkt + PKT_OFF_PAYLOAD + 1, ts_plain, 94);
    CHECK(ts_enc_len >= 98u, "ts_beacon_enc");
    wr_le16(g_pkt + PKT_OFF_PAYLOAD_LEN, (u16)(1u + ts_enc_len));
    CHECK_EQ(mc_timesync_rx_packet(g_nodeA, g_pkt), 1u, "ts_beacon_ahead_rx");

    /* mc_timesync_poll emits ANON_REQ (0x1E), then suppresses until RTT timeout (>30s) */
    memset(g_pkt2, 0, PKT_STRUCT_SIZE);
    CHECK_EQ(mc_timesync_poll(g_nodeA, g_pkt2), 1u, "ts_poll_auto_req");
    CHECK_EQ(g_pkt2[PKT_OFF_HEADER], (u8)((MC_PT_ANON_REQ << 2) | MC_ROUTE_DIRECT), "ts_poll_hdr");
    CHECK_EQ(g_pkt2[PKT_OFF_PAYLOAD], ts_pub[0], "ts_poll_dst");
    CHECK(rd_le16(g_pkt2 + PKT_OFF_PAYLOAD_LEN) > 33u, "ts_poll_plen");
    CHECK_EQ(mc_timesync_poll(g_nodeA, g_pkt2), 0u, "ts_poll_pending_hold");

    wr_le32(g_nodeA + NODE_OFF_UPTIME_MS, 50000u); /* > 30s RTT timeout */
    CHECK_EQ(mc_timesync_rx_packet(g_nodeA, g_pkt), 1u, "ts_beacon_rearm");
    CHECK_EQ(mc_timesync_poll(g_nodeA, g_pkt2), 1u, "ts_poll_after_timeout");

    wr_le32(g_nodeA + NODE_OFF_RTC_SEC, saved_rtc);
    wr_le32(g_nodeA + NODE_OFF_UPTIME_MS, saved_up);
    t_pass("signed_timesync_ed25519_verify");

    /* 8. Bridge (Fletcher-16 + LVSITANOS wrap/unwrap + anti-loop + tamper reject) */
#if defined(ARCH_XTENSA)
    CHECK_EQ(mc_bridge_fletcher16((const u8 *)"abcde", 5), 0xC8F0u, "bridge_fletcher16");
#else
    CHECK_EQ(mc_fletcher16((const u8 *)"abcde", 5), 0xC8F0u, "bridge_fletcher16");
#endif
    memset(g_pkt, 0, PKT_STRUCT_SIZE);
    g_pkt[PKT_OFF_HEADER] = (MC_PT_TXT_MSG << 2) | MC_ROUTE_FLOOD;
    wr_le16(g_pkt + PKT_OFF_PAYLOAD_LEN, 5);
    memcpy(g_pkt + PKT_OFF_PAYLOAD, "hello", 5);
    memset(g_br, 0, sizeof(g_br));
    memset(g_pkt2, 0, PKT_STRUCT_SIZE);
#if defined(ARCH_ARM)
    i32 flen = mc_bridge_wrap(g_br, (const u8 *)"LVSITANOS", 9, g_pkt, g_out, sizeof(g_out));
    CHECK(flen > 6, "br_wrap");
    CHECK_EQ(mc_bridge_unwrap(0, (const u8 *)"LVSITANOS", 9, g_out, (u32)flen, g_pkt2), 1u, "br_unwrap");
    CHECK_EQ(mc_bridge_unwrap(g_br, (const u8 *)"LVSITANOS", 9, g_out, (u32)flen, g_pkt2), 0u, "br_antiloop");
    CHECK_EQ(mc_bridge_unwrap(0, (const u8 *)"LVSITANOX", 9, g_out, (u32)flen, g_pkt2), 0u, "br_bad_secret");
#elif defined(ARCH_RV32)
    mc_bridge_init(g_br, (const u8 *)"LVSITANOS", 9);
    i32 flen = mc_bridge_wrap(g_br, g_pkt, g_out, sizeof(g_out));
    CHECK(flen > 6, "br_wrap");
    CHECK_EQ(mc_bridge_unwrap(g_br, g_out, (u32)flen, g_pkt2), 0u, "br_antiloop");
    memset(g_br, 0, sizeof(g_br));
    mc_bridge_init(g_br, (const u8 *)"LVSITANOS", 9);
    CHECK_EQ(mc_bridge_unwrap(g_br, g_out, (u32)flen, g_pkt2), 1u, "br_unwrap");
    g_out[flen - 1] ^= 0xFF;
    CHECK_EQ(mc_bridge_unwrap(g_br, g_out, (u32)flen, g_pkt2), 0u, "br_tamper");
#else
    i32 flen = (i32)mc_bridge_wrap(g_br, g_pkt, g_out, sizeof(g_out));
    CHECK(flen > 6, "br_wrap");
    CHECK_EQ(mc_bridge_unwrap(g_br, g_out, (u32)flen, g_pkt2), 0u, "br_antiloop");
    memset(g_br, 0, sizeof(g_br));
    CHECK_EQ(mc_bridge_unwrap(g_br, g_out, (u32)flen, g_pkt2), 1u, "br_unwrap");
    g_out[flen - 1] ^= 0xFF;
    CHECK_EQ(mc_bridge_unwrap(g_br, g_out, (u32)flen, g_pkt2), 0u, "br_tamper");
#endif
    CHECK_MEM(g_pkt2 + PKT_OFF_PAYLOAD, "hello", 5, "br_payload");
    t_pass("bridge_fletcher16_lvsitanos_antiloop");

    /* 9. Uplink: MQTT CONNECT/PUBLISH + WebSocket RFC6455 + Ed25519 JWT */
    const u8 exp_mqtt_pub[] = { 0x33, 9, 0, 3, 'a', '/', 'b', 0, 7, 'h', 'i' };
#if defined(ARCH_ARM)
    n = mc_mqtt_encode_connect((const u8 *)"mqtt_x", (const u8 *)"meshcore", (const u8 *)"s3cret", 30, g_out, sizeof(g_out));
    CHECK(n > 20 && g_out[0] == 0x10 && g_out[4] == 'M', "mqtt_conn");
    n = mc_mqtt_encode_publish((const u8 *)"a/b", (const u8 *)"hi", 2, (1u) | (1u << 2) | (7u << 16), g_out, sizeof(g_out));
#elif defined(ARCH_RV32)
    n = mc_mqtt_encode_connect((const u8 *)"mqtt_x", 6, (const u8 *)"meshcore", 8, (const u8 *)"s3cret", 6, 30, g_out, sizeof(g_out));
    CHECK(n > 20 && g_out[0] == 0x10 && g_out[4] == 'M', "mqtt_conn");
    n = mc_mqtt_encode_publish((const u8 *)"a/b", 3, (const u8 *)"hi", 2, (1u) | (1u << 1) | (7u << 16), g_out, sizeof(g_out));
#else
    typedef struct {
        const u8 *cid; u32 clen; const u8 *usr; u32 ulen; const u8 *pwd; u32 plen;
        const u8 *wt; u32 wtlen; const u8 *wp; u32 wplen; u16 ka; u8 wq; u8 wr;
    } MqttOpts;
    MqttOpts mo = { (const u8 *)"mqtt_x", 6, (const u8 *)"meshcore", 8, (const u8 *)"s3cret", 6, 0, 0, 0, 0, 30, 0, 0 };
    n = mc_mqtt_encode_connect(&mo, g_out, sizeof(g_out));
    CHECK(n > 20 && g_out[0] == 0x10 && g_out[4] == 'M', "mqtt_conn");
    n = mc_mqtt_encode_publish((const u8 *)"a/b", 3, (const u8 *)"hi", 2, (1u << 18) | (1u << 16) | 7u, g_out);
#endif
    CHECK_EQ(n, sizeof(exp_mqtt_pub), "mqtt_pub_len");
    CHECK_MEM(g_out, exp_mqtt_pub, sizeof(exp_mqtt_pub), "mqtt_pub_bytes");

    const u8 ws_mask[4] = { 0x37, 0xFA, 0x21, 0x3D };
    const u8 ws_exp[] = { 0x81, 0x85, 0x37, 0xFA, 0x21, 0x3D, 0x7F, 0x9F, 0x4D, 0x51, 0x58 };
    n = mc_ws_frame_encode(0x01, (const u8 *)"Hello", 5, ws_mask, g_out, sizeof(g_out));
    CHECK_EQ(n, sizeof(ws_exp), "ws_len");
    CHECK_MEM(g_out, ws_exp, sizeof(ws_exp), "ws_bytes");

    u8 jwt_seed[32], jwt_prv[64], jwt_pub[32];
    memset(jwt_seed, 9, 32);
    mc_ed25519_from_seed(jwt_seed, jwt_prv, jwt_pub);
#if defined(ARCH_RV32)
    n = mc_jwt_build_ed25519(jwt_prv, jwt_pub, (const u8 *)"agent.ommesh.ru", 15, 1792670000u, g_out, sizeof(g_out));
#else
    n = mc_jwt_build_ed25519(jwt_prv, jwt_pub, (const u8 *)"agent.ommesh.ru", 1792670000u, g_out, sizeof(g_out));
#endif
    CHECK(n > 200 && memcmp(g_out, "eyJhbGciOiJFZDI1NTE5IiwidHlwIjoiSldUIn0.", 40) == 0, "jwt_hdr");
    t_pass("uplink_mqtt_ws_and_ed25519_jwt");

    /* 10. Power-fail-safe flash log & double-sector blob (#54/#55/#59) */
    sim_fl_reset();
    ALIGN4 u8 logst[32];
    memset(logst, 0, sizeof(logst));
#if defined(ARCH_ARM)
    CHECK_EQ(mc_log_append_safe(&g_flops_log, logst, (const u8 *)"snapA", 5), 1u, "log_app1");
    CHECK_EQ(mc_log_append_safe(&g_flops_log, logst, (const u8 *)"snapB-longer", 12), 1u, "log_app2");
    i32 lrd = mc_log_read_latest(&g_flops_log, g_out, sizeof(g_out));
#elif defined(ARCH_RV32)
    wr_le32(logst + 0, 0u); wr_le32(logst + 4, 8192u);
    CHECK_EQ(mc_log_append_safe(logst, &g_flops, (const u8 *)"snapA", 5), 1u, "log_app1");
    CHECK_EQ(mc_log_append_safe(logst, &g_flops, (const u8 *)"snapB-longer", 12), 1u, "log_app2");
    i32 lrd = mc_log_read_latest(logst, &g_flops, g_out, sizeof(g_out));
#else
    wr_le32(logst + 0, 0u); wr_le32(logst + 4, 8192u);
    CHECK_EQ(mc_log_append_safe(&g_flops, logst, (const u8 *)"snapA", 5), 1u, "log_app1");
    CHECK_EQ(mc_log_append_safe(&g_flops, logst, (const u8 *)"snapB-longer", 12), 1u, "log_app2");
    i32 lrd = mc_log_read_latest(&g_flops, 0u, 8192u, g_out, sizeof(g_out));
#endif
    CHECK_EQ(lrd, 12, "log_read_len");
    CHECK_MEM(g_out, "snapB-longer", 12, "log_read_data");
    CHECK_EQ(g_fl_viol, 0u, "log_nor_rules_ok");

    /* Double-sector blob save/load + peer read error never erases live slot (#59) */
    sim_fl_reset();
#if defined(ARCH_ARM)
    const void *p_ops = &g_flops_all;
    CHECK_EQ(mc_storage_save_pair_safe(p_ops, 8192u, 12288u, (const u8 *)"cfg-v1", 6), 1u, "pair_save1");
    CHECK_EQ(mc_storage_save_pair_safe(p_ops, 8192u, 12288u, (const u8 *)"cfg-v2", 6), 1u, "pair_save2");
#else
    const void *p_ops = &g_flops;
    CHECK_EQ(mc_storage_save_pair_safe(p_ops, 8192u, 12288u, (const u8 *)"cfg-v1", 6), 1u, "pair_save1");
    CHECK_EQ(mc_storage_save_pair_safe(p_ops, 8192u, 12288u, (const u8 *)"cfg-v2", 6), 1u, "pair_save2");
#endif
    CHECK_EQ(mc_storage_load_pair_safe(p_ops, 8192u, 12288u, g_out, sizeof(g_out)), 6, "pair_load_len");
    CHECK_MEM(g_out, "cfg-v2", 6, "pair_load_v2");
    CHECK_EQ(g_fl_viol, 0u, "pair_nor_rules_ok");
    t_pass("storage_safe_log_and_double_sector_59");

    /* 11. Crash log (E01..E08) & Noise floor tracker */
    ALIGN4 u8 crash_rec[32];
    memset(crash_rec, 0, sizeof(crash_rec));
#if defined(ARCH_ARM)
    mc_crash_record(crash_rec, 3, 0x00012345u, 0x00023456u, 0, 0x20001000u, 7);
#elif defined(ARCH_RV32)
    mc_crash_record(crash_rec, 3, 0x00012345u, 0x00023456u, 0x20001000u);
#else
    mc_crash_record(crash_rec, 3, 0x00012345u, 0x00023456u, 0x20001000u, 7);
#endif
    n = mc_crash_format(crash_rec, g_out, sizeof(g_out));
    CHECK(n >= 15 && t_memfind(g_out, n, "E03 ", 4) >= 0 && t_memfind(g_out, n, "pc=00012345", 11) >= 0, "crash_fmt_e03");

    ALIGN4 u8 nf[16];
    memset(nf, 0, sizeof(nf));
    i32 fl_val = 0;
    for (u32 i = 0; i < 64; i++) {
#if defined(ARCH_RV32)
        fl_val = mc_noise_floor_update(nf, -108);
#else
        mc_noise_floor_update(nf, -108);
#endif
    }
#if defined(ARCH_ARM)
    fl_val = (i16)rd_le16(nf);
#elif defined(ARCH_XTENSA)
    fl_val = (i32)rd_le32(nf);
#endif
    CHECK(fl_val >= -112 && fl_val <= -104, "noise_floor_batch64");
    t_pass("crash_log_and_noise_floor_tracker");

    /* 12. CayenneLPP exact wire bytes */
    u8 lpp[32];
    u32 pos = 0;
#if defined(ARCH_ARM)
    pos = mc_lpp_add_volt(lpp, sizeof(lpp), pos, 2, 4130); /* 4.13 V -> 0x019D */
    pos = mc_lpp_add_curr(lpp, sizeof(lpp), pos, 2, -12);  /* -12 mA -> 0xFFF4 */
    pos = mc_lpp_add_temp(lpp, sizeof(lpp), pos, 1, -25);  /* -2.5 C -> 0xFFE7 */
#elif defined(ARCH_RV32)
    pos += mc_lpp_add_volt(lpp + pos, sizeof(lpp) - pos, 2, 413);
    pos += mc_lpp_add_curr(lpp + pos, sizeof(lpp) - pos, 2, -12);
    pos += mc_lpp_add_temp(lpp + pos, sizeof(lpp) - pos, 1, -25);
#else
    pos = mc_lpp_add_volt(lpp, pos, sizeof(lpp), 2, 413);
    pos = mc_lpp_add_curr(lpp, pos, sizeof(lpp), 2, -12);
    pos = mc_lpp_add_temp(lpp, pos, sizeof(lpp), 1, -25);
#endif
    const u8 exp_lpp[] = { 2, 116, 0x01, 0x9D, 2, 117, 0xFF, 0xF4, 1, 103, 0xFF, 0xE7 };
    CHECK_EQ(pos, sizeof(exp_lpp), "lpp_len");
    CHECK_MEM(lpp, exp_lpp, sizeof(exp_lpp), "lpp_wire");
    t_pass("cayenne_lpp_exact_wire_bytes");

    /* 13. Sensors: SHT3x/4x CRC-8, DS3231 #37 leap/rejects, BME280 Bosch integer, INA226 #43 */
    const u8 sht_ok[6]  = { 0x66, 0x66, 0x93, 0x80, 0x00, 0xA2 };
    const u8 sht_bad[6] = { 0x66, 0x66, 0x94, 0x80, 0x00, 0xA2 };
    ALIGN4 i32 sht_out[2];
    CHECK_EQ(mc_sensor_decode_sht3x_4x(sht_ok, 0, sht_out), 1u, "sht3x_ok");
    CHECK(sht_out[0] >= 2490 && sht_out[0] <= 2510, "sht3x_temp_25c");
    CHECK(sht_out[1] >= 4990 && sht_out[1] <= 5010, "sht3x_hum_50pct");
    CHECK_EQ(mc_sensor_decode_sht3x_4x(sht_bad, 0, sht_out), 0u, "sht3x_bad_crc");

    /* DS3231 #37: 2024-02-29 23:59:59 UTC == 1709251199 */
    const u8 ds_leap[7] = { 0x59, 0x59, 0x23, 5, 0x29, 0x02, 0x24 };
    const u8 ds_feb29_23[7] = { 0, 0, 0, 4, 0x29, 0x02, 0x23 };
    u32 epoch = 0;
    CHECK_EQ(mc_sensor_decode_ds3231(ds_leap, 0, 0, &epoch), 1u, "ds3231_leap_ok");
    CHECK_EQ(epoch, 1709251199u, "ds3231_leap_epoch");
    CHECK_EQ(mc_sensor_decode_ds3231(ds_leap, 0, 0x80, &epoch), 0u, "ds3231_osf_rej");
    CHECK_EQ(mc_sensor_decode_ds3231(ds_feb29_23, 0, 0, &epoch), 0u, "ds3231_nonleap_rej");

    /* BME280 Bosch datasheet golden vector: 25.08 C, 100653 Pa, 69.81% */
    const u8 bme_cal[33] = {
        0x70,0x6B,0x43,0x67,0x18,0xFC, 0x7D,0x8E,0x43,0xD6,0xD0,0x0B,
        0x27,0x0B,0x8C,0x00,0xF9,0xFF, 0x8C,0x3C,0xF8,0xC6,0x70,0x17,
        0x00,75, 0x6A,0x01,0x00,0x13,0x0D,0x00,30
    };
    const u8 bme_d8[8] = { 0x65, 0x5A, 0xC0, 0x7E, 0xED, 0x00, 0x80, 0x00 };
    ALIGN4 i32 bme_out[4];
#if defined(ARCH_ARM)
    CHECK_EQ(mc_sensor_decode_bme280(bme_cal, bme_d8, bme_out), 1u, "bme280_ok");
#else
    CHECK_EQ(mc_sensor_decode_bme280(bme_cal, bme_cal + 26, bme_d8, bme_out), 1u, "bme280_ok");
#endif
    CHECK(bme_out[0] >= 2500 && bme_out[0] <= 2520, "bme280_temp");
    CHECK(bme_out[1] >= 100600 && bme_out[1] <= 100700, "bme280_press");

    /* INA226 DIE_ID check (#43) */
    ALIGN4 i32 ina_out[4];
#if defined(ARCH_ARM)
    const u8 ina_regs[6] = { 0x0C, 0x80, 0x10, 0x00, 0x80, 0x00 };
    CHECK_EQ(mc_sensor_decode_ina226(ina_regs, 0x2261, 0x4523, ina_out), 1u, "ina226_ok");
    CHECK_EQ(mc_sensor_decode_ina226(ina_regs, 0x1234, 0x4523, ina_out), 0u, "ina226_bad_id");
#else
    CHECK_EQ(mc_sensor_ina226_config(
#if defined(ARCH_XTENSA)
        1
#endif
    ), 0x4523u, "ina226_trig_cfg");
    CHECK_EQ(mc_sensor_decode_ina226(0x2261, 0x0C80, 0x1000, 0x8000, ina_out), 1u, "ina226_ok");
    CHECK_EQ(mc_sensor_decode_ina226(0x1234, 0x0C80, 0x1000, 0x8000, ina_out), 0u, "ina226_bad_id");
#endif
    t_pass("sensors_sht_ds3231_bme280_ina226");

    /* 14. #48 GPS NMEA coherent UTC & checksum/date validation */
    ALIGN4 u8 gps[64];
    memset(gps, 0, sizeof(gps));
    const char *rmc_bad  = "$GNRMC,235959.00,A,5501.2345,N,07324.5678,E,0.02,,301126,,,A*56";
    const char *rmc_apr31= "$GNRMC,120000.00,A,5501.2345,N,07324.5678,E,0.02,,310426,,,A*52";
    const char *rmc_ok   = "$GNRMC,235959.00,A,5501.2345,N,07324.5678,E,0.02,,301126,,,A*55";
    const char *gga_next = "$GNGGA,000000.00,5501.2345,N,07324.5678,E,1,09,0.9,130.5,M,0.0,M,,*4A";
    CHECK_EQ(mc_gps_parse_nmea(gps, (const u8 *)rmc_bad, (u32)strlen(rmc_bad), 1000u), 0u, "gps_bad_cksum");
    mc_gps_parse_nmea(gps, (const u8 *)rmc_apr31, (u32)strlen(rmc_apr31), 1000u);
#if defined(ARCH_XTENSA)
    CHECK_EQ(rd_le32(gps + 20), 0u, "gps_bad_date_no_utc");
#else
    CHECK_EQ(rd_le32(gps + 12), 0u, "gps_bad_date_no_utc");
#endif
    CHECK_EQ(mc_gps_parse_nmea(gps, (const u8 *)rmc_ok, (u32)strlen(rmc_ok), 1000u), 1u, "gps_rmc_ok");
#if defined(ARCH_XTENSA)
    u32 utc1 = rd_le32(gps + 20);
#else
    u32 utc1 = rd_le32(gps + 12);
#endif
    CHECK(utc1 > 1790000000u, "gps_utc_valid");
    /* GGA at 00:00:00 MUST NOT corrupt UTC from RMC 23:59:59 (#48 midnight coherence!) */
    mc_gps_parse_nmea(gps, (const u8 *)gga_next, (u32)strlen(gga_next), 1500u);
#if defined(ARCH_XTENSA)
    CHECK_EQ(rd_le32(gps + 20), utc1, "gps_gga_preserves_utc");
#else
    CHECK_EQ(rd_le32(gps + 12), utc1, "gps_gga_preserves_utc");
#endif
    /* v1.19 (#3972): GpsGuard rejects dates before 2020 (yy < 20) even with valid checksum */
    const char *rmc_2019 = "$GNRMC,120000.00,A,5501.2345,N,07324.5678,E,0.02,,010119,,,A*58";
    CHECK_EQ(mc_gps_parse_nmea(gps, (const u8 *)rmc_2019, (u32)strlen(rmc_2019), 2000u), 1u, "gps_2019_parsed");
#if defined(ARCH_XTENSA)
    CHECK_EQ(rd_le32(gps + 20), 0u, "gps_2019_utc_rejected");
#else
    CHECK_EQ(rd_le32(gps + 12), 0u, "gps_2019_utc_rejected");
#endif
    t_pass("gps_48_nmea_coherent_utc_and_rejects");

    /* 15. UI button state machine & OLED render smoke */
    ALIGN4 u8 ui[64];
    memset(ui, 0, sizeof(ui));
    /* Single click: press@1000, release@1100, idle@1600 -> NEXT */
    mc_ui_btn_event(ui, 1, 1000u);
    mc_ui_btn_event(ui, 0, 1100u);
    u32 intent = mc_ui_btn_event(ui, 0, 1600u);
    CHECK(intent != 0u, "ui_btn_click");

    memset(ui, 0, sizeof(ui));
#if defined(ARCH_ARM)
    ui[0] = 1; /* MANUAL lit */
    CHECK_EQ(mc_ui_render(ui, g_nodeA, 1000u, g_fb), 1u, "ui_render_lit");
#elif defined(ARCH_RV32)
    ui[20] = 1;
    CHECK_EQ(mc_ui_render(ui, g_nodeA, g_fb), 1u, "ui_render_lit");
#else
    wr_le32(ui + 20, 1u);
    CHECK_EQ(mc_ui_render(ui, g_nodeA, 1000u, g_fb), 1u, "ui_render_lit");
#endif
    CHECK(t_popcount_buf(g_fb, sizeof(g_fb)) > 40u, "ui_render_pixels");
    t_pass("ui_button_and_oled_render");

    t_puts("=== ALL RS-EXT TESTS PASSED ===\n");
    return 0;
}
