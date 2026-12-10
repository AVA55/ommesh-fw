/* Local companion notifications. No heap, blocking delays or per-message flash writes. */
#include "mc_alerts.h"
#include "mc_comp.h"
#ifdef MC_ALERT_FEATURE

/* Config: LED, tone (off/single/bridge), pattern, local start/end minutes LE.
 * Both times 0xffff disables quiet hours. One, two or three 100ms pulses.
 * Opt-in: until configured, receiving an ordinary DM does nothing. */
u8 mc_alert_config[MC_ALERT_CFG_LEN] = {0, 0, 0, 255, 255, 255, 255};
static u8 native_store, committed, pending, tx_led, alert_led;
#ifdef MC_ALERT_TINY
u16 mc_alert_repeat_minutes = 15u;
static u8 repeat_saved, repeat_armed, repeat_playing;
static u32 repeat_at;
#endif
static struct {
    u32 start;
#ifdef MC_ALERT_TINY
    u32 tiny_at; /* independent timestamp when external LED is still playing */
#if !MC_ALERT_HW_SEQ
    u8 tiny_phase;
#endif
#endif
    u8 led, tone, count, last_edge;
} seq;

static int valid(const u8 *p) {
    u16 from = mc_rd_le16(p + 3), to = mc_rd_le16(p + 5);
    if (p[0] > MC_ALERT_MAX_LAYOUT || p[1] > 2u || p[2] > 2u) return 0;
    if (p[1] && !(MC_ALERT_OUTPUTS & (1u << p[1]))) return 0;
    return (from == 0xffffu && to == 0xffffu) || (from < 1440u && to < 1440u && from != to);
}

