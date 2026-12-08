/* ============================================================================
 * MeshCore Core — Packet Wire Codec, Hash & Seen Duplicate Filter
 * ============================================================================ */
#include "mc_core.h"

static inline bool has_transport_codes(u8 header) {
    u8 route = header & MC_PH_ROUTE_MASK;
    return (route == MC_ROUTE_TRANSPORT_FLOOD) || (route == MC_ROUTE_TRANSPORT_DIRECT);
}

static inline i32 path_byte_len(u8 path_len) {
    u32 hash_size_m1 = (u32)(path_len >> 6);
    if (hash_size_m1 == 3u) {
        return -1; /* 4-byte hop hash reserved */
    }
    u32 path_bytes = (hash_size_m1 + 1u) * (u32)(path_len & MC_PATH_HASH_COUNT_MASK);
    if (path_bytes > MC_MAX_PATH_SIZE) {
        return -1;
    }
    return (i32)path_bytes;
}

u32 mc_packet_parse(const u8 *raw, u32 raw_len, Packet *pkt) {
    /* Zero fixed 12-byte metadata header (header.._pad) */
    memset(pkt, 0, PKT_OFF_PATH);

    if (raw_len < 2u) {
        return 0u;
    }

    u8 header = raw[0];
    pkt->header = header;
    u32 i = 1u;

    /* Reject payload_ver > MC_PAYLOAD_VER_1 (0) */
    if (((header >> MC_PH_VER_SHIFT) & MC_PH_VER_MASK) > MC_PAYLOAD_VER_1) {
        return 0u;
    }

    if (has_transport_codes(header)) {
        if (raw_len < i + 5u) {
            return 0u;
        }
        pkt->tc0 = mc_rd_le16(&raw[i]);
        pkt->tc1 = mc_rd_le16(&raw[i + 2u]);
        i += 4u;
    }

    if (i >= raw_len) {
        return 0u;
    }

    u8 path_len = raw[i++];
    pkt->path_len = path_len;

    i32 path_bytes_i = path_byte_len(path_len);
    if (path_bytes_i < 0) {
        return 0u;
    }
    u32 path_bytes = (u32)path_bytes_i;

    if (i + path_bytes > raw_len) {
        return 0u;
    }

    if (path_bytes > 0u) {
        memcpy(pkt->path, &raw[i], path_bytes);
        i += path_bytes;
    }

    u32 payload_len = raw_len - i;
    if (payload_len > MC_MAX_PACKET_PAYLOAD) {
        return 0u;
    }

    pkt->payload_len = (u16)payload_len;
    if (payload_len > 0u) {
        memcpy(pkt->payload, &raw[i], payload_len);
    }
    return 1u;
}

i32 mc_packet_encode(const Packet *pkt, u8 *raw255) {
    u8 path_len = pkt->path_len;
    i32 path_bytes_i = path_byte_len(path_len);
    if (path_bytes_i < 0) {
        return -1;
    }
    u32 path_bytes = (u32)path_bytes_i;

    u32 payload_len = pkt->payload_len;
    if (payload_len > MC_MAX_PACKET_PAYLOAD) {
        return -1;
    }

    u8 header = pkt->header;
    raw255[0] = header;
    u32 i = 1u;

    if (has_transport_codes(header)) {
        mc_wr_le16(&raw255[i], pkt->tc0);
        mc_wr_le16(&raw255[i + 2u], pkt->tc1);
        i += 4u;
    }

    raw255[i++] = path_len;

    if (i + path_bytes + payload_len > MC_MAX_TRANS_UNIT) {
        return -1;
    }

    if (path_bytes > 0u) {
        memcpy(&raw255[i], pkt->path, path_bytes);
        i += path_bytes;
    }
    if (payload_len > 0u) {
        memcpy(&raw255[i], pkt->payload, payload_len);
        i += payload_len;
    }
    return (i32)i;
}

void mc_packet_hash(const Packet *pkt, u8 *hash8) {
    u8 buf[1u + 2u + MC_MAX_PACKET_PAYLOAD];
    u8 digest[32];

    u8 ptype = (u8)((pkt->header >> MC_PH_TYPE_SHIFT) & MC_PH_TYPE_MASK);
    u32 n = 0u;
    buf[n++] = ptype;

    if (ptype == MC_PT_TRACE) {
        buf[n++] = pkt->path_len;
        buf[n++] = 0u;
    }

    u32 plen = pkt->payload_len;
    if (plen > MC_MAX_PACKET_PAYLOAD) {
        plen = MC_MAX_PACKET_PAYLOAD;
    }
    if (plen > 0u) {
        memcpy(&buf[n], pkt->payload, plen);
        n += plen;
    }

    mc_sha256(buf, n, digest);
    memcpy(hash8, digest, MC_MAX_HASH_SIZE);
}

static u32 hash8_is_zero(const u8 *h) {
    u8 acc = 0u;
    for (u32 k = 0u; k < MC_MAX_HASH_SIZE; k++) {
        acc |= h[k];
    }
    return (acc == 0u) ? 1u : 0u;
}

u32 mc_seen_check_add_cap(SeenTable *tbl, const u8 *hash8, u32 cap) {
    if (!tbl || !hash8) return 0u;
    if (cap == 0u || cap > SEEN_CAPACITY) {
        cap = SEEN_CAPACITY;
    }

    u32 count = tbl->count;
    if (count > cap) {
        count = cap;
    }

    for (u32 i = 0u; i < count; i++) {
        if (!hash8_is_zero(tbl->entries[i]) &&
            memcmp(tbl->entries[i], hash8, MC_MAX_HASH_SIZE) == 0) {
            return 1u;
        }
    }

    u32 head = tbl->head;
    if (head >= cap) {
        head = mc_umod32(head, cap);
    }
    memcpy(tbl->entries[head], hash8, MC_MAX_HASH_SIZE);
    head++;
    if (head >= cap) {
        head = 0u;
    }
    tbl->head = head;
    if (count < cap) {
        tbl->count = count + 1u;
    } else {
        tbl->count = cap;
    }
    return 0u;
}

u32 mc_seen_check_add(SeenTable *tbl, const u8 *hash8) {
    return mc_seen_check_add_cap(tbl, hash8, SEEN_CAPACITY);
}

void mc_seen_remove(SeenTable *tbl, const u8 *hash8) {
    if (!tbl || !hash8 || hash8_is_zero(hash8)) return;
    u32 count = tbl->count;
    if (count > SEEN_CAPACITY) {
        count = SEEN_CAPACITY;
    }
    for (u32 i = 0u; i < count; i++) {
        if (memcmp(tbl->entries[i], hash8, MC_MAX_HASH_SIZE) == 0) {
            memset(tbl->entries[i], 0, MC_MAX_HASH_SIZE);
        }
    }
}
