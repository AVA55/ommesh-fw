/* ============================================================================
 * MeshCore Freestanding C — Shared App Runtime (FlashOps, OTA Vtable, Button)
 * Replaces arch/{arm,rv32,xtensa}/app/app_common.S.
 * ============================================================================ */
#include "mc_core.h"
#include "mc_ota.h"
#include "mc_ui.h"

extern u32 mc_ui_btn_event(void *st, u32 down, u32 now_ms);

#if defined(ARCH_ARM)
/* ============================================================================
 * ARM Cortex-M4 (nRF52840): NVMC FlashOps, OTA Staging + SRAM Self-Updater
 * ============================================================================ */
#define SD_APP_VECTORS      0x00026000u
#define OTA_NRF_STAGE_BASE  0x00044000u
#define OTA_NRF_STAGE_CAP   0x00048000u
#define FLASH_LOG_BYTES     16384u
#define BCFG_BOARD_ID       0u
#define BCFG_BTN_PIN        20u
#define BCFG_DISP_BL        34u

extern void hal_flash_read(u32 addr, u8 *out, u32 len);
extern void hal_flash_write(u32 addr, const u8 *src, u32 len);
extern void hal_flash_erase_page(u32 addr);
extern void hal_wdt_feed(void);
extern void hal_usbd_poll(void);
extern void hal_delay_ms(u32 ms);
extern u32  hal_gpio_read(u32 pin);
extern void hal_gpio_write(u32 pin, u32 val);
extern void sd_ble_stop(void);
extern void sd_disable_if_enabled(void);

extern u32 mc_storage_save_pair_safe(const void *fl, u32 sec_a, u32 sec_b,
                                     const u8 *data, u32 len);

u8  g_ota_sess[4096] __attribute__((aligned(8)));
u8  g_plan_buf[4160] __attribute__((aligned(8)));
u8  g_fw_st[16]      __attribute__((aligned(4)));
u32 g_ota_apply_len;
u32 g_nrf_sim_flash_ptr;
u32 g_nrf_sim_rebooted;
static u8 g_techo_touch_st[4]; /* [0]=inited, [1]=idle_lvl */

static u32 nrf_sim_off(u32 addr) {
    if (addr >= 0x01000000u) return (addr - 0x01000000u) + 0x00100000u;
    return addr;
}

u32 _app_fl_read(void *ctx, u32 addr, u8 *out, u32 len) {
    (void)ctx;
    if (addr == 0u) return 1u;
    if (g_nrf_sim_flash_ptr != 0u) {
        const u8 *src = (const u8 *)(uintptr_t)g_nrf_sim_flash_ptr + nrf_sim_off(addr);
        memcpy(out, src, len);
        return 0u;
    }
    hal_flash_read(addr, out, len);
    return 0u;
}

u32 _app_fl_write(void *ctx, u32 addr, const u8 *src, u32 len) {
    (void)ctx;
    if (addr == 0u) return 1u;
    if (g_nrf_sim_flash_ptr != 0u) {
        u8 *dst = (u8 *)(uintptr_t)g_nrf_sim_flash_ptr + nrf_sim_off(addr);
        for (u32 i = 0; i < len; i++) dst[i] &= src[i];
        return 0u;
    }
    hal_flash_write(addr, src, len);
    return 0u;
}

u32 _app_fl_erase(void *ctx, u32 addr, u32 len) {
    (void)ctx;
    if (addr == 0u) return 1u;
    if (g_nrf_sim_flash_ptr != 0u) {
        u8 *dst = (u8 *)(uintptr_t)g_nrf_sim_flash_ptr + nrf_sim_off(addr);
        memset(dst, 0xFF, len);
        return 0u;
    }
    i32 rem = (i32)len;
    while (rem > 0) {
        hal_wdt_feed();
        hal_flash_erase_page(addr);
        addr += OTA_SECTOR_SIZE;
        rem  -= (i32)OTA_SECTOR_SIZE;
    }
    return 0u;
}

typedef struct {
    u32 (*read)(void *, u32, u8 *, u32);
    u32 (*write)(void *, u32, const u8 *, u32);
    u32 (*erase)(void *, u32, u32);
    void *ctx;
    u32 base;
    u32 size;
} ArmFlashOps;

