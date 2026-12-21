/* Exercise the runtime, parser and clock together, including GPS power cycles. */
#include "test_harness.h"
#include "../src/app/app_runtime.h"

const AppPlatEnv g_app_plat = {
#if defined(ARCH_RV32)
    .gps_direct_nmea_rtc = 1u,
#else
    .gps_direct_nmea_rtc = 0u,
#endif
};

#if MC_HAS_WIFI
u32 app_plat_serial_dollar_cmd(const u8 *line, u32 len) {
    (void)line;
    (void)len;
    return 0u;
}
#endif

bool mc_fault_marker_local_command(const u8 *line, u32 len) {
    (void)line;
    (void)len;
    return false;
}

static const u8 first[] = "$GPRMC,123519,A,4807.038,N,01131.000,E,022.4,084.4,230326,003.1,W*63";
static const u8 second[] = "$GPRMC,123521,A,4807.038,N,01131.000,E,022.4,084.4,230326,003.1,W*68";

int test_main(void) {
    g_node_state.rtc_sec = 1735689600u;
    mc_timesync_note_set(&g_node_state, TIME_CLOCK_APPROX);
    g_gps_cli_cfg.enabled = 1u;
    g_gps_cli_cfg.period_s = 0u;
    app_rt_gps_1hz_tick(1000u);
    app_rt_handle_nmea(first, sizeof(first) - 1u, 1100u, 1u);
    u32 utc = g_gps_st.utc_sec;
    CHECK(utc > 1760000000u, "valid RMC parsed");
    app_rt_gps_1hz_tick(2000u);
    CHECK_EQ(g_node_state.rtc_sec, utc, "first GPS time");
    CHECK_EQ(mc_timesync_get_clock_state(), TIME_CLOCK_TRUSTED, "repeater clock follows accepted GPS");
    if (app_plat_gps_uses_direct_nmea_rtc()) {
        CHECK((g_node_state.flags & 0x0800u) != 0u, "large correction requests a checkpoint");
    }

    /* A tick without a new sample must not reapply the previous second. */
    g_node_state.rtc_sec++;
    app_rt_gps_1hz_tick(3000u);
    CHECK_EQ(g_node_state.rtc_sec, utc + 1u, "sample consumed only once");

    g_gps_cli_cfg.enabled = 0u;
    app_rt_gps_1hz_tick(4000u);
    CHECK_EQ(g_gps_st.rmc_cnt, 0u, "parser reset on power down");
    g_gps_cli_cfg.enabled = 1u;
    app_rt_gps_1hz_tick(5000u);
    g_node_state.flags = 0u;
    app_rt_handle_nmea(second, sizeof(second) - 1u, 5100u, 1u);
    app_rt_gps_1hz_tick(6000u);
    CHECK_EQ(g_node_state.rtc_sec, utc + 2u, "first sample after wake is accepted");
    CHECK_EQ(g_node_state.flags & 0x0800u, 0u, "small correction does not request flash");

    /* Use the same plausibility check on both paths. */
    g_node_state.rtc_sec = utc + 400000u;
    mc_timesync_note_set(&g_node_state, TIME_CLOCK_TRUSTED);
    app_rt_handle_nmea(first, sizeof(first) - 1u, 6100u, 1u);
    app_rt_gps_1hz_tick(7000u);
    CHECK_EQ(g_node_state.rtc_sec, utc + 400000u, "reject implausible time");
    CHECK_EQ(g_node_state.flags & 0x0800u, 0u, "rejected RMC cannot request flash");
    g_gps_cli_cfg.enabled = 0u;
    app_rt_gps_1hz_tick(8000u);
    mc_timesync_note_set(&g_node_state, TIME_CLOCK_APPROX);
    app_rt_handle_nmea(first, sizeof(first) - 1u, 8100u, 1u);
    app_rt_gps_1hz_tick(9000u);
    CHECK_EQ(mc_timesync_get_clock_state(), TIME_CLOCK_APPROX, "inactive repeater does not gain clock trust");

    /* A companion accepts the next valid time without touching its TX flag. */
    g_node_state.flags = 0u;
    g_node_state.rtc_sec = 1735689600u;
    g_gps_cli_cfg.enabled = 1u;
    app_rt_gps_1hz_tick(10000u);
    app_rt_handle_nmea(second, sizeof(second) - 1u, 10100u, 0u);
    app_rt_gps_1hz_tick(11000u);
    CHECK_EQ(g_node_state.rtc_sec, utc + 2u, "companion clock updated");
    CHECK_EQ(mc_timesync_get_clock_state(), TIME_CLOCK_TRUSTED, "companion trusted time preserved");
    CHECK_EQ(g_node_state.flags & NODE_FLAG_TX_PENDING, 0u, "companion TX state unchanged");
    t_pass("GPS runtime clock and parser lifecycle");
    return 0;
}
