/* ============================================================================
 * MeshCore Pure Assembly (RV32IMAC) — ESP32-C6 Watchdogs, SYSTIMER & Reboot
 * Peripherals (verified against ESP32-C6 SVD / esp32c6 PAC):
 *   LP_WDT   = 0x600B1C00 (WDTCONFIG0=0x00, WDTWPROTECT=0x18, SWD_CONF=0x1C, SWD_WPROTECT=0x20)
 *   TIMG0    = 0x60008000 (WDTCONFIG0=0x48, WDTWPROTECT=0x64)
 *   TIMG1    = 0x60009000 (WDTCONFIG0=0x48, WDTWPROTECT=0x64)
 *   SYSTIMER = 0x6000A000 (16 MHz; CONF=0x00, UNIT0_OP=0x04, HI=0x40, LO=0x44)
 *   PCR      = 0x60096000 (SYSTIMER_CONF=0x54)
 *   LP_AON   = 0x600B1000 (SYS_CFG=0x34, bit31 = HPSYS_SW_RESET)
 * ============================================================================ */

.equ LP_WDT_BASE,               0x600B1C00
.equ LP_WDT_CONFIG0,            0x00
.equ LP_WDT_WPROTECT,           0x18
.equ LP_WDT_SWD_CONF,           0x1C
.equ LP_WDT_SWD_WPROTECT,       0x20

.equ TIMG0_BASE,                0x60008000
.equ TIMG1_BASE,                0x60009000
.equ TIMG_WDT_CONFIG0,          0x48
.equ TIMG_WDT_WPROTECT,         0x64

.equ WDT_WKEY,                  0x50D83AA1

.equ PCR_BASE,                  0x60096000
.equ PCR_SYSTIMER_CONF,         0x54

.equ SYSTIMER_BASE,             0x6000A000
.equ SYSTIMER_CONF,             0x00
.equ SYSTIMER_UNIT0_OP,         0x04
.equ SYSTIMER_UNIT0_HI,         0x40
.equ SYSTIMER_UNIT0_LO,         0x44

.equ LP_AON_BASE,               0x600B1000
.equ LP_AON_SYS_CFG,            0x34

/* ----------------------------------------------------------------------------
 * void hal_wdt_disable()
 *   Disables LP_WDT, LP SWD (super watchdog), TIMG0_WDT, and TIMG1_WDT.
 * ---------------------------------------------------------------------------- */
.section .text.hal_wdt_disable, "ax", @progbits
.balign 4
.globl hal_wdt_disable
.type hal_wdt_disable, @function
hal_wdt_disable:
    li      t1, WDT_WKEY

    /* Disable LP_WDT */
    li      t0, LP_WDT_BASE
    sw      t1, LP_WDT_WPROTECT(t0)
    sw      zero, LP_WDT_CONFIG0(t0)
    sw      zero, LP_WDT_WPROTECT(t0)

    /* Disable Super Watchdog (SWD): set SWD_AUTO_FEED_EN (bit18) | SWD_DISABLE (bit30) */
    sw      t1, LP_WDT_SWD_WPROTECT(t0)
    lw      t2, LP_WDT_SWD_CONF(t0)
    li      t3, ((1 << 18) | (1 << 30))
    or      t2, t2, t3
    sw      t2, LP_WDT_SWD_CONF(t0)
    sw      zero, LP_WDT_SWD_WPROTECT(t0)

    /* Disable TIMG0 WDT */
    li      t0, TIMG0_BASE
    sw      t1, TIMG_WDT_WPROTECT(t0)
    sw      zero, TIMG_WDT_CONFIG0(t0)
    sw      zero, TIMG_WDT_WPROTECT(t0)

    /* Disable TIMG1 WDT */
    li      t0, TIMG1_BASE
    sw      t1, TIMG_WDT_WPROTECT(t0)
    sw      zero, TIMG_WDT_CONFIG0(t0)
    sw      zero, TIMG_WDT_WPROTECT(t0)

    ret
.size hal_wdt_disable, .-hal_wdt_disable

/* ----------------------------------------------------------------------------
 * void hal_systimer_init()
 *   Enables SYSTIMER peripheral clock and unit0 counter (16 MHz).
 * ---------------------------------------------------------------------------- */
