/* ============================================================================
 * MeshCore Pure Xtensa LX7 Assembly — ESP32-S3 Bare-Metal Startup (IRAM)
 * Entry `_start`: initializes Windowed ABI (PS.WOE=1), stack at 0x3FCE0000,
 * zeroes .bss, disables watchdogs, calls board_init() then app_main().
 * ============================================================================ */

    .section .iram0.text, "ax"
    .align 4
    .global _start
    .type _start, @function
_start:
    /* Reset register window state before enabling PS.WOE=1 */
    movi    a8, 0
    wsr     a8, windowbase
    rsync
    movi    a8, 1
    wsr     a8, windowstart
    rsync

    /* Set PS: WOE=1 (bit 18), UM=1 (bit 5), INTLEVEL=0 -> 0x00040020 */
    movi    a8, 0x00040020
    wsr     a8, ps
    rsync

    /* Set initial stack pointer in DRAM (0x3FCE0000 - 32B save area) */
    movi    a1, _stack_top
    addi    a1, a1, -32
    movi    a0, 0                   /* terminate call backtrace */

    /* Zero .bss section (_bss_start .. _bss_end, 4-byte aligned) */
    movi    a8, _bss_start
    movi    a9, _bss_end
    movi    a10, 0
.Lbss_zero:
    bgeu    a8, a9, .Lbss_done
    s32i    a10, a8, 0
    addi    a8, a8, 4
    j       .Lbss_zero
.Lbss_done:

    /* Disable RTC, TIMG0, TIMG1 watchdogs and start SYSTIMER (IRAM -> IROM via callx8) */
    movi    a8, hal_wdt_disable
    callx8  a8

    /* Initialize board hardware (VEXT, GPIO, SPI2, FEM, serial, display) */
    movi    a8, board_init
    callx8  a8

    /* Enter MeshCore role application (app_repeater.S or app_companion.S) */
    movi    a8, app_main
    callx8  a8

.Lhalt:
    waiti   0
    j       .Lhalt
    .size _start, .-_start
