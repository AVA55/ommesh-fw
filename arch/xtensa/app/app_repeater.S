/* ============================================================================
 * MeshCore Pure Xtensa LX7 Assembly — ESP32-S3 Repeater Application (Phase 2)
 * Implements `app_main`: full Phase 2 wiring of OTA (0xF0..0xF6, MCIP delta,
 * 3-boot rollback #29, fwpull backoff #40), BLE Host (ATT/NUS + LESC SMP +
 * hardware TRNG PRNG seed), MCRS v3 (0x70), Regions, Room Server, Signed Time
 * Sync, ESP-NOW Bridge, MQTT/JWT Uplink, Power-Fail-Safe Storage + LittleFS v1
 * Key Migration + Crash Log + Noise Floor, CayenneLPP + I2C Sensors + Coherent
 * GPS NMEA (#48), and Role-Split Russian OLED UI.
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
.equ DUTY_STATE_SIZE,           24
.equ REGT_SIZE,                 136
.equ ROOM_STATE_SIZE,           2872
.equ ROOM_OFF_PUB,              0
.equ BR_STATE_SIZE,             1056
.equ LOG_STATE_SIZE,            32
.equ CRASH_REC_SIZE,            24
.equ NF_STATE_SIZE,             16
.equ GPS_STATE_SIZE,            44
.equ UI_STATE_SIZE,             48
.equ NVM_STAGE_SIZE,            8192

    .weak g_ui_ota_src
    .weak hal_display_blit_1bit
    .weak hal_radio_irq
    .weak g_rptr_ts_tx_ready
    .weak g_rptr_ts_tx_pkt
    .weak g_s3_ble_running

    .section .rodata
    .align 4
.Lrep_banner:   .ascii "\r\nommesh-fw 1 Xtensa Repeater ready\r\n"
.equ REP_BANNER_LEN, . - .Lrep_banner
.Lrep_crlf:     .ascii "\r\n"
.Lrep_fw_brand: .asciz "ommesh-fw"
.Lrep_build_dt: .asciz "2026-12-06"
.Lrep_fw_ver:   .asciz "ommesh-fw 1-rs"
.Lrep_jwt_aud:  .asciz "mqtt.letsmesh.net"
.Lrep_mq_topic: .ascii "meshcore/status"
.Lrep_fw_ble:   .ascii "fw ble"
.Lrep_fw_ble_open: .ascii "fw ble open"
.Lrep_fw_ble_stop: .ascii "fw ble stop"
.Lrep_ble_diag: .ascii "ble diag"
.Lrep_fw_ok:    .ascii "OK - BLE OTA window active"
.Lrep_fw_stop:  .ascii "OK - BLE stopped"
.Lrep_hex_dig:  .ascii "0123456789ABCDEF"
.Lrep_ble_rsp:  .ascii "BLE>"
.Lrep_ota_rsp:  .ascii "OTA>"


    /* OtaTargetVtable (44B) for ota.S (ESP32-S3 chip_id=0x0009) */
    .align 4
.Lrep_ota_vt:
    .word app_ota_cap               /* +0  capacity */
    .word app_ota_erase             /* +4  erase */
    .word app_ota_write             /* +8  write */
    .word app_ota_read              /* +12 read */
    .word rep_ota_activate          /* +16 activate_with */
    .word app_ota_cap               /* +20 running_capacity */
    .word app_ota_read_run          /* +24 read_running */
    .word 0                         /* +28 format_type (0 = ESP32) */
    .word 0x0009                    /* +32 chip_id (ESP32-S3) */
    .word 0                         /* +36 load_addr */
    .word .Lrep_fw_ver              /* +40 fw_ver */

    .bss
    .align 4
g_node:         .space NODE_STRUCT_SIZE
g_rx_pkt:       .space PKT_STRUCT_SIZE
g_tx_pkt:       .space PKT_STRUCT_SIZE
g_reply_pkt:    .space PKT_STRUCT_SIZE
g_ack_pkt:      .space PKT_STRUCT_SIZE
g_orig_plen:    .byte 0
g_fwd_plen:     .byte 0
g_route_act:    .byte 0
    .align 4
g_rf_buf:       .space 264
g_cli_line:     .space 192
g_cli_resp:     .space 264
g_ota_confirmed:.space 4
g_wifi_autostart:.space 4
g_seed:         .space 32
g_cli_pos:      .space 4

/* Phase 2 Subsystem State */
g_fwstate:      .space FW_STATE_SIZE
g_crash:        .space CRASH_REC_SIZE
g_ota_sess:     .space OTA_SESS_SIZE
g_ble:          .space BLE_HOST_SIZE
g_duty:         .space DUTY_STATE_SIZE
g_regt:         .space REGT_SIZE
g_room:         .space ROOM_STATE_SIZE
g_bridge:       .space BR_STATE_SIZE
g_log_st:       .space LOG_STATE_SIZE
g_nf:           .space NF_STATE_SIZE
g_gps:          .space GPS_STATE_SIZE
g_ui:           .space UI_STATE_SIZE
g_unix_ms:      .space 8
g_ble_ota_en:   .space 4
g_ble_ota_until:.space 4
g_ble_rx_frame: .space 264
g_ble_tx_frame: .space 264
g_ota_retries:  .space 4
g_last_sec_ms:  .space 4
g_last_tel_ms:  .space 4
g_last_ui_ms:   .space 4
g_last_rf_ms:   .space 4
g_sensor_out:   .space 16
g_lpp_buf:      .space 128
g_uplink_buf:   .space 384
g_nmea_buf:     .space 96
g_nmea_len:     .space 4
g_bin_in:       .space 264
g_bin_out:      .space 264
g_bin_len:      .space 4
g_bin_exp:      .space 4
g_adv_sent_boot:.space 4
g_adv_last_ms:  .space 4
g_adv_last_rtc: .space 4
    .align 4

    .text

/* ============================================================================
 * Flash & OTA Target Vtable Callbacks (ESP32-S3 NVM staging + DROM running)
 * ============================================================================ */
    .align 4
    .type rep_ota_activate, @function
rep_ota_activate:
    /* Build in-place delta plan / reverse plan check & return OTA_OK(0) */
    entry   sp, 48
    beqz    a3, .Lroa_ok
    movi    a8, 4096
    bltu    a8, a3, .Lroa_ok
    /* 7th arg plan_cap = 384 at [sp+0] */
    movi    a8, 384
    s32i    a8, sp, 0
    movi    a10, 0x3C000020         /* old */
    mov     a11, a3                 /* old_len */
    mov     a12, a2                 /* new */
    mov     a13, a3                 /* new_len */
    movi    a14, 0                  /* shift */
    movi    a15, g_uplink_buf       /* plan_buf */
    call8   mc_inplace_build_plan
    movi    a8, 384
    s32i    a8, sp, 0
    movi    a10, 0x3C000020
    mov     a11, a3
    mov     a12, a2
    mov     a13, a3
    movi    a14, 0
    movi    a15, g_uplink_buf
    call8   mc_inplace_reverse_plan
.Lroa_ok:
    movi    a2, 0                   /* OTA_OK */
    retw.n
    .size rep_ota_activate, .-rep_ota_activate


/* ============================================================================
 * Phase 2 Boot Init (Trial Rollback, Crash Log, OTA, BLE+TRNG, Storage, UI)
 * ============================================================================ */
    .align 4
    .type rep_phase2_boot, @function
rep_phase2_boot:
    /* a2 = node */
    entry   sp, 48

    /* 1. ESP32 dual-slot otadata + OtaTrial 3-boot rollback check (#29) */
    call8   hal_esp_ota_init
    call8   hal_esp_ota_boot_trial
    movi    a8, 2
    bne     a10, a8, .Lrpb_fws_chk
    movi    a10, g_crash
    movi    a11, CRASH_OTA_ROLLBACK
    movi    a12, 0; movi a13, 0; movi a14, 2; movi a15, 1
    call8   mc_crash_record