.section .text.hal_systimer_init, "ax", @progbits
.balign 4
.globl hal_systimer_init
.type hal_systimer_init, @function
hal_systimer_init:
    /* Enable SYSTIMER APB clock in PCR */
    li      t0, PCR_BASE
    lw      t1, PCR_SYSTIMER_CONF(t0)
    ori     t1, t1, 1                   /* SYSTIMER_CLK_EN */
    andi    t1, t1, ~2                  /* clear SYSTIMER_RST_EN */
    sw      t1, PCR_SYSTIMER_CONF(t0)

    /* Enable UNIT0 work + register clock in SYSTIMER.CONF */
    li      t0, SYSTIMER_BASE
    lw      t1, SYSTIMER_CONF(t0)
    li      t2, ((1 << 31) | (1 << 30))
    or      t1, t1, t2
    sw      t1, SYSTIMER_CONF(t0)
    ret
.size hal_systimer_init, .-hal_systimer_init

/* ----------------------------------------------------------------------------
 * u32 hal_millis()
 *   Reads 52-bit SYSTIMER unit0 (16 MHz), shifts right by 4 (microseconds),
 *   and divides 64-bit microseconds by 1000 to return milliseconds in a0.
 * ---------------------------------------------------------------------------- */
.section .text.hal_millis, "ax", @progbits
.balign 4
.globl hal_millis
.type hal_millis, @function
hal_millis:
    li      t0, SYSTIMER_BASE
    li      t1, (1 << 30)               /* TIMER_UNIT0_UPDATE */
    sw      t1, SYSTIMER_UNIT0_OP(t0)

    /* Wait until bit 29 (TIMER_UNIT0_VALUE_VALID) is set */
    li      t2, (1 << 29)
.Lms_wait:
    lw      t1, SYSTIMER_UNIT0_OP(t0)
    and     t1, t1, t2
    beqz    t1, .Lms_wait

    lw      a5, SYSTIMER_UNIT0_HI(t0)   /* high 20 bits */
    lw      a4, SYSTIMER_UNIT0_LO(t0)   /* low 32 bits */
    li      t3, 0x000FFFFF
    and     a5, a5, t3

    /* Convert 16 MHz ticks to microseconds: (a5:a4) >>= 4 */
    srli    a4, a4, 4
    slli    t3, a5, 28
    or      a4, a4, t3
    srli    a5, a5, 4

    /* Divide 64-bit microseconds (a5:a4) by 1000 -> milliseconds in a0 */
    li      t0, 1000
    beqz    a5, .Lms_fast32

    li      a0, 0                       /* quotient */
    li      a6, 0                       /* remainder */
    li      t6, 64
.Lms_div64:
    srli    t1, a5, 31
    slli    a6, a6, 1
    or      a6, a6, t1
    srli    t2, a4, 31
    slli    a5, a5, 1
    or      a5, a5, t2
    slli    a4, a4, 1
    slli    a0, a0, 1
    bltu    a6, t0, .Lms_div_next
    sub     a6, a6, t0
    ori     a0, a0, 1
.Lms_div_next:
    addi    t6, t6, -1
    bnez    t6, .Lms_div64
    ret

.Lms_fast32:
    divu    a0, a4, t0
    ret
.size hal_millis, .-hal_millis

/* ----------------------------------------------------------------------------
 * void hal_delay_ms(u32 ms)
 *   Busy-waits using hal_millis() for `a0` milliseconds.
 * ---------------------------------------------------------------------------- */
.section .text.hal_delay_ms, "ax", @progbits
.balign 4
.globl hal_delay_ms
.type hal_delay_ms, @function
hal_delay_ms:
    beqz    a0, .Ldly_done
    addi    sp, sp, -16
    sw      ra, 12(sp)
    sw      s0, 8(sp)
    sw      s1, 4(sp)

    mv      s0, a0                      /* duration */
    call    hal_millis
    mv      s1, a0                      /* start */
.Ldly_loop:
    call    hal_millis
    sub     t0, a0, s1
    bltu    t0, s0, .Ldly_loop

    lw      ra, 12(sp)
    lw      s0, 8(sp)
    lw      s1, 4(sp)
    addi    sp, sp, 16
.Ldly_done:
    ret
.size hal_delay_ms, .-hal_delay_ms

/* ----------------------------------------------------------------------------
 * void hal_reboot()
 *   Triggers ESP32-C6 HP system software reset via LP_AON.SYS_CFG[31].
 * ---------------------------------------------------------------------------- */
.section .text.hal_reboot, "ax", @progbits
.balign 4
.globl hal_reboot
.type hal_reboot, @function
hal_reboot:
    li      t0, LP_AON_BASE
    lw      t1, LP_AON_SYS_CFG(t0)
    li      t2, (1 << 31)
    or      t1, t1, t2
    sw      t1, LP_AON_SYS_CFG(t0)
.Lreb_halt:
    j       .Lreb_halt
.size hal_reboot, .-hal_reboot
