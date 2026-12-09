"""Execute the actual firmware reboot guard against synthetic BLE/storage functions."""
from pathlib import Path
import subprocess
import tempfile

source = (Path(__file__).resolve().parents[1] / "src/app/app_companion.c").read_text()
start = source.index("static u32 comp_force_save(u32 for_reboot)")
stop = source.index("\nvoid app_main(", start)
harness = r"""
#include <assert.h>
#include <stdint.h>
typedef uint32_t u32;
typedef uint8_t u8;
#define ARCH_XTENSA 1
static struct { u32 erase_req, prefs_dirty; } g_cli_prefs;
static u32 g_comp_contacts_dirty, g_comp_channels_dirty, g_comp_gps_dirty;
static u32 ble, stop_calls, restart_calls, write_calls, fail, logs;
static u32 hal_ble_is_connected(void) { return ble; }
static void stop_ble(void) { ++stop_calls; ble = 0u; }
static void (*hal_ble_stop)(void) = stop_ble;
static void hal_wdt_feed(void) {}
static u32 hal_millis(void) { return 0u; }
static void hal_ble_poll(u32 now) { (void)now; }
static void hal_delay_ms(u32 delay) { assert(delay > 0u); }
static void comp_esp_start_ble(void) { ++restart_calls; }
static void comp_persist_log_cb(const u8 *ptr, u32 len) {
    assert(ptr && len); ++logs;
}
static void comp_mcui_poll_save(u32 force) {
    assert(force == 1u); assert(ble == 0u); ++write_calls;
    if (!fail) {
        g_comp_contacts_dirty = g_comp_channels_dirty = g_comp_gps_dirty = 0u;
        g_cli_prefs.prefs_dirty = 0u;
    }
}
"""
checks = r"""
int main(void) {
    assert(comp_force_save(1u) == 1u && write_calls == 0u);
    ble = 1u; g_cli_prefs.prefs_dirty = g_comp_channels_dirty = g_comp_contacts_dirty = 1u;
    assert(comp_force_save(1u) == 1u && stop_calls == 1u && write_calls == 1u);
    assert(restart_calls == 0u && logs == 0u);
    ble = 1u; fail = 1u; g_cli_prefs.prefs_dirty = 1u;
    assert(comp_force_save(1u) == 0u && stop_calls == 2u && write_calls == 2u);
    assert(restart_calls == 1u && logs == 1u && g_cli_prefs.prefs_dirty == 1u);
    ble = 1u; hal_ble_stop = 0;
    assert(comp_force_save(1u) == 0u && write_calls == 2u);
    g_cli_prefs.erase_req = 1u;
    assert(comp_force_save(1u) == 1u && write_calls == 2u);
    g_cli_prefs.erase_req = 0u; g_cli_prefs.prefs_dirty = 1u;
    fail = 0u; ble = 1u; hal_ble_stop = stop_ble;
    assert(comp_force_save(0u) == 1u && ble == 0u && restart_calls == 2u);
    assert(g_cli_prefs.prefs_dirty == 0u && write_calls == 3u);
    return 0;
}
"""
with tempfile.TemporaryDirectory() as work:
    c = Path(work) / "mock.c"
    exe = Path(work) / "mock"
    c.write_text(harness + source[start:stop] + checks)
    subprocess.run(["cc", "-Wall", "-Wextra", "-Werror", str(c), "-o", str(exe)], check=True)
    subprocess.run([str(exe)], check=True)
print("PASS: actual reboot guard; BLE stop before write, abort + reconnect on flash failure, clean/wipe unaffected")