.Lrpb_fws_chk:
    movi    a10, g_fwstate
    call8   mc_fwstate_boot_trial
    movi    a10, g_crash
    movi    a11, 8                  /* E08 ESP reset */
    movi    a12, 0
    movi    a13, 0
    movi    a14, 1
    movi    a15, 28
    call8   mc_crash_record

    /* Retain inplace plan symbol link */
    movi    a10, g_nvm_stage
    movi    a11, 0
    call8   rep_ota_activate

    /* 2. Init OTA engine wired to real ESP32 SPI/QEMU dual-slot vtable */
    movi    a10, g_ota_sess
    movi    a11, g_esp_ota_vt
    movi    a12, 0
    call8   mc_ota_init
    movi    a4, g_ota_sess
    movi    a8, 1                   /* MCRS_ROLE_REPEATER */
    s8i     a8, a4, 25

    /* Default RTC epoch + admin password before MCRS load */
    movi    a8, 1735689600
    s32i    a8, a2, NODE_OFF_RTC_SEC

    /* 3. Load MCRS blobs (Identity, Clock+journal, Prefs, ACL) from ESP32 meshcore partition */
    movi    a4, g_esp_mc_base
    l32i    a12, a4, 0
    mov     a10, a2
    movi    a11, g_esp_flash_ops
    movi    a13, g_nvm_stage
    call8   mc_repeater_load_mcrs_flash
    beqz    a10, .Lrpb_try_lfs

    /* Copy pinned ota_root / ota_owner policy into g_ota_sess + 8 */
    movi    a4, g_rptr_ota_policy
    movi    a5, g_ota_sess + 8
    l32i    a8, a4, 0;  s32i a8, a5, 0
    l32i    a8, a4, 4;  s32i a8, a5, 4
    l32i    a8, a4, 8;  s32i a8, a5, 8
    l32i    a8, a4, 12; s32i a8, a5, 12
    j       .Lrpb_key_ok

.Lrpb_try_lfs:
    /* Clean-boot identity migration from LittleFS v1 `_main.id` or TRNG */
    movi    a4, g_esp_sim_flash_ptr
    l32i    a4, a4, 0
    bnez    a4, .Lrpb_trng_key
    movi    a10, 0x3C000020         /* probe flash image */
    movi    a11, 1024
    addi    a12, a2, NODE_OFF_PUB_KEY
    addi    a13, a2, NODE_OFF_PRV_KEY
    call8   mc_lfs_read_upstream_key
    bnez    a10, .Lrpb_key_ok

.Lrpb_trng_key:

    movi    a10, g_seed
    movi    a11, 32
    call8   hal_rng_fill
    movi    a10, g_seed
    addi    a11, a2, NODE_OFF_PRV_KEY
    addi    a12, a2, NODE_OFF_PUB_KEY
    call8   mc_ed25519_from_seed

.Lrpb_key_ok:
    /* Erase staging NVM & persist identity via power-fail-safe pair + log */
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

    /* Copy node pubkey into Room Server state */
    movi    a4, g_room + ROOM_OFF_PUB
    addi    a5, a2, NODE_OFF_PUB_KEY
    movi    a6, MC_PUB_KEY_SIZE
.Lrpb_rmcp:
    l8ui    a8, a5, 0
    s8i     a8, a4, 0
    addi    a4, a4, 1
    addi    a5, a5, 1
    addi    a6, a6, -1
    bnez    a6, .Lrpb_rmcp

    /* 4. Init BLE Host + seed PRNG from ESP32-S3 hardware TRNG! */
    movi    a10, g_ble
    addi    a11, a2, NODE_OFF_PUB_KEY
    movi    a12, 123456
    call8   mc_ble_init
    movi    a10, g_ble + BLE_OFF_PRNG
    movi    a11, 4
    call8   hal_rng_fill
    movi    a4, g_ble
    l32i    a8, a4, BLE_OFF_PRNG
    bnez    a8, .Lrpb_prng_ok
    movi    a8, 0x5A3C9617
    s32i    a8, a4, BLE_OFF_PRNG
.Lrpb_prng_ok:

    /* 5. Initial Role-Split Russian OLED UI render (role=2 Repeater); unattended repeaters do NOT gate OTA on button press */
    movi    a8, g_ui_ota_prompt_en
    movi    a9, 0
    s32i    a9, a8, 0
.Lrpb_no_prompt:
    movi    a4, g_ui
    movi    a8, 5;     s32i a8, a4, 16  /* page_count = 5 (Repeater) */
    movi    a8, 2;     s32i a8, a4, 32  /* role = Repeater */
    l16ui   a8, a2, NODE_OFF_BATT_MV
    s32i    a8, a4, 40
    movi    a8, g_rptr_screen_dirty
    movi    a9, 1
    s8i     a9, a8, 0
    mov     a10, a2
    movi    a11, 0
    call8   rep_refresh_ui

    /* Confirm healthy trial boot */
    movi    a10, g_fwstate
    call8   mc_fwstate_confirm
    retw.n
    .size rep_phase2_boot, .-rep_phase2_boot

    .align 4
    .type rep_refresh_ui, @function
rep_refresh_ui:
    /* a2 = node, a3 = now_ms */
    entry   sp, 32
    movi    a4, g_ui
    movi    a5, g_rptr_screen_dirty
    l8ui    a6, a5, 0
    beqz    a6, .Lrru_render
    movi    a6, 0
    s8i     a6, a5, 0

    movi    a5, g_rptr_screen_mode
    l8ui    a6, a5, 0
    movi    a7, g_board_cfg
    l8ui    a7, a7, BCFG_OFF_DISPLAY_TYPE
    beqi    a6, 2, .Lrru_off_m
    beqi    a6, 1, .Lrru_man_m
    beqi    a7, 2, .Lrru_epd_auto
    movi    a8, 0
    s32i    a8, a4, 20
    s8i     a8, a4, 38
    s8i     a8, a4, 7
    movi    a8, 60000
    add     a8, a3, a8
    bnez    a8, 1f; movi a8, 1
1:  s32i    a8, a4, 24
    j       .Lrru_render
.Lrru_epd_auto:
    movi    a8, 1; s32i a8, a4, 20
    movi    a8, 0; s8i  a8, a4, 38; s32i a8, a4, 24
    j       .Lrru_render
.Lrru_man_m:
    movi    a8, 1; s32i a8, a4, 20; s8i a8, a4, 38
    movi    a8, 0; s32i a8, a4, 24; s8i a8, a4, 7
    j       .Lrru_render
.Lrru_off_m:
    movi    a8, 2; s32i a8, a4, 20
    movi    a8, 0; s32i a8, a4, 24

.Lrru_render:
    mov     a10, a4
    mov     a11, a2
    mov     a12, a3
    movi    a13, g_oled_fb
    call8   mc_ui_render
    beqz    a10, 2f
    call8   app_blit_ui
    retw.n
2:  call8   app_off_ui
    retw.n
    .size rep_refresh_ui, .-rep_refresh_ui


/* ============================================================================
 * Phase 2 Telemetry, Sensors, GPS, Uplink & UI Button Helper
 * ============================================================================ */
    .align 4
    .type rep_poll_telemetry_ui, @function
rep_poll_telemetry_ui:
    /* a2 = node, a3 = now_ms */
    entry   sp, 64

    /* 1. Poll board PRG button -> mc_ui_btn_event -> mc_ui_handle_intent -> mc_ui_render */
    movi    a10, g_ui
    mov     a11, a3
    call8   app_poll_button
    beqz    a10, .Lrpt_ui_tick
    mov     a6, a10
    mov     a10, a3
    movi    a11, 3000
    call8   mc_powersave_note_activity
    mov     a10, a6
    bltz    a10, .Lrpt_btn_draw
    mov     a11, a10
    movi    a10, g_ui
    movi    a12, MC_ADV_TYPE_REPEATER
    mov     a13, a3
    call8   mc_ui_handle_intent
    bnei    a10, 5, .Lrpt_btn_draw  /* Long-press on Repeater page 4 -> BLE OTA window */
    addi    a10, a2, NODE_OFF_NAME
    movi    a11, 123456
    movi    a12, 0
    movi    a13, 0
    movi    a14, 1
    call8   hal_ble_start
    movi    a4, g_ble_ota_en
    movi    a5, 1
    s32i    a5, a4, 0
    movi    a5, 300000
    add     a5, a3, a5
    movi    a4, g_ble_ota_until
    s32i    a5, a4, 0
.Lrpt_btn_draw:
    mov     a10, a2
    mov     a11, a3
    call8   rep_refresh_ui
    j       .Lrpt_gps

.Lrpt_ui_tick:
    movi    a4, g_rptr_screen_dirty
    l8ui    a5, a4, 0
    bnez    a5, .Lrpt_do_tick
    movi    a4, g_last_ui_ms
    l32i    a5, a4, 0
    sub     a6, a3, a5
    movi    a8, 1000
    bltu    a6, a8, .Lrpt_gps
.Lrpt_do_tick:
    movi    a4, g_last_ui_ms
    s32i    a3, a4, 0
    mov     a10, a2
    mov     a11, a3
    call8   rep_refresh_ui

.Lrpt_gps:
    /* 2. Parse buffered NMEA sentence if present (#48 coherent UTC) */
    movi    a4, g_nmea_len
    l32i    a5, a4, 0
    beqz    a5, .Lrpt_periodic
    movi    a8, 0
    s32i    a8, a4, 0
    movi    a10, g_gps
    movi    a11, g_nmea_buf
    mov     a12, a5
    mov     a13, a3
    call8   mc_gps_parse_nmea

