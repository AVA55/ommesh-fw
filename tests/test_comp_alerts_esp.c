/* Cross-ISA ESP32-S3 (Xtensa) & ESP32-C6 (RV32) companion alert verification:
 * real MCRS protocol/core, real LEDC/GPIO-matrix register writes (mock MMIO),
 * Tiny 3000/3367 Hz & 2x500 ms ext LED timing, and native MCRS flash persistence. */
#include "mc_comp.h"
#include "mc_alerts.h"
#include "test_harness.h"

#if defined(TARGET_BOARD_HELTEC_V3)
#define BID BOARD_HELTEC_V3
#define OTHER_BID BOARD_HELTEC_V4
#elif defined(TARGET_BOARD_HELTEC_V4)
#define BID BOARD_HELTEC_V4
#define OTHER_BID BOARD_HELTEC_V3
#elif defined(TARGET_BOARD_T3S3)
#define BID BOARD_T3S3
#define OTHER_BID BOARD_HELTEC_V4
#elif defined(TARGET_BOARD_HELTEC_PAPER)
#define BID BOARD_HELTEC_PAPER
#define OTHER_BID BOARD_HELTEC_V4
#elif defined(TARGET_BOARD_XIAO_C6)
#define BID BOARD_XIAO_C6
#define OTHER_BID BOARD_HELTEC_V4
#else
#error "Unsupported ESP board in test_comp_alerts_esp.c"
#endif

#if defined(ARCH_XTENSA)
#define EXP_SIG_GPIO  256u
#define EXP_SIG_LEDC  73u
#define EXP_INV_BIT   (1u << 9)
#define EXP_CONF_OFF  0x00D0u
#define EXP_DIV_SHIFT 4u
#else
#define EXP_SIG_GPIO  128u
#define EXP_SIG_LEDC  0u
#define EXP_INV_BIT   (1u << 8)
#define EXP_CONF_OFF  0x01F0u
#define EXP_DIV_SHIFT 5u
#endif

volatile u32 mc_alert_test_regs[0x200u / 4u];
volatile u32 mc_alert_test_gpio_out[49];
volatile u32 mc_alert_test_iomux[49];
volatile u32 mc_alert_test_gpio_en[2];
volatile u32 mc_alert_test_gpio_lv[2];
volatile u32 mc_alert_test_clk[2];

#define LREG(off) mc_alert_test_regs[(off) / 4u]

static NodeState n;
static u8 resp[300], scratch[4096];
static u32 light, master = 1u;

void mc_alert_board_led(u32 on) { light = on; }
u32 mc_alert_board_now(void) { return n.uptime_ms; }
#ifdef MC_ALERT_EXT_LED
u32 mc_alert_board_light_allowed(void) { return master; }
#endif

static u32 pin_en(u32 p) { return (mc_alert_test_gpio_en[p >> 5] >> (p & 31u)) & 1u; }
static u32 pin_lv(u32 p) { return (mc_alert_test_gpio_lv[p >> 5] >> (p & 31u)) & 1u; }

static u32 frame(const u8 *payload, u32 len) {
    u8 f[256] = {COMP_FRAME_IN, 0, 0};
    wr_le16(f + 1, (u16)len);
    memcpy(f + 3, payload, len);
    return mc_companion_handle_frame(&n, f, len + 3u, resp, sizeof(resp));
}