void mc_alert_store_native(u8 yes) {
    native_store = yes; committed = pending = 0u;
#ifdef MC_ALERT_TINY
    repeat_saved = repeat_armed = 0u;
    mc_alert_repeat_minutes = 15u;
#endif
}
u32 mc_alert_store_take_pending(void) { u8 v = pending; pending = 0u; return v; }
u32 mc_alert_store_enabled(void) { return native_store; }
void mc_alert_store_committed(void) {
    committed = native_store; pending = 0u;
#ifdef MC_ALERT_TINY
    repeat_saved = native_store;
#endif
}
#ifdef MC_ALERT_EXT_LED
static void load_layout(const char *hex, u8 layout) {
#else
void mc_alert_store_load(const char *hex) {
#endif
    if (!native_store) return;
    u8 p[MC_ALERT_CFG_LEN];
    for (u32 i = 0u; i < MC_ALERT_CFG_LEN; ++i) {
        i32 h = mc_hex_nibble((u8)*hex++);
        if (h < 0) return;
        i32 l = mc_hex_nibble((u8)*hex++);
        if (l < 0) return;
        p[i] = (u8)((h << 4) | l);
    }
#ifdef MC_ALERT_EXT_LED
    if (p[0] > layout) return; /* Never interpret an out-of-range v1 row as external. */
#endif
    if (*hex == 0 && valid(p)) {
        memcpy(mc_alert_config, p, sizeof(p));
        committed = native_store;
    }
}

#ifdef MC_ALERT_EXT_LED
void mc_alert_store_load(const char *hex) { load_layout(hex, 1u); }
void mc_alert_store_load_v2(const char *hex) { load_layout(hex, 2u); }
static u8 ext_led;
#endif

void mc_alert_set_tx_led(u32 on) {
    tx_led = (u8)(on != 0u);
    mc_alert_board_led(tx_led | alert_led);
}
static void alert_light(u8 on) {
#ifdef MC_ALERT_EXT_LED
    if (seq.led == 2u) {
        if (on && !mc_alert_board_light_allowed()) on = 0u;
        if (ext_led != on) { ext_led = on; mc_alert_board_ext_led(on); }
        return; /* Do not write the ordinary board/TX LED for an external signal. */
    }
#endif
    if (alert_led != on) {
        alert_led = on;
        mc_alert_board_led(tx_led | on);
    }
}

void mc_alert_silence(void) {
#ifdef MC_ALERT_TINY
    repeat_playing = 0u;
#endif
    if (seq.count) {
        if (seq.tone) mc_alert_board_tone(0u, 0u);
        alert_light(0u);
        seq.count = 0u;
    }
}

#ifdef MC_ALERT_TINY

#if !MC_ALERT_HW_SEQ
/* Software-sequenced Tiny motif (55 ms @ 3000 Hz, 45 ms gap, 75 ms @ 3367 Hz)
 * for ESP32-S3 and ESP32-C6 LEDC hardware PWM. */
static void sw_tiny_tick(u32 now) {
    if (!seq.tone || seq.count != 1u) return;
    u32 ran = now - seq.tiny_at;
    u8 phase = (ran < 55u) ? 0u : (ran < 100u) ? 1u : (ran < 175u) ? 2u : 3u;
    if (phase == seq.tiny_phase) return;
    seq.tiny_phase = phase;
    if (phase == 0u)      mc_alert_board_freq(seq.tone, 3000u);
    else if (phase == 2u) mc_alert_board_freq(seq.tone, 3367u);
    else                  mc_alert_board_tone(0u, 0u);
}

static u32 sw_tiny_wait(u32 now) {
    if (!seq.tone || seq.count != 1u) return 0u;
    u32 ran = now - seq.tiny_at;
    if (ran < 55u)  return 55u - ran;
    if (ran < 100u) return 100u - ran;
    if (ran < 175u) return 175u - ran;
    return 0u;
}
#endif

#ifdef MC_ALERT_EXT_LED
static u32 ext_tiny_left(u32 now) {
    u32 ran = now - seq.tiny_at;
    return seq.tone && seq.count == 1u && ran < 175u ? 175u - ran : 0u;
}
#if MC_ALERT_HW_SEQ
/* PWM2 sets the three fixed 500ms slots. Wait only for cleanup, never
 * for the physical LED edges. The 2s bound is for a failed peripheral. */
#define EXT_DONE_MS 1502u
#define EXT_FAILSAFE_MS 2000u
static void ext_tick(u32 elapsed) {
    u32 tone_end = seq.tone && seq.count > 1u ? (2u * seq.count - 1u) * 100u : 0u;
    if (ext_led && (elapsed >= EXT_FAILSAFE_MS || mc_alert_board_ext_stopped())) alert_light(0u);
    if (!ext_led && !ext_tiny_left(seq.start + elapsed) && elapsed >= tone_end) {
        mc_alert_silence();
        return;
    }
    if (!seq.tone || seq.count == 1u) return; /* Tiny also runs independently of CPU. */
    u8 edge = elapsed >= tone_end ? 255u : (u8)mc_udiv32(elapsed, 100u);
    if (edge == seq.last_edge) return;
    seq.last_edge = edge;
    u8 tone = edge == 255u || (edge & 1u) ? 0u : seq.tone;
    mc_alert_board_tone(tone, tone ? 100u - mc_umod32(elapsed, 100u) : 0u);
}

static u32 ext_wait(u32 elapsed) {
    u32 led = 0u;
    if (ext_led) {
        if (mc_alert_board_ext_stopped() || elapsed >= EXT_FAILSAFE_MS) return 1u;
        led = elapsed < EXT_DONE_MS ? EXT_DONE_MS - elapsed : 10u;
        if (led > EXT_FAILSAFE_MS - elapsed) led = EXT_FAILSAFE_MS - elapsed;
    }
    if (!seq.tone) return led ? led : 1u;
    u32 wait = 0u;
    if (seq.count == 1u) {
        wait = ext_tiny_left(seq.start + elapsed);
    } else {
        u32 limit = (2u * seq.count - 1u) * 100u;
        u8 edge = elapsed >= limit ? 255u : (u8)mc_udiv32(elapsed, 100u);
        if (edge != seq.last_edge) return 1u;
        if (edge != 255u) wait = 100u - mc_umod32(elapsed, 100u);
    }
    if (!led) return wait ? wait : 1u;
    return !wait || led < wait ? led : wait;
}
#else /* !MC_ALERT_HW_SEQ: software-timed 500/500/500 ms external LED + LEDC tone */
static void ext_tick(u32 elapsed) {
    u32 now = seq.start + elapsed;
    u32 tone_end = seq.tone && seq.count > 1u ? (2u * seq.count - 1u) * 100u : 0u;
    u8 led_on = (u8)((elapsed < 500u) || (elapsed >= 1000u && elapsed < 1500u));
    alert_light(led_on);
    if (seq.tone && seq.count == 1u) sw_tiny_tick(now);
    if (elapsed >= 1500u && !ext_tiny_left(now) && elapsed >= tone_end) {
        mc_alert_silence();
        return;
    }
    if (!seq.tone || seq.count == 1u) return;
    u8 edge = elapsed >= tone_end ? 255u : (u8)mc_udiv32(elapsed, 100u);
    if (edge == seq.last_edge) return;
    seq.last_edge = edge;
    u8 tone = edge == 255u || (edge & 1u) ? 0u : seq.tone;
    mc_alert_board_tone(tone, tone ? 100u - mc_umod32(elapsed, 100u) : 0u);
}

static u32 ext_wait(u32 elapsed) {
    u32 led = (elapsed < 500u) ? (500u - elapsed)
            : (elapsed < 1000u) ? (1000u - elapsed)
            : (elapsed < 1500u) ? (1500u - elapsed) : 0u;
    if (!seq.tone) return led ? led : 1u;
    u32 wait = 0u;
    if (seq.count == 1u) {
        wait = sw_tiny_wait(seq.start + elapsed);
    } else {
        u32 limit = (2u * seq.count - 1u) * 100u;
        u8 edge = elapsed >= limit ? 255u : (u8)mc_udiv32(elapsed, 100u);
        if (edge != seq.last_edge) return 1u;
        if (edge != 255u) wait = 100u - mc_umod32(elapsed, 100u);
    }
    if (!led) return wait ? wait : 1u;
    return !wait || led < wait ? led : wait;
}
#endif
#endif /* MC_ALERT_EXT_LED */

#endif

void mc_alert_tick(u32 now) {
    if (!seq.count) return;
#ifdef MC_ALERT_EXT_LED
    if (ext_led && !mc_alert_board_light_allowed()) alert_light(0u);
#endif
    u32 elapsed = now - seq.start; /* unsigned: milliseconds wrap */
#ifdef MC_ALERT_TINY
#ifdef MC_ALERT_EXT_LED
    if (seq.led == 2u) { ext_tick(elapsed); return; }
#endif
    if (seq.count == 1u && seq.tone) {
#if !MC_ALERT_HW_SEQ
        sw_tiny_tick(now);
#endif
        if (elapsed >= 175u) { mc_alert_silence(); return; }
        alert_light((u8)(seq.led && elapsed < 100u));
        return;
    }
#endif
    if (elapsed >= (2u * seq.count - 1u) * 100u) { mc_alert_silence(); return; }
    u8 edge = (u8)mc_udiv32(elapsed, 100u);
    if (edge == seq.last_edge) return;
    seq.last_edge = edge;
    u8 on = (u8)((edge & 1u) == 0u);
    alert_light((u8)(seq.led && on));
    if (seq.tone) mc_alert_board_tone(on ? seq.tone : 0u, 100u - mc_umod32(elapsed, 100u));
}

u32 mc_alert_wait(u32 now) {
    if (!seq.count) return 0u;
    u32 elapsed = now - seq.start;
#ifdef MC_ALERT_TINY
#ifdef MC_ALERT_EXT_LED
    if (seq.led == 2u) return ext_wait(elapsed);
#endif
    if (seq.count == 1u && seq.tone) {
        if (elapsed >= 175u) return 1u;
#if !MC_ALERT_HW_SEQ
        u32 tw = sw_tiny_wait(now);
        u32 lw = (seq.led && elapsed < 100u) ? (100u - elapsed) : (175u - elapsed);
        return (tw && tw < lw) ? tw : lw;
#else
        return seq.led && elapsed < 100u ? 100u - elapsed : 175u - elapsed;
#endif
    }
#endif
    if (elapsed >= (2u * seq.count - 1u) * 100u || mc_udiv32(elapsed, 100u) != seq.last_edge) return 1u;
    return 100u - mc_umod32(elapsed, 100u);
}

#ifdef MC_ALERT_TINY
/* The existing ARM post-RX ACK hold is 200ms, longer than the entire motif.
 * Keep that original deadline and only split the pre-existing wait at alert
 * boundaries. No new stall or wake is added to the normal RX/idle path. */
void mc_alert_rx_dwell(u32 budget_ms, void (*delay_ms)(u32)) {
    if (!seq.count || (seq.led != 2u && (seq.count != 1u || !seq.tone))) {
        delay_ms(budget_ms); return;
    }
    u32 now = mc_alert_board_now(), end = now + budget_ms;
    for (;;) {
        mc_alert_tick(now);
        u32 remain = end - now;
        if ((i32)remain <= 0) return;
        u32 step = mc_alert_wait(now);
        if (!step || step >= remain) {
            delay_ms(remain);
            mc_alert_tick(mc_alert_board_now());
            return;
        }
        delay_ms(step);
        u32 next = mc_alert_board_now();
        /* Preserve the HAL's own bounded behavior with a failed/stalled RTC. */
        if (next == now) { mc_alert_silence(); delay_ms(remain - step); return; }
        now = next;
    }
}
#endif

static void start(u32 now, const u8 *p, u8 allow_tone) {
    mc_alert_silence();
    if (!p[0] && (!allow_tone || !p[1])) return;
#ifdef MC_ALERT_TINY
    /* Decryption, routing or a previous USB call can predate the loop snapshot.
     * Timestamp the actual onset instead of losing later notes to that work. */
    if (p[0] == 2u || (allow_tone && p[1] && p[2] == 0u)) now = mc_alert_board_now();
#endif
    seq.start = now; seq.led = p[0]; seq.tone = allow_tone ? p[1] : 0u;
    seq.count = (u8)(1u + p[2]); seq.last_edge = 255u;
#ifdef MC_ALERT_TINY
    seq.tiny_at = now;
#if !MC_ALERT_HW_SEQ
    seq.tiny_phase = 255u;
#else
    if (seq.tone && seq.count == 1u) mc_alert_board_tiny_start(seq.tone);
#endif
#ifdef MC_ALERT_EXT_LED
    if (seq.led == 2u) alert_light(1u);
#endif
#endif
    mc_alert_tick(now);
}

static u8 sound_allowed(const NodeState *node, const u8 *p) {
    u8 sound = 1u;
    u32 from = mc_rd_le16(p + 3), to = mc_rd_le16(p + 5);
    if (p[1] && from != 0xffffu) {
        sound = 0u;
        u32 (*clock_state)(void) = (u32 (*)(void))mc_weak_ptr((void *)mc_timesync_get_clock_state);
        u32 state = clock_state ? clock_state() : TIME_CLOCK_UNKNOWN;
        if (state == TIME_CLOCK_APPROX || state == TIME_CLOCK_TRUSTED) {
            /* Reduce UTC first so signed offset works at either end of u32 time. */
            i32 local = (i32)mc_umod32(node->rtc_sec, 86400u) + ((i32)node->tz_quarter_hrs * 900);
            if (local < 0) local += 86400;
            if (local >= 86400) local -= 86400;
            u32 m = mc_udiv32((u32)local, 60u);
            sound = (u8)!(from < to ? (m >= from && m < to) : (m >= from || m < to));
        }
    }
    return sound;
}

static void alert_message(const NodeState *node, u8 sound) {
    const u8 *p = mc_alert_config;
    if (!p[0] && !p[1]) return;
    sound = (u8)(sound && sound_allowed(node, p));
#ifdef MC_ALERT_TINY
    /* A real arriving message has priority over the sound-only reminder. */
    if (repeat_playing) mc_alert_silence();
#endif
    if (seq.count) {
#ifdef MC_ALERT_EXT_LED
        /* A long double flash must not create a new 1.5-second mute.
         * Coalesce only while a Tiny motif is already playing. Do not
         * restart the external LED sequence or alter either 500 ms pulse. */
        if (seq.led == 2u && seq.count == 1u && p[1] && p[2] == 0u && sound) {
            u32 now = mc_alert_board_now();
            if (!ext_tiny_left(now)) {
                seq.tiny_at = now;
                seq.tone = p[1];
#if MC_ALERT_HW_SEQ
                mc_alert_board_tiny_start(seq.tone);
#else
                seq.tiny_phase = 255u;
                sw_tiny_tick(now);
#endif
            }
        }
#endif
        return;
    }
    start(node->uptime_ms, p, sound);
}

void mc_alert_dm(const NodeState *node) { alert_message(node, 1u); }

#ifdef MC_ALERT_TINY
static u8 focus_key[32], focus_active;
static u32 focus_deadline;
void mc_alert_clear_focus(void) { focus_active = 0u; }
u32 mc_alert_focus_command(const NodeState *node, const u8 *in, u32 len, u8 *out, u32 cap) {
    if (cap < 3u) return 0u;
    if ((len != 3u && len != 35u) || in[2] != 1u) {
        out[0] = RESP_CODE_ERR; out[1] = 6u; return 2u;
    }
    focus_active = (len == 35u);
    if (focus_active) {
        memcpy(focus_key, in + 3u, sizeof(focus_key));
        focus_deadline = node->uptime_ms + 12000u;
    }
    out[0] = MCRS_OPCODE; out[1] = MCRS_SUB_ALERT_FOCUS; out[2] = 1u;
    return 3u;
}

u32 mc_alert_for_peer(const NodeState *node, const u8 *key) {
    if (focus_active && (i32)(node->uptime_ms - focus_deadline) >= 0) mc_alert_clear_focus();
    u8 sound = (u8)!(focus_active && !memcmp(focus_key, key, sizeof(focus_key)));
    alert_message(node, sound);
    return sound;
}

static u32 mention_boundary(u8 c) {
    return c == ' ' || c == '\n' || c == '\r' || c == '\t' || c == ':' ||
           c == ',' || c == '!' || c == '?' || c == '(' || c == ')' || c == ';';
}

/* Bounded UTF-8 needed only to separate the protocol's one-emoji
 * reaction forms from actual addressed text. Unknown clusters are not muted. */
static u32 reaction_cp(const u8 *p, u32 len, u32 *used) {
    u32 a = p[0], k = 1u, min = 0u;
    if (a >= 0x80u) {
        if (a >= 0xc2u && a <= 0xdfu) { k = 2u; a &= 0x1fu; min = 0x80u; }
        else if (a >= 0xe0u && a <= 0xefu) { k = 3u; a &= 0x0fu; min = 0x800u; }
        else if (a >= 0xf0u && a <= 0xf4u) { k = 4u; a &= 0x07u; min = 0x10000u; }
        else return 0u;
        if (k > len) return 0u;
        for (u32 j = 1u; j < k; ++j) {
            if ((p[j] & 0xc0u) != 0x80u) return 0u;
            a = (a << 6) | (p[j] & 0x3fu);
        }
        if (a < min || a > 0x10ffffu || (a >= 0xd800u && a <= 0xdfffu)) return 0u;
    }
    *used = k;
    return a;
}

static u32 reaction_pictographic(u32 c) {
    return (c >= 0x1f300u && c <= 0x1faffu) || (c >= 0x2600u && c <= 0x27bfu);
}

static u32 reaction_emoji(const u8 *p, u32 len) {
    u32 k, first = reaction_cp(p, len, &k);
    if (!first) return 0u;
    u32 pos = k, count = 1u, emoji = first >= 0x2000u, pictographic = reaction_pictographic(first);
    u32 regional = first >= 0x1f1e6u && first <= 0x1f1ffu;
    while (pos < len && count < 32u) {
        u32 c = reaction_cp(p + pos, len - pos, &k);
        if (!c) return 0u;
        pos += k;
        ++count;
        if (c == 0xfe0fu || c == 0x20e3u) { emoji = 1u; continue; }
        if (c == 0xfe0eu || (c >= 0x0300u && c <= 0x036fu) ||
            (c >= 0x1f3fbu && c <= 0x1f3ffu) || (c >= 0xe0020u && c <= 0xe007fu)) continue;
        if (regional && count == 2u && c >= 0x1f1e6u && c <= 0x1f1ffu) continue;
        if (c != 0x200du || !pictographic || pos == len || count == 32u) return 0u;
        c = reaction_cp(p + pos, len - pos, &k);
        if (!reaction_pictographic(c)) return 0u;
        pos += k;
        ++count;
    }
    return emoji && pos == len;
}

/* MeshCore One uses either @[Name]emoji or emoji@[Name], followed by a
 * single LF and exactly eight Crockford characters. Match the exact addressed
 * tag already found by the group parser; do not mute a prose message ending in a hash. */
static u32 addressed_text_reaction(const u8 *p, u32 len, u32 at, u32 name_len) {
    u32 tag_end = at + name_len + 3u;
    if (len <= tag_end || len < 10u || p[len - 9u] != '\n') return 0u;
    u32 line_end = len - 9u;
    if (tag_end > line_end) return 0u;
    for (u32 i = at + 2u; i + 1u < tag_end; ++i) if (p[i] == ']') return 0u;
    for (u32 i = line_end + 1u; i < len; ++i) {
        u32 c = p[i];
        if (c >= 'a' && c <= 'z') c -= 'a' - 'A';
        if (!((c >= '0' && c <= '9') || (c >= 'A' && c <= 'Z' && c != 'U'))) return 0u;
    }
    if (!at && tag_end < line_end) return reaction_emoji(p + tag_end, line_end - tag_end);
    if (at && tag_end == line_end) return reaction_emoji(p, at);
    return 0u;
}

/* Scan only admitted text, without the standard channel sender prefix.
 * Accept Ommesh's @[name] and a bounded plain @name used by bots. */
u32 mc_alert_group(const NodeState *node, const u8 *body, u32 len, u32 channel) {
    u32 start = 0u, end = 0u;
    while (end < sizeof(node->node_name) && node->node_name[end]) ++end;
    while (end > start && node->node_name[end-1u] == ' ') --end;
    while (start < end && node->node_name[start] == ' ') ++start;
    u32 n = end - start;
    if (!n || len < n + 1u) return 0u;
    u32 sender_prefix = 0u;
    if (channel) {
        for (u32 j = 0; j < len && j <= 40u && j + 1u < len; ++j) {
            if (body[j] != ':' || body[j + 1u] != ' ') continue;
            if (j) { body += j + 2u; len -= j + 2u; sender_prefix = 1u; }
            break;
        }
    }
    for (u32 i = 0; i + n + 1u <= len; ++i) {
        if (body[i] != '@') continue;
        u32 next = i + n + 1u;
        u32 bracketed = next + 1u < len && body[i + 1u] == '[' && body[next + 1u] == ']' &&
                        !memcmp(body + i + 2u, node->node_name + start, n);
        u32 bare = (!i || mention_boundary(body[i - 1u])) &&
                   (next == len || mention_boundary(body[next]) ||
                    (body[next] == '.' && (next + 1u == len || mention_boundary(body[next + 1u])))) &&
                   !memcmp(body + i + 1u, node->node_name + start, n);
        if (bracketed || bare) {
            if (bracketed && sender_prefix && addressed_text_reaction(body, len, i, n)) return 0u;
            alert_message(node, 1u);
            return 1u;
        }
    }
    return 0u;
}

void mc_alert_load_repeat(const char *hex) {
    if (!native_store) return;
    u8 b[2];
    for (u32 i = 0u; i < 2u; ++i) {
        i32 h = mc_hex_nibble((u8)*hex++);
        if (h < 0) return;
        i32 l = mc_hex_nibble((u8)*hex++);
        if (l < 0) return;
        b[i] = (u8)((h << 4) | l);
    }
    u16 v = mc_rd_le16(b);
    if (!*hex && v <= MC_ALERT_REPEAT_MAX_MINUTES) {
        mc_alert_repeat_minutes = v;
        repeat_saved = 1u;
    }
}

void mc_alert_repeat_tick(const NodeState *node, u32 connected) {
    if (connected || !mc_alert_repeat_minutes || !mc_alert_config[1] || !mc_alert_queue_waiting()) {
        if (repeat_playing) mc_alert_silence();
        repeat_armed = 0u;
        return;
    }
    u32 delay = 60000u * mc_alert_repeat_minutes;
    if (!repeat_armed) { repeat_at = node->uptime_ms + delay; repeat_armed = 1u; return; }
    if ((i32)(node->uptime_ms - repeat_at) < 0) return;
    /* Quiet hours defer checks without generating a backlog of missed tones. */
    if (!sound_allowed(node, mc_alert_config) || seq.count) {
        repeat_at = node->uptime_ms + 1000u;
        return;
    }
    u8 p[MC_ALERT_CFG_LEN];
    memcpy(p, mc_alert_config, sizeof(p));
    p[0] = 0u;
    start(node->uptime_ms, p, 1u);
    repeat_playing = 1u;
    repeat_at = node->uptime_ms + delay;
}

u32 mc_alert_repeat_command(const u8 *in, u32 len, u8 *out, u32 cap) {
    if (cap < 2u) return 0u;
    if (len < 4u || in[2] != 1u || in[3] > 1u ||
        len != (in[3] ? 6u : 4u)) goto malformed;
    if (cap < 7u) return 0u;
    if (in[3]) {
        u16 v = mc_rd_le16(in + 4u);
        if (v > MC_ALERT_REPEAT_MAX_MINUTES) goto malformed;
        if (v != mc_alert_repeat_minutes) {
            mc_alert_repeat_minutes = v;
            repeat_saved = 0u;
            repeat_armed = 0u;
            if (repeat_playing) mc_alert_silence();
        }
        if (!repeat_saved && native_store) pending = 1u;
    }
    out[0] = MCRS_OPCODE; out[1] = MCRS_SUB_ALERT_REMINDER; out[2] = 1u; out[3] = in[3];
    mc_wr_le16(out + 4u, mc_alert_repeat_minutes);
    out[6] = repeat_saved && native_store;
    return 7u;
malformed:
    out[0] = RESP_CODE_ERR; out[1] = 6u; return 2u;
}
#endif

u32 mc_alert_command(NodeState *node, const u8 *in, u32 len, u8 *out, u32 cap) {
    /* Called only on an identified supported companion. Validate before any effect. */
    if (cap < 2u) return 0u;
    if (len < 4u || in[2] == 0u || in[2] > MC_ALERT_MAX_LAYOUT || in[3] > 3u || cap < 13u ||
        len != ((in[3] == 1u || in[3] == 2u) ? 11u : 4u) ||
        (len == 11u && (
#ifdef MC_ALERT_EXT_LED
            in[4] > in[2] ||
#endif
            !valid(in + 4)))) {
        out[0] = RESP_CODE_ERR; out[1] = 6u; return 2u;
    }
    u8 op = in[3];
    if (op == 1u) {
        const u8 *next = in + 4;
#ifdef MC_ALERT_EXT_LED
        /* A v1 editor sees external as off. Saving that projection must not
         * disable it as a side effect of changing tone or quiet hours. */
        u8 adjusted[MC_ALERT_CFG_LEN];
        if (in[2] == 1u && mc_alert_config[0] == 2u && next[0] == 0u) {
            memcpy(adjusted, next, sizeof(adjusted)); adjusted[0] = 2u; next = adjusted;
        }
#endif
        if (memcmp(mc_alert_config, next, MC_ALERT_CFG_LEN)) {
            mc_alert_silence(); memcpy(mc_alert_config, next, MC_ALERT_CFG_LEN);
            committed = 0u;
        }
        if (!committed) pending = 1u;
    } else if (op == 2u) {
        /* Explicit local preview; quiet hours suppress only unsolicited sounds. */
        start(node->uptime_ms, in + 4, 1u);
    } else if (op == 3u) mc_alert_silence();
    out[0] = MCRS_OPCODE; out[1] = MCRS_SUB_ALERTS; out[2] = 1u; out[3] = op;
    out[4] = MC_ALERT_OUTPUTS; out[5] = committed;
    memcpy(out + 6, mc_alert_config, MC_ALERT_CFG_LEN);
#ifdef MC_ALERT_EXT_LED
    if (in[2] == 2u) { out[2] = 2u; out[4] |= 8u; }
    else if (out[6] == 2u) out[6] = 0u;
#endif
    return 13u;
}
#endif