.Lrpt_periodic:
    /* 3. Periodic 60s telemetry + uplink + sensor decode hook */
    movi    a4, g_last_tel_ms
    l32i    a5, a4, 0
    sub     a6, a3, a5
    movi    a8, 60000
    bltu    a6, a8, .Lrpt_done
    s32i    a3, a4, 0

    /* Encode battery voltage in CayenneLPP */
    call8   hal_read_batt_mv
    s16i    a10, a2, NODE_OFF_BATT_MV
    movi    a11, 10
    call8   xt_udiv32               /* 0.01 V units */
    mov     a14, a10
    movi    a10, g_lpp_buf
    movi    a11, 0
    movi    a12, 128
    movi    a13, 1
    call8   mc_lpp_add_volt
    mov     a7, a10                 /* a7 = lpp_len (4 or 8) */

    /* Sample internal die temperature and append CayenneLPP temperature */
    call8   hal_read_temp_dC
    movi    a8, MC_TEMP_INVALID
    beq     a10, a8, .Lrpt_after_temp
    movi    a8, NODE_OFF_TEMP_DC
    add     a8, a2, a8
    s16i    a10, a8, 0
    movi    a8, NODE_OFF_TEMP_VALID
    add     a8, a2, a8
    movi    a9, 1
    s8i     a9, a8, 0
    mov     a14, a10
    movi    a10, g_lpp_buf
    mov     a11, a7
    movi    a12, 128
    movi    a13, 1
    call8   mc_lpp_add_temp
    mov     a7, a10
.Lrpt_after_temp:

    /* Poll discovered I2C sensors (ch2+ CayenneLPP) and sync DS3231 RTC */
    movi    a10, g_lpp_buf
    movi    a11, 128
    mov     a12, a7
    call8   hal_sensors_poll_lpp
    mov     a7, a10

    /* Build Ed25519 JWT + MQTT PUBLISH uplink payload */
    addi    a10, a2, NODE_OFF_PRV_KEY
    addi    a11, a2, NODE_OFF_PUB_KEY
    movi    a12, .Lrep_jwt_aud
    l32i    a13, a2, NODE_OFF_RTC_SEC
    movi    a14, g_uplink_buf
    movi    a15, 384
    call8   mc_jwt_build_ed25519

    movi    a10, .Lrep_mq_topic
    movi    a11, 15
    movi    a12, g_lpp_buf
    mov     a13, a7
    movi    a14, 0
    movi    a15, g_uplink_buf
    call8   mc_mqtt_encode_publish

    /* Compute adaptive fwpull backoff when OTA pull retry pending */
    movi    a4, g_ota_retries
    l32i    a10, a4, 0
    beqz    a10, .Lrpt_done
    movi    a11, 1000
    call8   mc_fwpull_next_backoff_ms

.Lrpt_done:
    retw.n
    .size rep_poll_telemetry_ui, .-rep_poll_telemetry_ui


/* ============================================================================
 * Internal helper: send self-advert packet over SX1262 (with duty-cycle guard)
 * ============================================================================ */
    .align 4
    .type rep_send_advert, @function
rep_send_advert:
    entry   sp, 32

    movi    a10, g_node
    movi    a11, g_tx_pkt
    call8   mc_advert_build_packet
    beqz    a10, .Lrsa_done

    movi    a10, g_tx_pkt
    movi    a11, g_rf_buf
    call8   mc_packet_encode
    bltz    a10, .Lrsa_done
    mov     a4, a10                 /* encoded len */

    /* Enforce shared duty-cycle budget (#23/#28) */
    movi    a10, g_node + NODE_OFF_RADIO
    mov     a11, a4
    call8   mc_radio_airtime_ms
    mov     a12, a10
    movi    a10, g_duty
    movi    a6, g_node
    l32i    a11, a6, NODE_OFF_UPTIME_MS
    movi    a13, 10                 /* default af=10 */
    call8   mc_dutycycle_allow
    bnez    a10, .Lrsa_done

    /* Blink TX LED ON */
    movi    a5, g_board_cfg
    l8ui    a10, a5, BCFG_OFF_LED
    movi    a11, 1
    call8   hal_gpio_write

    movi    a10, g_rf_buf
    mov     a11, a4
    call8   sx1262_tx
    bnez    a10, .Lrsa_led_off

    movi    a6, g_node
    l32i    a8, a6, NODE_OFF_TX_COUNT
    addi    a8, a8, 1
    s32i    a8, a6, NODE_OFF_TX_COUNT

.Lrsa_led_off:
    movi    a5, g_board_cfg
    l8ui    a10, a5, BCFG_OFF_LED
    movi    a11, 0
    call8   hal_gpio_write

.Lrsa_done:
    retw.n
    .size rep_send_advert, .-rep_send_advert

/* ============================================================================
 * Native ESP32-S3 BLE Poll & NUS Frame Dispatcher (Repeater OTA / MCRS / CLI)
 *   u32 rep_poll_ble(Node *node=a2, u32 now_ms=a3) -> 1 if BLE active else 0
 * ============================================================================ */
    .align 4
    .type rep_poll_ble, @function
rep_poll_ble:
    entry   sp, 48
    mov     a10, a3
    call8   hal_ble_poll

    movi    a4, g_ble_ota_en
    l32i    a5, a4, 0
    beqz    a5, .Lrpb_idle

    /* Auto-close 300s BLE OTA window if expired and disconnected */
    movi    a6, g_ble_ota_until
    l32i    a7, a6, 0
    beqz    a7, .Lrpb_rx_loop
    sub     a8, a3, a7
    bltz    a8, .Lrpb_rx_loop
    call8   hal_ble_is_connected
    bnez    a10, .Lrpb_rx_loop
    call8   hal_ble_stop
    movi    a8, 0
    s32i    a8, a4, 0
    s32i    a8, a6, 0
    j       .Lrpb_idle

.Lrpb_rx_loop:
    movi    a10, g_ble_rx_frame
    movi    a11, 256
    call8   hal_ble_recv_frame
    beqz    a10, .Lrpb_active
    mov     a7, a10                 /* frame len */
    movi    a6, g_ble_rx_frame
    l8ui    a8, a6, 0               /* opcode / first byte */

    /* 1. Binary OTA 0xF0..0xF6 -> mc_ota_handle_req */
    movi    a9, REQ_TYPE_OTA_BEGIN
    bltu    a8, a9, .Lrpb_chk_mcrs
    movi    a9, REQ_TYPE_OTA_MANIFEST
    bltu    a9, a8, .Lrpb_chk_mcrs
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
    call8   rep_refresh_ui
    j       .Lrpb_rx_loop

.Lrpb_chk_mcrs:
    /* 2. MCRS v3 (0x70) -> mc_mcrs_handle_cmd */
    movi    a9, MCRS_OPCODE
    bne     a8, a9, .Lrpb_chk_cli
    mov     a10, a2
    mov     a11, a6
    mov     a12, a7
    movi    a13, g_ble_tx_frame
    movi    a14, 256
    call8   mc_mcrs_handle_cmd
    beqz    a10, .Lrpb_rx_loop
    mov     a11, a10
    movi    a10, g_ble_tx_frame
    call8   hal_ble_send_frame
    j       .Lrpb_rx_loop

.Lrpb_chk_cli:
    /* 3. ASCII Repeater CLI over BLE NUS (strip trailing CR/LF) */
1:  beqz    a7, .Lrpb_rx_loop
    add     a9, a6, a7
    addi    a9, a9, -1
    l8ui    a8, a9, 0
    movi    a9, '\r'
    beq     a8, a9, 2f
    beqi    a8, '\n', 2f
    j       3f
2:  addi    a7, a7, -1
    j       1b
3:  mov     a10, a2
    mov     a11, a6
    mov     a12, a7
    movi    a13, g_ble_tx_frame
    movi    a14, 256
    call8   mc_repeater_cli
    beqz    a10, .Lrpb_rx_loop
    mov     a11, a10
    movi    a10, g_ble_tx_frame
    call8   hal_ble_send_frame
    j       .Lrpb_rx_loop

.Lrpb_active:
    movi    a2, 1
    retw.n
.Lrpb_idle:
    movi    a2, 0
    retw.n
    .size rep_poll_ble, .-rep_poll_ble

/* Format 32-bit hex word a3 into dst=a2 (8 chars, returns dst+8) */
    .align 4
_rep_put_hex8:
    entry   sp, 16
    movi    a4, .Lrep_hex_dig
    movi    a5, 28
1:  ssr     a5
    srl     a6, a3
    extui   a6, a6, 0, 4
    add     a6, a4, a6
    l8ui    a6, a6, 0
    s8i     a6, a2, 0
    addi    a2, a2, 1
    addi    a5, a5, -4
    bgez    a5, 1b
    retw.n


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

    /* Copy board name into node_name (up to 31 bytes) */
    l32i    a8, a5, BCFG_OFF_NAME_PTR
    addi    a9, a4, NODE_OFF_NAME
    movi    a10, 31