extern u32 mc_storage_save_pair_safe(const FlashOps *, u32, u32, const u8 *, u32);
static u8 flash[0x20000u];
static i32 rd(void *ctx, u32 a, u8 *b, u32 len) {
    (void)ctx;
    if (a > sizeof(flash) || len > sizeof(flash) - a) return MC_FL_ERR;
    memcpy(b, flash + a, len);
    return MC_FL_OK;
}
static i32 wr(void *ctx, u32 a, const u8 *b, u32 len) {
    (void)ctx;
    if (a > sizeof(flash) || len > sizeof(flash) - a) return MC_FL_ERR;
    for (u32 i = 0u; i < len; ++i) flash[a + i] &= b[i];
    return MC_FL_OK;
}
static i32 er(void *ctx, u32 a, u32 len) {
    (void)ctx;
#if defined(ARCH_RV32)
    (void)len;
    u32 elen = 4096u;
#else
    u32 elen = len;
#endif
    if (a > sizeof(flash) || elen > sizeof(flash) - a) return MC_FL_ERR;
    memset(flash + a, 255, elen);
    return MC_FL_OK;
}
static FlashOps ops = {rd, wr, er, 0};

static void test_caps_and_wire(void) {
    n.board_id = BID;
    n.role = MC_ADV_TYPE_CHAT;
    const u8 info[] = {MCRS_OPCODE, MCRS_SUB_INFO};
    CHECK_EQ(frame(info, 2u), 28u, "INFO frame size");
    u32 caps = rd_le32(resp + 12);
    CHECK(caps & MCRS_CAP_ALERTS, "advertises MCRS_CAP_ALERTS");
#ifdef MC_ALERT_EXT_LED
    CHECK(caps & MCRS_CAP_ALERTS_EXT_LED, "advertises ext LED cap");
#else
    CHECK(!(caps & MCRS_CAP_ALERTS_EXT_LED), "no ext LED cap");
#endif
#if MC_ALERT_HAS_PIEZO
    CHECK(caps & MCRS_CAP_ALERT_TINY, "advertises Tiny");
    CHECK(caps & MCRS_CAP_ALERT_FOCUS, "advertises focus");
    CHECK(caps & MCRS_CAP_ALERT_REMINDER, "advertises reminder");
#else
    CHECK(!(caps & (MCRS_CAP_ALERT_TINY | MCRS_CAP_ALERT_FOCUS | MCRS_CAP_ALERT_REMINDER)),
          "LED-only board omits piezo/tiny/focus/reminder caps");
    const u8 bad_tone[] = {MCRS_OPCODE, MCRS_SUB_ALERTS, 1u, 2u, 0u, 1u, 0u, 255u, 255u, 255u, 255u};
    CHECK_EQ(frame(bad_tone, sizeof(bad_tone)), 5u, "LED-only rejects piezo tone");
    CHECK_EQ(resp[4], 6u, "illegal argument");
    const u8 rem_get[] = {MCRS_OPCODE, MCRS_SUB_ALERT_REMINDER, 1u, 0u};
    CHECK_EQ(frame(rem_get, sizeof(rem_get)), 5u, "LED-only rejects reminder");
    CHECK_EQ(resp[4], 1u, "unsupported");
#endif
    n.role = MC_ADV_TYPE_REPEATER;
    frame(info, 2u);
    CHECK(!(rd_le32(resp + 12) & MCRS_CAP_ALERTS), "repeater never advertises alerts");
    n.role = MC_ADV_TYPE_CHAT;
    t_pass("ESP caps, role gating and LED-only validation");
}

