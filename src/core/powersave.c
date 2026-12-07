/* ============================================================================
 * MeshCore Core — Power Saving State, Accounting & CLI
 * Matches meshcore-rs `powersaving` / `powersaving on|off|stats` contract.
 * ============================================================================ */
#include "mc_core.h"

extern u8 g_comp_gps_dirty __attribute__((weak));

PowerSaveState g_ps_state = {
    .supported = 1u,
};

u8 g_ui_sleep_pct;

void mc_powersave_init(u32 now_ms) {
    memset(&g_ps_state, 0, sizeof(g_ps_state));
    g_ps_state.started_ms     = now_ms;
    g_ps_state.awake_until_ms = now_ms + 2000u;
    g_ps_state.supported      = 1u;
    g_ps_state.flags          = 1u;
    g_ui_sleep_pct            = 0u;
}

void mc_powersave_note_activity(u32 now_ms, u32 grace_ms) {
    u32 deadline = now_ms + grace_ms;
    if ((i32)(deadline - g_ps_state.awake_until_ms) > 0) {
        g_ps_state.awake_until_ms = deadline;
    }
}

void mc_powersave_record(u32 slept_ms, u32 now_ms) {
    g_ps_state.flags |= 1u;

    u32 lo = g_ps_state.sleep_ms_lo + slept_ms;
    u32 hi = g_ps_state.sleep_ms_hi + ((lo < slept_ms) ? 1u : 0u);
    g_ps_state.sleep_ms_lo = lo;
    g_ps_state.sleep_ms_hi = hi;
    g_ps_state.wake_count++;

    u32 elapsed_ms = now_ms - g_ps_state.started_ms;
    if (elapsed_ms == 0u) {
        elapsed_ms = 1u;
    }

    u32 pct;
    if (hi == 0u && lo < 40000000u) {
        pct = mc_udiv32(lo * 100u, elapsed_ms);
    } else {
        u32 sleep_s = hi * 4294967u + mc_udiv32(lo, 1000u);
        u32 elapsed_s = mc_udiv32(elapsed_ms, 1000u);
        if (elapsed_s == 0u) {
            elapsed_s = 1u;
        }
        if (sleep_s > 42949672u) {
            pct = 100u;
        } else {
            pct = mc_udiv32(sleep_s * 100u, elapsed_s);
        }
    }

    if (pct > 100u) {
        pct = 100u;
    }
    g_ps_state.sleep_pct = (u8)pct;
    g_ui_sleep_pct       = (u8)pct;
}

u32 mc_powersave_format_stats(u32 now_ms, u8 *out, u32 cap) {
    if (!out || cap == 0u) {
        return 0u;
    }
    u32 pos = 0u;
    if (g_ps_state.wake_count == 0u) {
        mc_buf_puts(out, cap, &pos, "> no sleep yet");
        return pos;
    }
    mc_buf_puts(out, cap, &pos, "> asleep ");
    mc_buf_put_u32(out, cap, &pos, g_ps_state.sleep_pct);
    mc_buf_puts(out, cap, &pos, "% of ");
    mc_buf_put_u32(out, cap, &pos, mc_udiv32(now_ms - g_ps_state.started_ms, 60000u));
    mc_buf_puts(out, cap, &pos, " min (");
    mc_buf_put_u32(out, cap, &pos, g_ps_state.wake_count);
    mc_buf_puts(out, cap, &pos, " sleeps)");
    return pos;
}

u32 mc_powersave_cli(NodeState *node, const u8 *cmd, u32 cmd_len, u8 *resp, u32 cap) {
    if (!node || !resp) {
        return 0u;
    }

    while (cmd_len > 0u && cmd[0] == ' ') {
        cmd++;
        cmd_len--;
    }
    while (cmd_len > 0u) {
        u8 c = cmd[cmd_len - 1u];
        if (c == '\r' || c == '\n' || c == ' ') {
            cmd_len--;
        } else {
            break;
        }
    }
    if (cmd_len == 0u) {
        return 0u;
    }

    const char *reply = NULL;
    if (mc_str_eq(cmd, cmd_len, "powersaving")) {
        reply = (node->flags & NODE_FLAG_POWERSAVING) ? "on" : "off";
    } else if (mc_str_eq(cmd, cmd_len, "powersaving on")) {
        if (!g_ps_state.supported) {
            reply = "Board not supported";
        } else if (g_ps_state.bridge_active) {
            reply = "Bridge not supported";
        } else {
            node->flags |= NODE_FLAG_POWERSAVING;
            g_ps_state.prefs_dirty = 1u;
            if (&g_comp_gps_dirty) {
                g_comp_gps_dirty = 1u;
            }
            reply = "on - After 2 minutes";
        }
    } else if (mc_str_eq(cmd, cmd_len, "powersaving off")) {
        node->flags &= (u16)~NODE_FLAG_POWERSAVING;
        g_ps_state.prefs_dirty = 1u;
        if (&g_comp_gps_dirty) {
            g_comp_gps_dirty = 1u;
        }
        reply = "off";
    } else if (mc_str_eq(cmd, cmd_len, "powersaving stats")) {
        return mc_powersave_format_stats(node->uptime_ms, resp, cap);
    } else if (mc_str_eq(cmd, cmd_len, "set bridge.enabled on")) {
        node->flags &= (u16)~NODE_FLAG_POWERSAVING;
        g_ps_state.bridge_active = 1u;
        reply = "OK";
    } else if (mc_str_eq(cmd, cmd_len, "set bridge.enabled off")) {
        g_ps_state.bridge_active = 0u;
        reply = "OK";
    } else {
        return 0u;
    }

    u32 pos = 0u;
    mc_buf_puts(resp, cap, &pos, reply);
    return pos;
}