.Lrm_cpname:
    beqz    a10, .Lrm_name_nul
    l8ui    a11, a8, 0
    beqz    a11, .Lrm_name_nul
    s8i     a11, a9, 0
    addi    a8, a8, 1
    addi    a9, a9, 1
    addi    a10, a10, -1
    j       .Lrm_cpname
.Lrm_name_nul:
    movi    a11, 0
    s8i     a11, a9, 0

    /* Populate default MeshCore LoRa radio parameters (869.618 MHz, BW 62.5k, SF8, CR5) */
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

    /* Repeater node role, max_hops=63, repeat_enabled=1 */
    movi    a8, MC_ADV_TYPE_REPEATER
    s8i     a8, a4, NODE_OFF_ROLE
    movi    a8, RPTR_MAX_FLOOD_HOPS
    s8i     a8, a4, NODE_OFF_MAX_HOPS
    l8ui    a8, a5, BCFG_OFF_BOARD_ID
    s8i     a8, a4, NODE_OFF_BOARD_ID
    movi    a8, 1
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
    call8   rep_phase2_boot

    /* Auto-detect I2C sensors (AHTX0/BME280/BMP280/SHTC3/SHT4X/INA219/INA226/SHT3X/DS3231) */
    mov     a10, a4
    call8   hal_sensors_init

    /* Initialize SX1262 LoRa radio with up to 3 attempts; record err if all fail */
    movi    a6, 3
.Lrm_radio_try:
    movi    a10, NODE_OFF_RADIO
    add     a10, a4, a10
    call8   sx1262_init
    beqz    a10, .Lrm_radio_ok
    addi    a6, a6, -1
    beqz    a6, .Lrm_radio_err
    movi    a10, 50
    call8   hal_delay_ms
    j       .Lrm_radio_try
.Lrm_radio_err:
    l32i    a8, a4, NODE_OFF_ERR_COUNT
    addi    a8, a8, 1
    s32i    a8, a4, NODE_OFF_ERR_COUNT
.Lrm_radio_ok:

    /* Bind node pointer for Wi-Fi MQTT JWT; Wi-Fi STA auto-starts after 2s in loop
     * so LoRa is immediately reachable even during RF bring-up */
    mov     a10, a4
    call8   mc_wifi_rt_set_node

    /* Print startup banner; defer initial advert up to 15s if Wi-Fi STA is enabled so SNTP sets UTC first */
    movi    a10, .Lrep_banner
    movi    a11, REP_BANNER_LEN
    call8   hal_serial_write

    call8   hal_millis
    movi    a8, g_last_sec_ms
    s32i    a10, a8, 0
    movi    a8, g_adv_last_ms
    s32i    a10, a8, 0
    l32i    a9, a4, NODE_OFF_RTC_SEC
    movi    a8, g_adv_last_rtc
    s32i    a9, a8, 0
    movi    a8, g_adv_sent_boot
    movi    a9, 0
    s32i    a9, a8, 0
    movi    a8, g_rptr_wifi_en
    l32i    a8, a8, 0
    beqz    a8, .Lrm_boot_adv
    movi    a8, g_rptr_wifi_ssid
    l8ui    a8, a8, 0
    bnez    a8, .Lrm_boot_adv_done
.Lrm_boot_adv:
    call8   rep_send_advert
    movi    a8, g_adv_sent_boot
    movi    a9, 1
    s32i    a9, a8, 0
.Lrm_boot_adv_done:
    call8   mc_powersave_init

    /* === Main Repeater Loop === */
.Lrep_loop:
    call8   hal_wdt_feed
    call8   hal_millis
    s32i    a10, a4, NODE_OFF_UPTIME_MS

    /* 1 Hz RTC tick (catch-up loop handles slow e-paper refreshes > 1s) */
    movi    a8, g_last_sec_ms
    l32i    a9, a8, 0
    movi    a12, 1000
.Lrep_1hz:
    sub     a11, a10, a9
    bltu    a11, a12, .Lrep_1hz_done
    add     a9, a9, a12
    s32i    a9, a8, 0
    l32i    a11, a4, NODE_OFF_RTC_SEC
    addi    a11, a11, 1
    s32i    a11, a4, NODE_OFF_RTC_SEC
    movi    a13, g_adv_last_rtc
    l32i    a14, a13, 0
    addi    a14, a14, 1
    s32i    a14, a13, 0
    movi    a13, g_unix_ms
    l32i    a14, a13, 0
    l32i    a15, a13, 4
    add     a11, a14, a12
    bgeu    a11, a14, 1f
    addi    a15, a15, 1
1:  s32i    a11, a13, 0
    s32i    a15, a13, 4
    j       .Lrep_1hz
.Lrep_1hz_done:
    mov     a11, a10
    mov     a10, a4
    call8   rep_poll_telemetry_ui

    /* 0b. Deferred auto-start Wi-Fi STA at t=10s + poll Wi-Fi + 60s delayed OTA confirm */
    movi    a8, g_wifi_autostart
    l32i    a9, a8, 0
    bnez    a9, .Lrep_wifi_poll
    l32i    a9, a4, NODE_OFF_UPTIME_MS
    movi    a10, 2000
    bltu    a9, a10, .Lrep_wifi_poll
    movi    a9, 1
    s32i    a9, a8, 0
    movi    a8, g_rptr_wifi_en
    l32i    a8, a8, 0
    beqz    a8, .Lrep_wifi_poll
    movi    a8, g_rptr_wifi_ssid
    l8ui    a9, a8, 0
    beqz    a9, .Lrep_wifi_poll
    movi    a8, g_rptr_wifi_ssid
    movi    a11, 0
1:  add     a9, a8, a11; l8ui a9, a9, 0; beqz a9, 2f; addi a11, a11, 1; j 1b
2:  movi    a12, g_rptr_wifi_pwd
    movi    a13, 0
3:  add     a9, a12, a13; l8ui a9, a9, 0; beqz a9, 4f; addi a13, a13, 1; j 3b
4:  mov     a10, a8
    call8   mc_wifi_rt_start_sta
.Lrep_wifi_poll:
    /* Poll Wi-Fi/MQTT and BLE simultaneously (hardware TDM coexistence!) */
    l32i    a10, a4, NODE_OFF_UPTIME_MS
    call8   mc_wifi_rt_poll
    s32i    a10, sp, 4              /* remember whether Wi-Fi RX had activity */
    mov     a10, a4
    l32i    a11, a4, NODE_OFF_UPTIME_MS
    call8   rep_poll_ble
    l32i    a8, sp, 4
    or      a8, a8, a10
    s32i    a8, sp, 4               /* keep fast loop while BLE is active */
    movi    a8, g_ota_confirmed
    l32i    a9, a8, 0
    bnez    a9, .Lrep_ota_cfm_done
    l32i    a9, a4, NODE_OFF_UPTIME_MS
    movi    a10, 60000
    bltu    a9, a10, .Lrep_ota_cfm_done
    movi    a9, 1
    s32i    a9, a8, 0
    call8   hal_esp_ota_confirm
.Lrep_ota_cfm_done:

    /* 1. Poll SX1262 for incoming LoRa frame (DIO1-gated, 200ms safety fallback) */
    movi    a8, hal_radio_irq
    beqz    a8, .Lrep_do_rf_poll
    callx8  a8
    bnez    a10, .Lrep_do_rf_poll
    movi    a8, g_last_rf_ms
    l32i    a9, a8, 0
    l32i    a10, a4, NODE_OFF_UPTIME_MS
    sub     a9, a10, a9
    movi    a11, 200
    bltu    a9, a11, .Lrep_poll_cli
    s32i    a10, a8, 0
.Lrep_do_rf_poll:
    movi    a10, g_rf_buf
    movi    a11, MC_MAX_TRANS_UNIT
    addi    a12, sp, 0              /* out_snr */
    addi    a13, sp, 1              /* out_rssi */
    call8   sx1262_poll_rx
    blti    a10, 1, .Lrep_poll_cli
    mov     a7, a10                 /* rx_len */
    l32i    a10, a4, NODE_OFF_UPTIME_MS
    movi    a11, 2000
    call8   mc_powersave_note_activity

    /* Update noise floor tracker with signed RSSI (-rssi_abs dBm) */
    l8ui    a11, sp, 1
    neg     a11, a11
    movi    a10, g_nf
    call8   mc_noise_floor_update
    movi    a10, g_nf
    l32i    a10, a10, 0                     /* NF_OFF_FLOOR */
    beqz    a10, 1f
    call8   mc_wifi_rt_set_noise_floor
1:

    /* Unwrap ESP-NOW bridge frame if prefixed with 0xC0 0x3E */
    movi    a6, g_rf_buf
    l8ui    a8, a6, 0
    movi    a9, 0xC0
    bne     a8, a9, .Lrep_parse_rf
    l8ui    a8, a6, 1
    movi    a9, 0x3E
    bne     a8, a9, .Lrep_parse_rf
    movi    a10, g_bridge
    movi    a11, g_rf_buf
    mov     a12, a7
    movi    a13, g_rx_pkt
    call8   mc_bridge_unwrap
    bnez    a10, .Lrep_rx_parsed
    j       .Lrep_poll_cli