static void test_ledc_and_ext_led(void) {
#if MC_ALERT_HAS_PIEZO
    /* Bridge Tiny preview: 0..55ms @ 3000 Hz, 55..100ms silent, 100..175ms @ 3367 Hz, 175ms off */
    u8 cmd[] = {MCRS_OPCODE, MCRS_SUB_ALERTS, MC_ALERT_MAX_LAYOUT, 2u,
                MC_ALERT_MAX_LAYOUT, 2u, 0u, 255u, 255u, 255u, 255u};
    n.uptime_ms = 1000u;
    CHECK_EQ(frame(cmd, sizeof(cmd)), 16u, "Tiny + ext LED preview");
    CHECK_EQ(LREG(EXP_CONF_OFF), (1u << 31) | 3u, "LEDC enabled on 40 MHz XTAL_CLK");
    CHECK_EQ((LREG(0xA0) >> EXP_DIV_SHIFT) & 0x3FFFFu, 13333u, "Tiny note 1 = 3000 Hz");
    CHECK_EQ(LREG(0x08), 128u << 4, "50 percent duty");
    CHECK_EQ(mc_alert_test_gpio_out[MC_ALERT_PIEZO_A], EXP_SIG_LEDC, "Piezo A -> LEDC CH0");
    CHECK_EQ(mc_alert_test_gpio_out[MC_ALERT_PIEZO_B], EXP_SIG_LEDC | EXP_INV_BIT, "Piezo B -> inverted LEDC CH0");
    CHECK_EQ(pin_en(MC_ALERT_PIEZO_A), 1u, "Piezo A enabled");
    CHECK_EQ(pin_en(MC_ALERT_PIEZO_B), 1u, "Piezo B enabled");
#ifdef MC_ALERT_EXT_LED
    CHECK_EQ(pin_en(MC_ALERT_EXT_LED_PIN), 1u, "Ext LED active at t=0");
    CHECK_EQ(pin_lv(MC_ALERT_EXT_LED_PIN), 1u, "Ext LED high at t=0");
#endif
    CHECK_EQ(mc_alert_wait(1000u), 55u, "next edge = 55 ms");

    n.uptime_ms = 1055u; mc_alert_tick(n.uptime_ms);
    CHECK_EQ(LREG(EXP_CONF_OFF), 0u, "Tiny 45 ms gap stops LEDC");
    CHECK_EQ(mc_alert_test_gpio_out[MC_ALERT_PIEZO_A], EXP_SIG_GPIO, "Piezo A idle low");
    CHECK_EQ(mc_alert_test_gpio_out[MC_ALERT_PIEZO_B], EXP_SIG_GPIO, "Piezo B idle low");
    CHECK_EQ(mc_alert_wait(1055u), 45u, "next edge = 45 ms");

    n.uptime_ms = 1100u; mc_alert_tick(n.uptime_ms);
    CHECK_EQ((LREG(0xA0) >> EXP_DIV_SHIFT) & 0x3FFFFu, 11880u, "Tiny note 2 = 3367 Hz");
    CHECK_EQ(mc_alert_wait(1100u), 75u, "next edge = 75 ms");

    n.uptime_ms = 1175u; mc_alert_tick(n.uptime_ms);
    CHECK_EQ(LREG(EXP_CONF_OFF), 0u, "Tiny finishes at 175 ms");
#ifdef MC_ALERT_EXT_LED
    CHECK_EQ(pin_lv(MC_ALERT_EXT_LED_PIN), 1u, "Ext LED still on during first 500 ms");
    n.uptime_ms = 1500u; mc_alert_tick(n.uptime_ms);
    CHECK_EQ(pin_en(MC_ALERT_EXT_LED_PIN), 0u, "Ext LED high-Z during 500 ms gap");
    n.uptime_ms = 2000u; mc_alert_tick(n.uptime_ms);
    CHECK_EQ(pin_en(MC_ALERT_EXT_LED_PIN), 1u, "Ext LED second 500 ms flash on");
    CHECK_EQ(pin_lv(MC_ALERT_EXT_LED_PIN), 1u, "Ext LED second flash high");
    n.uptime_ms = 2500u; mc_alert_tick(n.uptime_ms);
    CHECK_EQ(pin_en(MC_ALERT_EXT_LED_PIN), 0u, "Ext LED returns high-Z at 1500 ms");
    CHECK_EQ(mc_alert_wait(2500u), 0u, "sequence complete");
#endif
    /* Single-ended 2 kHz must not route Piezo B */
    memset((void *)mc_alert_test_gpio_out, 0, sizeof(mc_alert_test_gpio_out));
    memset((void *)mc_alert_test_gpio_en, 0, sizeof(mc_alert_test_gpio_en));
    u8 single[] = {MCRS_OPCODE, MCRS_SUB_ALERTS, 1u, 2u, 0u, 1u, 1u, 255u, 255u, 255u, 255u};
    n.uptime_ms = 3000u;
    CHECK_EQ(frame(single, sizeof(single)), 16u, "single-ended 2 kHz preview");
    CHECK_EQ((LREG(0xA0) >> EXP_DIV_SHIFT) & 0x3FFFFu, 20000u, "2000 Hz divider");
    CHECK_EQ(pin_en(MC_ALERT_PIEZO_A), 1u, "single enables A");
    CHECK_EQ(pin_en(MC_ALERT_PIEZO_B), 0u, "single never touches B");
    mc_alert_silence();
    t_pass("ESP LEDC 2kHz/Tiny/bridge inversion + ext LED 500/500/500ms high-Z");
#else
    /* Onboard LED only (Heltec Wireless Paper) */
    u8 cmd[] = {MCRS_OPCODE, MCRS_SUB_ALERTS, 1u, 2u, 1u, 0u, 1u, 255u, 255u, 255u, 255u};
    n.uptime_ms = 1000u;
    CHECK_EQ(frame(cmd, sizeof(cmd)), 16u, "onboard LED preview");
    CHECK_EQ(light, 1u, "pulse 1 on");
    mc_alert_tick(1100u); CHECK_EQ(light, 0u, "gap off");
    mc_alert_tick(1200u); CHECK_EQ(light, 1u, "pulse 2 on");
    mc_alert_tick(1300u); CHECK_EQ(light, 0u, "finished off");
    CHECK_EQ(mc_alert_wait(1300u), 0u, "no pending wait");
    t_pass("ESP LED-only onboard flash sequence");
#endif
}

