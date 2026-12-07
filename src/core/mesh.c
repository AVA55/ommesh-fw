/* ============================================================================
 * MeshCore Core — Mesh Routing Engine (Flood / Direct / Trace / Advert)
 * ============================================================================ */
#include "mc_core.h"

static void update_neighbor(NodeState *node, const Packet *pkt) {
    const u8 *pub = &pkt->payload[0];
    u32 count = node->neighbor_count;
    if (count > NEIGHBOR_MAX) {
        count = NEIGHBOR_MAX;
    }

    Neighbor *slot = NULL;
    for (u32 i = 0u; i < count; i++) {
        if (memcmp(node->neighbors[i].pub_key, pub, MC_PUB_KEY_SIZE) == 0) {
            slot = &node->neighbors[i];
            break;
        }
    }

    if (!slot) {
        if (count < NEIGHBOR_MAX) {
            slot = &node->neighbors[count];
            node->neighbor_count = count + 1u;
        } else {
            slot = &node->neighbors[0];
        }
        memcpy(slot->pub_key, pub, MC_PUB_KEY_SIZE);
    }

    slot->last_seen = node->rtc_sec;
    slot->snr       = pkt->snr;
    slot->rssi      = pkt->rssi;
    slot->hops      = (u8)(pkt->path_len & MC_PATH_HASH_COUNT_MASK);
    slot->flags     = (pkt->payload_len > 100u) ? pkt->payload[100] : 0u;
}

