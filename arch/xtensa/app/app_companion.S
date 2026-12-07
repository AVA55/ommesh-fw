/* ============================================================================
 * MeshCore Pure Xtensa LX7 Assembly — ESP32-S3 Companion Application (Phase 2)
 * Implements `app_main`: full Phase 2 wiring of OTA (0xF0..0xF6, MCIP delta,
 * 3-boot rollback #29, fwpull backoff #40), BLE Host (Nordic UART ATT + LESC
 * SMP + 4-bond IRK RPA + hardware TRNG PRNG seed), MCRS v3 (0x70), 32-slot ACK
 * table, Flood Guard, Signed Time Sync, Room post cache, Power-Fail-Safe
 * Storage + LittleFS v1 Key Migration + Crash Log, CayenneLPP + Coherent GPS
 * NMEA (#48), and Role-Split Russian OLED UI.
 * Windowed ABI, dc232b + ESP32-S3 compatible (ZERO muluh/mulsh/quou/remu!).
 * ============================================================================ */

#undef BOARD_HELTEC_V4
#undef BOARD_HELTEC_V3
#undef BOARD_HELTEC_PAPER
#undef BOARD_T3S3
#include "meshcore_consts.inc"

.equ BCFG_OFF_BOARD_ID,         0
.equ BCFG_OFF_DISPLAY_TYPE,     2
.equ BCFG_OFF_RADIO_FLAGS,      3
.equ BCFG_OFF_TX_DBM,           4
.equ BCFG_OFF_LED,              17
.equ BCFG_OFF_BTN,              18
.equ BCFG_OFF_NAME_PTR,         28

.equ BLE_HOST_SIZE,             640
.equ BLE_OFF_PRNG,              24
.equ OTA_SESS_SIZE,             1824
.equ FW_STATE_SIZE,             16
.equ FG_STATE_SIZE,             784
.equ ROOM_STATE_SIZE,           2872
.equ ROOM_OFF_PUB,              0
.equ LOG_STATE_SIZE,            32
.equ CRASH_REC_SIZE,            24
.equ GPS_STATE_SIZE,            44
.equ UI_STATE_SIZE,             48
.equ NVM_STAGE_SIZE,            8192

    .weak g_ui_ota_src
    .weak hal_display_blit_1bit
    .weak g_ui_ble_pin_active
    .weak g_s3_ble_running
    .weak mc_wifi_rt_is_awake

    .section .rodata
    .align 4
.Lcomp_fw_ver:  .asciz "ommesh-fw 1"

    /* OtaTargetVtable (44B) for ota.S (ESP32-S3 chip_id=0x0009) */
    .align 4
.Lcomp_ota_vt:
    .word app_ota_cap              /* +0  capacity */
    .word app_ota_erase            /* +4  erase */
    .word app_ota_write            /* +8  write */
    .word app_ota_read             /* +12 read */
    .word comp_ota_activate         /* +16 activate_with */
    .word app_ota_cap              /* +20 running_capacity */
    .word app_ota_read_run         /* +24 read_running */
    .word 0                         /* +28 format_type (0 = ESP32) */
    .word 0x0009                    /* +32 chip_id (ESP32-S3) */
    .word 0                         /* +36 load_addr */
    .word .Lcomp_fw_ver             /* +40 fw_ver */

    .bss
    .align 4
g_node:         .space NODE_STRUCT_SIZE
g_rx_pkt:       .space PKT_STRUCT_SIZE
g_tx_pkt:       .space PKT_STRUCT_SIZE
g_ack_pkt:      .space PKT_STRUCT_SIZE
g_orig_plen:    .byte 0
g_fwd_plen:     .byte 0
g_route_act:    .byte 0
    .align 4
g_rf_buf:       .space 264
g_in_frame:     .space 264
g_out_frame:    .space 264
g_seed:         .space 32
g_rx_state:     .space 4            /* 0=wait '<', 1=len_lo, 2=len_hi, 3=body */
g_rx_expect:    .space 4
g_rx_idx:       .space 4
g_rx_last_ms:   .space 4

/* Phase 2 Subsystem State */
g_fwstate:      .space FW_STATE_SIZE
g_crash:        .space CRASH_REC_SIZE
g_ota_sess:     .space OTA_SESS_SIZE
g_ble:          .space BLE_HOST_SIZE
g_fg:           .space FG_STATE_SIZE
g_room:         .space ROOM_STATE_SIZE
g_log_st:       .space LOG_STATE_SIZE
g_gps:          .space GPS_STATE_SIZE
g_ui:           .space UI_STATE_SIZE
g_unix_ms:      .space 8
g_last_sec_ms:  .space 4
g_last_tel_ms:  .space 4
g_last_ui_ms:   .space 4
g_xt_msg_lit:   .space 4
g_lpp_buf:      .space 64
g_ble_rsp:      .space 264
g_ble_rx_frame: .space 264
g_ble_tx_frame: .space 264
g_ble_last_pin: .space 4
g_ble_last_name:.space 32
g_ble_bonds_buf:.space 204
g_ble_pin_ui_prev: .space 4
g_nmea_buf:     .space 96
g_nmea_len:     .space 4
    .global g_ui_gps_valid
g_ui_gps_valid: .byte 0
    .align 4
g_gps_nv_buf:   .space 8

    .text

/* ============================================================================
 * OTA Target Activate Callback (Companion)
 * ============================================================================ */
    .align 4
    .type comp_ota_activate, @function
comp_ota_activate:
    entry   sp, 48
    beqz    a3, .Lcoa_ok
    movi    a8, 4096
    bltu    a8, a3, .Lcoa_ok
    movi    a8, 256
    s32i    a8, sp, 0
    movi    a10, 0x3C000020
    mov     a11, a3
    mov     a12, a2
    mov     a13, a3
    movi    a14, 0
    movi    a15, g_ble_rsp
    call8   mc_inplace_build_plan
    movi    a10, 0
    movi    a11, 1000
    call8   mc_fwpull_next_backoff_ms
.Lcoa_ok:
    movi    a2, 0
    retw.n
    .size comp_ota_activate, .-comp_ota_activate


/* ============================================================================
 * Phase 2 Boot Init (Trial Rollback, Crash, OTA, BLE+TRNG, Storage, UI)
 * ============================================================================ */
    .align 4
    .type comp_phase2_boot, @function
comp_phase2_boot:
    /* a2 = node */
    entry   sp, 48

    /* 1. ESP32 dual-slot otadata + OtaTrial 3-boot rollback check (#29) */
    call8   hal_esp_ota_init
    call8   hal_esp_ota_boot_trial
    movi    a8, 2
    bne     a10, a8, .Lcpb_fws_chk
    movi    a10, g_crash
    movi    a11, CRASH_OTA_ROLLBACK
    movi    a12, 0; movi a13, 0; movi a14, 2; movi a15, 1
    call8   mc_crash_record
.Lcpb_fws_chk:
    movi    a10, g_fwstate
    call8   mc_fwstate_boot_trial
    movi    a10, g_crash
    movi    a11, 8
    movi    a12, 0; movi a13, 0; movi a14, 1; movi a15, 28
    call8   mc_crash_record

    /* Retain inplace plan symbol link */
    movi    a10, g_nvm_stage
    movi    a11, 0
    call8   comp_ota_activate

    /* 2. Init OTA engine wired to real ESP32 SPI/QEMU dual-slot vtable */
    movi    a10, g_ota_sess
    movi    a11, g_esp_ota_vt
    movi    a12, 0
    call8   mc_ota_init
    movi    a4, g_ota_sess
    movi    a8, 2                   /* MCRS_ROLE_COMPANION */
    s8i     a8, a4, 25

    /* Default RTC epoch before MCRS load */
    movi    a8, 1735689600
    s32i    a8, a2, NODE_OFF_RTC_SEC

    /* 3. Load MCRS blobs + MCLG contacts from ESP32 companion partition */
    movi    a4, g_esp_comp_base
    l32i    a12, a4, 0
    movi    a4, g_esp_comp_size
    l32i    a13, a4, 0
    mov     a10, a2
    movi    a11, g_esp_flash_ops
    movi    a14, g_nvm_stage
    call8   mc_companion_load_mcrs_flash
    mov     a6, a10

    /* Restore persisted UI/GPS/TZ preferences ("MCUI" v1/v2) from g_esp_comp_base + 0xC000/+0xD000 */
    movi    a4, g_esp_sim_flash_ptr
    l32i    a4, a4, 0
    bnez    a4, .Lcpb_after_gps_nv
    movi    a4, g_esp_comp_base
    l32i    a5, a4, 0
    beqz    a5, .Lcpb_after_gps_nv
    movi    a4, g_esp_comp_size
    l32i    a4, a4, 0
    movi    a8, 0xE000
    bltu    a4, a8, .Lcpb_after_gps_nv
    movi    a10, g_esp_flash_ops
    movi    a8, 0xC000
    add     a11, a5, a8
    movi    a8, 0xD000
    add     a12, a5, a8
    movi    a13, g_gps_nv_buf
    movi    a14, 8
    call8   mc_storage_load_pair_safe
    movi    a8, 6
    blt     a10, a8, .Lcpb_after_gps_nv
    mov     a5, a10                 /* save loaded len */
    movi    a4, g_gps_nv_buf
    l32i    a8, a4, 0
    movi    a9, 0x4955434D          /* "MCUI" LE */
    bne     a8, a9, .Lcpb_after_gps_nv
    l8ui    a7, a4, 4               /* version (1 or 2) */
    movi    a9, 1
    bltu    a7, a9, .Lcpb_after_gps_nv
    movi    a9, 2
    bltu    a9, a7, .Lcpb_after_gps_nv
    l8ui    a8, a4, 5
    extui   a9, a8, 0, 1
    movi    a10, g_comp_gps_en
    s8i     a9, a10, 0
    movi    a10, g_ui_gps_valid
    movi    a11, 0xFF
    beqz    a9, 1f
    movi    a11, 0
