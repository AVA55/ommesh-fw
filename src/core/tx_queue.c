/* ============================================================================
 * MeshCore Core — Repeater TX Queue, Delay/CAD Retry, Scheduler & Radio Logger
 * Freestanding C (zero libc/heap/FPU, Xtensa dc232b safe via mc_udiv32).
 * Addresses:
 *   - #4:  Unified dutycycle / af lookup across ARM, RV32, Xtensa
 *   - #6:  flood.advert.interval (0 disables scheduled flood; 3..168h honored)
 *   - #7:  Separate txdelay (flood) and direct.txdelay (direct/trace)
 *   - #8:  cad_enabled respected when transmitting/forwarding
 *   - #10: Non-blocking TX queue with CAD busy retry + deadline, fwd_count on
 *          TX_DONE only, and seen-table rollback on drop/failure
 *   - #12: Live USB console radio event logging gated by g_cli_prefs.logging
 * ============================================================================ */
#include "mc_core.h"

u32 g_rptr_txq_len;

#define MC_TXQ_MAX_DELAY_MS     4000u
#define MC_TXQ_CAD_MIN_WAIT_MS  3000u
#define MC_TXQ_CAD_MAX_WAIT_MS  6000u
#define MC_TXQ_CAD_MAX_RETRIES  20u

/* ============================================================================
 * Radio Event Logger (Issue #12)
 * Emits single-line events to USB serial when g_cli_prefs.logging != 0.
 * ============================================================================ */
static void log_emit(void (*log_write)(const u8 *buf, u32 len), const u8 *buf, u32 len) {
    if (!log_write || len == 0u || g_cli_prefs.logging == 0u) return;
    log_write(buf, len);
}

static void log_put_snr_x4(u8 *buf, u32 cap, u32 *pos, i8 snr_x4) {
    static const char *const k_q2[4] = { ".00", ".25", ".50", ".75" };
    i32 v = (i32)snr_x4;
    if (v < 0) {
        mc_buf_putc(buf, cap, pos, '-');
        v = -v;
    }
    mc_buf_put_u32(buf, cap, pos, (u32)v >> 2);
    mc_buf_puts(buf, cap, pos, k_q2[(u32)v & 3u]);
}

void mc_rptr_log_rx(void (*log_write)(const u8 *buf, u32 len),
                    const Packet *pkt, u32 raw_len, i16 rssi_dbm) {
    if (!log_write || !pkt || g_cli_prefs.logging == 0u) return;
    u8 line[128];
    u32 pos = 0u;
    u8 ptype = (u8)((pkt->header >> MC_PH_TYPE_SHIFT) & MC_PH_TYPE_MASK);
    u8 route = (u8)(pkt->header & MC_PH_ROUTE_MASK);
    mc_buf_puts(line, sizeof(line), &pos, "[LOG] RX len=");
    mc_buf_put_u32(line, sizeof(line), &pos, raw_len);
    mc_buf_puts(line, sizeof(line), &pos, " type=");
    mc_buf_put_u32(line, sizeof(line), &pos, ptype);
    mc_buf_puts(line, sizeof(line), &pos, " route=");
    mc_buf_put_u32(line, sizeof(line), &pos, route);
    mc_buf_puts(line, sizeof(line), &pos, " rssi=");
    mc_buf_put_i32(line, sizeof(line), &pos, (i32)rssi_dbm);
    mc_buf_puts(line, sizeof(line), &pos, " snr=");
    log_put_snr_x4(line, sizeof(line), &pos, pkt->snr);
    mc_buf_puts(line, sizeof(line), &pos, "\r\n");
    log_emit(log_write, line, pos);
}

