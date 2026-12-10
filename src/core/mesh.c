/* ============================================================================
 * MeshCore Core — Mesh Routing Engine (Flood / Direct / Trace / Advert)
 * ============================================================================ */
#include "mc_core.h"

McNodeStats g_node_stats;

void mc_stats_reset(NodeState *node) {
    if (node) {
        node->rx_count       = 0u;
        node->tx_count       = 0u;
        node->fwd_count      = 0u;
        node->dup_drop_count = 0u;
        node->err_count      = 0u;
    }
    i16 nf = g_node_stats.noise_floor;
    memset(&g_node_stats, 0, sizeof(g_node_stats));
    g_node_stats.noise_floor = nf;
}

void mc_stats_note_rx_radio(i16 rssi_dbm, i8 snr_x4, u32 air_ms) {
    if (rssi_dbm < 0) {
        g_node_stats.last_rssi = rssi_dbm;
    }
    g_node_stats.last_snr_x4 = (i16)snr_x4;
    if (air_ms != 0u) {
        u32 tot = (u32)g_node_stats.rx_air_ms_rem + air_ms;
        u32 add = mc_udiv32(tot, 1000u);
        g_node_stats.rx_air_secs += add;
        g_node_stats.rx_air_ms_rem = (u16)(tot - add * 1000u);
    }
}

void mc_stats_note_tx_packet(const Packet *pkt, u32 air_ms) {
    if (pkt) {
        u8 route = pkt->header & MC_PH_ROUTE_MASK;
        if (route == MC_ROUTE_DIRECT || route == MC_ROUTE_TRANSPORT_DIRECT) {
            g_node_stats.sent_direct++;
        } else {
            g_node_stats.sent_flood++;
        }
    }
    if (air_ms != 0u) {
        u32 tot = (u32)g_node_stats.tx_air_ms_rem + air_ms;
        u32 add = mc_udiv32(tot, 1000u);
        g_node_stats.tx_air_secs += add;
        g_node_stats.tx_air_ms_rem = (u16)(tot - add * 1000u);
    }
}

void mc_stats_note_rx_err(NodeState *node) {
    if (node) {
        node->err_count++;
    }
}

void mc_stats_note_err_event(void) {
    if (g_node_stats.err_events < 0xFFFFu) {
        g_node_stats.err_events++;
    }
}

void mc_stats_set_noise_floor(i16 nf_dbm) {
    if (nf_dbm < 0 && nf_dbm >= -140) {
        g_node_stats.noise_floor = nf_dbm;
    }
}

i16 mc_stats_get_noise_floor(void) {
    return (g_node_stats.noise_floor != 0) ? g_node_stats.noise_floor : (i16)-115;
}

void mc_stats_note_fwd_done(NodeState *node) {
    if (node) {
        node->fwd_count++;
    }
}

void mc_mesh_upsert_neighbor(NodeState *node, const u8 *pub32, i8 snr, i8 rssi, u8 flags) {
    if (!node || !pub32) return;
    if (memcmp(pub32, node->pub_key, MC_PUB_KEY_SIZE) == 0) return;

    u32 count = node->neighbor_count;
    if (count > NEIGHBOR_MAX) {
        count = NEIGHBOR_MAX;
    }

    Neighbor *slot = NULL;
    for (u32 i = 0u; i < count; i++) {
        if (memcmp(node->neighbors[i].pub_key, pub32, MC_PUB_KEY_SIZE) == 0) {
            slot = &node->neighbors[i];
            break;
        }
    }

    if (!slot) {
        if (count < NEIGHBOR_MAX) {
            slot = &node->neighbors[count];
            node->neighbor_count = count + 1u;
        } else {
            /* Evict oldest neighbor (minimum last_seen timestamp) */
            u32 oldest_idx = 0u;
            u32 oldest_ts  = node->neighbors[0].last_seen;
            for (u32 i = 1u; i < NEIGHBOR_MAX; i++) {
                if (node->neighbors[i].last_seen < oldest_ts) {
                    oldest_ts  = node->neighbors[i].last_seen;
                    oldest_idx = i;
                }
            }
            slot = &node->neighbors[oldest_idx];
        }
        memcpy(slot->pub_key, pub32, MC_PUB_KEY_SIZE);
    }

    slot->last_seen = node->rtc_sec;
    slot->snr       = snr;
    slot->rssi      = rssi;
    slot->hops      = 0u;
    slot->flags     = flags;
}

static void update_neighbor(NodeState *node, const Packet *pkt) {
    /* Only directly heard (0-hop) Repeaters belong in direct neighbors */
    if ((pkt->path_len & MC_PATH_HASH_COUNT_MASK) != 0u) return;
    if (pkt->payload_len <= 100u) return;
    u8 adv_flags = pkt->payload[100];
    if ((adv_flags & 0x0Fu) != MC_ADV_TYPE_REPEATER) return;
    mc_mesh_upsert_neighbor(node, &pkt->payload[0], pkt->snr, pkt->rssi, adv_flags);
}