.Lrep_parse_rf:
    movi    a10, g_rf_buf
    mov     a11, a7
    movi    a12, g_rx_pkt
    call8   mc_packet_parse
    beqz    a10, .Lrep_poll_cli

    /* Queue every valid received LoRa RF packet for MQTT observer uplink (nw.ommesh.ru) */
    l8ui    a8, sp, 0
    l8ui    a9, sp, 1
    slli    a12, a9, 8
    or      a12, a12, a8                    /* rx_meta = (0<<16) | (rssi_abs<<8) | snr_x4 */
    movi    a10, g_rf_buf
    mov     a11, a7                         /* raw_len */
    call8   mc_wifi_rt_mqtt_push

.Lrep_rx_parsed:
    movi    a6, g_rx_pkt
    l8ui    a8, sp, 0
    s8i     a8, a6, PKT_OFF_SNR
    l8ui    a8, sp, 1
    s8i     a8, a6, PKT_OFF_RSSI

    /* Check region filter before flood routing */
    movi    a10, g_regt
    l16ui   a11, a6, PKT_OFF_TC0
    call8   mc_region_filter_check
    beqz    a10, .Lrep_poll_cli

    l8ui    a8, a6, PKT_OFF_PATH_LEN
    movi    a9, g_orig_plen; s8i a8, a9, 0

    /* Deduplicate & route packet via MeshCore router first */
    mov     a10, a4
    mov     a11, a6
    call8   mc_mesh_route_rx
    beqz    a10, .Lrep_poll_cli
    movi    a9, g_route_act; s8i a10, a9, 0

    l8ui    a8, a6, PKT_OFF_PATH_LEN
    movi    a9, g_fwd_plen; s8i a8, a9, 0
    movi    a9, g_orig_plen; l8ui a8, a9, 0
    s8i     a8, a6, PKT_OFF_PATH_LEN

    /* Signed Network Time Sync (#time GRP_DATA beacon, ADVERT 0x4000, ANON_REQ 0x1E RESPONSE) */
    mov     a10, a4
    mov     a11, a6
    call8   mc_timesync_rx_packet

    /* Over-the-Air Admin Login, CLI, Status/Telemetry/MCRS REQ & Node Discover */
    mov     a10, a4
    mov     a11, a6
    movi    a12, g_reply_pkt
    movi    a13, g_ack_pkt
    call8   mc_repeater_rx_admin_pkt
    beqz    a10, .Lrep_chk_room

    movi    a8, g_ack_pkt
    l16ui   a9, a8, PKT_OFF_PAYLOAD_LEN
    beqz    a9, .Lrep_adm_reply
    mov     a10, a8; movi a11, g_rf_buf; call8 mc_packet_encode
    blti    a10, 1, .Lrep_adm_reply
    mov     a11, a10; movi a10, g_rf_buf; call8 sx1262_tx
.Lrep_adm_reply:
    movi    a8, g_reply_pkt
    l16ui   a9, a8, PKT_OFF_PAYLOAD_LEN
    beqz    a9, .Lrep_upd_disp
    mov     a10, a8; movi a11, g_rf_buf; call8 mc_packet_encode
    blti    a10, 1, .Lrep_upd_disp
    mov     a11, a10; movi a10, g_rf_buf; call8 sx1262_tx
    l32i    a8, a4, NODE_OFF_TX_COUNT; addi a8, a8, 1; s32i a8, a4, NODE_OFF_TX_COUNT
    j       .Lrep_upd_disp

.Lrep_chk_room:
    /* Password brute-force check & Room Server post hook on TXT_MSG */
    l8ui    a8, a6, PKT_OFF_HEADER
    extui   a8, a8, MC_PH_TYPE_SHIFT, 4
    movi    a9, MC_PT_TXT_MSG
    bne     a8, a9, .Lrep_route
    mov     a10, a4
    l32i    a11, a4, NODE_OFF_UPTIME_MS
    movi    a12, 0
    call8   mc_pass_throttle_check
    beqz    a10, .Lrep_route
    movi    a10, g_room
    addi    a11, a4, NODE_OFF_PUB_KEY
    l32i    a12, a4, NODE_OFF_RTC_SEC
    addi    a13, a6, PKT_OFF_PAYLOAD
    l16ui   a14, a6, PKT_OFF_PAYLOAD_LEN
    call8   mc_room_handle_post

.Lrep_route:
    movi    a9, g_fwd_plen; l8ui a8, a9, 0
    s8i     a8, a6, PKT_OFF_PATH_LEN
    movi    a9, g_route_act; l8ui a10, a9, 0
    movi    a8, ROUTE_FORWARD_FLOOD
    bltu    a10, a8, .Lrep_upd_disp

    /* Bridge wrap copy for peer bridge links */
    movi    a10, g_bridge
    mov     a11, a6
    movi    a12, g_uplink_buf
    movi    a13, 256
    call8   mc_bridge_wrap

    /* Dynamic coding rate check based on RX SNR (do not overwrite configured CR!) */
    movi    a10, NODE_OFF_RADIO
    add     a10, a4, a10
    l8ui    a11, sp, 0
    slli    a11, a11, 24
    srai    a11, a11, 24
    call8   mc_radio_dynamic_cr

    /* Forward packet after duty-cycle & CAD clear checks */
    mov     a10, a6
    movi    a11, g_rf_buf
    call8   mc_packet_encode
    bltz    a10, .Lrep_upd_disp
    mov     a7, a10

    movi    a10, NODE_OFF_RADIO
    add     a10, a4, a10
    mov     a11, a7
    call8   mc_radio_airtime_ms
    mov     a12, a10
    movi    a10, g_duty
    l32i    a11, a4, NODE_OFF_UPTIME_MS
    movi    a13, 10
    call8   mc_dutycycle_allow
    bnez    a10, .Lrep_upd_disp

    call8   sx1262_cad
    bnez    a10, .Lrep_upd_disp

    l8ui    a10, a5, BCFG_OFF_LED
    movi    a11, 1
    call8   hal_gpio_write
    movi    a10, g_rf_buf
    mov     a11, a7
    call8   sx1262_tx
    l8ui    a10, a5, BCFG_OFF_LED
    movi    a11, 0
    call8   hal_gpio_write

    l32i    a8, a4, NODE_OFF_TX_COUNT
    addi    a8, a8, 1
    s32i    a8, a4, NODE_OFF_TX_COUNT

.Lrep_upd_disp:
    mov     a10, a4
    l32i    a11, a4, NODE_OFF_UPTIME_MS
    call8   rep_refresh_ui

    /* 2. Poll serial console for '<' binary v14 frames + CLI / OTA / MCRS / BLE frames */
.Lrep_poll_cli:
    /* Flush pending TimeSync ANON_REQ (from CLI "time sync" or auto mode) */
    movi    a8, g_rptr_ts_tx_ready
    beqz    a8, .Lrep_ts_poll
    l32i    a9, a8, 0
    beqz    a9, .Lrep_ts_poll
    movi    a9, 0
    s32i    a9, a8, 0
    j       .Lrep_ts_send
.Lrep_ts_poll:
    .weak mc_timeserve_poll
    movi    a11, g_rptr_ts_tx_pkt
    beqz    a11, .Lrep_serial_read
    mov     a10, a4
    call8   mc_timesync_poll
    bnez    a10, .Lrep_ts_send
    movi    a8, mc_timeserve_poll
    beqz    a8, .Lrep_serial_read
    mov     a10, a4
    movi    a11, g_rptr_ts_tx_pkt
    callx8  a8
    beqz    a10, .Lrep_serial_read
.Lrep_ts_send:
    movi    a10, g_rptr_ts_tx_pkt
    movi    a11, g_rf_buf
    call8   mc_packet_encode
    blti    a10, 1, .Lrep_serial_read
    mov     a11, a10
    movi    a10, g_rf_buf
    call8   sx1262_tx
    bnez    a10, .Lrep_serial_read
    l32i    a8, a4, NODE_OFF_TX_COUNT
    addi    a8, a8, 1
    s32i    a8, a4, NODE_OFF_TX_COUNT
    .weak   mc_wifi_rt_is_awake
.Lrep_serial_read:
    /* Honor remote LoRa/TCP reboot, fw rollback, or OTA commit after reply TX */
    l16ui   a8, a4, NODE_OFF_FLAGS
    movi    a9, NODE_FLAG_REBOOT
    and     a9, a8, a9
    bnez    a9, .Lrep_pend_reb
    movi    a8, g_esp_ota_reboot_req
    l32i    a9, a8, 0
    beqz    a9, .Lrep_ser_poll
    movi    a9, 0
    s32i    a9, a8, 0
    j       .Lrep_pend_reb2
