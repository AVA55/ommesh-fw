/* Run the real companion shutdown/OTA gates with a RAM NOR backend.
 * Only the application and pair store are under test here. The contact,
 * channel, and text prefs serializers have their own console-api tests. */
#include "test_harness.h"
#include "../src/app/app_companion.c"

#define assert(cond) CHECK(cond, "companion_identity_reboot")
#define BASE 4096u
#define SIZE 0x15000u

u8 g_comp_identity_dirty, g_comp_gps_dirty, g_comp_gps_en, g_comp_cli_non_serial;
u8 g_comp_ui_show_clock, g_comp_screen_mode, g_comp_ble_name[32];
u32 g_comp_ble_pin, g_comp_contacts_dirty, g_comp_channels_dirty;
CliPrefs g_cli_prefs;
PowerSaveState g_ps_state;
const McBoardDesc g_board_desc;

u32 g_esp_sim_flash_ptr, g_esp_ota_reboot_req;
u32 g_esp_comp_base = BASE, g_esp_comp_size = SIZE;
static u8 nor[BASE + SIZE];
static u32 connected, erased, stopped, rebooted, feeds, now, contact_fail, pending, fail_addr;
static u32 contacts_saved, channels_saved, prefs_saved;
static u8 bonds[50];
static u32 fwstate_confirmed, ota_confirmed, boot_outcome, boot_has_rb;

static void request_ota(void) { g_esp_ota_reboot_req = 1u; }

u32 hal_ble_take_bonds_dirty(const u8 **out) {
    if (!pending) return 0u;
    pending = 0u;
    *out = bonds;
    return sizeof(bonds);
}
u32 hal_millis(void) { return now; }
void hal_delay_ms(u32 ms) { now += ms; }
void hal_serial_write(const u8 *buf, u32 len) { (void)buf; (void)len; }
void hal_ble_poll(u32 ms) { (void)ms; }
u32 hal_ble_start(const u8 *name, u32 pin, const u8 *data, u32 len, u32 ota) {
    (void)name; (void)pin; (void)data; (void)len; (void)ota; return 1u;
}
McCompTxQueue g_comp_txq;
u32 g_rptr_ble_en = 1u;
u32 mc_radio_is_receiving(u32 now_ms) { (void)now_ms; return 0u; }
i32 mc_wifi_rt_poll(u32 now_ms) { (void)now_ms; return 0; }
void mc_wifi_rt_set_node(void *node) { (void)node; }
u32 hal_ble_is_connected(void) { return connected; }
void hal_ble_stop(void) { stopped++; connected = 0u; }
void hal_wdt_feed(void) { feeds++; }
void hal_reboot(void) { rebooted++; }
void mc_stats_note_err_event(void) {}
void mc_alert_store_poll(NodeState *n, const FlashOps *fl, u32 base, u8 *scr) {
    (void)n; (void)fl; (void)base; (void)scr;
}
u32 mc_alert_store_is_pending(void) { return 0u; }

u32 hal_esp_ota_confirm(void) { ota_confirmed++; return 1u; }
void mc_fwstate_confirm(void *st) { (void)st; fwstate_confirmed++; }
void mc_fwpull_set_boot_outcome(u8 outcome, u8 has_rollback) {
    boot_outcome = outcome;
    boot_has_rb = has_rollback;
}

u32 mc_companion_save_contacts(const FlashOps *fl, u32 base, u32 size) {
    (void)fl; (void)base; (void)size;
    if (contact_fail) return 0u;
    contacts_saved++;
    return 1u;
}
u32 mc_companion_save_channels(const FlashOps *fl, u32 base, u8 *scratch) {
    (void)fl; (void)base; (void)scratch;
    channels_saved++;
    return 1u;
}
u32 mc_companion_flush_prefs(NodeState *node, const FlashOps *fl,
                             u32 base, u8 *scratch, u32 ms, McPersistRetry *retry,
                             void (*log)(const u8 *, u32)) {
    (void)node; (void)fl; (void)base; (void)scratch; (void)ms; (void)retry; (void)log;
    prefs_saved++;
    g_cli_prefs.prefs_dirty = 0u;
    return 1u;
}

/* The clock journal is covered by its own suite. An OTA or erase must
 * never append a clock record even if a checkpoint would otherwise be due. */