1:  s8i     a11, a10, 0
    movi    a9, 2
    bltu    a7, a9, .Lcpb_after_gps_nv
    movi    a9, 7
    blt     a5, a9, .Lcpb_after_gps_nv
    extui   a9, a8, 1, 1
    movi    a10, g_comp_ui_show_clock
    s8i     a9, a10, 0
    extui   a9, a8, 2, 2
    movi    a10, 2
    bltu    a10, a9, 2f
    movi    a10, g_comp_screen_mode
    s8i     a9, a10, 0
2:  /* Restore bit 4 (0x10) -> NODE_FLAG_POWERSAVING */
    extui   a9, a8, 4, 1
    l16ui   a10, a2, NODE_OFF_FLAGS
    movi    a11, ~NODE_FLAG_POWERSAVING
    and     a10, a10, a11
    beqz    a9, 21f
    movi    a11, NODE_FLAG_POWERSAVING
    or      a10, a10, a11
21: s16i    a10, a2, NODE_OFF_FLAGS
    l8ui    a8, a4, 6               /* tz_quarter_hrs (i8, -48..+56) */
    slli    a8, a8, 24
    srai    a8, a8, 24
    movi    a9, -48
    blt     a8, a9, .Lcpb_after_gps_nv
    movi    a9, 56
    blt     a9, a8, .Lcpb_after_gps_nv
    movi    a9, NODE_OFF_TZ_QUARTER_HRS
    add     a9, a2, a9
    s8i     a8, a9, 0
    movi    a9, 900
    mull    a8, a8, a9
    movi    a9, g_comp_tz_sec
    s32i    a8, a9, 0
.Lcpb_after_gps_nv:
    beqz    a6, .Lcpb_try_lfs

    /* Copy pinned ota_root / ota_owner policy into g_ota_sess + 8 */
    movi    a4, g_comp_ota_policy
    movi    a5, g_ota_sess + 8
    l32i    a8, a4, 0;  s32i a8, a5, 0
    l32i    a8, a4, 4;  s32i a8, a5, 4
    l32i    a8, a4, 8;  s32i a8, a5, 8
    l32i    a8, a4, 12; s32i a8, a5, 12
    j       .Lcpb_key_ok

.Lcpb_try_lfs:
    /* Clean-boot LittleFS v1 key migration or hardware TRNG keypair */
    movi    a4, g_esp_sim_flash_ptr
    l32i    a4, a4, 0
    bnez    a4, .Lcpb_trng_key
    movi    a10, 0x3C000020
    movi    a11, 1024
    addi    a12, a2, NODE_OFF_PUB_KEY
    addi    a13, a2, NODE_OFF_PRV_KEY
    call8   mc_lfs_read_upstream_key
    bnez    a10, .Lcpb_key_ok

.Lcpb_trng_key:

    movi    a10, g_seed
    movi    a11, 32
    call8   hal_rng_fill
    movi    a10, g_seed
    addi    a11, a2, NODE_OFF_PRV_KEY
    addi    a12, a2, NODE_OFF_PUB_KEY
    call8   mc_ed25519_from_seed

.Lcpb_key_ok:
    /* Persist identity safely (pair + log) */
    movi    a10, g_nvm_stage
    movi    a11, 0
    movi    a12, NVM_STAGE_SIZE
    call8   app_nvm_erase

    movi    a10, g_app_flash_ops
    movi    a11, 0
    movi    a12, 4096
    addi    a13, a2, NODE_OFF_PRV_KEY
    movi    a14, 96
    call8   mc_storage_save_pair_safe

    movi    a4, g_log_st
    movi    a8, 0;    s32i a8, a4, 0
    movi    a8, 4096; s32i a8, a4, 4
    movi    a10, g_app_flash_ops
    movi    a11, g_log_st
    addi    a12, a2, NODE_OFF_PUB_KEY
    movi    a13, MC_PUB_KEY_SIZE
    call8   mc_log_append_safe

    /* 4. Init BLE Host (Nordic UART + LESC Passkey + 4-bond IRK) + TRNG seed! */
    movi    a10, g_ble
    addi    a11, a2, NODE_OFF_PUB_KEY
    movi    a12, 123456
    call8   mc_ble_init
    movi    a10, g_ble + BLE_OFF_PRNG
    movi    a11, 4
    call8   hal_rng_fill
    movi    a4, g_ble
    l32i    a8, a4, BLE_OFF_PRNG
    bnez    a8, .Lcpb_prng_ok
    movi    a8, 0x5A3C9617
    s32i    a8, a4, BLE_OFF_PRNG
.Lcpb_prng_ok:

    /* 5. Initial Role-Split Russian OLED UI render (role=1 Companion) + OTA prompt gate */
    movi    a4, g_esp_sim_flash_ptr
    l32i    a4, a4, 0
    bnez    a4, .Lcpb_no_prompt
    movi    a4, g_board_cfg
    l8ui    a8, a4, BCFG_OFF_DISPLAY_TYPE
    beqz    a8, .Lcpb_no_prompt
    l8ui    a8, a4, BCFG_OFF_BTN
    movi    a9, 0xFF
    beq     a8, a9, .Lcpb_no_prompt
    movi    a8, g_ui_ota_prompt_en
    movi    a9, 1
    s32i    a9, a8, 0
.Lcpb_no_prompt:
    movi    a4, g_ui
    movi    a8, 7;     s32i a8, a4, 16  /* page_count = 7 (Companion) */
    movi    a8, 1;     s32i a8, a4, 32  /* role = Companion */
    l16ui   a8, a2, NODE_OFF_BATT_MV
    s32i    a8, a4, 40
    movi    a8, g_comp_screen_dirty
    movi    a9, 1
    s8i     a9, a8, 0
    mov     a10, a2
    movi    a11, 0
    call8   comp_refresh_ui

    movi    a10, g_fwstate
    call8   mc_fwstate_confirm
    retw.n
    .size comp_phase2_boot, .-comp_phase2_boot

    .align 4
comp_refresh_ui:
    /* a2 = node, a3 = now_ms */
    entry   sp, 32
    movi    a4, g_ui
    movi    a5, g_comp_screen_dirty
    l8ui    a6, a5, 0
    beqz    a6, .Lcru_chk_msg
    movi    a6, 0
    s8i     a6, a5, 0

    movi    a5, g_comp_screen_mode
    l8ui    a6, a5, 0
    movi    a7, g_board_cfg
    l8ui    a7, a7, BCFG_OFF_DISPLAY_TYPE
    beqi    a6, 2, .Lcru_off_m
    beqi    a6, 1, .Lcru_man_m
    beqi    a7, 2, .Lcru_epd_auto
    movi    a8, 0
    s32i    a8, a4, 20              /* UI_OFF_MODE = 0 (AUTO) */
    s8i     a8, a4, 38              /* UI_OFF_MANOFF_B = 0 */
    s8i     a8, a4, 7               /* UI_OFF_WAKING = 0 */
    movi    a8, 60000
    add     a8, a3, a8
    bnez    a8, 1f; movi a8, 1
1:  s32i    a8, a4, 24              /* UI_OFF_LIT_UNTIL */
    j       .Lcru_chk_msg
.Lcru_epd_auto:
    movi    a8, 1; s32i a8, a4, 20
    movi    a8, 0; s8i  a8, a4, 38; s32i a8, a4, 24
    j       .Lcru_chk_msg
.Lcru_man_m:
    movi    a8, 1; s32i a8, a4, 20; s8i a8, a4, 38
    movi    a8, 0; s32i a8, a4, 24; s8i a8, a4, 7
    j       .Lcru_chk_msg
.Lcru_off_m:
    movi    a8, 2; s32i a8, a4, 20
    movi    a8, 0; s32i a8, a4, 24