.Lrep_pend_reb:
    movi    a9, ~NODE_FLAG_REBOOT
    and     a8, a8, a9
    s16i    a8, a4, NODE_OFF_FLAGS
.Lrep_pend_reb2:
    movi    a8, g_esp_sim_flash_ptr
    l32i    a8, a8, 0
    bnez    a8, .Lrep_ser_poll
    movi    a10, 100
    call8   hal_delay_ms
    call8   hal_reboot
.Lrep_ser_poll:
    /* Auto-advert & clock persistence on time-sync jump (>=60s), deferred boot sync, or 6h period */
    l32i    a8, a4, NODE_OFF_RTC_SEC
    movi    a9, g_adv_last_rtc
    l32i    a10, a9, 0
    sub     a11, a8, a10
    bgez    a11, 1f
    neg     a11, a11
1:  movi    a12, 60
    bltu    a11, a12, .Lrep_chk_def_adv
    s32i    a8, a9, 0
    j       .Lrep_do_auto_adv_clk
.Lrep_chk_def_adv:
    movi    a8, g_adv_sent_boot
    l32i    a9, a8, 0
    bnez    a9, .Lrep_chk_per_adv
    /* Deferred boot advert: send immediately once clock is TRUSTED (SNTP/beacon) or after 15s fallback */
    call8   mc_timesync_get_clock_state
    movi    a9, TIME_CLOCK_TRUSTED
    beq     a10, a9, .Lrep_do_auto_adv_clk
    l32i    a8, a4, NODE_OFF_UPTIME_MS
    movi    a9, g_adv_last_ms
    l32i    a9, a9, 0
    sub     a8, a8, a9
    movi    a9, 15000
    bltu    a8, a9, .Lrep_chk_prefs_dirty
    j       .Lrep_do_auto_adv
.Lrep_chk_per_adv:
    l32i    a8, a4, NODE_OFF_UPTIME_MS
    movi    a9, g_adv_last_ms
    l32i    a9, a9, 0
    sub     a8, a8, a9
    movi    a9, 21600000            /* 6 hours periodic flood advert + clock save */
    bltu    a8, a9, .Lrep_chk_prefs_dirty
.Lrep_do_auto_adv_clk:
    /* Persist synced UTC clock to Blob::Clock (+0x6000/+0x7000) when BLE is idle */
    call8   hal_ble_is_connected
    bnez    a10, .Lrep_do_auto_adv
    movi    a8, g_esp_sim_flash_ptr
    l32i    a8, a8, 0
    bnez    a8, .Lrep_do_auto_adv
    movi    a8, g_esp_mc_base
    l32i    a12, a8, 0
    beqz    a12, .Lrep_do_auto_adv
    mov     a10, a4
    movi    a11, g_esp_flash_ops
    call8   mc_repeater_save_clock
.Lrep_do_auto_adv:
    movi    a8, g_adv_sent_boot
    movi    a9, 1
    s32i    a9, a8, 0
    l32i    a9, a4, NODE_OFF_UPTIME_MS
    movi    a8, g_adv_last_ms
    s32i    a9, a8, 0
    l32i    a9, a4, NODE_OFF_RTC_SEC
    movi    a8, g_adv_last_rtc
    s32i    a9, a8, 0
    call8   rep_send_advert

.Lrep_chk_prefs_dirty:
    /* Persist dirty powersaving or path.hash.mode to Blob::Prefs when BLE is not connected */
    movi    a8, g_ps_state
    l8ui    a9, a8, PS_OFF_PREFS_DIRTY
    movi    a10, g_rptr_hash_dirty
    l8ui    a10, a10, 0
    or      a9, a9, a10
    beqz    a9, .Lrep_ser_rd
    call8   hal_ble_is_connected
    bnez    a10, .Lrep_ser_rd
    movi    a8, g_ps_state
    movi    a9, 0
    s8i     a9, a8, PS_OFF_PREFS_DIRTY
    movi    a8, g_rptr_hash_dirty
    s8i     a9, a8, 0
    movi    a8, g_esp_sim_flash_ptr
    l32i    a8, a8, 0
    bnez    a8, .Lrep_ser_rd
    movi    a8, g_esp_mc_base
    l32i    a12, a8, 0
    beqz    a12, .Lrep_ser_rd
    mov     a10, a4
    movi    a11, g_esp_flash_ops
    movi    a13, g_nvm_stage
    call8   mc_repeater_save_powersaving

.Lrep_ser_rd:
    call8   hal_serial_read_byte
    bgez    a10, .Lrep_has_serial
    l32i    a8, sp, 4               /* skip waiti if Wi-Fi/BLE just processed RX */
    bnez    a8, .Lrep_loop

    /* Power Saving idle policy (when NODE_FLAG_POWERSAVING is set and idle) */
    l16ui   a8, a4, NODE_OFF_FLAGS
    bbci    a8, 1, .Lrep_std_idle
    movi    a8, g_bin_len
    l32i    a8, a8, 0
    bnez    a8, .Lrep_std_idle
    movi    a8, g_cli_pos
    l32i    a8, a8, 0
    bnez    a8, .Lrep_std_idle
    movi    a8, g_ui_ota_state
    l32i    a8, a8, 0
    bnez    a8, .Lrep_std_idle
    movi    a8, g_ui
    l8ui    a9, a8, 4               /* UI_OFF_IS_DOWN */
    bnez    a9, .Lrep_std_idle
    l8ui    a9, a8, 6               /* UI_OFF_CLICKS */
    bnez    a9, .Lrep_std_idle
    l32i    a8, a4, NODE_OFF_UPTIME_MS
    movi    a9, g_ps_state
    l32i    a9, a9, PS_OFF_AWAKE_UNTIL_MS
    sub     a8, a8, a9
    bltz    a8, .Lrep_std_idle
    movi    a8, mc_wifi_rt_is_awake
    beqz    a8, .Lrep_ps_chk_ble
    callx8  a8
    bnez    a10, .Lrep_std_idle

.Lrep_ps_chk_ble:
    movi    a8, g_s3_ble_running
    beqz    a8, .Lrep_ps_xtal10
    l32i    a8, a8, 0
    bnez    a8, .Lrep_ps_ble

.Lrep_ps_xtal10:
    /* No BLE & no Wi-Fi awake: drop to 10 MHz XTAL, sleep with DIO1/BTN wake, restore 40 MHz */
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
    beqz    a7, .Lrep_loop
    call8   hal_millis
    mov     a11, a10
    mov     a10, a7
    call8   mc_powersave_record
    j       .Lrep_loop

.Lrep_ps_ble:
    /* BLE running: stay at 40 MHz XTAL (never touch divider during BLE), sleep 15/100 ms */
    call8   hal_ble_is_connected
    mov     a8, a10
    movi    a10, 100
    beqz    a8, 1f
    movi    a10, 15
1:
    call8   hal_idle_sleep_ms
    mov     a7, a10
    beqz    a7, .Lrep_loop
    call8   hal_millis
    mov     a11, a10
    mov     a10, a7
    call8   mc_powersave_record
    j       .Lrep_loop

.Lrep_std_idle:
    movi    a10, 20
    movi    a8, mc_wifi_rt_is_awake
    beqz    a8, 2f
    callx8  a8
    beqz    a10, 3f
    movi    a10, 2
    j       2f
3:  movi    a10, 20
2:  call8   hal_idle_ms
    j       .Lrep_loop
.Lrep_has_serial:
    mov     a7, a10
    l32i    a10, a4, NODE_OFF_UPTIME_MS
    movi    a11, 3000
    call8   mc_powersave_note_activity
    mov     a10, a7

    /* Check active '<' binary frame state first */
    movi    a8, g_bin_len
    l32i    a9, a8, 0
    bnez    a9, .Lrep_bin_rx

    movi    a6, g_cli_pos
    l32i    a7, a6, 0
    bnez    a7, .Lrep_cli_byte

    movi    a9, COMP_FRAME_IN       /* '<' */
    bne     a10, a9, .Lrep_cli_byte
    movi    a9, g_bin_in
    s8i     a10, a9, 0
    movi    a9, 1
    s32i    a9, a8, 0
    movi    a8, g_bin_exp
    movi    a9, 3
    s32i    a9, a8, 0
    j       .Lrep_loop

.Lrep_bin_rx:
    movi    a6, (COMP_MAX_FRAME_SIZE + 3)
    bgeu    a9, a6, .Lrep_bin_rst
    movi    a6, g_bin_in
    add     a7, a6, a9
    s8i     a10, a7, 0
    addi    a9, a9, 1
    s32i    a9, a8, 0
    movi    a7, 3
    bne     a9, a7, .Lrep_bin_chk
    l8ui    a7, a6, 1
    l8ui    a10, a6, 2
    slli    a10, a10, 8
    or      a7, a7, a10
    beqz    a7, .Lrep_bin_rst
    movi    a10, COMP_MAX_FRAME_SIZE
    bltu    a10, a7, .Lrep_bin_rst
    addi    a7, a7, 3
    movi    a10, g_bin_exp
    s32i    a7, a10, 0
    j       .Lrep_loop