void mc_rptr_log_rx_err(void (*log_write)(const u8 *buf, u32 len), i32 code) {
    if (!log_write || g_cli_prefs.logging == 0u) return;
    u8 line[64];
    u32 pos = 0u;
    mc_buf_puts(line, sizeof(line), &pos, "[LOG] RX ERR code=");
    mc_buf_put_i32(line, sizeof(line), &pos, code);
    mc_buf_puts(line, sizeof(line), &pos, "\r\n");
    log_emit(log_write, line, pos);
}

void mc_rptr_log_tx_ok(void (*log_write)(const u8 *buf, u32 len),
                       const Packet *pkt, u32 raw_len, u32 air_ms, u32 is_fwd) {
    if (!log_write || !pkt || g_cli_prefs.logging == 0u) return;
    u8 line[128];
    u32 pos = 0u;
    u8 ptype = (u8)((pkt->header >> MC_PH_TYPE_SHIFT) & MC_PH_TYPE_MASK);
    u8 route = (u8)(pkt->header & MC_PH_ROUTE_MASK);
    mc_buf_puts(line, sizeof(line), &pos, "[LOG] TX OK len=");
    mc_buf_put_u32(line, sizeof(line), &pos, raw_len);
    mc_buf_puts(line, sizeof(line), &pos, " air=");
    mc_buf_put_u32(line, sizeof(line), &pos, air_ms);
    mc_buf_puts(line, sizeof(line), &pos, "ms type=");
    mc_buf_put_u32(line, sizeof(line), &pos, ptype);
    mc_buf_puts(line, sizeof(line), &pos, " route=");
    mc_buf_put_u32(line, sizeof(line), &pos, route);
    mc_buf_puts(line, sizeof(line), &pos, is_fwd ? " fwd=1\r\n" : " fwd=0\r\n");
    log_emit(log_write, line, pos);
}

void mc_rptr_log_tx_fail(void (*log_write)(const u8 *buf, u32 len),
                         const char *reason, u32 detail) {
    if (!log_write || g_cli_prefs.logging == 0u) return;
    u8 line[96];
    u32 pos = 0u;
    mc_buf_puts(line, sizeof(line), &pos, "[LOG] TX FAIL ");
    mc_buf_puts(line, sizeof(line), &pos, reason ? reason : "err");
    if (detail != 0u) {
        mc_buf_puts(line, sizeof(line), &pos, " code=");
        mc_buf_put_u32(line, sizeof(line), &pos, detail);
    }
    mc_buf_puts(line, sizeof(line), &pos, "\r\n");
    log_emit(log_write, line, pos);
}

void mc_rptr_log_tx_skip(void (*log_write)(const u8 *buf, u32 len),
                         const char *reason, u32 wait_ms) {
    if (!log_write || g_cli_prefs.logging == 0u) return;
    u8 line[96];
    u32 pos = 0u;
    mc_buf_puts(line, sizeof(line), &pos, "[LOG] TX SKIP ");
    mc_buf_puts(line, sizeof(line), &pos, reason ? reason : "skip");
    if (wait_ms != 0u) {
        mc_buf_puts(line, sizeof(line), &pos, " wait=");
        mc_buf_put_u32(line, sizeof(line), &pos, wait_ms);
        mc_buf_puts(line, sizeof(line), &pos, "ms");
    }
    mc_buf_puts(line, sizeof(line), &pos, "\r\n");
    log_emit(log_write, line, pos);
}

/* ============================================================================
 * Duty Cycle & Flood Advert Helpers (Issues #4 & #6)
 * ============================================================================ */
u32 mc_rptr_get_af(void) {
    mc_cli_prefs_ensure_init();
    if (g_rptr_af_set != 0u) {
        return (g_rptr_af > 99u) ? 99u : g_rptr_af;
    }
    u32 af = mc_udiv32(g_cli_prefs.af_x1000 + 500u, 1000u);
    return (af > 99u) ? 99u : af;
}