.Lcru_chk_msg:
    movi    a5, g_ui_msg_count
    beqz    a5, .Lcru_do_render
    l32i    a6, a5, 0
    movi    a7, g_xt_msg_lit
    l32i    a8, a7, 0
    beq     a6, a8, .Lcru_do_render
    s32i    a6, a7, 0
    movi    a5, g_comp_screen_mode
    l8ui    a6, a5, 0
    bnez    a6, .Lcru_do_render
    l32i    a6, a4, 20
    bnez    a6, .Lcru_do_render
    movi    a8, 60000
    add     a8, a3, a8
    bnez    a8, 2f; movi a8, 1
2:  s32i    a8, a4, 24

.Lcru_do_render:
    mov     a10, a4
    mov     a11, a2
    mov     a12, a3
    movi    a13, g_oled_fb
    call8   mc_ui_render
    beqz    a10, 3f
    call8   app_blit_ui
    retw.n
3:  call8   app_off_ui
    retw.n
    .size comp_refresh_ui, .-comp_refresh_ui


/* ============================================================================
 * Phase 2 Telemetry, GPS, Button & UI Render Helper
 * ============================================================================ */
    .align 4
    .type comp_poll_ui_gps, @function
comp_poll_ui_gps:
    /* a2 = node, a3 = now_ms */
    entry   sp, 48

    /* Poll board PRG button -> mc_ui_btn_event -> mc_ui_render */
    movi    a10, g_ui
    mov     a11, a3
    call8   app_poll_button
    beqz    a10, .Lcpg_ui_tick
    mov     a6, a10
    mov     a10, a3
    movi    a11, 3000
    call8   mc_powersave_note_activity
    mov     a10, a6
    bgez    a10, .Lcpg_btn_act      /* >0 -> UI action; -1 -> wake redraw */
    mov     a10, a2
    mov     a11, a3
    call8   comp_refresh_ui
    j       .Lcpg_gps
.Lcpg_btn_act:
    /* Long-press on Companion page 4 (GPS -> 0x15), page 5 (OTA -> 0x16), or page 6 (Анонс -> 0x17) */
    movi    a4, g_ui
    l32i    a8, a4, 44              /* UI_OFF_ACTION */
    movi    a9, 0x15
    bne     a8, a9, 0f
    movi    a8, 0; s32i a8, a4, 44
    movi    a8, g_ui_gps_valid
    l8ui    a9, a8, 0
    movi    a10, g_comp_gps_en
    movi    a11, 0xFF
    beq     a9, a11, .Lcpg_gps_on
    s8i     a11, a8, 0
    movi    a11, 0; s8i a11, a10, 0
    movi    a10, g_comp_gps_dirty
    movi    a11, 1; s8i a11, a10, 0
    j       2f
.Lcpg_gps_on:
    movi    a11, 0; s8i a11, a8, 0
    movi    a11, 1; s8i a11, a10, 0
    movi    a10, g_comp_gps_dirty
    s8i     a11, a10, 0
    j       2f
0:  movi    a9, 0x16
    bne     a8, a9, 1f
    movi    a8, 0; s32i a8, a4, 44
    movi    a8, g_ui_ota_state
    l8ui    a9, a8, 0
    movi    a10, OTA_UI_READY
    bne     a9, a10, .Lcpg_ota_probe
    movi    a8, g_esp_ota_reboot_req
    movi    a9, 1
    s32i    a9, a8, 0
    j       2f
.Lcpg_ota_probe:
    mov     a10, a2
    movi    a11, g_ota_sess
    movi    a12, g_comp_tx_pkt
    call8   mc_companion_ota_check_trigger
    j       2f
1:  movi    a9, 0x17
    bne     a8, a9, 2f
    movi    a8, 0; s32i a8, a4, 44
    l16ui   a8, a2, NODE_OFF_FLAGS
    movi    a9, (NODE_FLAG_ADVERT | NODE_FLAG_ADVERT_FLOOD)
    or      a8, a8, a9
    s16i    a8, a2, NODE_OFF_FLAGS
    mov     a10, a2
    call8   mc_companion_note_advert
2:  mov     a10, a2
    mov     a11, a3
    call8   comp_refresh_ui
    j       .Lcpg_gps

.Lcpg_ui_tick:
    mov     a10, a2
    call8   mc_companion_ota_check_poll
    movi    a4, g_ui_ble_pin_active
    beqz    a4, 0f
    l32i    a5, a4, 0
    movi    a4, g_ble_pin_ui_prev
    l32i    a6, a4, 0
    beq     a5, a6, 0f
    s32i    a5, a4, 0
    j       .Lcpg_do_tick
0:  movi    a4, g_comp_screen_dirty
    l8ui    a5, a4, 0
    bnez    a5, .Lcpg_do_tick
    movi    a4, g_comp_ts_dirty
    l8ui    a5, a4, 0
    beqz    a5, 1f
    movi    a5, 0
    s8i     a5, a4, 0
    j       .Lcpg_do_tick
1:  movi    a4, g_last_ui_ms
    l32i    a5, a4, 0
    sub     a6, a3, a5
    movi    a8, 1000
    bltu    a6, a8, .Lcpg_gps
.Lcpg_do_tick:
    movi    a4, g_last_ui_ms
    s32i    a3, a4, 0
    mov     a10, a2
    mov     a11, a3
    call8   comp_refresh_ui

.Lcpg_gps:
    /* Persist UI/GPS/TZ preferences ("MCUI" v2) if dirty (defer while BLE connected:
     * SPI flash erase runs rsil 15 for ~50-100ms which would stall active BLE link!) */
    movi    a4, g_comp_gps_dirty
    l8ui    a5, a4, 0
    beqz    a5, .Lcpg_nmea
    call8   hal_ble_is_connected
    bnez    a10, .Lcpg_nmea
    movi    a4, g_comp_gps_dirty
    movi    a5, 0
    s8i     a5, a4, 0
    movi    a4, g_ps_state
    s8i     a5, a4, PS_OFF_PREFS_DIRTY
    movi    a4, g_esp_sim_flash_ptr
    l32i    a4, a4, 0
    bnez    a4, .Lcpg_nmea
    movi    a4, g_esp_comp_base
    l32i    a5, a4, 0
    beqz    a5, .Lcpg_nmea
    movi    a4, g_esp_comp_size
    l32i    a4, a4, 0
    movi    a8, 0xE000
    bltu    a4, a8, .Lcpg_nmea
    movi    a4, g_gps_nv_buf
    movi    a8, 0x4955434D          /* "MCUI" LE */
    s32i    a8, a4, 0
    movi    a8, 2                   /* version = 2 */
    s8i     a8, a4, 4
    movi    a9, g_comp_gps_en
    l8ui    a8, a9, 0
    extui   a8, a8, 0, 1
    movi    a9, g_comp_ui_show_clock
    l8ui    a9, a9, 0
    extui   a9, a9, 0, 1
    slli    a9, a9, 1
    or      a8, a8, a9
    movi    a9, g_comp_screen_mode
    l8ui    a9, a9, 0
    extui   a9, a9, 0, 2
    slli    a9, a9, 2
    or      a8, a8, a9
    /* Save NODE_FLAG_POWERSAVING into bit 4 (0x10) of MCUI[5] */
    l16ui   a9, a2, NODE_OFF_FLAGS
    extui   a9, a9, 1, 1
    slli    a9, a9, 4
    or      a8, a8, a9
    s8i     a8, a4, 5
    movi    a9, NODE_OFF_TZ_QUARTER_HRS
    add     a9, a2, a9
    l8ui    a8, a9, 0
    s8i     a8, a4, 6
    movi    a8, 0
    s8i     a8, a4, 7
    movi    a10, g_esp_flash_ops
    movi    a8, 0xC000
    add     a11, a5, a8
    movi    a8, 0xD000
    add     a12, a5, a8
    mov     a13, a4
    movi    a14, 8
    call8   mc_storage_save_pair_safe

.Lcpg_nmea:
    /* Parse buffered NMEA sentence (#48 coherent UTC) */
    movi    a4, g_nmea_len
    l32i    a5, a4, 0
    beqz    a5, .Lcpg_lpp
    movi    a8, 0
    s32i    a8, a4, 0
    movi    a10, g_gps
    movi    a11, g_nmea_buf
    mov     a12, a5
    mov     a13, a3
    call8   mc_gps_parse_nmea