ArmFlashOps g_app_flash_ops = {
    _app_fl_read, _app_fl_write, _app_fl_erase, 0, 0u, FLASH_LOG_BYTES
};

u32 _app_ota_cap(void *ctx) { (void)ctx; return OTA_NRF_STAGE_CAP; }

u32 _app_ota_erase(void *ctx, u32 off, u32 len) {
    (void)ctx;
    if (off + len > OTA_NRF_STAGE_CAP) return 0u;
    return 1u - _app_fl_erase(0, OTA_NRF_STAGE_BASE + off, len);
}

u32 _app_ota_write(void *ctx, u32 off, const u8 *src, u32 len) {
    (void)ctx;
    if (off + len > OTA_NRF_STAGE_CAP) return 0u;
    return 1u - _app_fl_write(0, OTA_NRF_STAGE_BASE + off, src, len);
}

u32 _app_ota_read(void *ctx, u32 off, u8 *dst, u32 len) {
    (void)ctx;
    if (off + len > OTA_NRF_STAGE_CAP) return 0u;
    return 1u - _app_fl_read(0, OTA_NRF_STAGE_BASE + off, dst, len);
}

u32 _app_ota_activate(void *ctx, u32 img_len, u32 allow_no_rollback) {
    (void)allow_no_rollback;
    const u8 *bcfg = (const u8 *)ctx;
    if (g_nrf_sim_flash_ptr == 0u) {
        mc_inplace_build_plan((const u8 *)(uintptr_t)SD_APP_VECTORS, OTA_SECTOR_SIZE,
                              (const u8 *)(uintptr_t)OTA_NRF_STAGE_BASE, OTA_SECTOR_SIZE,
                              OTA_SECTOR_SIZE, g_plan_buf, sizeof(g_plan_buf));
    }

    u8 bid = bcfg[BCFG_BOARD_ID];
    u32 trial_sec = 0x000E2000u;
    if (bid == BOARD_T096 || bid == BOARD_MESHPOCKET) trial_sec = 0x00090000u;
    else if (bid == BOARD_TECHO)                      trial_sec = 0x01008000u;

    u8 trial_blob[4] = { 0u, 0u, 0u, 0u };
    mc_storage_save_pair_safe(&g_app_flash_ops, trial_sec, trial_sec + 0x1000u, trial_blob, 3u);

    g_ota_apply_len = img_len;
    g_fw_st[0] = 1u;
    mc_fwstate_boot_trial(g_fw_st);
    return OTA_ERR_OK;
}

u32 _app_ota_run_cap(void *ctx) {
    u8 bid = ((const u8 *)ctx)[BCFG_BOARD_ID];
    if (bid == BOARD_T096)       return 0x0005E000u;
    if (bid == BOARD_MESHPOCKET) return 0x00066000u;
    if (bid == BOARD_TECHO)      return 0x000C7000u;
    return 0x00069000u;
}

u32 _app_ota_run_read(void *ctx, u32 off, u8 *dst, u32 len) {
    (void)ctx;
    return 1u - _app_fl_read(0, SD_APP_VECTORS + off, dst, len);
}

u32 _app_ota_fmt(void *ctx) { (void)ctx; return 0u; }

const OtaTargetVtable g_app_ota_vt = {
    _app_ota_cap,
    _app_ota_erase,
    _app_ota_write,
    _app_ota_read,
    _app_ota_activate,
    _app_ota_run_cap,
    _app_ota_run_read,
    _app_ota_fmt,
    SD_APP_VECTORS,
    OTA_NRF_CHIP_NRF52840,
};

/* SRAM-resident NVMC self-updater: erases & flashes 0x26000 from 0x44000, then resets.
 * Kept as naked inline Thumb-2 so zero flash literal-pool reads or calls occur while erasing! */