static void test_esp_storage(void) {
    const u32 BASE = 0x10000u;
    memset(flash, 255, sizeof(flash));
    u8 id[96] = {1};
    const u8 pref[] = "name=EspNode\n";
    CHECK(mc_storage_save_pair_safe(&ops, BASE, BASE + 0x1000u, id, sizeof(id)), "save id");
    CHECK(mc_storage_save_pair_safe(&ops, BASE + 0x2000u, BASE + 0x3000u, pref, sizeof(pref) - 1u), "save prefs");
    CHECK(mc_companion_load_mcrs_flash(&n, &ops, BASE, 0x10000u, scratch), "load ESP flash");
    CHECK_EQ(mc_alert_store_enabled(), 1u, "ESP native alert store enabled");

    u8 set_cmd[] = {MCRS_OPCODE, MCRS_SUB_ALERTS, MC_ALERT_MAX_LAYOUT, 1u,
                    MC_ALERT_MAX_LAYOUT, MC_ALERT_HAS_PIEZO ? 2u : 0u, 0u, 255u, 255u, 255u, 255u};
    CHECK_EQ(frame(set_cmd, sizeof(set_cmd)), 16u, "SET profile");
    mc_alert_store_poll(&n, &ops, BASE, scratch);

    u8 get_cmd[] = {MCRS_OPCODE, MCRS_SUB_ALERTS, MC_ALERT_MAX_LAYOUT, 0u};
    CHECK_EQ(frame(get_cmd, sizeof(get_cmd)), 16u, "GET after commit");
    CHECK_EQ(resp[8], 1u, "durable after verified commit");

    memset(mc_alert_config, 0, sizeof(mc_alert_config));
    CHECK(mc_companion_load_mcrs_flash(&n, &ops, BASE, 0x10000u, scratch), "reload ESP flash");
    CHECK_EQ(frame(get_cmd, sizeof(get_cmd)), 16u, "GET after reload");
    CHECK_MEM(resp + 9, set_cmd + 4, 7u, "persisted config restored across reboot");
    t_pass("ESP native MCRS prefs persistence and reload");
}

int test_main(void) {
    test_caps_and_wire();
    test_ledc_and_ext_led();
    test_esp_storage();
    return 0;
}
