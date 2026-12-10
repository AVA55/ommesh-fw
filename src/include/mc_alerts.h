#ifndef MC_ALERTS_H
#define MC_ALERTS_H
#include "mc_core.h"

/* Companion sound & light alerts across all 10 boards (ARM, Xtensa, RV32).
 * Omitted completely from repeaters and generic unit builds without ROLE_COMPANION. */
#if defined(ROLE_COMPANION)
#if defined(ARCH_ARM)
#if defined(TARGET_BOARD_T096)
#define MC_ALERT_FEATURE        1
#define MC_ALERT_WIRE_BOARD     MCRS_BOARD_HELTEC_T096
#define MC_ALERT_PIEZO_A        31u /* P3-3 / D31 (P0.31) */
#define MC_ALERT_PIEZO_B        29u /* P3-4 / D29 (P0.29) */
#define MC_ALERT_EXT_LED        1
#define MC_ALERT_EXT_LED_PIN    45u /* P3-7 / D45 (P1.13) */
#define MC_ALERT_OUTPUTS        7u
#elif defined(TARGET_BOARD_T114)
#define MC_ALERT_FEATURE        1
#define MC_ALERT_WIRE_BOARD     MCRS_BOARD_HELTEC_T114
#define MC_ALERT_PIEZO_A        31u /* P2-10 / D31 (P0.31) */
#define MC_ALERT_PIEZO_B        29u /* P2-11 / D29 (P0.29) */
#define MC_ALERT_EXT_LED        1
#define MC_ALERT_EXT_LED_PIN    30u /* P2-12 / D30 (P0.30) */
#define MC_ALERT_OUTPUTS        7u
#elif defined(TARGET_BOARD_PROMICRO)
#define MC_ALERT_FEATURE        1
#define MC_ALERT_WIRE_BOARD     MCRS_BOARD_PROMICRO
#define MC_ALERT_PIEZO_A        38u /* Pin 12 / 106 (P1.06, upstream PIN_MSG_TONE) */
#define MC_ALERT_PIEZO_B        24u /* Pin 8  / 024 (P0.24) */
#define MC_ALERT_EXT_LED        1
#define MC_ALERT_EXT_LED_PIN    39u /* Mid pad / 107 (P1.07) */
#define MC_ALERT_OUTPUTS        7u
#elif defined(TARGET_BOARD_T_ECHO)
#define MC_ALERT_FEATURE        1
#define MC_ALERT_WIRE_BOARD     MCRS_BOARD_T_ECHO
#define MC_ALERT_PIEZO_A        6u  /* CN1-9 / P0.06 (matches T-ECHO-BEEP IO9) */
#define MC_ALERT_PIEZO_B        39u /* CN1-7 / P1.07 */
#define MC_ALERT_EXT_LED        1
#define MC_ALERT_EXT_LED_PIN    38u /* CN1-6 / P1.06 */
#define MC_ALERT_OUTPUTS        7u
#elif defined(TARGET_BOARD_MESH_POCKET)
#define MC_ALERT_FEATURE        1
#define MC_ALERT_WIRE_BOARD     MCRS_BOARD_HELTEC_MESH_POCKET
#define MC_ALERT_PIEZO_A        7u  /* Internal P1-5 / P0.07 */
#define MC_ALERT_PIEZO_B        6u  /* Internal P1-6 / P0.06 */
#define MC_ALERT_OUTPUTS        7u
#endif
#elif defined(ARCH_XTENSA)
#if defined(TARGET_BOARD_HELTEC_V3)
#define MC_ALERT_FEATURE        1
#define MC_ALERT_WIRE_BOARD     MCRS_BOARD_HELTEC_V3
#define MC_ALERT_PIEZO_A        4u  /* J3-15 / GPIO4 */
#define MC_ALERT_PIEZO_B        6u  /* J3-17 / GPIO6 */
#define MC_ALERT_EXT_LED        1
#define MC_ALERT_EXT_LED_PIN    7u  /* J3-18 / GPIO7 */
#define MC_ALERT_OUTPUTS        7u
#elif defined(TARGET_BOARD_HELTEC_V4)
#define MC_ALERT_FEATURE        1
#define MC_ALERT_WIRE_BOARD     MCRS_BOARD_HELTEC_V4
#define MC_ALERT_PIEZO_A        4u  /* J3-15 / GPIO4 (same piezo pins as V3) */
#define MC_ALERT_PIEZO_B        6u  /* J3-17 / GPIO6 */
#define MC_ALERT_EXT_LED        1
#define MC_ALERT_EXT_LED_PIN    47u /* J2-13 / GPIO47 */
#define MC_ALERT_OUTPUTS        7u
#elif defined(TARGET_BOARD_T3S3)
#define MC_ALERT_FEATURE        1
#define MC_ALERT_WIRE_BOARD     MCRS_BOARD_T3S3
#define MC_ALERT_PIEZO_A        15u /* JP2-12 / GPIO15 */
#define MC_ALERT_PIEZO_B        16u /* JP2-13 / GPIO16 */
#define MC_ALERT_EXT_LED        1
#define MC_ALERT_EXT_LED_PIN    47u /* JP2-7  / GPIO47 */
#define MC_ALERT_OUTPUTS        7u
#elif defined(TARGET_BOARD_HELTEC_PAPER)
#define MC_ALERT_FEATURE        1
#define MC_ALERT_WIRE_BOARD     MCRS_BOARD_HELTEC_PAPER
#define MC_ALERT_PIEZO_A        0xFFu
#define MC_ALERT_PIEZO_B        0xFFu
#define MC_ALERT_OUTPUTS        1u  /* Onboard orange LED (GPIO18) only; no side GPIO header */
#endif
#elif defined(ARCH_RV32)
#if defined(TARGET_BOARD_XIAO_C6)
#define MC_ALERT_FEATURE        1
#define MC_ALERT_WIRE_BOARD     MCRS_BOARD_XIAO_C6
#define MC_ALERT_PIEZO_A        16u /* D6 / GPIO16 */
#define MC_ALERT_PIEZO_B        17u /* D7 / GPIO17 */
#define MC_ALERT_EXT_LED        1
#define MC_ALERT_EXT_LED_PIN    22u /* D4 / GPIO22 (avoid if I2C sensor on D4/D5) */
#define MC_ALERT_OUTPUTS        7u
#endif
#endif
#endif /* ROLE_COMPANION */