u32 mc_companion_clock_due(const NodeState *node, u32 ms) {
    (void)node; (void)ms;
    return 1u;
}
void mc_companion_checkpoint_clock(const NodeState *node, const FlashOps *fl,
                                   u32 base, u8 *scratch, u32 ms) {
    (void)node; (void)fl; (void)base; (void)scratch; (void)ms;
    assert(0);
}
static u32 partial_erase, read_error;
static i32 mock_read(void *ctx, u32 addr, u8 *out, u32 len) {
    (void)ctx;
    assert(addr + len <= sizeof(nor));
    if (read_error && addr == read_error) return MC_FL_ERR;
    memcpy(out, nor + addr, len);
    return MC_FL_OK;
}
static i32 mock_write(void *ctx, u32 addr, const u8 *data, u32 len) {
    (void)ctx;
    assert(!connected && addr + len <= sizeof(nor));
    for (u32 i = 0; i < len; i++) nor[addr + i] &= data[i];
    return MC_FL_OK;
}
static i32 mock_erase(void *ctx, u32 addr, u32 len) {
    (void)ctx;
    assert(!connected && addr + len <= sizeof(nor));
    if (fail_addr && addr == fail_addr) return MC_FL_ERR;
    memset(nor + addr, 0xff, len);
    if (partial_erase && addr == partial_erase) nor[addr + len - 1u] = 0u;
    erased++;
    return MC_FL_OK;
}
const FlashOps g_esp_flash_ops = {mock_read, mock_write, mock_erase, 0};