.Lcpg_lpp:
    /* Periodic 60s CayenneLPP battery voltage update */
    movi    a4, g_last_tel_ms
    l32i    a5, a4, 0
    sub     a6, a3, a5
    movi    a8, 60000
    bltu    a6, a8, .Lcpg_done
    s32i    a3, a4, 0
    call8   hal_read_batt_mv
    s16i    a10, a2, NODE_OFF_BATT_MV
    movi    a11, 10
    call8   xt_udiv32
    mov     a14, a10
    movi    a10, g_lpp_buf
    movi    a11, 0
    movi    a12, 64
    movi    a13, 1
    call8   mc_lpp_add_volt
    mov     a5, a10
    call8   hal_read_temp_dC
    movi    a8, MC_TEMP_INVALID
    beq     a10, a8, .Lcpg_done
    movi    a8, NODE_OFF_TEMP_DC
    add     a8, a2, a8
    s16i    a10, a8, 0
    movi    a8, NODE_OFF_TEMP_VALID
    add     a8, a2, a8
    movi    a9, 1
    s8i     a9, a8, 0
    mov     a14, a10
    movi    a10, g_lpp_buf
    mov     a11, a5
    movi    a12, 64
    movi    a13, 1
    call8   mc_lpp_add_temp

.Lcpg_done:
    retw.n
    .size comp_poll_ui_gps, .-comp_poll_ui_gps


/* ============================================================================
 * Internal helper: broadcast self-advert over SX1262
 * ============================================================================ */
    .align 4
    .type comp_send_advert, @function
comp_send_advert:
    entry   sp, 32
    movi    a6, g_node
    l16ui   a7, a6, NODE_OFF_FLAGS
    movi    a8, ~(NODE_FLAG_ADVERT | NODE_FLAG_ADVERT_FLOOD)
    and     a8, a7, a8
    s16i    a8, a6, NODE_OFF_FLAGS

    mov     a10, a6
    movi    a11, g_tx_pkt
    call8   mc_advert_build_packet
    beqz    a10, .Lcsa_done
    movi    a8, NODE_FLAG_ADVERT_FLOOD
    and     a8, a7, a8
    bnez    a8, 1f
    movi    a8, g_tx_pkt
    l8ui    a9, a8, PKT_OFF_HEADER
    movi    a10, ~MC_PH_ROUTE_MASK; and a9, a9, a10
    movi    a10, MC_ROUTE_DIRECT;   or  a9, a9, a10
    s8i     a9, a8, PKT_OFF_HEADER
1:  movi    a10, g_tx_pkt
    movi    a11, g_rf_buf
    call8   mc_packet_encode
    bltz    a10, .Lcsa_done
    mov     a4, a10

    movi    a5, g_board_cfg
    l8ui    a10, a5, BCFG_OFF_LED
    movi    a11, 1
    call8   hal_gpio_write
    movi    a10, g_rf_buf
    mov     a11, a4
    call8   sx1262_tx
    l8ui    a10, a5, BCFG_OFF_LED
    movi    a11, 0
    call8   hal_gpio_write

    movi    a6, g_node
    l32i    a8, a6, NODE_OFF_TX_COUNT
    addi    a8, a8, 1
    s32i    a8, a6, NODE_OFF_TX_COUNT
.Lcsa_done:
    retw.n
    .size comp_send_advert, .-comp_send_advert

/* Internal helper: transmit g_comp_tx_pkt if NODE_FLAG_TX_PENDING is set */
    .align 4
    .type comp_flush_pending_tx, @function
comp_flush_pending_tx:
    entry   sp, 32
    movi    a2, g_node
    l16ui   a3, a2, NODE_OFF_FLAGS
    movi    a4, NODE_FLAG_TX_PENDING
    and     a5, a3, a4
    beqz    a5, .Lcfpt_done
    movi    a4, ~NODE_FLAG_TX_PENDING
    and     a3, a3, a4
    s16i    a3, a2, NODE_OFF_FLAGS

    movi    a10, g_comp_tx_pkt
    movi    a11, g_rf_buf
    call8   mc_packet_encode
    blti    a10, 1, .Lcfpt_done
    mov     a4, a10

    movi    a5, g_board_cfg
    l8ui    a10, a5, BCFG_OFF_LED
    movi    a11, 1
    call8   hal_gpio_write
    movi    a10, g_rf_buf
    mov     a11, a4
    call8   sx1262_tx
    l8ui    a10, a5, BCFG_OFF_LED
    movi    a11, 0
    call8   hal_gpio_write

    l32i    a8, a2, NODE_OFF_TX_COUNT
    addi    a8, a8, 1
    s32i    a8, a2, NODE_OFF_TX_COUNT
.Lcfpt_done:
    retw.n
    .size comp_flush_pending_tx, .-comp_flush_pending_tx

/* ============================================================================
 * Native ESP32-S3 BLE Poll, Config Sync & NUS Frame Dispatcher (Companion)
 *   void comp_sync_ble_cfg(Node *node=a2)
 *   void comp_poll_ble(Node *node=a2, u32 now_ms=a3)
 * ============================================================================ */
    .align 4
    .type comp_sync_ble_cfg, @function
comp_sync_ble_cfg:
    entry   sp, 32
    /* Sync PIN changes (CMD_SET_DEVICE_PIN) */
    movi    a4, g_comp_pin
    l32i    a5, a4, 0
    bnez    a5, 1f
    movi    a5, 123456
1:  movi    a6, g_ble_last_pin
    l32i    a7, a6, 0
    beq     a5, a7, 2f
    s32i    a5, a6, 0
    mov     a10, a5
    call8   hal_ble_set_pin
2:
    /* Sync advertising name changes (set name / set ble.name) */
    movi    a4, g_comp_ble_name
    l8ui    a5, a4, 0
    bnez    a5, 3f
    addi    a4, a2, NODE_OFF_NAME
3:  movi    a6, g_ble_last_name
    movi    a7, 0
4:  add     a8, a4, a7; l8ui a8, a8, 0
    add     a9, a6, a7; l8ui a9, a9, 0
    bne     a8, a9, 5f
    beqz    a8, .Lcsbc_done
    addi    a7, a7, 1
    movi    a10, 31
    bltu    a7, a10, 4b
    j       .Lcsbc_done
5:  /* Copy new name into g_ble_last_name & refresh BLE advertising */
    movi    a7, 0
6:  add     a8, a4, a7; l8ui a8, a8, 0
    add     a9, a6, a7; s8i  a8, a9, 0
    beqz    a8, 7f
    addi    a7, a7, 1
    movi    a10, 31
    bltu    a7, a10, 6b
    movi    a8, 0; s8i a8, a6, 31
7:  addi    a10, a2, NODE_OFF_NAME
    movi    a11, 0
    call8   hal_ble_update_name
.Lcsbc_done:
    retw.n
    .size comp_sync_ble_cfg, .-comp_sync_ble_cfg

    .align 4
    .type comp_poll_ble, @function
comp_poll_ble:
    /* a2 = node, a3 = now_ms */
    entry   sp, 48
    mov     a10, a3
    call8   hal_ble_poll

    /* Persist newly paired/updated BLE LESC bonds ONLY when disconnected!
     * (ESP32-S3 SPI flash erase masks all IRQs via rsil 15 for ~50-100ms,
     * which would stall RW-BLE link events if executed mid-connection.) */
    call8   hal_ble_is_connected
    bnez    a10, .Lcpbl_rx
    addi    a10, sp, 0              /* const u8 *ptr out */
    call8   hal_ble_take_bonds_dirty
    beqz    a10, .Lcpbl_rx
    mov     a6, a10                 /* byte_len */
    movi    a4, g_esp_sim_flash_ptr
    l32i    a4, a4, 0
    bnez    a4, .Lcpbl_rx
    movi    a4, g_esp_comp_base
    l32i    a5, a4, 0
    beqz    a5, .Lcpbl_rx
    movi    a4, g_esp_comp_size
    l32i    a4, a4, 0
    movi    a8, 0xA000
    bltu    a4, a8, .Lcpbl_rx
    movi    a10, g_esp_flash_ops
    movi    a8, 0x8000
    add     a11, a5, a8
    movi    a8, 0x9000
    add     a12, a5, a8
    l32i    a13, sp, 0              /* ptr to exported bonds */
    mov     a14, a6                 /* byte_len */
    call8   mc_storage_save_pair_safe

.Lcpbl_rx:
    movi    a10, g_ble_rx_frame
    movi    a11, 256
    call8   hal_ble_recv_frame
    beqz    a10, .Lcpbl_done
    mov     a7, a10                 /* payload len */
    mov     a10, a3
    movi    a11, 3000
    call8   mc_powersave_note_activity
    movi    a6, g_ble_rx_frame
    l8ui    a8, a6, 0               /* opcode */

    /* 1. Binary OTA 0xF0..0xF6 -> mc_ota_handle_req */
    movi    a9, REQ_TYPE_OTA_BEGIN
    bltu    a8, a9, .Lcpbl_mcrs
    movi    a9, REQ_TYPE_OTA_MANIFEST
    bltu    a9, a8, .Lcpbl_mcrs
    movi    a9, g_ui_ota_src
    beqz    a9, 1f
    movi    a10, 'B'; s8i a10, a9, 0
    movi    a10, 'L'; s8i a10, a9, 1
    movi    a10, 'E'; s8i a10, a9, 2
    movi    a10, 0;   s8i a10, a9, 3