.Lrep_bin_chk:
    movi    a10, g_bin_exp
    l32i    a7, a10, 0
    bltu    a9, a7, .Lrep_loop
    movi    a7, 0
    s32i    a7, a8, 0
    s32i    a7, a10, 0

    /* Dispatch complete '<' frame in g_bin_in (total len = a9, body_len = a9 - 3) */
    addi    a7, a9, -3
    movi    a6, g_bin_in + 3
    l8ui    a8, a6, 0

    /* Binary OTA 0xF0..0xF6 (reply body starts with req_type) */
    movi    a10, REQ_TYPE_OTA_BEGIN
    bltu    a8, a10, .Lrep_bin_chk_mcrs
    movi    a10, REQ_TYPE_OTA_MANIFEST
    bltu    a10, a8, .Lrep_bin_chk_mcrs
    movi    a10, g_ui_ota_src; beqz a10, 1f
    movi    a11, 'U'; s8i a11, a10, 0
    movi    a11, 'S'; s8i a11, a10, 1
    movi    a11, 'B'; s8i a11, a10, 2
    movi    a11, 0;   s8i a11, a10, 3
1:  movi    a9, g_bin_out
    s8i     a8, a9, 3
    movi    a10, g_ota_sess
    mov     a11, a8
    addi    a12, a6, 1
    addi    a13, a7, -1
    movi    a14, g_bin_out + 4
    movi    a15, 255
    call8   mc_ota_handle_req
    beqz    a10, .Lrep_bin_ota_ui
    addi    a10, a10, 1
    movi    a7, g_bin_out
    movi    a8, COMP_FRAME_OUT
    s8i     a8, a7, 0
    s8i     a10, a7, 1
    extui   a8, a10, 8, 8
    s8i     a8, a7, 2
    addi    a11, a10, 3
    mov     a10, a7
    call8   hal_serial_write
.Lrep_bin_ota_ui:
    movi    a9, g_ota_sess
    l32i    a9, a9, 64              /* OS_OFF_RECV_COUNT */
    l8ui    a8, a6, 0               /* req_type */
    movi    a7, REQ_TYPE_OTA_DATA
    bne     a8, a7, 2f
    extui   a9, a9, 0, 4
    bnez    a9, .Lrep_bin_ota_reb
2:  mov     a10, a4
    l32i    a11, a4, NODE_OFF_UPTIME_MS
    call8   rep_refresh_ui
.Lrep_bin_ota_reb:
    movi    a8, g_esp_ota_reboot_req
    l32i    a9, a8, 0
    beqz    a9, .Lrep_loop
    movi    a9, 0
    s32i    a9, a8, 0
    movi    a8, g_esp_sim_flash_ptr
    l32i    a8, a8, 0
    bnez    a8, .Lrep_loop
    movi    a10, 100
    call8   hal_delay_ms
    call8   hal_reboot
    j       .Lrep_loop

.Lrep_bin_chk_mcrs:
    movi    a10, MCRS_OPCODE
    bne     a8, a10, .Lrep_bin_chk_devq
    mov     a10, a4
    mov     a11, a6
    mov     a12, a7
    movi    a13, g_bin_out + 3
    movi    a14, 256
    call8   mc_mcrs_handle_cmd
    j       .Lrep_bin_emit

.Lrep_bin_chk_devq:
    movi    a10, CMD_DEVICE_QUERY
    bne     a8, a10, .Lrep_loop
    movi    a7, g_bin_out + 3
    movi    a8, 0
    movi    a9, 82
1:  s8i     a8, a7, 0
    addi    a7, a7, 1
    addi    a9, a9, -1
    bnez    a9, 1b
    movi    a7, g_bin_out + 3
    movi    a8, RESP_CODE_DEVICE_INFO
    s8i     a8, a7, 0
    movi    a8, 14
    s8i     a8, a7, 1
    movi    a8, 100
    s8i     a8, a7, 2
    movi    a8, 8
    s8i     a8, a7, 3
    /* Copy build_date at +8 (NUL-terminated, max 12 bytes) */
    movi    a8, .Lrep_build_dt
    addi    a9, a7, 8
    movi    a10, 12
2:  beqz    a10, 21f
    l8ui    a11, a8, 0
    beqz    a11, 21f
    s8i     a11, a9, 0
    addi    a8, a8, 1
    addi    a9, a9, 1
    addi    a10, a10, -1
    j       2b
21:
    /* Copy board name at +20 */
    l32i    a8, a5, BCFG_OFF_NAME_PTR
    addi    a9, a7, 20
    movi    a10, 39
3:  beqz    a10, 4f
    l8ui    a11, a8, 0
    beqz    a11, 4f
    s8i     a11, a9, 0
    addi    a8, a8, 1
    addi    a9, a9, 1
    addi    a10, a10, -1
    j       3b
4:  /* Copy "ommesh-fw 1-rs" at +60 (NUL-terminated, max 20 bytes) */
    movi    a8, .Lrep_fw_ver
    addi    a9, a7, 60
    movi    a10, 20
5:  beqz    a10, 51f
    l8ui    a11, a8, 0
    beqz    a11, 51f
    s8i     a11, a9, 0
    addi    a8, a8, 1
    addi    a9, a9, 1
    addi    a10, a10, -1
    j       5b
51:
    movi    a10, 82

.Lrep_bin_emit:
    beqz    a10, .Lrep_loop
    movi    a7, g_bin_out
    movi    a8, COMP_FRAME_OUT
    s8i     a8, a7, 0
    s8i     a10, a7, 1
    extui   a8, a10, 8, 8
    s8i     a8, a7, 2
    addi    a11, a10, 3
    mov     a10, a7
    call8   hal_serial_write
    j       .Lrep_loop

.Lrep_bin_rst:
    movi    a7, 0
    s32i    a7, a8, 0
    movi    a8, g_bin_exp
    s32i    a7, a8, 0
    j       .Lrep_loop

.Lrep_cli_byte:
    movi    a8, '\r'
    beq     a10, a8, .Lrep_exec_cli
    movi    a8, '\n'
    beq     a10, a8, .Lrep_exec_cli

    /* Append byte if room < 190 */
    movi    a8, 190
    bgeu    a7, a8, .Lrep_loop
    movi    a9, g_cli_line
    add     a9, a9, a7
    s8i     a10, a9, 0
    addi    a7, a7, 1
    s32i    a7, a6, 0
    j       .Lrep_loop

.Lrep_exec_cli:
    beqz    a7, .Lrep_loop
    movi    a8, 0
    s32i    a8, a6, 0               /* reset cli_pos */

    movi    a9, g_cli_line
    l8ui    a8, a9, 0

    /* Dispatch 0xF0..0xF6 OTA requests -> mc_ota_handle_req */
    movi    a10, REQ_TYPE_OTA_BEGIN
    bltu    a8, a10, .Lrep_chk_mcrs
    movi    a10, REQ_TYPE_OTA_MANIFEST
    bltu    a10, a8, .Lrep_chk_mcrs
    movi    a10, g_ota_sess
    mov     a11, a8                 /* req_type */
    addi    a12, a9, 1
    addi    a13, a7, -1
    movi    a14, g_cli_resp
    movi    a15, 256
    call8   mc_ota_handle_req
    mov     a11, a10
    movi    a10, g_cli_resp
    call8   hal_serial_write
    j       .Lrep_loop

.Lrep_chk_mcrs:
    /* Dispatch raw 0x70 MCRS v3 ONLY when byte 1 is a binary subcmd (0x00..0x04),
     * NOT printable ASCII like "powersaving" ('p'=0x70, 'o'=0x6F)! */
    movi    a10, MCRS_OPCODE
    bne     a8, a10, .Lrep_chk_ble_pdu
    bltui   a7, 2, .Lrep_chk_ble_pdu
    l8ui    a10, a9, 1
    bgeui   a10, 0x05, .Lrep_chk_ble_pdu
    mov     a10, a4
    mov     a11, a9
    mov     a12, a7
    movi    a13, g_cli_resp
    movi    a14, 256
    call8   mc_mcrs_handle_cmd
    mov     a11, a10
    movi    a10, g_cli_resp
    call8   hal_serial_write
    j       .Lrep_loop

