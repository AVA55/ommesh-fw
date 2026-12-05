/* ============================================================================
 * MeshCore Pure Xtensa LX7 Assembly — ESP32-S3 Watchdogs, SYSTIMER & Reboot
 * Registers (ESP32-S3 TRM):
 *   RTC_CNTL  = 0x60008000 (OPTIONS0 +0x00, WDTCONFIG0 +0x98, WDTFEED +0xA8,
 *                           WDTWPROTECT +0xB0, SWD_CONF +0xB4, SWD_WPROT +0xB8)
 *   TIMG0 WDT = 0x6001F048 (WDTWPROTECT 0x6001F064)
 *   TIMG1 WDT = 0x60020048 (WDTWPROTECT 0x60020064)
 *   SYSTIMER  = 0x60023000 (CONF +0x00, UNIT0_OP +0x04, VAL_HI +0x40, VAL_LO +0x44)
 * Windowed ABI, dc232b + ESP32-S3 compatible (uses xt_udiv64_32, no quou/remu).
 * ============================================================================ */

.equ RTC_CNTL_BASE,             0x60008000
.equ RTC_WDT_UNLOCK,            0x50D83AA1
.equ RTC_SWD_UNLOCK,            0x8F1D312A

.equ TIMG0_BASE,                0x6001F000
.equ TIMG1_BASE,                0x60020000
.equ TIMG_WDTCONFIG0_OFF,       0x48
.equ TIMG_WDTCONFIG1_OFF,       0x4C
.equ TIMG_WDTCONFIG2_OFF,       0x50
.equ TIMG_WDTFEED_OFF,          0x60
.equ TIMG_WDTWPROTECT_OFF,      0x64

.equ SYSTIMER_BASE,             0x60023000
.equ SYSTIMER_CONF_OFF,         0x00
.equ SYSTIMER_UNIT0_OP_OFF,     0x04
.equ SYSTIMER_UNIT0_HI_OFF,     0x40
.equ SYSTIMER_UNIT0_LO_OFF,     0x44

    .text

/* ----------------------------------------------------------------------------
 * void hal_wdt_disable(void)
 *   Disables RTC WDT, Super WDT, TIMG0 WDT, TIMG1 WDT and starts SYSTIMER0.
 * ---------------------------------------------------------------------------- */
    .align 4
    .global hal_wdt_disable
    .type hal_wdt_disable, @function
hal_wdt_disable:
    entry   sp, 16

    /* 1. Disable RTC WDT (0x60008098 / 0x600080A8, protect 0x600080B0) */
    movi    a4, RTC_CNTL_BASE
    movi    a5, RTC_WDT_UNLOCK
    movi    a6, 0
    s32i    a5, a4, 0xB0            /* unlock RTC WDT */
    memw
    s32i    a6, a4, 0x98            /* WDTCONFIG0 = 0 */
    s32i    a6, a4, 0xA8            /* clear WDTFEED / stage config */
    memw
    s32i    a6, a4, 0xB0            /* relock RTC WDT */

    /* Disable Super WDT (SWD_CONF +0xB4, SWD_WPROTECT +0xB8) */
    movi    a5, RTC_SWD_UNLOCK
    s32i    a5, a4, 0xB8
    memw
    movi    a5, 0xC0000000          /* SWD_DISABLE | SWD_AUTO_FEED_EN */
    s32i    a5, a4, 0xB4
    memw
    s32i    a6, a4, 0xB8

    /* 2. Disable TIMG0 WDT (0x6001F048) */
    movi    a4, TIMG0_BASE
    movi    a5, RTC_WDT_UNLOCK
    s32i    a5, a4, TIMG_WDTWPROTECT_OFF
    memw
    s32i    a6, a4, TIMG_WDTCONFIG0_OFF
    memw
    s32i    a6, a4, TIMG_WDTWPROTECT_OFF

    /* 3. Disable TIMG1 WDT (0x60020048) */
    movi    a4, TIMG1_BASE
    s32i    a5, a4, TIMG_WDTWPROTECT_OFF
    memw
    s32i    a6, a4, TIMG_WDTCONFIG0_OFF
    memw
    s32i    a6, a4, TIMG_WDTWPROTECT_OFF

    /* 4. Enable SYSTIMER UNIT0 (16 MHz monotonic counter) */
    movi    a4, SYSTIMER_BASE
    l32i    a5, a4, SYSTIMER_CONF_OFF
    movi    a7, 0xC0000000          /* CLK_EN | TIMER_UNIT0_WORK_EN */
    or      a5, a5, a7
    s32i    a5, a4, SYSTIMER_CONF_OFF
    memw

    retw.n
    .size hal_wdt_disable, .-hal_wdt_disable

