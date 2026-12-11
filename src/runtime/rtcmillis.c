/* ============================================================================
 * MeshCore Freestanding C — RTC tick -> millisecond conversion
 *
 * The ARM nRF52840 RTC1 runs at 1024 Hz with a 24-bit counter. One counter
 * overflow is exactly 2^24 ticks = 16,384,000 ms (integer!), so the HAL keeps
 * the completed overflows as a millisecond epoch and this helper converts the
 * remainder. This keeps hal_millis() monotonic modulo 2^32 (natural wrap after
 * 49.71 days) instead of reconstructing a 32-bit *tick* value (which wraps
 * after 48.54 days and made the millisecond value jump by +100,663,297 ms).
 * ============================================================================ */
#include "mc_core.h"

u32 mc_rtc_to_ms(u32 epoch_ms, u32 counter) {
    /* counter is a 24-bit RTC1 tick value (0 .. 2^24-1). */
    u32 whole_s = counter >> 10;                     /* full seconds: <= 16383 */
    u32 frac    = (counter & 0x3FFu) * 1000u;        /* <= 1,023,000 (fits u32) */
    return epoch_ms + whole_s * 1000u + (frac >> 10);
}