u32 mc_mesh_route_rx(NodeState *node, Packet *pkt) {
    node->rx_count++;

    u8 hdr   = pkt->header;
    u8 route = hdr & MC_PH_ROUTE_MASK;
    u8 ptype = (u8)((hdr >> MC_PH_TYPE_SHIFT) & MC_PH_TYPE_MASK);

    /* Phase 2 #58: reject malformed ADVERT BEFORE seen-table insertion */
    if (ptype == MC_PT_ADVERT) {
        if (pkt->payload_len < 100u || pkt->payload_len > 100u + MC_MAX_ADVERT_DATA_SIZE) {
            node->err_count++;
            return ROUTE_DROP;
        }
    }

    u8 hash8[MC_MAX_HASH_SIZE];
    mc_packet_hash(pkt, hash8);
    if (mc_seen_check_add(&node->seen, hash8)) {
        node->dup_drop_count++;
        return ROUTE_DROP;
    }

    /* --- DIRECT / TRANSPORT_DIRECT --- */
    if (route == MC_ROUTE_DIRECT || route == MC_ROUTE_TRANSPORT_DIRECT) {
        if (ptype == MC_PT_TRACE) {
            u32 plen = pkt->payload_len;
            u32 path_len = pkt->path_len;
            if (plen < 9u || path_len >= MC_MAX_PATH_SIZE) {
                return ROUTE_DROP;
            }
            u32 path_sz = (u32)(pkt->payload[8] & 3u);
            u32 hash_len = 1u << path_sz;
            u32 offset = path_len << path_sz;
            u32 avail = plen - 9u;

            /* Validate trace hop table: avail % hash_len == 0 and (avail / hash_len) <= 63 */
            if ((avail & (hash_len - 1u)) != 0u || (avail >> path_sz) > RPTR_MAX_TRACE_HOPS) {
                return ROUTE_DROP;
            }
            if (offset >= avail) {
                return ROUTE_LOCAL;
            }
            if (offset + hash_len > avail) {
                return ROUTE_DROP;
            }
            if (memcmp(&pkt->payload[9u + offset], node->pub_key, hash_len) != 0) {
                return ROUTE_DROP;
            }
            if ((node->flags & 1u) == 0u || path_len >= RPTR_MAX_TRACE_HOPS) {
                return ROUTE_DROP;
            }
            pkt->path[path_len] = (u8)pkt->snr;
            pkt->path_len = (u8)(path_len + 1u);
            node->fwd_count++;
            return ROUTE_FORWARD_TRACE;
        }

        u8 path_len = pkt->path_len;
        u32 hash_count = path_len & MC_PATH_HASH_COUNT_MASK;
        if (hash_count == 0u) {
            if (ptype == MC_PT_ADVERT) {
                if (!mc_advert_verify_packet(pkt)) {
                    node->err_count++;
                    return ROUTE_DROP;
                }
                update_neighbor(node, pkt);
            }
            return ROUTE_LOCAL;
        }

        u32 hash_size = (u32)(path_len >> 6) + 1u;
        if (memcmp(pkt->path, node->pub_key, hash_size) != 0) {
            return ROUTE_DROP;
        }
        if ((node->flags & 1u) == 0u) {
            return ROUTE_DROP;
        }

        hash_count--;
        u32 rem_bytes = hash_count * hash_size;
        if (rem_bytes > 0u) {
            memmove(&pkt->path[0], &pkt->path[hash_size], rem_bytes);
        }
        pkt->path_len = (u8)((path_len & 0xC0u) | hash_count);
        node->fwd_count++;
        return ROUTE_FORWARD_DIRECT;
    }

    /* --- FLOOD / TRANSPORT_FLOOD --- */
    if (ptype == MC_PT_ADVERT) {
        if (pkt->payload_len < 100u) {
            node->err_count++;
            return ROUTE_DROP;
        }
        /* Drop own echoed advert */
        if (memcmp(&pkt->payload[0], node->pub_key, MC_PUB_KEY_SIZE) == 0) {
            return ROUTE_DROP;
        }
        if (!mc_advert_verify_packet(pkt)) {
            node->err_count++;
            return ROUTE_DROP;
        }
        update_neighbor(node, pkt);
    }

    if ((node->flags & 1u) == 0u) {
        return ROUTE_LOCAL;
    }

    /* RegionMap flood scope filtering (wildcard '*' and scoped '#region' transport codes) */
    if (!mc_cli_region_allows_flood(pkt)) {
        return ROUTE_LOCAL;
    }

    u8 path_len = pkt->path_len;
    u32 hash_size_m1 = (u32)(path_len >> 6);
    if (hash_size_m1 == 3u) {
        return ROUTE_DROP;
    }
    u32 hash_size = hash_size_m1 + 1u;
    u32 hash_count = path_len & MC_PATH_HASH_COUNT_MASK;

    u32 max_hops = node->max_hops;
    if (max_hops == 0u || max_hops > RPTR_MAX_FLOOD_HOPS) {
        max_hops = RPTR_MAX_FLOOD_HOPS;
    }
    if (hash_count >= max_hops || hash_count >= RPTR_MAX_FLOOD_HOPS) {
        return ROUTE_DROP;
    }

    /* v1.19 (#3682): Scope 0 rule */
    if (node->flood_max_unscoped != 0u) {
        if (route == MC_ROUTE_FLOOD || (route == MC_ROUTE_TRANSPORT_FLOOD && pkt->tc0 == 0u)) {
            if (hash_count >= node->flood_max_unscoped) {
                return ROUTE_LOCAL;
            }
        }
    }
    if (ptype == MC_PT_ADVERT && node->flood_max_advert != 0u) {
        if (hash_count >= node->flood_max_advert) {
            return ROUTE_LOCAL;
        }
    }

    if ((hash_count + 1u) * hash_size > MC_MAX_PATH_SIZE) {
        return ROUTE_DROP;
    }

    /* Loop detection (off / minimal / moderate / strict) */
    {
        u8 ld = g_cli_prefs.loop_detect;
        if (ld != 0u) {
            static const u8 k_loop_max[3][4] = {
                { 0u, 4u, 2u, 1u }, /* 1 = minimal */
                { 0u, 2u, 1u, 1u }, /* 2 = moderate */
                { 0u, 1u, 1u, 1u }, /* 3 = strict */
            };
            u32 lim = k_loop_max[(ld <= 3u) ? (ld - 1u) : 2u][hash_size];
            u32 matches = 0u;
            for (u32 k = 0u; k < hash_count; k++) {
                if (memcmp(&pkt->path[k * hash_size], node->pub_key, hash_size) == 0) {
                    matches++;
                    if (matches >= lim) {
                        return ROUTE_DROP;
                    }
                }
            }
        }
    }

    memcpy(&pkt->path[hash_count * hash_size], node->pub_key, hash_size);
    pkt->path_len = (u8)((path_len & 0xC0u) | (hash_count + 1u));
    node->fwd_count++;
    return ROUTE_FORWARD_FLOOD;
}