u32 mc_rptr_flood_advert_due(u32 now_ms, u32 last_adv_ms, u8 flood_interval_h) {
    if (flood_interval_h == 0u) return 0u;
    u32 hrs = flood_interval_h;
    if (hrs > 168u) hrs = 168u;
    u32 period_ms = hrs * 3600000u;
    return ((now_ms - last_adv_ms) >= period_ms) ? 1u : 0u;
}

/* ============================================================================
 * TX Queue, Forwarding Delays & CAD Retry (Issues #7, #8, #10)
 * ============================================================================ */
void mc_txq_init(McTxQueue *q) {
    if (!q) return;
    memset(q, 0, sizeof(*q));
    g_rptr_txq_len = 0u;
}

u32 mc_txq_calc_delay_ms(const NodeState *node, const Packet *pkt, u32 route_act, u32 enc_len) {
    if (!node || !pkt) return 0u;
    mc_cli_prefs_ensure_init();
    u32 air_ms = mc_radio_airtime_ms(&node->radio, (enc_len > 0u) ? enc_len : ((u32)pkt->payload_len + 8u));
    if (air_ms == 0u) air_ms = 50u;

    if (route_act == ROUTE_FORWARD_DIRECT || route_act == ROUTE_FORWARD_TRACE) {
        u32 df = (u32)g_cli_prefs.direct_tx_delay_x1000;
        if (df == 0u) return 0u;
        u32 d = mc_udiv32(air_ms * df, 1000u);
        if (d == 0u) d = 1u;
        if (d > MC_TXQ_MAX_DELAY_MS) d = MC_TXQ_MAX_DELAY_MS;
        return d;
    }

    /* Flood forwarding delay: scales with airtime * txdelay and SNR score */
    u32 ff = (u32)g_cli_prefs.tx_delay_x1000;
    if (ff == 0u) return 0u;

    u32 base = mc_udiv32(air_ms * ff, 1000u);
    if (base < 4u) base = 4u;

    /* Higher SNR (closer to sender) waits slightly longer so distant edge
     * repeaters forward first (score 1..5, mapped to 0.5x..1.5x of base). */
    i32 snr_db = (i32)pkt->snr >> 2;
    u32 mult_q4; /* in quarter-steps: 2=0.5x .. 6=1.5x */
    if      (snr_db <= -10) mult_q4 = 2u;
    else if (snr_db <= -4)  mult_q4 = 3u;
    else if (snr_db <=  2)  mult_q4 = 4u;
    else if (snr_db <=  8)  mult_q4 = 5u;
    else                    mult_q4 = 6u;

    u32 delay = (base * mult_q4) >> 2;
    /* Small deterministic per-node/packet jitter (0..base/8) to break ties */
    u32 jspan = (base >> 3);
    if (jspan > 0u) {
        u8 mix = (u8)(node->pub_key[0] ^ pkt->payload[0] ^ pkt->path_len);
        delay += mc_umod32((u32)mix, jspan + 1u);
    }
    if (delay == 0u) delay = 1u;
    if (delay > MC_TXQ_MAX_DELAY_MS) delay = MC_TXQ_MAX_DELAY_MS;
    return delay;
}

static void txq_sync_len(const McTxQueue *q) {
    g_rptr_txq_len = q ? (u32)q->count : 0u;
}

static void txq_drop_item(McTxQueue *q, NodeState *node, McTxItem *it,
                          void (*log_write)(const u8 *buf, u32 len),
                          const char *reason, u32 detail, u32 is_skip) {
    mc_stats_note_err_event();
    if ((it->flags & MC_TXQ_FLAG_FWD) != 0u && node) {
        mc_seen_remove(&node->seen, it->hash8);
    }
    if (is_skip) {
        mc_rptr_log_tx_skip(log_write, reason, detail);
    } else {
        mc_rptr_log_tx_fail(log_write, reason, detail);
    }
    it->active = 0u;
    if (q->count > 0u) q->count--;
    txq_sync_len(q);
}

