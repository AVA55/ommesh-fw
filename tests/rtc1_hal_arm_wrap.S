/* Use the actual HAL and IRQ entry points with a RAM-backed RTC1 in QEMU user mode. */
    .bss
    .balign 4
    .global rtc1_test_regs
rtc1_test_regs:
    .space 0x544
    .set NRF_RTC1_BASE, rtc1_test_regs

#include "../arch/arm/hal/clock_rtc.S"

    .global rtc1_test_epoch
    .set rtc1_test_epoch, rtc1_ms_epoch