__attribute__((section(".data.sram_ota_apply"), naked, noinline))
void _sram_nvmc_apply_app(u32 len_aligned) {
    __asm__ volatile(
        "cpsid   i\n"
        "movw    r2, #0x4635\n"
        "movt    r2, #0x6E52\n"
        "movw    r1, #0x0600\n"
        "movt    r1, #0x4001\n"
        "str     r2, [r1, #0]\n"
        "movw    r3, #0xE000\n"
        "movt    r3, #0x4001\n"
        "movw    r4, #0x6000\n"
        "movt    r4, #0x0002\n"
        "movw    r5, #0x4000\n"
        "movt    r5, #0x0004\n"
        "adds    r6, r4, r0\n"
        "10:\n"
        "cmp     r4, r6\n"
        "bhs     20f\n"
        "str     r2, [r1, #0]\n"
        "11: ldr r7, [r3, #0x400]; tst r7, #1; beq 11b\n"
        "movs    r7, #2; str r7, [r3, #0x504]\n"
        "12: ldr r7, [r3, #0x400]; tst r7, #1; beq 12b\n"
        "str     r4, [r3, #0x508]\n"
        "13: ldr r7, [r3, #0x400]; tst r7, #1; beq 13b\n"
        "movs    r7, #1; str r7, [r3, #0x504]\n"
        "14: ldr r7, [r3, #0x400]; tst r7, #1; beq 14b\n"
        "movw    r12, #1024\n"
        "15:\n"
        "ldr     r7, [r5], #4\n"
        "str     r7, [r4], #4\n"
        "16: ldr r7, [r3, #0x400]; tst r7, #1; beq 16b\n"
        "subs    r12, r12, #1\n"
        "bne     15b\n"
        "movs    r7, #0; str r7, [r3, #0x504]\n"
        "b       10b\n"
        "20:\n"
        "dsb\n"
        "movw    r1, #0xED0C\n"
        "movt    r1, #0xE000\n"
        "movw    r2, #0x0004\n"
        "movt    r2, #0x05FA\n"
        "str     r2, [r1, #0]\n"
        "dsb\n"
        "21: b   21b\n"
    );
}

void _app_apply_ota_if_ready(void) {
    u32 st = mc_rd_le32(g_ota_sess + 12u);
    if (st != 2u) return;
    u32 len = g_ota_apply_len;
    if (len == 0u) return;
    g_ota_apply_len = 0u;

    if (g_nrf_sim_flash_ptr != 0u) {
        u32 n = (len + 4095u) & ~4095u;
        u8 *base = (u8 *)(uintptr_t)g_nrf_sim_flash_ptr;
        memcpy(base + SD_APP_VECTORS, base + OTA_NRF_STAGE_BASE, n);
        g_nrf_sim_rebooted = 1u;
        return;
    }

    hal_usbd_poll();
    hal_delay_ms(120u);
    hal_usbd_poll();
#ifdef ROLE_COMPANION
    sd_ble_stop();
#else
    sd_disable_if_enabled();
#endif
    _sram_nvmc_apply_app((len + 3u) & ~3u);
}

i32 app_poll_button(const void *board_cfg, void *ui_btn, void *ui_st, u32 now_ms) {
    const u8 *bcfg = (const u8 *)board_cfg;
    u8       *us   = (u8 *)ui_st;

    /* T-Echo capacitive touch pad (P0.11, auto-calibrated polarity) -> momentary frontlight */
    if (bcfg[BCFG_BOARD_ID] == BOARD_TECHO) {
        u32 lvl = hal_gpio_read(11u);
        u32 on = 0u;
        if (!g_techo_touch_st[0]) {
            g_techo_touch_st[0] = 1u;
            g_techo_touch_st[1] = (u8)lvl;
        } else {
            on = (lvl ^ g_techo_touch_st[1]) & 1u;
        }
        if (us[0] == 2u) on = 0u;
        hal_gpio_write(bcfg[BCFG_DISP_BL], on);
    }

    u8 bpin = bcfg[BCFG_BTN_PIN];
    if (bpin == 0xFFu) return 0;

    u32 down     = hal_gpio_read(bpin) ^ 1u;
    u8  was_down = ((const u8 *)ui_btn)[8];
    u32 ev       = mc_ui_btn_event(ui_btn, down, now_ms);
    if (ev != 0u) return (i32)ev;

    if (down && !was_down) {
        u32 dark = 0u;
        u32 lit_until = mc_rd_le32(us + 8u);
        if (us[0] == 0u) {
            if (now_ms >= lit_until) dark = 1u;
        } else if (us[0] == 1u) {
            if (us[16] != 0u || (lit_until != 0u && now_ms >= lit_until)) {
                dark = 1u;
            }
        }
        if (dark) {
            us[2]  = 1u;
            us[16] = 0u;
            mc_wr_le32(us + 8u, now_ms + UI_DEFAULT_TIMEOUT_MS);
            return -1;
        }
    }
    return 0;
}