1:  movi    a9, g_ble_tx_frame
    s8i     a8, a9, 0
    movi    a10, g_ota_sess
    mov     a11, a8
    addi    a12, a6, 1
    addi    a13, a7, -1
    addi    a14, a9, 1
    movi    a15, 255
    call8   mc_ota_handle_req
    beqz    a10, 2f
    addi    a11, a10, 1
    movi    a10, g_ble_tx_frame
    call8   hal_ble_send_frame
2:  mov     a10, a2
    mov     a11, a3
    call8   comp_refresh_ui
    j       .Lcpbl_rx

.Lcpbl_mcrs:
    /* 2. MCRS v3 (0x70) -> mc_mcrs_handle_cmd */
    movi    a9, MCRS_OPCODE
    bne     a8, a9, .Lcpbl_std
    mov     a10, a2
    mov     a11, a6
    mov     a12, a7
    movi    a13, g_ble_tx_frame
    movi    a14, 256
    call8   mc_mcrs_handle_cmd
    beqz    a10, .Lcpbl_mcrs_fl
    mov     a11, a10
    movi    a10, g_ble_tx_frame
    call8   hal_ble_send_frame
.Lcpbl_mcrs_fl:
    call8   comp_flush_pending_tx
    j       .Lcpbl_rx

.Lcpbl_std:
    /* 3. Standard Companion v14 frame: wrap raw NUS body with '<' len_lo len_hi */
    movi    a9, COMP_MAX_FRAME_SIZE
    bltu    a9, a7, .Lcpbl_rx
    movi    a9, g_in_frame
    movi    a10, COMP_FRAME_IN
    s8i     a10, a9, 0
    s8i     a7, a9, 1
    srli    a10, a7, 8
    s8i     a10, a9, 2
    movi    a10, 0
3:  bgeu    a10, a7, 4f
    add     a11, a6, a10; l8ui a11, a11, 0
    add     a12, a9, a10; s8i  a11, a12, 3
    addi    a10, a10, 1
    j       3b
4:  mov     a10, a2
    mov     a11, a9
    addi    a12, a7, 3
    movi    a13, g_out_frame
    movi    a14, 260
    call8   mc_companion_handle_frame
    bltui   a10, 4, .Lcpbl_post
    movi    a11, g_out_frame + 3
    addi    a12, a10, -3
    mov     a10, a11
    mov     a11, a12
    call8   hal_ble_send_frame
.Lcpbl_post:
    call8   comp_flush_pending_tx
    mov     a10, a2
    call8   comp_sync_ble_cfg
    l16ui   a8, a2, NODE_OFF_FLAGS
    movi    a9, NODE_FLAG_RADIO_DIRTY; and a9, a8, a9; beqz a9, 5f
    movi    a9, ~NODE_FLAG_RADIO_DIRTY; and a8, a8, a9; s16i a8, a2, NODE_OFF_FLAGS
    movi    a10, NODE_OFF_RADIO; add a10, a2, a10; call8 sx1262_init
5:  l16ui   a8, a2, NODE_OFF_FLAGS
    movi    a9, NODE_FLAG_ADVERT; and a9, a8, a9; beqz a9, .Lcpbl_rx
    call8   comp_send_advert
    j       .Lcpbl_rx

.Lcpbl_done:
    retw.n
    .size comp_poll_ble, .-comp_poll_ble


/* ============================================================================
 * void app_main(void)
 * Register map (main loop): a4=&g_node, a5=&g_board_cfg, sp+0=snr, sp+1=rssi.
 * ============================================================================ */
    .align 4
    .global app_main
    .type app_main, @function
app_main:
    entry   sp, 64

    movi    a4, g_node
    movi    a5, g_board_cfg

    /* Copy board name into node_name */
    l32i    a8, a5, BCFG_OFF_NAME_PTR
    addi    a9, a4, NODE_OFF_NAME
    movi    a10, 31
.Lcm_cpname:
    beqz    a10, .Lcm_name_nul
    l8ui    a11, a8, 0
    beqz    a11, .Lcm_name_nul
    s8i     a11, a9, 0
    addi    a8, a8, 1
    addi    a9, a9, 1
    addi    a10, a10, -1
    j       .Lcm_cpname
.Lcm_name_nul:
    movi    a11, 0
    s8i     a11, a9, 0

    /* Default MeshCore LoRa parameters */
    movi    a8, 869618000
    s32i    a8, a4, NODE_OFF_RADIO + RCFG_OFF_FREQ_HZ
    movi    a8, 62500
    s32i    a8, a4, NODE_OFF_RADIO + RCFG_OFF_BW_HZ
    movi    a8, 8
    s8i     a8, a4, NODE_OFF_RADIO + RCFG_OFF_SF
    movi    a8, 5
    s8i     a8, a4, NODE_OFF_RADIO + RCFG_OFF_CR
    l8ui    a8, a5, BCFG_OFF_TX_DBM
    s8i     a8, a4, NODE_OFF_RADIO + RCFG_OFF_TX_POWER
    l8ui    a8, a5, BCFG_OFF_RADIO_FLAGS
    s8i     a8, a4, NODE_OFF_RADIO + RCFG_OFF_FLAGS
    movi    a8, 32
    s16i    a8, a4, NODE_OFF_RADIO + RCFG_OFF_PREAMBLE
    movi    a8, 0x14
    s8i     a8, a4, NODE_OFF_RADIO + RCFG_OFF_SW_HI
    movi    a8, 0x24
    s8i     a8, a4, NODE_OFF_RADIO + RCFG_OFF_SW_LO

    /* Companion role = CHAT (1), repeat_enabled = 0 */
    movi    a8, MC_ADV_TYPE_CHAT
    s8i     a8, a4, NODE_OFF_ROLE
    movi    a8, RPTR_MAX_FLOOD_HOPS
    s8i     a8, a4, NODE_OFF_MAX_HOPS
    l8ui    a8, a5, BCFG_OFF_BOARD_ID
    s8i     a8, a4, NODE_OFF_BOARD_ID
    movi    a8, 0
    s16i    a8, a4, NODE_OFF_FLAGS

    call8   hal_read_batt_mv
    s16i    a10, a4, NODE_OFF_BATT_MV

    /* Sample internal die temp once at boot (before Wi-Fi PHY init) */
    call8   hal_read_temp_dC
    movi    a8, MC_TEMP_INVALID
    beq     a10, a8, 1f
    movi    a8, NODE_OFF_TEMP_DC
    add     a8, a4, a8
    s16i    a10, a8, 0
    movi    a8, NODE_OFF_TEMP_VALID
    add     a8, a4, a8
    movi    a9, 1
    s8i     a9, a8, 0
1:

    /* Run Phase 2 boot initialization (trial rollback, OTA, BLE+TRNG, LFS/storage, UI) */
    mov     a10, a4
    call8   comp_phase2_boot

    /* Auto-detect I2C sensors on ESP32-S3 I2C0 bus */
    mov     a10, a4
    call8   hal_sensors_init

    /* Init SX1262, confirm ESP32 trial boot, and start native ESP32-S3 BLE */
    movi    a10, NODE_OFF_RADIO
    add     a10, a4, a10
    call8   sx1262_init
    call8   hal_esp_ota_confirm

    /* Load persisted BLE LESC bonds (CompBlob::Bonds at +0x8000/+0x9000) before hal_ble_start */
    movi    a6, 0                   /* bonds_len = 0 */
    movi    a8, g_esp_sim_flash_ptr
    l32i    a8, a8, 0
    bnez    a8, .Lcm_ble_go
    movi    a8, g_esp_comp_base
    l32i    a7, a8, 0
    beqz    a7, .Lcm_ble_go
    movi    a8, g_esp_comp_size
    l32i    a8, a8, 0
    movi    a9, 0xA000
    bltu    a8, a9, .Lcm_ble_go
    movi    a10, g_esp_flash_ops
    movi    a8, 0x8000
    add     a11, a7, a8
    movi    a8, 0x9000
    add     a12, a7, a8
    movi    a13, g_ble_bonds_buf
    movi    a14, 200
    call8   mc_storage_load_pair_safe
    movi    a8, 50
    blt     a10, a8, .Lcm_ble_go
    movi    a8, 200
    bgeu    a8, a10, 0f
    mov     a10, a8
0:  mov     a6, a10

.Lcm_ble_go:
    movi    a8, g_comp_pin
    l32i    a11, a8, 0
    bnez    a11, 1f
    movi    a11, 123456
1:  movi    a8, g_ble_last_pin
    s32i    a11, a8, 0
    /* Seed g_ble_last_name so boot does not trigger a redundant start_adv in comp_sync_ble_cfg */
    movi    a8, g_comp_ble_name
    l8ui    a9, a8, 0
    bnez    a9, 2f
    addi    a8, a4, NODE_OFF_NAME