u32 mc_txq_enqueue(McTxQueue *q, NodeState *node, const Packet *pkt,
                   const u8 *hash8, u32 now_ms, u32 delay_ms, u8 flags,
                   void (*log_write)(const u8 *buf, u32 len)) {
    if (!q || !pkt) return 0u;
    McTxItem *slot = NULL;
    for (u32 i = 0u; i < MC_TXQ_CAP; i++) {
        if (!q->items[i].active) {
            slot = &q->items[i];
            break;
        }
    }
    if (!slot) {
        mc_stats_note_err_event();
        if ((flags & MC_TXQ_FLAG_FWD) != 0u && node && hash8) {
            mc_seen_remove(&node->seen, hash8);
        }
        mc_rptr_log_tx_fail(log_write, "qfull", 0u);
        return 0u;
    }

    slot->pkt = *pkt;
    if (hash8) {
        memcpy(slot->hash8, hash8, MC_MAX_HASH_SIZE);
    } else {
        memset(slot->hash8, 0, MC_MAX_HASH_SIZE);
    }
    slot->send_at_ms = now_ms + delay_ms;

    u32 wait_budget = MC_TXQ_CAD_MIN_WAIT_MS;
    if (node) {
        u32 est_air = mc_radio_airtime_ms(&node->radio, (u32)pkt->payload_len + 8u);
        u32 scaled = est_air << 2;
        if (scaled > wait_budget) wait_budget = scaled;
        if (wait_budget > MC_TXQ_CAD_MAX_WAIT_MS) wait_budget = MC_TXQ_CAD_MAX_WAIT_MS;
    }
    slot->deadline_ms = slot->send_at_ms + wait_budget;
    slot->flags       = flags;
    slot->cad_retries = 0u;
    slot->active      = 1u;
    q->count++;
    txq_sync_len(q);
    return 1u;
}