void HardFault_Handler(void) {
    for (;;) {}
}

#elif defined(ARCH_RV32)
/* ============================================================================
 * RISC-V RV32IMAC (ESP32-C6): NVM Arena, OTA Slot Vtable & GPIO9 Button
 * ============================================================================ */
#define NVM_ARENA_SIZE  16384u
#define OTA_SLOT_SIZE   16384u

extern u32 g_esp_sim_flash_ptr;

u8 g_app_nvm_flash[NVM_ARENA_SIZE] __attribute__((aligned(16)));
u8 g_app_ota_slot[OTA_SLOT_SIZE]   __attribute__((aligned(16)));

void app_strcpy(u8 *dst, const u8 *src, u32 cap) {
    if (cap == 0u) return;
    u32 n = cap - 1u;
    while (n > 0u && *src != 0u) { *dst++ = *src++; n--; }
    *dst = 0u;
}

void app_memcpy(u8 *dst, const u8 *src, u32 len) {
    memcpy(dst, src, len);
}

u32 app_fops_read(void *ctx, u32 off, u8 *dst, u32 len) {
    if (off > NVM_ARENA_SIZE || len > NVM_ARENA_SIZE - off) return 1u;
    memcpy(dst, (const u8 *)ctx + off, len);
    return 0u;
}

u32 app_fops_write(void *ctx, u32 off, const u8 *src, u32 len) {
    if (off > NVM_ARENA_SIZE || len > NVM_ARENA_SIZE - off) return 1u;
    memcpy((u8 *)ctx + off, src, len);
    return 0u;
}

u32 app_fops_erase(void *ctx, u32 off) {
    if (off > NVM_ARENA_SIZE || 4096u > NVM_ARENA_SIZE - off) return 1u;
    memset((u8 *)ctx + off, 0xFF, 4096u);
    return 0u;
}

u32 app_vt_cap(void *ctx)      { (void)ctx; return OTA_SLOT_SIZE; }
u32 app_vt_runcap(void *ctx)   { (void)ctx; return OTA_SLOT_SIZE; }
u32 app_vt_activate(void *ctx, u32 len, u32 allow_no_rollback) {
    (void)ctx; (void)len; (void)allow_no_rollback;
    return 1u;
}

u32 app_vt_erase(void *ctx, u32 off, u32 len) {
    if (off > OTA_SLOT_SIZE || len > OTA_SLOT_SIZE - off) return 0u;
    memset((u8 *)ctx + off, 0xFF, len);
    return 1u;
}

u32 app_vt_write(void *ctx, u32 off, const u8 *src, u32 len) {
    if (off > OTA_SLOT_SIZE || len > OTA_SLOT_SIZE - off) return 0u;
    memcpy((u8 *)ctx + off, src, len);
    return 1u;
}

u32 app_vt_read(void *ctx, u32 off, u8 *dst, u32 len) {
    if (off > OTA_SLOT_SIZE || len > OTA_SLOT_SIZE - off) return 0u;
    memcpy(dst, (const u8 *)ctx + off, len);
    return 1u;
}

u32 app_vt_readrun(void *ctx, u32 off, u8 *dst, u32 len) {
    return app_vt_read(ctx, off, dst, len);
}

typedef struct {
    u32 (*read)(void *, u32, u8 *, u32);
    u32 (*write)(void *, u32, const u8 *, u32);
    u32 (*erase)(void *, u32);
    void *ctx;
} RvFlashOps;

const RvFlashOps g_app_flash_ops = {
    app_fops_read, app_fops_write, app_fops_erase, g_app_nvm_flash
};

