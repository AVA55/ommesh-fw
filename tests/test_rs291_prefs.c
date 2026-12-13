#include "../src/include/mc_comp.h"
#include "../src/include/mc_rs_prefs.h"

extern u32 mc_repeater_save_acl(const FlashOps *, u32, u8 *);
extern i32 mc_storage_load_pair_safe(const FlashOps *, u32, u32, u8 *, u32);
extern u32 mc_storage_save_pair_safe(const FlashOps *, u32, u32, const u8 *, u32);
void t_pass(const char *);
void sys_exit(int);
#define REQ(x) do { if (!(x)) sys_exit(__LINE__); } while (0)
static u8 nor[0x100000], scratch[4096];
static NodeState node;
static i32 rd(void *ctx, u32 a, u8 *p, u32 n) {
    (void)ctx;
    if (a+n > sizeof(nor)) return MC_FL_ERR;
    memcpy(p, nor+a, n);
    return MC_FL_OK;
}
static i32 wr(void *ctx, u32 a, const u8 *p, u32 n) {
    (void)ctx;
    if (a+n > sizeof(nor)) return MC_FL_ERR;
    while (n--) nor[a++] &= *p++;
    return MC_FL_OK;
}
static i32 er(void *ctx, u32 a, u32 n) {
    (void)ctx;
    if (a+n > sizeof(nor)) return MC_FL_ERR;
    memset(nor+a, 255, n);
    return MC_FL_OK;
}
static const FlashOps flash = {rd, wr, er, 0};