u32 mc_txq_poll(McTxQueue *q, NodeState *node, u32 now_ms, void *duty_st,
                const McTxOps *ops) {
    if (!q || !node || !ops || !ops->radio_tx || q->count == 0u) return 0u;

    /* Select earliest ready active item */
    McTxItem *best = NULL;
    for (u32 i = 0u; i < MC_TXQ_CAP; i++) {
        McTxItem *it = &q->items[i];
        if (!it->active) continue;
        if ((i32)(now_ms - it->send_at_ms) < 0) continue;
        if (!best || (i32)(it->send_at_ms - best->send_at_ms) < 0) {
            best = it;
        }
    }
    if (!best) return 0u;

    u8 raw[MC_MAX_TRANS_UNIT];
    i32 n = mc_packet_encode(&best->pkt, raw);
    if (n <= 0) {
        txq_drop_item(q, node, best, ops->log_write, "encode", 0u, 0u);
        return 0u;
    }
    u32 len = (u32)n;
    u32 air = mc_radio_airtime_ms(&node->radio, len);

    mc_cli_prefs_ensure_init();
    u32 do_duty = ((best->flags & MC_TXQ_FLAG_CHECK_DUTY) != 0u &&
                   ops->duty_allow != NULL && duty_st != NULL) ? 1u : 0u;
    u32 do_cad  = ((best->flags & MC_TXQ_FLAG_CHECK_CAD) != 0u &&
                   g_cli_prefs.cad_enabled != 0u && ops->radio_cad != NULL) ? 1u : 0u;
    u32 af = do_duty ? mc_rptr_get_af() : 0u;

    /* 1. Pre-check duty cycle without deducting airtime when CAD will run (#27) */
    if (do_duty && do_cad) {
        u32 wait_ms = ops->duty_allow(duty_st, now_ms, 0u, af);
        if (wait_ms != 0u) {
            if ((i32)(now_ms + wait_ms - best->deadline_ms) <= 0) {
                best->send_at_ms = now_ms + wait_ms;
                mc_rptr_log_tx_skip(ops->log_write, "duty", wait_ms);
                return 0u;
            }
            txq_drop_item(q, node, best, ops->log_write, "duty", wait_ms, 1u);
            return 0u;
        }
    }

    /* 2. CAD check gated by g_cli_prefs.cad_enabled (#8) with deferred retry (#10).
     *    Busy CAD returns early before duty deduction so no budget is spent (#27). */
    if (do_cad) {
        if (ops->radio_cad() != 0u) {
            u32 backoff = 40u + ((u32)(best->cad_retries & 7u) * 30u);
            if (best->cad_retries < MC_TXQ_CAD_MAX_RETRIES &&
                (i32)(now_ms + backoff - best->deadline_ms) <= 0) {
                best->cad_retries++;
                best->send_at_ms = now_ms + backoff;
                mc_rptr_log_tx_skip(ops->log_write, "cad_busy", backoff);
                return 0u;
            }
            txq_drop_item(q, node, best, ops->log_write, "cad", 0u, 0u);
            return 0u;
        }
    }

    /* 3. Consume duty-cycle budget using active CLI/prefs af setting (#4, #27) */
    if (do_duty) {
        u32 wait_ms = ops->duty_allow(duty_st, now_ms, air, af);
        if (wait_ms != 0u) {
            if ((i32)(now_ms + wait_ms - best->deadline_ms) <= 0) {
                best->send_at_ms = now_ms + wait_ms;
                mc_rptr_log_tx_skip(ops->log_write, "duty", wait_ms);
                return 0u;
            }
            txq_drop_item(q, node, best, ops->log_write, "duty", wait_ms, 1u);
            return 0u;
        }
    }

    /* 4. Transmit over radio and account TX / FWD only on TX_DONE (#10) */
    if (ops->led_set) ops->led_set(1u);
    u32 rc = ops->radio_tx(raw, len);
    if (ops->radio_set_rx) ops->radio_set_rx();
    if (ops->led_set) ops->led_set(0u);

    if (rc == 0u) {
        u32 is_fwd = ((best->flags & MC_TXQ_FLAG_FWD) != 0u) ? 1u : 0u;
        node->tx_count++;
        if (is_fwd) {
            mc_stats_note_fwd_done(node);
        }
        mc_stats_note_tx_packet(&best->pkt, air);
        mc_rptr_log_tx_ok(ops->log_write, &best->pkt, len, air, is_fwd);
        best->active = 0u;
        if (q->count > 0u) q->count--;
        txq_sync_len(q);
        return 1u;
    }

    txq_drop_item(q, node, best, ops->log_write, "radio", rc, 0u);
    return 0u;
}

/* ============================================================================
 * Companion TX Executor (Issues #19 & #20)
 * Enforces duty-cycle allow check and CAD before invoking radio_tx, and
 * increments node->tx_count + TX radio stats strictly when radio_tx returns 0.
 * Returns: 0 = TX OK, 1 = deferred (duty/CAD), 2 = encode/radio error.
 * ============================================================================ */