2:  movi    a9, g_ble_last_name
    movi    a10, 0
3:  add     a12, a8, a10; l8ui a12, a12, 0
    add     a13, a9, a10; s8i  a12, a13, 0
    beqz    a12, 4f
    addi    a10, a10, 1
    movi    a12, 31
    bltu    a10, a12, 3b
    movi    a12, 0; s8i a12, a9, 31
4:  addi    a10, a4, NODE_OFF_NAME
    movi    a12, g_ble_bonds_buf
    mov     a13, a6
    bnez    a6, 5f
    movi    a12, 0
5:  movi    a14, 0                  /* is_ota = 0 -> "MeshCore-<name>" */
    call8   hal_ble_start

    call8   hal_millis
    movi    a8, g_last_sec_ms
    s32i    a10, a8, 0
    call8   mc_powersave_init

    /* === Main Companion Loop === */
.Lcomp_loop:
    call8   hal_wdt_feed
    call8   hal_millis
    s32i    a10, a4, NODE_OFF_UPTIME_MS

    /* 1 Hz RTC tick (catch-up loop handles slow e-paper refreshes > 1s) */
    movi    a8, g_last_sec_ms
    l32i    a9, a8, 0
    movi    a12, 1000
.Lcomp_1hz:
    sub     a11, a10, a9
    bltu    a11, a12, .Lcomp_1hz_done
    add     a9, a9, a12
    s32i    a9, a8, 0
    l32i    a11, a4, NODE_OFF_RTC_SEC
    addi    a11, a11, 1
    s32i    a11, a4, NODE_OFF_RTC_SEC
    movi    a13, g_unix_ms
    l32i    a14, a13, 0
    l32i    a15, a13, 4
    add     a11, a14, a12
    bgeu    a11, a14, 1f
    addi    a15, a15, 1
1:  s32i    a11, a13, 0
    s32i    a15, a13, 4
    j       .Lcomp_1hz
.Lcomp_1hz_done:
    mov     a11, a10
    mov     a10, a4
    call8   comp_poll_ui_gps
    l32i    a10, a4, NODE_OFF_UPTIME_MS
    call8   mc_wifi_rt_poll
    mov     a10, a4
    l32i    a11, a4, NODE_OFF_UPTIME_MS
    call8   comp_poll_ble

    /* 1. Poll SX1262 for received LoRa packets */
    movi    a10, g_rf_buf
    movi    a11, MC_MAX_TRANS_UNIT
    addi    a12, sp, 0
    addi    a13, sp, 1
    call8   sx1262_poll_rx
    blti    a10, 1, .Lcomp_poll_host
    mov     a6, a10                     /* save raw_len */
    l32i    a10, a4, NODE_OFF_UPTIME_MS
    movi    a11, 2000
    call8   mc_powersave_note_activity

    /* Emit PUSH_CODE_LOG_RX_DATA (0x88) before SeenTable filter so repeater echoes reach app */
    movi    a8, 173
    bltu    a8, a6, .Lcomp_parse_rx
    movi    a7, g_out_frame
    movi    a8, COMP_FRAME_OUT
    s8i     a8, a7, 0
    addi    a8, a6, 3
    s8i     a8, a7, 1
    movi    a8, 0
    s8i     a8, a7, 2
    movi    a8, PUSH_CODE_LOG_RX_DATA
    s8i     a8, a7, 3
    l8ui    a8, sp, 0
    s8i     a8, a7, 4
    l8ui    a8, sp, 1
    neg     a8, a8
    s8i     a8, a7, 5
    movi    a8, g_rf_buf
    addi    a9, a7, 6
    mov     a12, a6
.Lcomp_log_rx_cp:
    l8ui    a11, a8, 0
    s8i     a11, a9, 0
    addi    a8, a8, 1
    addi    a9, a9, 1
    addi    a12, a12, -1
    bnez    a12, .Lcomp_log_rx_cp
    mov     a10, a7
    addi    a11, a6, 6
    call8   hal_serial_write
    movi    a10, g_out_frame + 3
    addi    a11, a6, 3
    call8   hal_ble_send_frame

.Lcomp_parse_rx:
    mov     a11, a6
    movi    a10, g_rf_buf
    movi    a12, g_rx_pkt
    call8   mc_packet_parse
    beqz    a10, .Lcomp_poll_host

    movi    a6, g_rx_pkt
    l8ui    a8, sp, 0
    s8i     a8, a6, PKT_OFF_SNR
    l8ui    a8, sp, 1
    s8i     a8, a6, PKT_OFF_RSSI

    /* Save incoming path_len BEFORE mc_mesh_route_rx mutates pkt.path_len for client_repeat */
    l8ui    a8, a6, PKT_OFF_PATH_LEN
    movi    a9, g_orig_plen; s8i a8, a9, 0

    mov     a10, a4
    mov     a11, a6
    call8   mc_mesh_route_rx
    beqz    a10, .Lcomp_poll_host
    movi    a9, g_route_act; s8i a10, a9, 0

    l8ui    a8, a6, PKT_OFF_PATH_LEN
    movi    a9, g_fwd_plen; s8i a8, a9, 0
    movi    a9, g_orig_plen; l8ui a8, a9, 0
    s8i     a8, a6, PKT_OFF_PATH_LEN

    /* Phase 2 RX dispatch: Signed Network Time Sync (#time GRP_DATA, ADVERT 0x4000, ANON_REQ 0x1E RESPONSE) */
    mov     a10, a4
    mov     a11, a6
    call8   mc_timesync_rx_packet
    l8ui    a7, a6, PKT_OFF_HEADER
    extui   a7, a7, MC_PH_TYPE_SHIFT, 4
    beqz    a10, .Lcomp_chk_txt
    beqi    a7, MC_PT_GRP_DATA, .Lcomp_restore_fwd
    beqi    a7, MC_PT_RESPONSE, .Lcomp_restore_fwd
    beqi    a7, MC_PT_PATH,     .Lcomp_restore_fwd

.Lcomp_chk_txt:
    /* Run Flood Guard + Room message post cache on TXT_MSG */
    movi    a8, MC_PT_TXT_MSG
    bne     a7, a8, .Lcomp_chk_lora_ota
    movi    a10, g_fg
    movi    a11, 1                  /* PATH+ACK 20s flood guard */
    addi    a12, a6, PKT_OFF_PAYLOAD
    l32i    a13, a4, NODE_OFF_UPTIME_MS
    movi    a14, 0
    movi    a15, 0
    call8   mc_flood_guard_check
    movi    a10, g_room
    addi    a11, a4, NODE_OFF_PUB_KEY
    l32i    a12, a4, NODE_OFF_RTC_SEC
    addi    a13, a6, PKT_OFF_PAYLOAD
    l16ui   a14, a6, PKT_OFF_PAYLOAD_LEN
    call8   mc_room_handle_post
    j       .Lcomp_run_rx_core

.Lcomp_chk_lora_ota:
    movi    a8, MC_PT_RAW_CUSTOM
    bne     a7, a8, .Lcomp_run_rx_core
    l16ui   a8, a6, PKT_OFF_PAYLOAD_LEN
    beqz    a8, .Lcomp_run_rx_core
    l8ui    a9, a6, PKT_OFF_PAYLOAD
    movi    a10, REQ_TYPE_OTA_BEGIN;    bltu a9, a10, .Lcomp_run_rx_core
    movi    a10, REQ_TYPE_OTA_MANIFEST; bltu a10, a9, .Lcomp_run_rx_core
    movi    a10, g_ui_ota_src; beqz a10, 1f
    movi    a11, 'L'; s8i a11, a10, 0
    movi    a11, 'o'; s8i a11, a10, 1
    movi    a11, 'R'; s8i a11, a10, 2
    movi    a11, 'a'; s8i a11, a10, 3
    movi    a11, 0;   s8i a11, a10, 4
1:  movi    a7, g_out_frame; s8i a9, a7, 3
    movi    a10, g_ota_sess; mov a11, a9; addi a12, a6, (PKT_OFF_PAYLOAD + 1); addi a13, a8, -1
    movi    a14, g_out_frame + 4; movi a15, 255
    call8   mc_ota_handle_req
    beqz    a10, .Lcomp_disp_upd
    addi    a10, a10, 1
    movi    a7, g_out_frame
    movi    a8, COMP_FRAME_OUT; s8i a8, a7, 0
    s8i     a10, a7, 1; extui a8, a10, 8, 8; s8i a8, a7, 2
    addi    a11, a10, 3; mov a10, a7; call8 hal_serial_write
    j       .Lcomp_disp_upd

