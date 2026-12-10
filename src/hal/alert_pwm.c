/* nRF52840 PWM1 EasyDMA. Fixed Heltec accessory profiles (external passive
 * piezo only). Individual channels use one wave counter, opposite polarity and
 * the same 50% compare. No sample IRQs, CPU bit-banging or busy waits.
 * Register offsets per nRF52840 Product Specification, PWM section.
 * SEQEND0->STOP and equal-low GPIO OUT latches bound each burst even if the
 * main loop is delayed. EasyDMA samples must reside in aligned RAM. */
#include "mc_alerts.h"
#ifdef MC_ALERT_FEATURE
#define PIEZO_A 31u /* P0.31 */
#define PIEZO_B 29u /* P0.29 */

#ifdef MC_ALERT_TEST_REGS
extern volatile u32 mc_alert_test_regs[];
#define PWM1_REG(off) mc_alert_test_regs[(off)/4u]
#define hal_gpio_cfg_out mc_alert_test_gpio
#else
#define PWM1_REG(off) (*(volatile u32 *)(uintptr_t)(0x40021000u + (off)))
#endif
#define DISCONNECTED 0x80000000u
extern void hal_gpio_cfg_out(u32 pin, u32 initial_level);

#ifdef MC_ALERT_EXT_LED
/* Heltec T096 expansion header P3-7 = nRF P1.13 (D45), active-high
 * resistor + external LED to GND. Never use T-Echo's QSPI on this pin.
 * A quiet/disabled pin is not a low-driving output: DIR=input,
 * INPUT=disconnect, PULL=disabled, SENSE=disabled (nRF52840 reset config).
 * No write at startup, in onboard-only mode, or on unrelated TX changes. */
#ifdef MC_ALERT_TEST_REGS
extern volatile u32 mc_alert_test_ext_cnf;
extern volatile u32 mc_alert_test_ext_regs[];
#define EXT_PIN_CNF mc_alert_test_ext_cnf
#define PWM2_REG(off) mc_alert_test_ext_regs[(off)/4u]
#else
#define EXT_PIN_CNF (*(volatile u32 *)(uintptr_t)(0x50000300u + 0x700u + 13u*4u))
#define PWM2_REG(off) (*(volatile u32 *)(uintptr_t)(0x40022000u + (off)))
#endif

/* PWM EasyDMA common format, falling-edge polarity, compare=TOP/0 for
 * static high/low. 16 MHz / 128 / 125 = 1000 Hz, so 500 periods are 500ms.
 * The final low sample lets SEQEND0->STOP terminate independently of the
 * main loop, including while SX1262 TX blocks. Dedicated PWM2; no IRQs. */
static volatile u16 ext_samples[4] __attribute__((aligned(4))) = {
    0x8000u | 125u, 0x8000u, 0x8000u | 125u, 0x8000u
};
u32 mc_alert_board_ext_stopped(void) { return PWM2_REG(0x104) != 0u; }

void mc_alert_board_ext_led(u8 on) {
    if (!on) {
        EXT_PIN_CNF = 2u;      /* Fail dark immediately, including explicit SILENCE. */
        if (!mc_alert_board_ext_stopped()) {
            PWM2_REG(0x004) = 1u; /* STOP completes after the ≤1ms current period. */
#ifndef MC_ALERT_TEST_REGS
            for (u32 budget = 32768u; budget && !mc_alert_board_ext_stopped(); --budget) {}
#endif
        }
        PWM2_REG(0x500) = 0u; /* ENABLE; hard-off fallback always terminates. */
        PWM2_REG(0x560) = DISCONNECTED;
        return;
    }
    hal_gpio_cfg_out(45u, 0u); /* GPIO idle remains dark if sequence stops. */
    PWM2_REG(0x560) = 45u;
    PWM2_REG(0x564) = PWM2_REG(0x568) = PWM2_REG(0x56c) = DISCONNECTED;
    PWM2_REG(0x104) = 0u;     /* EVENTS_STOPPED */
    PWM2_REG(0x504) = 0u;     /* Up counter */
    PWM2_REG(0x508) = 125u;   /* COUNTERTOP */
    PWM2_REG(0x50c) = 7u;     /* PRESCALER: /128 */
    PWM2_REG(0x510) = 0u;     /* DECODER: common, refresh count */
    PWM2_REG(0x514) = 0u;     /* LOOP disabled */
    PWM2_REG(0x200) = 1u;     /* SHORTS.SEQEND0_STOP */
    PWM2_REG(0x520) = (u32)(uintptr_t)ext_samples;
    PWM2_REG(0x524) = 4u;
    PWM2_REG(0x528) = 499u;
    PWM2_REG(0x52c) = 0u;
    PWM2_REG(0x500) = 1u;
    __asm__ volatile ("dmb" ::: "memory");
    PWM2_REG(0x008) = 1u;    /* TASKS_SEQSTART[0] */
}
#endif

/* A zero COMPARE actually drives low only with FallingEdge polarity. */
#define PWM_LOW 0x8000u

/* 1 MHz / 500 = 2 kHz. A and B have opposite polarity, not staggered writes.
 * A second, zero-duty individual sample terminates the wave before STOP. */
