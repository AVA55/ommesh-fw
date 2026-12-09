/* Test the actual ESP32-S3 shutdown path with a RAM NOR backend.
 * Unused hardware paths from the application are discarded at link time. */
#include "test_harness.h"
#include "../src/app/app_companion.c"

#define assert(cond) CHECK(cond, "companion_identity_reboot")


u8 g_comp_identity_dirty;
u32 g_esp_sim_flash_ptr;
u32 g_esp_comp_base = 4096u;
u32 g_esp_comp_size = 0x15000u;
CliPrefs g_cli_prefs;
static u8 nor[0x16000u];
static u32 connected, erased, stopped, rebooted;

u32 hal_ble_is_connected(void) { return connected; }
void hal_ble_stop(void) { stopped++; connected = 0u; }
void hal_wdt_feed(void) {}
void hal_reboot(void) { rebooted++; }
static i32 mock_read(void *ctx, u32 addr, u8 *out, u32 len) {
    memcpy(out, nor + addr, len);
    return MC_FL_OK;
}
static i32 mock_write(void *ctx, u32 addr, const u8 *data, u32 len) {
    assert(!connected);
    for (u32 i = 0; i < len; i++) nor[addr + i] &= data[i];
    return MC_FL_OK;
}
static i32 mock_erase(void *ctx, u32 addr, u32 len) {
    assert(!connected);
    memset(nor + addr, 0xff, len);
    erased++;
    return MC_FL_OK;
}
const FlashOps g_esp_flash_ops = {mock_read, mock_write, mock_erase, 0};

int test_main(void) {
    u8 prior[96], saved[96], expected[96];
    memset(nor, 0xff, sizeof(nor));
    memset(prior, 10, sizeof(prior));
    assert(mc_storage_save_pair_safe(&g_esp_flash_ops, 4096u, 8192u, prior, 96u) == 1u);
    comp_reboot(); /* no pending identity: no extra write */
    assert(erased == 1u && rebooted == 1u);
    t_pass("clean_reboot_does_not_write_identity");
    memset(g_node_state.prv_key, 20, 64u);
    memset(g_node_state.pub_key, 30, 32u);
    memset(expected, 20, 64u);
    memset(expected + 64u, 30, 32u);

    connected = 1u;
    g_comp_identity_dirty = 1u; /* valid import accepted by core */
    comp_identity_poll_save(0u);
    assert(erased == 1u && stopped == 0u && g_comp_identity_dirty == 1u);
    comp_reboot();
    assert(stopped == 1u && rebooted == 2u);
    assert(erased == 2u && g_comp_identity_dirty == 0u);
    memset(&g_node_state, 0u, sizeof(g_node_state));
    assert(mc_storage_load_pair_safe(&g_esp_flash_ops, 4096u, 8192u, saved, 96u) == 96);
    CHECK_MEM(saved, expected, 96u, "persist_identity_on_ble_reboot");
    t_pass("persist_identity_on_ble_reboot");

    g_comp_identity_dirty = 1u;
    g_cli_prefs.erase_req = 1u;
    comp_factory_erase_flash();
    u32 before_reboot = erased;
    comp_reboot();
    assert(erased == before_reboot && rebooted == 3u);
    assert(mc_storage_load_pair_safe(&g_esp_flash_ops, 4096u, 8192u, saved, 96u) < 0);
    t_pass("factory_reset_does_not_restore_pending_identity");
    return 0;
}