int test_main(void) {
    u8 prior[96], saved[96], expected[96];
    memset(nor, 0xff, sizeof(nor));
    memset(prior, 10, sizeof(prior));
    assert(mc_storage_save_pair_safe(&g_esp_flash_ops, BASE, BASE + 4096u, prior, 96u) == 1u);
    request_ota();
    comp_apply_pending_ota();
    assert(erased == 1u && rebooted == 1u);
    t_pass("clean_reboot_does_not_write_identity");

    memset(g_node_state.prv_key, 20, 64u);
    memset(g_node_state.pub_key, 30, 32u);
    memset(expected, 20, 64u);
    memset(expected + 64u, 30, 32u);
    g_comp_identity_dirty = 1u;
#if defined(ARCH_XTENSA)
    connected = 1u; /* Only S3 needs to disconnect for flash writes. */
#endif
    request_ota();
    comp_apply_pending_ota();
#if defined(ARCH_XTENSA)
    assert(stopped == 1u);
#endif
    assert(erased == 2u && rebooted == 2u && g_comp_identity_dirty == 0u);
    memset(&g_node_state, 0u, sizeof(g_node_state));
    assert(mc_storage_load_pair_safe(&g_esp_flash_ops, BASE, BASE + 4096u, saved, 96u) == 96);
    CHECK_MEM(saved, expected, 96u, "persist_identity_on_ble_reboot");
    t_pass("persist_identity_on_ble_reboot");

    g_comp_contacts_dirty = g_comp_channels_dirty = g_cli_prefs.prefs_dirty = 1u;
    g_ps_state.prefs_dirty = 1u;
    contact_fail = 1u;
    request_ota();
    comp_apply_pending_ota();
    assert(rebooted == 2u && g_comp_contacts_dirty && !contacts_saved);
    assert(channels_saved == 1u && prefs_saved == 1u && !g_comp_gps_dirty);
    assert(erased == 3u && !g_ps_state.prefs_dirty);
    contact_fail = 0u;
    comp_apply_pending_ota();
    assert(rebooted == 2u && !contacts_saved);
    now += 3000u;
    comp_apply_pending_ota();
    assert(rebooted == 3u && contacts_saved == 1u && !g_comp_contacts_dirty);
    assert(channels_saved == 1u && prefs_saved == 1u);
    t_pass("ota_waits_for_contact_retry_and_flushes_all_state");

    g_comp_channels_dirty = g_comp_identity_dirty = g_cli_prefs.prefs_dirty = 1u;
    g_esp_comp_base = 0u;
    request_ota();
    comp_apply_pending_ota();
    assert(rebooted == 3u && g_comp_channels_dirty && g_comp_identity_dirty && g_cli_prefs.prefs_dirty);
    g_esp_comp_base = BASE;
    now += 3000u;
    comp_apply_pending_ota();
    assert(rebooted == 4u && !g_comp_channels_dirty && !g_comp_identity_dirty && !g_cli_prefs.prefs_dirty);
    t_pass("ota_requires_writable_store");

    memset(bonds, 0x5a, sizeof(bonds));
    pending = 1u;
    fail_addr = BASE + 0x8000u;
    request_ota();
    comp_apply_pending_ota();
    assert(rebooted == 4u && !pending);
    fail_addr = 0u;
    now += 3000u;
    comp_apply_pending_ota();
    assert(rebooted == 5u);
    assert(mc_storage_load_pair_safe(&g_esp_flash_ops, BASE + 0x8000u, BASE + 0x9000u, saved, 96u) == 50);
    CHECK_MEM(saved, bonds, sizeof(bonds), "bonds_readback");
    t_pass("ota_retries_consumed_dirty_bonds");

    g_comp_identity_dirty = 1u;
    g_cli_prefs.erase_req = 1u;
    request_ota();
    comp_apply_pending_ota();
    assert(rebooted == 5u);
    g_cli_prefs.erase_req = 0u;
    partial_erase = BASE + SIZE - 4096u;
    assert(app_companion_begin_reset() == ERR_CODE_FILE_IO_ERROR);
    read_error = partial_erase;
    partial_erase = 0u;
    assert(app_companion_begin_reset() == ERR_CODE_FILE_IO_ERROR);
    read_error = 0u;
    assert(rebooted == 5u && g_comp_identity_dirty);
    t_pass("reset_rejects_last_byte_and_readback_failures");
    fail_addr = BASE + 0x4000u;
    feeds = 0u;
    assert(app_companion_begin_reset() == ERR_CODE_FILE_IO_ERROR);
#if !defined(ARCH_RV32)
    assert(feeds >= (SIZE - 0x4000u) / 4096u);
#endif
    assert(rebooted == 5u && g_comp_identity_dirty);
    assert(mc_storage_load_pair_safe(&g_esp_flash_ops, BASE, BASE + 4096u, saved, 96u) == 96);
    t_pass("reset_io_error_keeps_identity_and_blocks_reboot");
#if defined(ARCH_XTENSA)
    connected = 1u;
    g_comp_cli_non_serial = 1u;
    u32 before = erased;
    assert(app_companion_begin_reset() == 0u && erased == before);
    g_cli_prefs.erase_req = 1u;
    assert(comp_force_save(1u) && !connected);
    assert(!comp_finish_ble_reset() && !g_cli_prefs.erase_req);
    assert(rebooted == 5u && g_comp_identity_dirty);
    t_pass("ble_ack_accepts_only_no_reboot_after_erase_failure");
    connected = 1u;
    assert(app_companion_begin_reset() == 0u);
    g_cli_prefs.erase_req = 1u;
    fail_addr = 0u;
    assert(comp_force_save(1u) && comp_finish_ble_reset());
#else
    fail_addr = 0u;
    assert(app_companion_begin_reset() == 0u);
    g_cli_prefs.erase_req = 1u;
#endif
    u32 before_reboot = erased;
    assert(comp_force_save(1u));
    hal_reboot();
    assert(erased == before_reboot && rebooted == 6u && !g_comp_identity_dirty);
    assert(mc_storage_load_pair_safe(&g_esp_flash_ops, BASE, BASE + 4096u, saved, 96u) < 0);
    t_pass("factory_reset_does_not_restore_pending_identity");

    fwstate_confirmed = 0u; ota_confirmed = 0u; boot_outcome = 0xFFu; boot_has_rb = 0xFFu;
    app_plat_ota_confirm(0u, 1u);
    assert(fwstate_confirmed == 1u && ota_confirmed == 1u);
    assert(app_plat_boot_outcome(0u) == (u32)FWP_BOOT_NORMAL);
    t_pass("esp_ota_normal_startup_unchanged");

    fwstate_confirmed = 0u; ota_confirmed = 0u; boot_outcome = 0xFFu; boot_has_rb = 0xFFu;
    app_plat_ota_confirm(2u, 1u);
    assert(fwstate_confirmed == 0u && ota_confirmed == 0u);
    assert(app_plat_boot_outcome(2u) == (u32)FWP_BOOT_ROLLED_BACK);
    t_pass("esp_ota_rollback_not_confirmed");

    fwstate_confirmed = 0u; ota_confirmed = 0u; boot_outcome = 0xFFu; boot_has_rb = 0xFFu;
    connected = 0u;
    app_plat_ota_confirm(1u, 0u);
    assert(fwstate_confirmed == 0u && ota_confirmed == 0u);
    assert(app_plat_boot_outcome(1u) == (u32)FWP_BOOT_TRIAL);
    app_plat_ota_deferred_confirm(120000u, 1u);
    assert(ota_confirmed == 0u && boot_outcome == 0xFFu);
    t_pass("esp_ota_unhealthy_trial_not_confirmed");

    fwstate_confirmed = 0u; ota_confirmed = 0u; boot_outcome = 0xFFu; boot_has_rb = 0xFFu;
    app_plat_ota_confirm(1u, 1u);
    assert(fwstate_confirmed == 1u && ota_confirmed == 1u);
    assert(app_plat_boot_outcome(1u) == (u32)FWP_BOOT_UPDATED);
    t_pass("esp_ota_healthy_trial_confirmed");

    /* #07: unavailable store must perform 0 erases and preserve dirty flag until retry */
    u32 er_before = erased;
    g_esp_comp_size = 0u;
    g_comp_identity_dirty = 1u;
    comp_identity_poll_save(1u);
    assert(erased == er_before);
    assert(g_comp_identity_dirty == 1u);
    g_esp_comp_size = SIZE;
    comp_identity_poll_save(1u);
    assert(erased == er_before + 1u);
    assert(g_comp_identity_dirty == 0u);
    t_pass("comp_save_preserves_dirty_when_store_unavailable");
    return 0;
}