static volatile u16 samples[8] __attribute__((aligned(4))) =
    {250u, 0x8000u | 250u, PWM_LOW, PWM_LOW, PWM_LOW, PWM_LOW, PWM_LOW, PWM_LOW};
static u8 claimed;

static void tone_stop(void) {
    if (!claimed) return;
#ifdef MC_ALERT_TINY
    /* STOP is asynchronous. A natural sequence end may already have set
     * STOPPED; otherwise wait for at most a bounded sub-ms-scale poll.
     * If the clock/peripheral fails, force low by disabling and detaching. */
    if (!PWM1_REG(0x104)) {
        PWM1_REG(0x004) = 1u;
#ifndef MC_ALERT_TEST_REGS
        for (u32 budget = 8192u; budget && !PWM1_REG(0x104); --budget) {}
#endif
    }
#else
    PWM1_REG(0x004) = 1u;
#endif
    PWM1_REG(0x500) = 0u;
    PWM1_REG(0x560) = DISCONNECTED;
    PWM1_REG(0x564) = DISCONNECTED;
    claimed = 0u;
}

static void tone_pins(u8 mode) {
    /* Do not touch B in single-ended mode or claim any pins on quiet boot. */
    hal_gpio_cfg_out(PIEZO_A, 0);
    if (mode == 2u) hal_gpio_cfg_out(PIEZO_B, 0);
    PWM1_REG(0x560) = PIEZO_A;
    PWM1_REG(0x564) = (mode == 2u) ? PIEZO_B : DISCONNECTED;
    PWM1_REG(0x568) = DISCONNECTED;
    PWM1_REG(0x56c) = DISCONNECTED;
#ifdef MC_ALERT_TINY
    PWM1_REG(0x104) = 0u; /* New sequence owns the next STOPPED event. */
#endif
    PWM1_REG(0x500) = 1u; /* ENABLE */
    PWM1_REG(0x504) = 0u; /* up counter */
}

void mc_alert_board_tone(u8 mode, u32 duration_ms) {
    tone_stop();
    if ((mode != 1u && mode != 2u) || !duration_ms) return;
    if (duration_ms > 100u) duration_ms = 100u;
    tone_pins(mode);
    PWM1_REG(0x508) = 500u; /* COUNTERTOP */
    PWM1_REG(0x50c) = 4u; /* PRESCALER: 16MHz / 16 */
    PWM1_REG(0x510) = 2u; /* DECODER: individual, refresh count */
    PWM1_REG(0x514) = 0u; /* LOOP disabled */
    PWM1_REG(0x200) = 1u; /* SHORTS.SEQEND0_STOP */
    PWM1_REG(0x520) = (u32)(uintptr_t)samples;
    PWM1_REG(0x524) = 8u; /* SEQ[0].CNT counts halfwords */
    PWM1_REG(0x528) = 2u * duration_ms - 1u; /* extra periods */
    PWM1_REG(0x52c) = 0u; /* ENDDELAY */
    __asm__ volatile ("dmb" ::: "memory");
    PWM1_REG(0x008) = 1u; /* TASKS_SEQSTART[0] */
    claimed = 1u;
}
#ifdef MC_ALERT_TINY
/* WaveForm decode uses channels A/B and a TOP in each four-halfword
 * sample. With LOOP=1 the peripheral chains sequence 0 then sequence 1.
 * REFRESH rates differ between sequences. Each ends in a zero-duty sample;
 * sequence 0's zero lasts the gap, sequence 1's zero is already safe when
 * LOOPSDONE->STOP releases both pins to their low OUT latch.
 * 115*7645/16MHz = 54.948 ms; 115*6261/16MHz = 45.001 ms;
 * 176*6811/16MHz = 74.921 ms. Neither RF nor flash can skip the second tone. */
static volatile u16 tiny0[8] __attribute__((aligned(4))) =
    {3822u, 0x8000u | 3822u, PWM_LOW, 7645u, PWM_LOW, PWM_LOW, PWM_LOW, 6261u};
static volatile u16 tiny1[8] __attribute__((aligned(4))) =
    {3405u, 0x8000u | 3405u, PWM_LOW, 6811u, PWM_LOW, PWM_LOW, PWM_LOW, 6811u};

void mc_alert_board_tiny_start(u8 mode) {
    tone_stop();
    if (mode != 1u && mode != 2u) return;
    tone_pins(mode);
    PWM1_REG(0x50c) = 0u;   /* 16 MHz */
    PWM1_REG(0x510) = 3u;   /* WaveForm */
    PWM1_REG(0x514) = 1u;   /* one complete pair */
    PWM1_REG(0x200) = 16u;  /* LOOPSDONE_STOP */
    PWM1_REG(0x520) = (u32)(uintptr_t)tiny0;
    PWM1_REG(0x524) = 8u;
    PWM1_REG(0x528) = 114u;
    PWM1_REG(0x52c) = 0u;
    PWM1_REG(0x540) = (u32)(uintptr_t)tiny1;
    PWM1_REG(0x544) = 8u;
    PWM1_REG(0x548) = 175u;
    PWM1_REG(0x54c) = 0u;
    __asm__ volatile ("dmb" ::: "memory");
    PWM1_REG(0x008) = 1u;
    claimed = 1u;
}
#endif
#endif