/* ----------------------------------------------------------------------------
 * void hal_wdt_arm_20s(void) / void hal_wdt_feed(void)
 *   Arms TIMG0 WDT for 20s system-reset safety net (80 MHz / 40000 = 2 kHz,
 *   stage0 = 40000 ticks = 20s) so any boot/HAL hang automatically resets
 *   and triggers ESP-IDF OTA rollback without manual button press!
 * ---------------------------------------------------------------------------- */
    .align 4
    .global hal_wdt_arm_20s
    .type hal_wdt_arm_20s, @function
hal_wdt_arm_20s:
    entry   sp, 16
    movi    a4, TIMG0_BASE
    movi    a5, RTC_WDT_UNLOCK
    s32i    a5, a4, TIMG_WDTWPROTECT_OFF
    memw
    movi    a6, 0x9C400000          /* prescaler = 40000 -> 2 kHz */
    s32i    a6, a4, TIMG_WDTCONFIG1_OFF
    movi    a6, 40000               /* 20 seconds */
    s32i    a6, a4, TIMG_WDTCONFIG2_OFF
    movi    a6, 0xE003B000          /* EN | STG0=sys_reset | PRO/APP reset */
    s32i    a6, a4, TIMG_WDTCONFIG0_OFF
    movi    a6, 1
    s32i    a6, a4, TIMG_WDTFEED_OFF
    memw
    movi    a6, 0
    s32i    a6, a4, TIMG_WDTWPROTECT_OFF
    retw.n
    .size hal_wdt_arm_20s, .-hal_wdt_arm_20s

    .align 4
    .global hal_wdt_feed
    .type hal_wdt_feed, @function
hal_wdt_feed:
    entry   sp, 16
    movi    a4, TIMG0_BASE
    movi    a5, RTC_WDT_UNLOCK
    s32i    a5, a4, TIMG_WDTWPROTECT_OFF
    movi    a6, 1
    s32i    a6, a4, TIMG_WDTFEED_OFF
    movi    a6, 0
    s32i    a6, a4, TIMG_WDTWPROTECT_OFF
    memw
    retw.n
    .size hal_wdt_feed, .-hal_wdt_feed


/* ----------------------------------------------------------------------------
 * u32 hal_millis(void)
 *   Reads ESP32-S3 SYSTIMER UNIT0 (16 MHz -> divide by 16000) -> ms in a2.
 * ---------------------------------------------------------------------------- */
    .align 4
    .global hal_millis
    .type hal_millis, @function
hal_millis:
    entry   sp, 32

    movi    a4, SYSTIMER_BASE
    movi    a8, 0x40000000          /* TIMER_UNIT0_UPDATE (bit 30) */
    s32i    a8, a4, SYSTIMER_UNIT0_OP_OFF
    memw

    /* Wait for TIMER_UNIT0_VALUE_VALID (bit 29) */
    movi    a9, 1000
.Lms_wait:
    l32i    a8, a4, SYSTIMER_UNIT0_OP_OFF
    bbsi    a8, 29, .Lms_read
    addi    a9, a9, -1
    bnez    a9, .Lms_wait

.Lms_read:
    l32i    a10, a4, SYSTIMER_UNIT0_HI_OFF   /* hi (20 bits) */
    l32i    a11, a4, SYSTIMER_UNIT0_LO_OFF   /* lo (32 bits) */
    movi    a12, 16000                       /* 16 MHz / 16000 = 1 kHz (ms) */
    call8   xt_udiv64_32
    mov     a2, a10
    retw.n
    .size hal_millis, .-hal_millis


/* ----------------------------------------------------------------------------
 * void hal_delay_ms(u32 ms)
 *   a2 = milliseconds to busy-wait via hal_millis().
 * ---------------------------------------------------------------------------- */
    .align 4
    .global hal_delay_ms
    .type hal_delay_ms, @function
hal_delay_ms:
    entry   sp, 32
    beqz    a2, .Ldly_done
    call8   hal_millis
    mov     a4, a10                 /* start_ms */
.Ldly_loop:
    call8   hal_millis
    sub     a8, a10, a4
    bgeu    a2, a8, .Ldly_loop      /* wait strictly > ms so ms=1 is at least 1.0 ms */
.Ldly_done:
    retw.n
    .size hal_delay_ms, .-hal_delay_ms


/* ----------------------------------------------------------------------------
 * void hal_reboot(void)
 *   Triggers ESP32-S3 full software system reset via RTC_CNTL_OPTIONS0_REG.
 * ---------------------------------------------------------------------------- */
    .align 4
    .global hal_reboot
    .type hal_reboot, @function
hal_reboot:
    entry   sp, 16
    movi    a4, RTC_CNTL_BASE
    l32i    a5, a4, 0
    movi    a6, 0x80000000          /* SW_SYS_RST (bit 31) */
    or      a5, a5, a6
    s32i    a5, a4, 0
    memw
.Lreb_spin:
    j       .Lreb_spin
    .size hal_reboot, .-hal_reboot
