/* Included after platform declarations by both role entry points. Do not start
 * radio/BLE or process commands using an unverified/unsaved identity. The
 * bootloader remains available to restore a backup. Never print key material. */
static __attribute__((noreturn)) void app_identity_hold(void) {
    static const u8 message[] = "Identity storage unresolved; radio stopped. Restore backup.\r\n";
    hal_serial_write(message, sizeof(message) - 1u);
    for (;;) {
#if defined(ARCH_ARM)
        hal_wdt_feed();
        hal_usbd_poll();
        hal_sleep_wfe();
#else
#if defined(ARCH_XTENSA)
        hal_wdt_feed();
#endif
        hal_idle_sleep_ms(200u);
#endif
    }
}
