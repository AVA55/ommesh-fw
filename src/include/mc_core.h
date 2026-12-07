/* ============================================================================
 * MeshCore Freestanding C — Core ABI Structs & Prototypes
 * Every struct layout is compile-time verified against mc_consts.h.
 * ============================================================================ */
#ifndef MC_CORE_H
#define MC_CORE_H

#include "mc_consts.h"
#include "mc_types.h"

typedef struct {
    u32 freq_hz;
    u32 bw_hz;
    u8  sf;
    u8  cr;
    i8  tx_power;
    u8  flags;
    u16 preamble_len;
    u8  sync_word_hi;
    u8  sync_word_lo;
} RadioParams;

_Static_assert(offsetof(RadioParams, freq_hz)      == RCFG_OFF_FREQ_HZ,  "RCFG_OFF_FREQ_HZ mismatch");
_Static_assert(offsetof(RadioParams, bw_hz)        == RCFG_OFF_BW_HZ,    "RCFG_OFF_BW_HZ mismatch");
_Static_assert(offsetof(RadioParams, sf)           == RCFG_OFF_SF,       "RCFG_OFF_SF mismatch");
_Static_assert(offsetof(RadioParams, cr)           == RCFG_OFF_CR,       "RCFG_OFF_CR mismatch");
_Static_assert(offsetof(RadioParams, tx_power)     == RCFG_OFF_TX_POWER, "RCFG_OFF_TX_POWER mismatch");
_Static_assert(offsetof(RadioParams, flags)        == RCFG_OFF_FLAGS,    "RCFG_OFF_FLAGS mismatch");
_Static_assert(offsetof(RadioParams, preamble_len) == RCFG_OFF_PREAMBLE, "RCFG_OFF_PREAMBLE mismatch");
_Static_assert(offsetof(RadioParams, sync_word_hi) == RCFG_OFF_SW_HI,    "RCFG_OFF_SW_HI mismatch");
_Static_assert(offsetof(RadioParams, sync_word_lo) == RCFG_OFF_SW_LO,    "RCFG_OFF_SW_LO mismatch");
_Static_assert(sizeof(RadioParams)                 == RCFG_STRUCT_SIZE,  "RCFG_STRUCT_SIZE mismatch");

typedef struct {
    u8  header;
    u8  path_len;
    i8  snr;
    i8  rssi;
    u16 tc0;
    u16 tc1;
    u16 payload_len;
    u16 _pad;
    u8  path[MC_MAX_PATH_SIZE];
    u8  payload[MC_MAX_PACKET_PAYLOAD];
} Packet;

_Static_assert(offsetof(Packet, header)      == PKT_OFF_HEADER,      "PKT_OFF_HEADER mismatch");
_Static_assert(offsetof(Packet, path_len)    == PKT_OFF_PATH_LEN,    "PKT_OFF_PATH_LEN mismatch");
_Static_assert(offsetof(Packet, snr)         == PKT_OFF_SNR,         "PKT_OFF_SNR mismatch");
_Static_assert(offsetof(Packet, rssi)        == PKT_OFF_RSSI,        "PKT_OFF_RSSI mismatch");
_Static_assert(offsetof(Packet, tc0)         == PKT_OFF_TC0,         "PKT_OFF_TC0 mismatch");
_Static_assert(offsetof(Packet, tc1)         == PKT_OFF_TC1,         "PKT_OFF_TC1 mismatch");
_Static_assert(offsetof(Packet, payload_len) == PKT_OFF_PAYLOAD_LEN, "PKT_OFF_PAYLOAD_LEN mismatch");
_Static_assert(offsetof(Packet, path)        == PKT_OFF_PATH,        "PKT_OFF_PATH mismatch");
_Static_assert(offsetof(Packet, payload)     == PKT_OFF_PAYLOAD,     "PKT_OFF_PAYLOAD mismatch");

typedef struct {
    u32 head;
    u32 count;
    u8  entries[SEEN_CAPACITY][MC_MAX_HASH_SIZE];
} SeenTable;

_Static_assert(offsetof(SeenTable, head)    == SEEN_OFF_HEAD,    "SEEN_OFF_HEAD mismatch");
_Static_assert(offsetof(SeenTable, count)   == SEEN_OFF_COUNT,   "SEEN_OFF_COUNT mismatch");
_Static_assert(offsetof(SeenTable, entries) == SEEN_OFF_ENTRIES, "SEEN_OFF_ENTRIES mismatch");
_Static_assert(sizeof(SeenTable)            == SEEN_STRUCT_SIZE, "SEEN_STRUCT_SIZE mismatch");

/* Crypto (ASM) */
void mc_sha256(const u8 *data, u32 len, u8 *out32);

/* Radio math */
u32 mc_radio_airtime_ms(const RadioParams *cfg, u32 pkt_len);
u8  mc_radio_dynamic_cr(const RadioParams *cfg, i8 snr_x4);

/* Packet wire codec, hash & seen filter */
u32 mc_packet_parse(const u8 *raw, u32 raw_len, Packet *pkt);
i32 mc_packet_encode(const Packet *pkt, u8 *raw255);
void mc_packet_hash(const Packet *pkt, u8 *hash8);
u32 mc_seen_check_add(SeenTable *tbl, const u8 *hash8);

#endif /* MC_CORE_H */