u32 mc_comp_tx_exec(NodeState *node, const Packet *pkt, u32 now_ms, void *duty_st,
                    u32 af, const McTxOps *ops, u32 *out_wait_ms) {
    if (out_wait_ms) *out_wait_ms = 0u;
    if (!node || !pkt || !ops || !ops->radio_tx) return 2u;

    u8 raw[MC_MAX_TRANS_UNIT];
    i32 n = mc_packet_encode(pkt, raw);
    if (n <= 0) {
        mc_stats_note_err_event();
        return 2u;
    }
    u32 len = (u32)n;
    u32 air = mc_radio_airtime_ms(&node->radio, len);

    mc_cli_prefs_ensure_init();
    u32 do_duty = (ops->duty_allow != NULL && duty_st != NULL) ? 1u : 0u;
    u32 do_cad  = (ops->radio_cad != NULL && g_cli_prefs.cad_enabled != 0u) ? 1u : 0u;

    /* 1. Pre-check duty cycle without consuming airtime when CAD will run (#27) */
    if (do_duty && do_cad) {
        u32 wait_ms = ops->duty_allow(duty_st, now_ms, 0u, af);
        if (wait_ms != 0u) {
            if (out_wait_ms) *out_wait_ms = wait_ms;
            return 1u;
        }
    }

    /* 2. CAD check — busy defers without deducting airtime budget (#27) */
    if (do_cad) {
        if (ops->radio_cad() != 0u) {
            if (out_wait_ms) *out_wait_ms = 40u;
            return 1u;
        }
    }

    /* 3. Consume airtime budget only once ready to transmit (#27) */
    if (do_duty) {
        u32 wait_ms = ops->duty_allow(duty_st, now_ms, air, af);
        if (wait_ms != 0u) {
            if (out_wait_ms) *out_wait_ms = wait_ms;
            return 1u;
        }
    }

    if (ops->led_set) ops->led_set(1u);
    u32 rc = ops->radio_tx(raw, len);
    if (ops->radio_set_rx) ops->radio_set_rx();
    if (ops->led_set) ops->led_set(0u);

    if (rc == 0u) {
        node->tx_count++;
        mc_stats_note_tx_packet(pkt, air);
        return 0u;
    }

    mc_stats_note_err_event();
    return 2u;
}

/* ============================================================================
 * Companion TX FIFO Queue (Issues #26 & #29)
 * Preserves deferred packets while accepting new commands, and feeds active
 * CLI dutycycle/af setting (mc_rptr_get_af()) into mc_comp_tx_exec().
 * ============================================================================ */
void mc_comp_txq_init(McCompTxQueue *q) {
    if (!q) return;
    memset(q, 0, sizeof(*q));
}

u32 mc_comp_txq_push(McCompTxQueue *q, const Packet *pkt) {
    if (!q || !pkt) return 0u;
    if (q->count >= MC_COMP_TXQ_CAP) {
        mc_stats_note_err_event();
        return 0u;
    }
    q->items[q->tail] = *pkt;
    q->tail = (u8)((q->tail + 1u) & (MC_COMP_TXQ_CAP - 1u));
    q->count++;
    return 1u;
}

u32 mc_comp_txq_capture_pending(McCompTxQueue *q, NodeState *node, const Packet *staged_pkt) {
    if (!q || !node || !staged_pkt) return 0u;
    if ((node->flags & NODE_FLAG_TX_PENDING) == 0u) return 0u;
    node->flags = (u16)(node->flags & (u16)~NODE_FLAG_TX_PENDING);
    return mc_comp_txq_push(q, staged_pkt);
}

u32 mc_comp_txq_poll(McCompTxQueue *q, NodeState *node, u32 now_ms, void *duty_st,
                     const McTxOps *ops, const Packet *staged_pkt) {
    if (!q || !node) return 0u;
    if (staged_pkt) {
        (void)mc_comp_txq_capture_pending(q, node, staged_pkt);
    }
    if (!ops || !ops->radio_tx || q->count == 0u) return 0u;
    if (q->retry_at_ms != 0u && (i32)(now_ms - q->retry_at_ms) < 0) {
        return 0u;
    }

    u32 wait_ms = 0u;
    u32 af = mc_rptr_get_af();
    u32 st = mc_comp_tx_exec(node, &q->items[q->head], now_ms, duty_st, af, ops, &wait_ms);
    if (st == 1u && q->retries < 25u) {
        q->retries++;
        q->retry_at_ms = now_ms + (wait_ms ? wait_ms : 40u);
        return 0u;
    }
    if (st == 1u) {
        mc_stats_note_err_event();
    }
    q->head = (u8)((q->head + 1u) & (MC_COMP_TXQ_CAP - 1u));
    q->count--;
    q->retries = 0u;
    q->retry_at_ms = 0u;
    return (st == 0u) ? 1u : 0u;
}