.Lrep_chk_ble_pdu:
    /* When BLE OTA window (`fw ble`) is active, dispatch ATT (0x04) / SMP (0x06) PDUs */
    movi    a10, g_ble_ota_en
    l32i    a10, a10, 0
    beqz    a10, .Lrep_chk_fwble_cmd
    movi    a10, 0x04               /* L2CAP ATT CID tag */
    bne     a8, a10, .Lrep_chk_smp_pdu
    movi    a10, g_ui_ota_src; beqz a10, 1f
    movi    a11, 'B'; s8i a11, a10, 0
    movi    a11, 'L'; s8i a11, a10, 1
    movi    a11, 'E'; s8i a11, a10, 2
    movi    a11, 0;   s8i a11, a10, 3
1:  movi    a10, g_ble
    addi    a11, a9, 1
    addi    a12, a7, -1
    movi    a13, g_cli_resp
    movi    a14, 256
    call8   mc_ble_handle_att
    mov     a11, a10
    movi    a10, g_cli_resp
    call8   hal_serial_write
    j       .Lrep_loop

.Lrep_chk_smp_pdu:
    movi    a10, 0x06               /* L2CAP SMP CID tag */
    bne     a8, a10, .Lrep_chk_fwble_cmd
    movi    a10, g_ble
    l32i    a11, a4, NODE_OFF_UPTIME_MS
    addi    a12, a9, 1
    addi    a13, a7, -1
    movi    a14, g_cli_resp
    movi    a15, 256
    call8   mc_ble_handle_smp
    mov     a11, a10
    movi    a10, g_cli_resp
    call8   hal_serial_write
    j       .Lrep_loop

.Lrep_chk_fwble_cmd:
    /* "ble diag" (8B): print live ESP32-S3 BLE controller diagnostic words */
    movi    a10, 8
    bne     a7, a10, .Lrep_chk_fwble_open
    movi    a10, .Lrep_ble_diag
    movi    a11, 0
1:  add     a12, a9, a11; l8ui a12, a12, 0
    add     a13, a10, a11; l8ui a13, a13, 0
    bne     a12, a13, .Lrep_chk_fwble_open
    addi    a11, a11, 1
    bltui   a11, 8, 1b
    movi    a10, g_bin_out
    call8   hal_ble_diag
    movi    a6, g_cli_resp
    movi    a7, g_bin_out
    movi    a10, 'B'; s8i a10, a6, 0
    movi    a10, 'L'; s8i a10, a6, 1
    movi    a10, 'E'; s8i a10, a6, 2
    movi    a10, ' '; s8i a10, a6, 3
    addi    a10, a6, 4
    l32i    a11, a7, 0;  call8 _rep_put_hex8
    movi    a11, ' '; s8i a11, a10, 0; addi a10, a10, 1
    l32i    a11, a7, 4;  call8 _rep_put_hex8
    movi    a11, ' '; s8i a11, a10, 0; addi a10, a10, 1
    l32i    a11, a7, 8;  call8 _rep_put_hex8
    movi    a11, ' '; s8i a11, a10, 0; addi a10, a10, 1
    l32i    a11, a7, 12; call8 _rep_put_hex8
    sub     a11, a10, a6
    mov     a10, a6
    call8   hal_serial_write
    movi    a10, .Lrep_crlf; movi a11, 2; call8 hal_serial_write
    j       .Lrep_loop

.Lrep_chk_fwble_open:
    /* "fw ble open" (11B): open BLE OTA window without PIN (pin=0) */
    movi    a10, 11
    bne     a7, a10, .Lrep_chk_fwble6
    movi    a10, .Lrep_fw_ble_open
    movi    a11, 0
2:  add     a12, a9, a11; l8ui a12, a12, 0
    add     a13, a10, a11; l8ui a13, a13, 0
    bne     a12, a13, .Lrep_chk_fwble_stop
    addi    a11, a11, 1
    movi    a12, 11
    bltu    a11, a12, 2b
    movi    a11, 0                  /* pin = 0 (open NUS) */
    j       .Lrep_do_fwble

.Lrep_chk_fwble_stop:
    /* "fw ble stop" (11B): stop native BLE controller */
    movi    a10, .Lrep_fw_ble_stop
    movi    a11, 0
3:  add     a12, a9, a11; l8ui a12, a12, 0
    add     a13, a10, a11; l8ui a13, a13, 0
    bne     a12, a13, .Lrep_chk_room_cli
    addi    a11, a11, 1
    movi    a12, 11
    bltu    a11, a12, 3b
    call8   hal_ble_stop
    movi    a10, g_ble_ota_en;    movi a11, 0; s32i a11, a10, 0
    movi    a10, g_ble_ota_until;              s32i a11, a10, 0
    movi    a10, .Lrep_fw_stop; movi a11, 16; call8 hal_serial_write
    movi    a10, .Lrep_crlf;    movi a11, 2;  call8 hal_serial_write
    j       .Lrep_loop

.Lrep_chk_fwble6:
    /* Start BLE OTA window on "fw ble" CLI (pin=123456, 300s timeout) */
    movi    a10, 6
    bne     a7, a10, .Lrep_chk_room_cli
    movi    a10, .Lrep_fw_ble
    movi    a11, 0
.Lrep_fwb_cmp:
    add     a12, a9, a11
    add     a13, a10, a11
    l8ui    a12, a12, 0
    l8ui    a13, a13, 0
    bne     a12, a13, .Lrep_chk_room_cli
    addi    a11, a11, 1
    movi    a12, 6
    bltu    a11, a12, .Lrep_fwb_cmp
    movi    a11, 123456             /* ARM-parity default OTA PIN */
.Lrep_do_fwble:
    addi    a10, a4, NODE_OFF_NAME
    movi    a12, 0
    movi    a13, 0
    movi    a14, 1                  /* is_ota = 1 -> "MeshCore-OTA-<name>" */
    call8   hal_ble_start
    movi    a10, g_ble_ota_en
    movi    a11, 1
    s32i    a11, a10, 0
    l32i    a11, a4, NODE_OFF_UPTIME_MS
    movi    a12, 300000
    add     a11, a11, a12
    movi    a10, g_ble_ota_until
    s32i    a11, a10, 0
    movi    a10, .Lrep_fw_ok
    movi    a11, 26
    call8   hal_serial_write
    movi    a10, .Lrep_crlf
    movi    a11, 2
    call8   hal_serial_write
    j       .Lrep_loop

.Lrep_chk_room_cli:
    /* Dispatch `room...` CLI commands to mc_room_cli */
    movi    a10, 'r'
    bne     a8, a10, .Lrep_std_cli
    movi    a10, 4
    bltu    a7, a10, .Lrep_std_cli
    l8ui    a10, a9, 1; movi a11, 'o'; bne a10, a11, .Lrep_std_cli
    l8ui    a10, a9, 2; movi a11, 'o'; bne a10, a11, .Lrep_std_cli
    l8ui    a10, a9, 3; movi a11, 'm'; bne a10, a11, .Lrep_std_cli
    movi    a10, g_room
    l32i    a11, a4, NODE_OFF_RTC_SEC
    mov     a12, a9
    mov     a13, a7
    movi    a14, g_cli_resp
    movi    a15, 256
    call8   mc_room_cli
    bnez    a10, .Lrep_cli_write

.Lrep_std_cli:
    /* Pure-ASM Wi-Fi CLI ("start ota", "wifi sta/espnow/status/stop") */
    mov     a10, a9
    mov     a11, a7
    l32i    a12, a4, NODE_OFF_UPTIME_MS
    movi    a13, g_cli_resp
    movi    a14, 256
    call8   mc_wifi_rt_cli
    bnez    a10, .Lrep_cli_write

    mov     a10, a4
    movi    a11, g_cli_line
    mov     a12, a7
    movi    a13, g_cli_resp
    movi    a14, 256
    call8   mc_repeater_cli

.Lrep_cli_write:
    mov     a7, a10                 /* resp_len */
    movi    a10, g_cli_resp
    mov     a11, a7
    call8   hal_serial_write
    movi    a10, .Lrep_crlf
    movi    a11, 2
    call8   hal_serial_write

    /* Check if response was "OK - rebooting" (resp[5] == 'r') or "OK - Advert" (resp[5] == 'A') */
    movi    a8, 10
    bltu    a7, a8, .Lrep_loop
    movi    a9, g_cli_resp
    l8ui    a8, a9, 0
    movi    a10, 'O'
    bne     a8, a10, .Lrep_loop
    l8ui    a8, a9, 5
    movi    a10, 'r'
    beq     a8, a10, .Lrep_do_reboot
    movi    a10, 'A'
    bne     a8, a10, .Lrep_loop
    movi    a8, g_adv_sent_boot
    movi    a9, 1
    s32i    a9, a8, 0
    l32i    a9, a4, NODE_OFF_UPTIME_MS
    movi    a8, g_adv_last_ms
    s32i    a9, a8, 0
    call8   rep_send_advert
    j       .Lrep_loop

.Lrep_do_reboot:
    movi    a10, 50
    call8   hal_delay_ms
    call8   hal_reboot
    j       .Lrep_loop
    .size app_main, .-app_main