.Lcomp_run_rx_core:
    /* Full Companion RX processor (GRP_DATA, GRP_TXT, TXT_MSG, ADVERT, ACK, REQ, RESPONSE, PATH, TRACE, CONTROL, RAW_CUSTOM) */
    mov     a10, a4
    mov     a11, a6
    movi    a12, g_out_frame
    movi    a13, g_ack_pkt
    call8   mc_companion_rx_packet
    beqz    a10, .Lcomp_chk_rx_ack
    mov     a7, a10                 /* total frame len (3 + body_len) */
    movi    a10, g_out_frame
    mov     a11, a7
    call8   hal_serial_write
    movi    a10, g_out_frame + 3
    addi    a11, a7, -3
    call8   hal_ble_send_frame

.Lcomp_chk_rx_ack:
    movi    a8, g_ack_pkt
    l16ui   a9, a8, PKT_OFF_PAYLOAD_LEN
    beqz    a9, .Lcomp_restore_fwd
    mov     a10, a8
    movi    a11, g_rf_buf
    call8   mc_packet_encode
    blti    a10, 1, .Lcomp_restore_fwd
    mov     a7, a10
    l8ui    a10, a5, BCFG_OFF_LED; movi a11, 1; call8 hal_gpio_write
    movi    a10, g_rf_buf; mov a11, a7; call8 sx1262_tx
    l8ui    a10, a5, BCFG_OFF_LED; movi a11, 0; call8 hal_gpio_write
    l32i    a8, a4, NODE_OFF_TX_COUNT; addi a8, a8, 1; s32i a8, a4, NODE_OFF_TX_COUNT

.Lcomp_restore_fwd:
    movi    a9, g_fwd_plen; l8ui a8, a9, 0
    s8i     a8, a6, PKT_OFF_PATH_LEN
    movi    a9, g_route_act; l8ui a8, a9, 0
    movi    a9, ROUTE_FORWARD_FLOOD
    bltu    a8, a9, .Lcomp_disp_upd
    mov     a10, a6; movi a11, g_rf_buf; call8 mc_packet_encode
    blti    a10, 1, .Lcomp_disp_upd
    mov     a7, a10
    l8ui    a10, a5, BCFG_OFF_LED; movi a11, 1; call8 hal_gpio_write
    movi    a10, g_rf_buf; mov a11, a7; call8 sx1262_tx
    l8ui    a10, a5, BCFG_OFF_LED; movi a11, 0; call8 hal_gpio_write
    l32i    a8, a4, NODE_OFF_TX_COUNT; addi a8, a8, 1; s32i a8, a4, NODE_OFF_TX_COUNT

.Lcomp_disp_upd:
    mov     a10, a4
    l32i    a11, a4, NODE_OFF_UPTIME_MS
    call8   comp_refresh_ui

    /* 2. Poll host serial for MeshCore v14 / MCRS v3 / OTA / BLE frames ('<' len_lo len_hi body...) */
.Lcomp_poll_host:
    call8   hal_serial_read_byte
    bgez    a10, .Lcomp_got_byte

    /* 400 ms inter-byte timeout resets torn '<' parser state */
    movi    a6, g_rx_state
    l32i    a7, a6, 0
    beqz    a7, .Lcomp_idle_iter
    l32i    a8, a4, NODE_OFF_UPTIME_MS
    movi    a9, g_rx_last_ms
    l32i    a9, a9, 0
    sub     a8, a8, a9
    movi    a9, 400
    bltu    a8, a9, .Lcomp_idle_iter
    movi    a8, 0
    s32i    a8, a6, 0

.Lcomp_idle_iter:
    /* Poll TimeSync auto-request timer / pending expiry when TX slot is free */
    l16ui   a8, a4, NODE_OFF_FLAGS
    movi    a9, NODE_FLAG_TX_PENDING
    and     a9, a8, a9
    bnez    a9, .Lcomp_do_flush_tx
    mov     a10, a4
    movi    a11, g_comp_tx_pkt
    call8   mc_timesync_poll
    beqz    a10, .Lcomp_do_flush_tx
    l16ui   a8, a4, NODE_OFF_FLAGS
    movi    a9, NODE_FLAG_TX_PENDING
    or      a8, a8, a9
    s16i    a8, a4, NODE_OFF_FLAGS
.Lcomp_do_flush_tx:
    call8   comp_flush_pending_tx
    l16ui   a8, a4, NODE_OFF_FLAGS
    movi    a9, NODE_FLAG_ADVERT
    and     a9, a8, a9
    beqz    a9, 1f
    call8   comp_send_advert
1:  movi    a8, g_esp_ota_reboot_req
    l32i    a9, a8, 0
    bnez    a9, .Lcomp_ota_chk_reb
    /* Stream pending CMD_GET_CONTACTS frames when serial & BLE TX ready */
    call8   hal_ble_tx_has_room
    beqz    a10, .Lcomp_do_idle
    movi    a10, g_out_frame
    call8   mc_companion_poll_iter_frame
    beqz    a10, .Lcomp_do_idle
    mov     a7, a10
    mov     a11, a7
    movi    a10, g_out_frame
    call8   hal_serial_write
    bltui   a7, 4, .Lcomp_loop
    movi    a10, g_out_frame + 3
    addi    a11, a7, -3
    call8   hal_ble_send_frame
    j       .Lcomp_loop
.Lcomp_do_idle:
    /* Power Saving idle policy (when NODE_FLAG_POWERSAVING is set and idle) */
    l16ui   a8, a4, NODE_OFF_FLAGS
    bbci    a8, 1, .Lcomp_std_idle
    movi    a8, g_rx_state
    l32i    a8, a8, 0
    bnez    a8, .Lcomp_std_idle
    movi    a8, g_ui_ota_state
    l32i    a8, a8, 0
    bnez    a8, .Lcomp_std_idle
    movi    a8, g_ui
    l8ui    a9, a8, 4               /* UI_OFF_IS_DOWN */
    bnez    a9, .Lcomp_std_idle
    l8ui    a9, a8, 6               /* UI_OFF_CLICKS */
    bnez    a9, .Lcomp_std_idle
    l32i    a8, a4, NODE_OFF_UPTIME_MS
    movi    a9, g_ps_state
    l32i    a9, a9, PS_OFF_AWAKE_UNTIL_MS
    sub     a8, a8, a9
    bltz    a8, .Lcomp_std_idle
    movi    a8, mc_wifi_rt_is_awake
    beqz    a8, .Lcomp_ps_chk_ble
    callx8  a8
    bnez    a10, .Lcomp_std_idle

.Lcomp_ps_chk_ble:
    movi    a8, g_s3_ble_running
    beqz    a8, .Lcomp_ps_xtal10
    l32i    a8, a8, 0
    bnez    a8, .Lcomp_ps_ble

.Lcomp_ps_xtal10:
    call8   hal_usb_host_active
    movi    a7, 250
    bnez    a10, 1f
    l32i    a8, a4, NODE_OFF_UPTIME_MS
    movi    a9, 120000
    movi    a7, 1000
    bltu    a8, a9, 1f
    movi    a7, 2000
1:
    call8   hal_cpu_set_xtal10
    mov     a10, a7
    call8   hal_idle_sleep_ms
    mov     a7, a10
    call8   hal_cpu_set_xtal40
    beqz    a7, .Lcomp_loop
    call8   hal_millis
    mov     a11, a10
    mov     a10, a7
    call8   mc_powersave_record
    j       .Lcomp_loop

.Lcomp_ps_ble:
    /* BLE active: keep 40 MHz XTAL, sleep 15/100 ms with instant BLE/DIO1/BTN wake */
    call8   hal_ble_is_connected
    mov     a8, a10
    movi    a10, 100
    beqz    a8, 1f
    movi    a10, 15
1:
    call8   hal_idle_sleep_ms
    mov     a7, a10
    beqz    a7, .Lcomp_loop
    call8   hal_millis
    mov     a11, a10
    mov     a10, a7
    call8   mc_powersave_record
    j       .Lcomp_loop

.Lcomp_std_idle:
    call8   hal_ble_is_connected
    beqz    a10, 2f
    movi    a10, 2
    j       3f
2:  movi    a10, 8
3:  call8   hal_idle_ms
    j       .Lcomp_loop

.Lcomp_got_byte:
    mov     a7, a10
    l32i    a10, a4, NODE_OFF_UPTIME_MS
    movi    a11, 3000
    call8   mc_powersave_note_activity
    mov     a10, a7
    l32i    a8, a4, NODE_OFF_UPTIME_MS
    movi    a9, g_rx_last_ms
    s32i    a8, a9, 0

    movi    a6, g_rx_state
    l32i    a7, a6, 0
    beqz    a7, .Lcf_st0
    movi    a8, 1
    beq     a7, a8, .Lcf_st1
    movi    a8, 2
    beq     a7, a8, .Lcf_st2
    j       .Lcf_st3

