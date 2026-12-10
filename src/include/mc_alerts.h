#ifndef MC_ALERTS_H
#define MC_ALERTS_H
#include "mc_core.h"

/* Omit code and state entirely from repeaters and unverified targets. */
#if defined(ARCH_ARM) && defined(ROLE_COMPANION) && defined(TARGET_BOARD_T096)
#define MC_ALERT_FEATURE 1
#endif

#ifdef MC_ALERT_FEATURE
#define MC_ALERT_CFG_LEN 7u
#define MC_ALERT_WIRE_BOARD MCRS_BOARD_HELTEC_T096
#define MC_ALERT_EXT_LED 1
#define MC_ALERT_TINY 1
void mc_alert_board_tiny_start(u8 mode);
u32 mc_alert_board_now(void);
void mc_alert_rx_dwell(u32 budget_ms, void (*delay_ms)(u32));
#define MC_ALERT_MAX_LAYOUT 2u
void mc_alert_store_load_v2(const char *hex);
u32 mc_alert_board_light_allowed(void);
void mc_alert_board_ext_led(u8 on);
u32 mc_alert_board_ext_stopped(void);
#define MC_ALERT_OUTPUTS 7u /* board LED + optional external passive piezo, single or bridge */
extern u8 mc_alert_config[MC_ALERT_CFG_LEN];
void mc_alert_store_native(u8 yes);
u32 mc_alert_store_take_pending(void);
void mc_alert_store_poll(NodeState *node, const FlashOps *fl, u32 base, u8 *scratch);
void mc_alert_store_load(const char *hex);
u32 mc_alert_store_enabled(void);
void mc_alert_store_committed(void);
u32 mc_alert_command(NodeState *node, const u8 *in, u32 len, u8 *out, u32 cap);
void mc_alert_dm(const NodeState *node);
#ifdef MC_ALERT_TINY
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
extern u8 g_comp_ble_sync_pending; /* cleared by SoftDevice glue on disconnect */
void mc_alert_ble_sync_request(u32 now, u32 (*send)(const u8 *, u32));
u32 mc_alert_ble_sync_poll(u32 now, u32 (*send)(const u8 *, u32));
u32 mc_alert_focus_command(const NodeState *node, const u8 *in, u32 len, u8 *out, u32 cap);
#endif
void mc_alert_silence(void);
void mc_alert_tick(u32 now);
u32 mc_alert_wait(u32 now);  /* zero: inactive; otherwise next edge, milliseconds */
void mc_alert_set_tx_led(u32 on);
void mc_alert_board_led(u32 on);
void mc_alert_board_tone(u8 mode, u32 duration_ms);
#endif
#endif