const OtaTargetVtable g_app_ota_vt = {
    app_vt_cap,
    app_vt_erase,
    app_vt_write,
    app_vt_read,
    app_vt_activate,
    app_vt_runcap,
    app_vt_readrun,
    0u,
    OTA_ESP_CHIP_ESP32C6,
    0x42000000u,
    NULL
};

u32 app_poll_button(void *ui_state, u32 now_ms) {
    if (g_esp_sim_flash_ptr != 0u) return 0u;
    u32 gpio_in = *(const volatile u32 *)(uintptr_t)0x6009103Cu;
    u32 down = ((gpio_in >> 9) & 1u) ^ 1u;
    return mc_ui_btn_event(ui_state, down, now_ms);
}

#else /* ARCH_XTENSA (ESP32-S3) */
/* ============================================================================
 * Xtensa LX7 (ESP32-S3): NVM Stage, Display Blit/Off & PRG Button
 * ============================================================================ */
#define NVM_STAGE_SIZE  8192u
#define BCFG_OFF_BTN    18u

extern void hal_display_blit_1bit(const u8 *fb) __attribute__((weak));
extern void hal_display_off(void)               __attribute__((weak));
extern u32  hal_gpio_read(u32 pin);
extern u8   g_board_cfg[];

u8 g_oled_fb[1024]               __attribute__((aligned(4)));
u8 g_nvm_stage[NVM_STAGE_SIZE]   __attribute__((aligned(4)));

u32 app_nvm_read(void *ctx, u32 off, u8 *dst, u32 len) {
    if (off + len > NVM_STAGE_SIZE) return 0u;
    memcpy(dst, (const u8 *)ctx + off, len);
    return 1u;
}

u32 app_nvm_write(void *ctx, u32 off, const u8 *src, u32 len) {
    if (off + len > NVM_STAGE_SIZE) return 0u;
    u8 *dst = (u8 *)ctx + off;
    for (u32 i = 0; i < len; i++) dst[i] &= src[i];
    return 1u;
}

u32 app_nvm_erase(void *ctx, u32 off, u32 len) {
    if (off + len > NVM_STAGE_SIZE) return 0u;
    memset((u8 *)ctx + off, 0xFF, len);
    return 1u;
}

u32 app_ota_cap(void *ctx) { (void)ctx; return NVM_STAGE_SIZE; }
u32 app_ota_erase(void *ctx, u32 off, u32 len) { return app_nvm_erase(ctx, off, len); }
u32 app_ota_write(void *ctx, u32 off, const u8 *src, u32 len) { return app_nvm_write(ctx, off, src, len); }
u32 app_ota_read(void *ctx, u32 off, u8 *dst, u32 len) { return app_nvm_read(ctx, off, dst, len); }

u32 app_ota_read_run(void *ctx, u32 off, u8 *dst, u32 len) {
    (void)ctx;
    memcpy(dst, (const u8 *)(uintptr_t)(0x3C000020u + off), len);
    return 1u;
}

typedef struct {
    u32 (*read)(void *, u32, u8 *, u32);
    u32 (*write)(void *, u32, const u8 *, u32);
    u32 (*erase)(void *, u32, u32);
    void *ctx;
} XtFlashOps;

const XtFlashOps g_app_flash_ops = {
    app_nvm_read, app_nvm_write, app_nvm_erase, g_nvm_stage
};

void app_blit_ui(void) {
    void (*fn)(const u8 *) = (void (*)(const u8 *))mc_weak_ptr(hal_display_blit_1bit);
    if (fn) fn(g_oled_fb);
}

void app_off_ui(void) {
    void (*fn)(void) = (void (*)(void))mc_weak_ptr(hal_display_off);
    if (fn) fn();
}

i32 app_poll_button(void *ui, u32 now_ms) {
    u8 bpin = g_board_cfg[BCFG_OFF_BTN];
    if (bpin == 0xFFu) return 0;
    u32 down     = (hal_gpio_read(bpin) == 0u) ? 1u : 0u;
    u8  was_down = ((const u8 *)ui)[4];
    u32 ev       = mc_ui_btn_event(ui, down, now_ms);
    if (ev != 0u) return (i32)ev;
    if (down && !was_down) return -1;
    return 0;
}
#endif