void mc_mesh_dedup_hash(const Packet *pkt, u8 *hash8) {
    u8 ptype = (u8)((pkt->header >> MC_PH_TYPE_SHIFT) & MC_PH_TYPE_MASK);
    if (ptype == MC_PT_MULTIPART && pkt->payload_len >= 5u &&
        (pkt->payload[0] & 0x0Fu) == MC_PT_ACK) {
        Packet inner;
        inner.header = (u8)((MC_PT_ACK << MC_PH_TYPE_SHIFT) | (pkt->header & MC_PH_ROUTE_MASK));
        inner.path_len = 0u;
        inner.payload_len = (u16)(pkt->payload_len - 1u);
        memcpy(inner.payload, pkt->payload + 1u, inner.payload_len);
        mc_packet_hash(&inner, hash8);
        return;
    }
    mc_packet_hash(pkt, hash8);
}

u32 mc_mesh_route_rx(NodeState *node, Packet *pkt) {
    node->rx_count++;

    u8 hdr   = pkt->header;
    u8 route = hdr & MC_PH_ROUTE_MASK;
    u8 ptype = (u8)((hdr >> MC_PH_TYPE_SHIFT) & MC_PH_TYPE_MASK);
    u32 is_direct = (route == MC_ROUTE_DIRECT || route == MC_ROUTE_TRANSPORT_DIRECT) ? 1u : 0u;
    if (is_direct) {
        g_node_stats.recv_direct++;
    } else {
        g_node_stats.recv_flood++;
    }

    /* Phase 2 #58: reject malformed ADVERT BEFORE seen-table insertion */
    if (ptype == MC_PT_ADVERT) {
        if (pkt->payload_len < 100u || pkt->payload_len > 100u + MC_MAX_ADVERT_DATA_SIZE) {
            node->err_count++;
            return ROUTE_DROP;
        }
    }

    /* A DIRECT frame addressed to another node must not consume a SeenTable
     * slot: only a matching next-hop hash may mark it seen. TRACE is excluded
     * (its path_len is a hop counter, not a next-hop hash). */
    if (is_direct && ptype != MC_PT_TRACE &&
        (pkt->path_len & MC_PATH_HASH_COUNT_MASK) != 0u) {
        u32 hm = (u32)(pkt->path_len >> 6);
        if (hm != 3u && memcmp(pkt->path, node->pub_key, hm + 1u) != 0) {
            return ROUTE_DROP;
        }
    }

    u8 hash8[MC_MAX_HASH_SIZE];
    mc_mesh_dedup_hash(pkt, hash8);
    u32 seen_cap = node->seen_size;
    if (seen_cap == 0u) seen_cap = g_rptr_seen_size;
    if (seen_cap < RPTR_SEEN_MIN || seen_cap > RPTR_SEEN_MAX) {
        seen_cap = RPTR_SEEN_MIN;
    }
    if (mc_seen_check_add_cap(&node->seen, hash8, seen_cap)) {
        node->dup_drop_count++;
        if (is_direct) {
            g_node_stats.direct_dups++;
        } else {
            g_node_stats.flood_dups++;
        }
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
        if (ptype == MC_PT_MULTIPART &&
            (pkt->payload_len < 5u || (pkt->payload[0] & 0x0Fu) != MC_PT_ACK)) {
            return ROUTE_DROP;
        }

        hash_count--;
        u32 rem_bytes = hash_count * hash_size;
        if (rem_bytes > 0u) {
            memmove(&pkt->path[0], &pkt->path[hash_size], rem_bytes);
        }
        pkt->path_len = (u8)((path_len & 0xC0u) | hash_count);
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
    if ((node->flags & NODE_FLAG_FLOOD_MAX_SET) == 0u && max_hops == 0u) {
        max_hops = RPTR_MAX_FLOOD_HOPS;
    }
    if (max_hops > RPTR_MAX_FLOOD_HOPS) {
        max_hops = RPTR_MAX_FLOOD_HOPS;
    }
    if (hash_count >= max_hops || hash_count >= RPTR_MAX_FLOOD_HOPS) {
        g_node_stats.flood_expired++;
        /* flood.max is a forwarding limit; the addressed role may still consume the packet. */
        return ROUTE_LOCAL;
    }

    /* v1.19 (#3682) & RS parity (#15): Scope 0 rule (explicit 0 blocks unscoped flood) */
    if ((node->flags & NODE_FLAG_FLOOD_UNSCOPED_SET) != 0u || node->flood_max_unscoped != 0u) {
        if (route == MC_ROUTE_FLOOD || (route == MC_ROUTE_TRANSPORT_FLOOD && pkt->tc0 == 0u)) {
            if (hash_count >= node->flood_max_unscoped) {
                return ROUTE_LOCAL;
            }
        }
    }
    if (ptype == MC_PT_ADVERT &&
        ((node->flags & NODE_FLAG_FLOOD_ADVERT_SET) != 0u || node->flood_max_advert != 0u)) {
        if (hash_count >= node->flood_max_advert) {
            return ROUTE_LOCAL;
        }
    }

    if ((hash_count + 1u) * hash_size > MC_MAX_PATH_SIZE) {
        g_node_stats.flood_expired++;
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
    return ROUTE_FORWARD_FLOOD;
}
