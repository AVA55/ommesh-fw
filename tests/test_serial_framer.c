/* Repeater serial framer: '<' binary frames and text CLI lines share one parser.
 * A half-typed line, garbage or an over-long line must never lock the binary
 * frames out (they carry DEVICE_QUERY, OTA, MCEP). The real static
 * app_rt_poll_serial() is driven with a scripted byte stream. */
#define ROLE_REPEATER 1
#include "test_harness.h"
#include "../src/app/app_runtime.c"

const AppPlatEnv g_app_plat = { .gps_direct_nmea_rtc = 0u };

#if MC_HAS_WIFI
u32 app_plat_serial_dollar_cmd(const u8 *line, u32 len) { (void)line; (void)len; return 0u; }
#endif
bool mc_fault_marker_local_command(const u8 *line, u32 len) { (void)line; (void)len; return false; }

static const u8 *s_in;
static u32 s_in_len, s_in_pos;
static u32 n_frames, n_lines, last_plen, last_line_len;
static u8  last_op, last_line[200];

i32 hal_serial_read_byte(void) { return (s_in_pos < s_in_len) ? (i32)s_in[s_in_pos++] : -1; }
void role_on_serial_byte(u32 now_ms) { (void)now_ms; }
void role_on_bin_frame(const u8 *body, u32 plen, u32 link, u32 now_ms) {
    (void)link; (void)now_ms;
    n_frames++;
    last_op = body[0];
    last_plen = plen;
}
void role_on_cli_line(const u8 *line, u32 len, u32 now_ms) {
    (void)now_ms;
    n_lines++;
    last_line_len = len;
    if (len > sizeof(last_line)) len = sizeof(last_line);
    memcpy(last_line, line, len);
}

static void feed(const u8 *d, u32 n, u32 now_ms) {
    s_in = d; s_in_len = n; s_in_pos = 0u;
    do { app_rt_poll_serial(now_ms); } while (s_in_pos < s_in_len);
    app_rt_poll_serial(now_ms);
}

static void silence(u32 now_ms) { feed((const u8 *)"", 0u, now_ms); }

static const u8 k_query[] = { '<', 1u, 0u, 0x16u };

int test_main(void) {
    u8 big[260];
    u32 now = 1000u;

    /* A complete line and a complete frame still work. */
    feed((const u8 *)"ver\n", 4u, now);
    CHECK_EQ(n_lines, 1u, "line delivered");
    CHECK_EQ(last_line_len, 3u, "line length");
    feed(k_query, sizeof(k_query), now);
    CHECK_EQ(n_frames, 1u, "frame delivered");
    CHECK_EQ(last_op, 0x16u, "frame opcode");

    /* A '<' inside a line is text, not a frame start. */
    feed((const u8 *)"a<b\n", 4u, now);
    CHECK_EQ(n_lines, 2u, "line with '<'");
    CHECK_EQ(last_line_len, 3u, "'<' kept in the line");
    CHECK_EQ(n_frames, 1u, "'<' inside a line is no frame");

    /* Interactive typing pause (2 s) preserves Repeater CLI; 15 s silence clears stale line. */
    now = 2000u;
    feed((const u8 *)"abc", 3u, now);
    now = 4000u;
    silence(now);
    CHECK_EQ(g_line_len, 3u, "2 s typing pause preserved on Repeater");
    now = 17500u;
    silence(now);
    CHECK_EQ(g_line_len, 0u, "stale partial line dropped after 15 s");
    feed(k_query, sizeof(k_query), now);
    CHECK_EQ(n_frames, 2u, "frame accepted after stale partial line");

    /* An over-long line is discarded up to its newline and never becomes commands. */
    now = 20000u;
    memset(big, 'x', sizeof(big));
    feed(big, 250u, now);
    CHECK_EQ(g_line_len, 0u, "overflow leaves the parser empty");
    CHECK_EQ(n_lines, 2u, "no fragment of an over-long line runs as a command");
    feed((const u8 *)"\n", 1u, now);
    CHECK_EQ(n_lines, 2u, "newline ends the discarded line");
    feed(k_query, sizeof(k_query), now);
    CHECK_EQ(n_frames, 3u, "frame accepted right after an over-long line");

    /* Over-long line without any newline: 400 ms silence releases the parser. */
    now = 21000u;
    feed(big, 250u, now);
    now = 21600u;
    silence(now);
    feed(k_query, sizeof(k_query), now);
    CHECK_EQ(n_frames, 4u, "frame accepted after an unterminated over-long line");
    feed((const u8 *)"ver\n", 4u, now);
    CHECK_EQ(n_lines, 3u, "text after the discarded line runs normally");
    CHECK_EQ(last_line_len, 3u, "new line is not polluted by the discarded one");

    /* A frame abandoned mid-way does not eat the next one. */
    now = 22000u;
    feed(k_query, 3u, now);
    CHECK(g_frm_state != 0u, "partial frame pending");
    now = 22500u;
    silence(now);
    CHECK_EQ(g_frm_state, 0u, "partial frame dropped after 400 ms");
    feed(k_query, sizeof(k_query), now);
    CHECK_EQ(n_frames, 5u, "frame accepted after an abandoned frame");

    t_pass("Repeater serial framer never locks out binary frames");
    return 0;
}
