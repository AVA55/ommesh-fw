/* Minimal read-only USB recovery step shared with the ARM test fixture. The
 * caller supplies the stock USB poll, which also services explicit UF2 touch. */
static inline i32 promicro_recovery_usb_poll(void (*poll_usb)(void),
                                             i32 (*read_byte)(void),
                                             void (*write_bytes)(const u8 *, u32)) {
    static const u8 status[] =
        "Pro Micro identity unresolved. Radio/BLE off. 1200-baud USB touch for UF2.\r\n";
    poll_usb();
    i32 ch = read_byte();
    if (ch == '\n' || ch == '\r') write_bytes(status, sizeof(status) - 1u);
    return ch;
}