static void seed(u32 base, u32 board, const char *prefs, u32 len) {
    u8 id[96];
    memset(id, 0x24, 64);
    memset(id+64, 0x57, 32);
    memset(nor, 255, sizeof(nor));
    memset(&node, 0, sizeof(node));
    memset(&g_cli_prefs, 0, sizeof(g_cli_prefs));
    node.board_id = (u8)board;
    REQ(mc_storage_save_pair_safe(&flash, base, base+0x1000, id, sizeof(id)));
    REQ(mc_storage_save_pair_safe(&flash, base+0x2000, base+0x3000, (const u8 *)prefs, len));
}
static u32 load_comp(u32 base) {
#if defined(ARCH_ARM)
    (void)base;
    u32 lna = 0;
    return mc_companion_load_mcrs_flash(&node, &flash, scratch, &lna);
#else
    return mc_companion_load_mcrs_flash(&node, &flash, base, 0x33000, scratch);
#endif
}
void test_rs291_prefs(void) {
    static const char native[] = "name=FW\ntxdelay=0.8\ndirect_txdelay=0.6\nint_thresh=99\nagc_reset_interval=12\nadc_mult=4.307\ngps_interval=6\nwifi_ssid=Lab\\\\mesh\n";
    static const char rs[] = "name=RS291\nf_txdelay=0.8\nd_txdelay=0.6\nint_thr=99\nagc_int=3\nmulti_ack=1\nadc_mult=5.42\ngps_interval=60\nwifi_ssid=Lab\\\\mesh\n";
    static const char rs_comp[] = "name=RS291\nf_txdelay=0.8\nd_txdelay=0.6\nint_thr=99\nagc_int=3\nmulti_ack=1\nrt_path=1\nman_add=1\nauto_max=7\nauto_add=1\nadc_mult=4.307\nwifi_ssid=Lab\\\\mesh\n";

    REQ(mc_rs_adc_divider(BOARD_HELTEC_V4, 5420u, true) == 4900u);
    REQ(mc_rs_adc_divider(BOARD_T114, 4307u, true) == 4900u);
    REQ(mc_rs_adc_divider(BOARD_T096, 4900u, true) == 5575u);
    REQ(mc_rs_adc_divider(BOARD_T3S3, 2400u, true) == 0u);
    REQ(mc_rs_adc_divider(BOARD_HELTEC_V4, 5420u, false) == 5420u);
    REQ(mc_rs_adc_divider(BOARD_T096, 0u, true) == 0u);
    t_pass("rs291_adc_units_are_board_specific");
    for (u32 i = 1u; i <= 4u; ++i) {
        REQ(mc_rs_s3_bond_len(41u * i) == 0u);
        REQ(mc_rs_s3_bond_len(50u * i) == 50u * i);
    }
    t_pass("esp32s3_bonds_accept_only_native_stride");

    g_rptr_admin_cnt = 0u;
    memset(g_rptr_admin_acl, 0, sizeof(g_rptr_admin_acl));
    seed(0x1000u, BOARD_HELTEC_V4, rs, sizeof(rs)-1u);
    static u8 acl[136u*26u+2u+4u*26u];
    memset(acl, 0, sizeof(acl));
    for (u32 i = 0; i < 26; ++i) {
        acl[136u*i] = (u8)(i+1u);
        acl[136u*i+32u] = 2;
    }
    acl[136u*26u] = 'T';
    acl[136u*26u+1u] = 'S';
    acl[136u*26u+2u] = 42u;
    REQ(mc_storage_save_pair_safe(&flash, 0x5000u, 0x6000u, acl, sizeof(acl)));
    REQ(mc_repeater_load_mcrs_flash(&node, &flash, 0x1000u, scratch) == 1u);
    REQ(g_cli_prefs.tx_delay_x1000 == 800 && g_cli_prefs.direct_tx_delay_x1000 == 600);
    REQ(g_cli_prefs.agc_reset_s == 12 && g_cli_prefs.int_thresh == 99 && g_cli_prefs.multi_acks == 1);
    REQ(g_cli_prefs.gps_interval_h == 1 && node.adc_mult_x1000 == 4900);
    REQ(!memcmp(g_rptr_wifi_ssid, "Lab\\mesh", 9));
    REQ(node.neighbor_count == 26u && g_rptr_admin_cnt == 16u);
    REQ(g_rptr_admin_acl[0].last_ts == 42u);
    REQ(mc_repeater_save_acl(&flash, 0x1000u, scratch) == 1u);
    REQ(mc_storage_load_pair_safe(&flash, 0x5000u, 0x6000u, scratch, sizeof(scratch)) == 16*140+2);
    REQ(scratch[16u*136u] == 'T' && scratch[16u*136u+1u] == 'S' && scratch[16u*136u+2u] == 42u);
    t_pass("rs291_repeater_prefs_and_large_acl_load");
    seed(0x1000u, BOARD_HELTEC_V4, native, sizeof(native)-1u);
    REQ(mc_repeater_load_mcrs_flash(&node, &flash, 0x1000u, scratch) == 1u);
    REQ(g_cli_prefs.gps_interval_h == 6 && node.adc_mult_x1000 == 4307);
    REQ(!memcmp(g_rptr_wifi_ssid, "Lab\\\\mesh", 10));
    t_pass("native_repeater_prefs_not_reinterpreted");

#if defined(ARCH_ARM)
    const u32 comp_base = 0x9C000u;
#else
    const u32 comp_base = 0x1000u;
#endif
    seed(comp_base, BOARD_T096, rs_comp, sizeof(rs_comp)-1u);
    REQ(load_comp(comp_base) == 1u);
    REQ(g_cli_prefs.tx_delay_x1000 == 800 && g_cli_prefs.direct_tx_delay_x1000 == 600);
    REQ(g_cli_prefs.agc_reset_s == 12 && g_cli_prefs.int_thresh == 99 && g_comp_multi_acks == 1);
    REQ(g_comp_manual_add == 1 && g_comp_autoadd_hops == 7 && g_comp_autoadd_cfg == 1);
    REQ(g_cli_prefs.rtpath == 1 && node.adc_mult_x1000 == 4900);
    REQ(!memcmp(g_rptr_wifi_ssid, "Lab\\mesh", 9));
    t_pass("rs291_companion_aliases_and_adc_load");
}