.Lcf_st0:
    movi    a8, COMP_FRAME_IN       /* '<' */
    bne     a10, a8, .Lcomp_loop
    movi    a9, g_in_frame
    s8i     a10, a9, 0
    movi    a8, 1
    s32i    a8, a6, 0
    j       .Lcomp_loop

.Lcf_st1:
    movi    a9, g_in_frame
    s8i     a10, a9, 1
    movi    a9, g_rx_expect
    s32i    a10, a9, 0
    movi    a8, 2
    s32i    a8, a6, 0
    j       .Lcomp_loop

.Lcf_st2:
    movi    a9, g_in_frame
    s8i     a10, a9, 2
    movi    a9, g_rx_expect
    l32i    a8, a9, 0
    slli    a10, a10, 8
    or      a8, a8, a10
    beqz    a8, .Lcf_reset
    movi    a10, COMP_MAX_FRAME_SIZE /* FIX #49: 176B cap */
    bltu    a10, a8, .Lcf_reset
    s32i    a8, a9, 0
    movi    a9, g_rx_idx
    movi    a8, 3
    s32i    a8, a9, 0
    movi    a8, 3
    s32i    a8, a6, 0
    j       .Lcomp_loop

.Lcf_st3:
    movi    a9, g_rx_idx
    l32i    a8, a9, 0
    movi    a11, g_in_frame
    add     a11, a11, a8
    s8i     a10, a11, 0
    addi    a8, a8, 1
    s32i    a8, a9, 0

    movi    a9, g_rx_expect
    l32i    a9, a9, 0
    addi    a9, a9, 3               /* total frame bytes = 3 + expect */
    bltu    a8, a9, .Lcomp_loop

    /* Complete frame received! Reset parser, flush any pending TX, and dispatch */
    movi    a10, 0
    s32i    a10, a6, 0
    s32i    a9, sp, 4               /* save total frame len */
    call8   comp_flush_pending_tx

    movi    a7, g_in_frame
    l8ui    a8, a7, 3               /* body[0] opcode */
    l32i    a9, sp, 4
    addi    a6, a9, -3              /* body_len */

    /* Dispatch 0xF0..0xF6 binary OTA frames -> mc_ota_handle_req (reply starts with req_type) */
    movi    a10, REQ_TYPE_OTA_BEGIN
    bltu    a8, a10, .Lcomp_chk_ble_frame
    movi    a10, REQ_TYPE_OTA_MANIFEST
    bltu    a10, a8, .Lcomp_chk_ble_frame
    movi    a10, g_ui_ota_src; beqz a10, 1f
    movi    a11, 'U'; s8i a11, a10, 0
    movi    a11, 'S'; s8i a11, a10, 1
    movi    a11, 'B'; s8i a11, a10, 2
    movi    a11, 0;   s8i a11, a10, 3
1:  movi    a9, g_out_frame
    s8i     a8, a9, 3
    movi    a10, g_ota_sess
    mov     a11, a8                 /* req_type */
    addi    a12, a7, 4              /* payload */
    addi    a13, a6, -1             /* payload_len */
    movi    a14, g_out_frame + 4
    movi    a15, 255
    call8   mc_ota_handle_req
    beqz    a10, .Lcomp_ota_ui
    addi    a10, a10, 1
    movi    a7, g_out_frame
    movi    a9, COMP_FRAME_OUT
    s8i     a9, a7, 0
    s8i     a10, a7, 1
    extui   a9, a10, 8, 8
    s8i     a9, a7, 2
    addi    a11, a10, 3
    mov     a10, a7
    call8   hal_serial_write
.Lcomp_ota_ui:
    movi    a9, g_in_frame
    l8ui    a8, a9, 3               /* req_type */
    movi    a9, REQ_TYPE_OTA_DATA
    bne     a8, a9, 2f
    movi    a9, g_ota_sess
    l32i    a9, a9, 64              /* OS_OFF_RECV_COUNT */
    extui   a9, a9, 0, 4
    bnez    a9, .Lcomp_ota_chk_reb
2:  mov     a10, a4
    l32i    a11, a4, NODE_OFF_UPTIME_MS
    call8   comp_refresh_ui
.Lcomp_ota_chk_reb:
    movi    a8, g_esp_ota_reboot_req
    l32i    a9, a8, 0
    beqz    a9, .Lcomp_loop
    movi    a9, 0
    s32i    a9, a8, 0
    movi    a8, g_esp_sim_flash_ptr
    l32i    a8, a8, 0
    bnez    a8, .Lcomp_loop
    movi    a10, 100
    call8   hal_delay_ms
    call8   hal_reboot
    j       .Lcomp_loop

.Lcomp_chk_ble_frame:
    /* Dispatch BLE ATT (0xE4), SMP (0xE6), RPA match (0xE7) bridged frames */
    movi    a10, 0xE4
    bne     a8, a10, .Lcomp_chk_smp_frame
    movi    a10, g_ui_ota_src; beqz a10, 1f
    movi    a11, 'B'; s8i a11, a10, 0
    movi    a11, 'L'; s8i a11, a10, 1
    movi    a11, 'E'; s8i a11, a10, 2
    movi    a11, 0;   s8i a11, a10, 3
1:  movi    a10, g_ble
    addi    a11, a7, 4
    addi    a12, a6, -1
    movi    a13, g_out_frame + 3
    movi    a14, 256
    call8   mc_ble_handle_att
    j       .Lcomp_emit_framed

.Lcomp_chk_smp_frame:
    movi    a10, 0xE6
    bne     a8, a10, .Lcomp_chk_rpa_frame
    movi    a10, g_ble
    l32i    a11, a4, NODE_OFF_UPTIME_MS
    addi    a12, a7, 4
    addi    a13, a6, -1
    movi    a14, g_out_frame + 3
    movi    a15, 256
    call8   mc_ble_handle_smp
    j       .Lcomp_emit_framed

.Lcomp_chk_rpa_frame:
    movi    a10, 0xE7
    bne     a8, a10, .Lcomp_chk_mcrs_frame
    movi    a10, g_ble
    addi    a11, a7, 4
    call8   mc_ble_match_rpa
    movi    a7, g_out_frame
    s8i     a10, a7, 3
    movi    a10, 1
    j       .Lcomp_emit_framed

.Lcomp_chk_mcrs_frame:
    /* Direct dispatch 0x70 MCRS v3 -> mc_mcrs_handle_cmd */
    movi    a10, MCRS_OPCODE
    bne     a8, a10, .Lcomp_std_frame
    mov     a10, a4
    addi    a11, a7, 3
    mov     a12, a6
    movi    a13, g_out_frame + 3
    movi    a14, 256
    call8   mc_mcrs_handle_cmd

.Lcomp_emit_framed:
    beqz    a10, .Lcomp_loop
    movi    a7, g_out_frame
    movi    a8, COMP_FRAME_OUT
    s8i     a8, a7, 0
    s8i     a10, a7, 1
    extui   a8, a10, 8, 8
    s8i     a8, a7, 2
    addi    a11, a10, 3
    mov     a10, a7
    call8   hal_serial_write
    call8   comp_flush_pending_tx
    j       .Lcomp_loop

.Lcomp_std_frame:
    mov     a10, a4
    movi    a11, g_in_frame
    l32i    a12, sp, 4
    movi    a13, g_out_frame
    movi    a14, 260
    call8   mc_companion_handle_frame
    beqz    a10, .Lcomp_loop

    mov     a11, a10
    movi    a10, g_out_frame
    call8   hal_serial_write

    /* Post-command hardware effects (TX packet, radio dirty, BLE cfg, self advert, reboot) */
    call8   comp_flush_pending_tx
    mov     a10, a4
    call8   comp_sync_ble_cfg
    l16ui   a8, a4, NODE_OFF_FLAGS
    movi    a9, NODE_FLAG_RADIO_DIRTY; and a9, a8, a9; beqz a9, 1f
    movi    a9, ~NODE_FLAG_RADIO_DIRTY; and a8, a8, a9; s16i a8, a4, NODE_OFF_FLAGS
    movi    a10, NODE_OFF_RADIO; add a10, a4, a10; call8 sx1262_init
1:  l16ui   a8, a4, NODE_OFF_FLAGS
    movi    a9, NODE_FLAG_ADVERT; and a9, a8, a9; beqz a9, 2f
    call8   comp_send_advert
2:  l16ui   a8, a4, NODE_OFF_FLAGS
    movi    a9, NODE_FLAG_REBOOT; and a9, a8, a9; bnez a9, .Lcomp_do_reb
    j       .Lcomp_loop

.Lcomp_do_reb:
    movi    a10, 50
    call8   hal_delay_ms
    call8   hal_reboot
    j       .Lcomp_loop

.Lcf_reset:
    movi    a8, 0
    s32i    a8, a6, 0
    j       .Lcomp_loop
    .size app_main, .-app_main