#ifdef MC_ALERT_FEATURE
#define MC_ALERT_CFG_LEN 7u
#define MC_ALERT_HAS_PIEZO ((MC_ALERT_OUTPUTS & 6u) != 0u)
#define MC_ALERT_TINY 1
#if defined(ARCH_ARM)
#define MC_ALERT_HW_SEQ 1 /* nRF52840 PWM1/PWM2 EasyDMA autonomous sequencer */
#else
#define MC_ALERT_HW_SEQ 0 /* ESP32-S3 / ESP32-C6 LEDC hardware PWM + tick sequencer */
#endif
#ifdef MC_ALERT_EXT_LED
#define MC_ALERT_MAX_LAYOUT 2u
void mc_alert_store_load_v2(const char *hex);
u32 mc_alert_board_light_allowed(void);
void mc_alert_board_ext_led(u8 on);
u32 mc_alert_board_ext_stopped(void);
#else
#define MC_ALERT_MAX_LAYOUT 1u
#endif
void mc_alert_board_tiny_start(u8 mode);
void mc_alert_board_freq(u8 mode, u32 freq_hz);
u32 mc_alert_board_now(void);
void mc_alert_rx_dwell(u32 budget_ms, void (*delay_ms)(u32));
extern u8 mc_alert_config[MC_ALERT_CFG_LEN];
void mc_alert_store_native(u8 yes);
u32 mc_alert_store_take_pending(void);
void mc_alert_store_poll(NodeState *node, const FlashOps *fl, u32 base, u8 *scratch);
void mc_alert_store_load(const char *hex);
u32 mc_alert_store_enabled(void);
void mc_alert_store_committed(void);
u32 mc_alert_command(NodeState *node, const u8 *in, u32 len, u8 *out, u32 cap);
void mc_alert_dm(const NodeState *node);
u32 mc_alert_for_peer(const NodeState *node, const u8 *key);
u32 mc_alert_group(const NodeState *node, const u8 *body, u32 len, u32 channel);
void mc_alert_clear_focus(void);
#define MC_ALERT_REPEAT_MAX_MINUTES 1440u
extern u16 mc_alert_repeat_minutes;
void mc_alert_load_repeat(const char *hex);
void mc_alert_repeat_tick(const NodeState *node, u32 connected);
u32 mc_alert_repeat_command(const u8 *in, u32 len, u8 *out, u32 cap);
void mc_alert_queue_mark_latest(void);
u32 mc_alert_queue_waiting(void);
extern u8 g_comp_ble_sync_pending; /* cleared by BLE glue on disconnect */
void mc_alert_ble_sync_request(u32 now, u32 (*send)(const u8 *, u32));
u32 mc_alert_ble_sync_poll(u32 now, u32 (*send)(const u8 *, u32));
u32 mc_alert_focus_command(const NodeState *node, const u8 *in, u32 len, u8 *out, u32 cap);
void mc_alert_silence(void);
void mc_alert_tick(u32 now);
u32 mc_alert_wait(u32 now);  /* zero: inactive; otherwise next edge, milliseconds */
void mc_alert_set_tx_led(u32 on);
void mc_alert_board_led(u32 on);
void mc_alert_board_tone(u8 mode, u32 duration_ms);
#endif
#endif
