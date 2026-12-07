/* ============================================================================
 * MeshCore Pure Assembly (RV32IMAC) — Repeater Role Application (XIAO ESP32-C6)
 * Uses: Semtech LR2021 driver + MeshCore protocol core + Phase 2 subsystems
 *       (OTA, BLE NUS/LESC, MCRS v3, Room Server, Regions, TimeSync, Bridge,
 *       MQTT/JWT/WS, Power-Fail-Safe Storage/LittleFS/Crash/Noise, Sensors/GPS/UI)
 * Exports: app_main
 * ============================================================================ */

#ifdef BOARD_XIAO_C6
#undef BOARD_XIAO_C6
#endif
.include "meshcore_consts.inc"

.equ NODE_FLAG_REPEAT_EN,       0x0001
.equ NODE_FLAG_ADVERT_PENDING,  0x0100
.equ NODE_FLAG_REBOOT_PENDING,  0x0200
.equ NODE_FLAG_RADIO_DIRTY,     0x0400

.weak g_ui_ota_src
.weak g_rptr_ts_tx_ready
.weak g_rptr_ts_tx_pkt
.weak g_rptr_af
.weak g_rptr_af_set
.weak g_c6_ble_up
.weak g_c6_wifi_up
.weak g_ps_state

.equ DEFAULT_FREQ_HZ,           869618000
.equ DEFAULT_BW_HZ,             62500
.equ DEFAULT_SF,                8
.equ DEFAULT_CR,                5
.equ DEFAULT_TX_DBM,            22
.equ DEFAULT_EPOCH,             1735689600 /* 2025-01-01 00:00:00 UTC */

/* Phase 2 state sizes & offsets */
.equ OTA_STRUCT_SIZE,           1872
.equ OTA_COMMITTED,             12
.equ OTA_POLICY,                128
.equ OTA_POL_ROLE,              145
.equ FWS_SIZE,                  16
.equ FWS_TRIAL_SLOT,            0
.equ FWS_NO_TRIAL,              0xFF
.equ BLE_HOST_SIZE,             720
.equ BLE_OFF_RNG_LO,            60
.equ BLE_OFF_RX_LEN,            336
.equ BLE_OFF_RX_BUF,            340
.equ BLE_OFF_LOCAL_IRK,         700
.equ ROOM_STRUCT_SIZE,          6644
.equ REG_STRUCT_SIZE,           324
.equ BR_STRUCT_SIZE,            1068
.equ TIMESYNC_STRUCT_SIZE,      12
.equ LOG_STRUCT_SIZE,           32
.equ CRASH_STRUCT_SIZE,         24
.equ NF_STRUCT_SIZE,            16
.equ DUTY_STRUCT_SIZE,          16
.equ GPS_STRUCT_SIZE,           32
.equ GPS_UTC_EPOCH,             12
.equ GPS_UTC_VALID,             26
.equ UI_STRUCT_SIZE,            32
.equ UI_LIT_UNTIL,              8
.equ UI_TIMEOUT,                12
.equ UI_SCREEN_MODE,            20
.equ UI_PAGE_CNT,               22
.equ UI_ROLE,                   23
.equ UI_MANUAL_OFF,             30

.equ NVM_ARENA_SIZE,            16384   /* 4 x 4KB sectors (pair + ring log) */
.equ OTA_SLOT_SIZE,             16384   /* 4 x 4KB sectors (staging/rollback) */
.equ INPLACE_PLAN_CAP,          8192

.equ GPIO_BASE,                 0x60091000
.equ GPIO_IN,                   0x3C
.equ PIN_BOOT,                  9

.section .rodata.app_repeater, "a", @progbits
.Lrep_banner:       .ascii "\r\nommesh-fw 1 Repeater (XIAO ESP32-C6 + LR2021)\r\n"
.Lrep_banner_end:
.Lrep_default_name: .asciz "XIAO-C6-Rptr"
.Lrep_admin_pass:   .asciz "password"
.Lrep_fw_brand:     .asciz "ommesh-fw"
.Lrep_build_date:   .asciz "2026-12-06"
.Lrep_model_str:    .asciz "Xiao-C6"
.Lrep_ver_str:      .asciz "ommesh-fw 1-rs"
.Lrep_crlf:         .ascii "\r\n"

.Lrep_cmd_room_dot: .ascii "room."
.Lrep_cmd_room_sp:  .ascii "room "
.Lrep_cmd_fw_ble:   .ascii "fw ble"
.Lrep_cmd_fw_ble_open: .ascii "fw ble open"
.Lrep_cmd_fw_ble_stop: .ascii "fw ble stop"
.Lrep_cmd_ble_diag: .ascii "ble diag"
.Lrep_cmd_fw_pull:  .ascii "fw pull"
.Lrep_cmd_uplink:   .ascii "uplink"
.Lrep_cmd_nmea_pfx: .ascii "$G"
.Lrep_ble_msg:      .ascii "> BLE OTA window active\r\n"
.Lrep_ble_msg_end:
.Lrep_ble_stop_msg: .ascii "> BLE stopped\r\n"
.Lrep_ble_stop_end:
.Lrep_hex_dig:      .ascii "0123456789ABCDEF"
.Lrep_pull_msg:     .ascii "> OTA plan & backoff ready\r\n"
.Lrep_pull_msg_end:
.Lrep_up_msg:       .ascii "> Uplink frame encoded\r\n"
.Lrep_up_msg_end:
.Lrep_mqtt_cid:     .ascii "mc-rptr"
.Lrep_mqtt_topic:   .ascii "meshcore/xiao-c6/rx"
.Lrep_jwt_aud:      .ascii "https://meshcore.io"

.section .bss.app_repeater, "aw", @nobits
.align 2
.Lrep_node:         .space NODE_STRUCT_SIZE
.Lrep_pkt:          .space PKT_STRUCT_SIZE
.Lrep_reply_pkt:    .space PKT_STRUCT_SIZE
.Lrep_ack_pkt:      .space PKT_STRUCT_SIZE
.Lrep_orig_plen:    .byte 0
.Lrep_fwd_plen:     .byte 0
.balign 4
.Lrep_raw:          .space 260
.Lrep_cli_in:       .space 128
.Lrep_cli_out:      .space 256
.Lrep_seed:         .space 32

.Lrep_bin_in:       .space 260
.Lrep_bin_out:      .space 260
.Lrep_bin_len:      .space 4
.Lrep_bin_exp:      .space 4
.Lrep_ble_active:   .space 4
.Lrep_ble_until:    .space 4
.Lrep_ble_rx_frame: .space 264
.Lrep_ble_tx_frame: .space 264
.Lrep_boot_act:     .space 4
.Lrep_sensor_flags: .space 4            /* bit0=ina226, bit1=bme280, bit2=ds3231 */
.Lrep_uplink_en:    .space 4
.Lrep_bridge_en:    .space 4
.Lrep_wifi_auto:    .space 4

.align 2
.Lrep_fw_state:     .space FWS_SIZE
.Lrep_crash_log:    .space CRASH_STRUCT_SIZE
.Lrep_log_state:    .space LOG_STRUCT_SIZE
.Lrep_noise_state:  .space NF_STRUCT_SIZE
.Lrep_duty_state:   .space DUTY_STRUCT_SIZE
.Lrep_ts_state:     .space TIMESYNC_STRUCT_SIZE
.Lrep_gps_state:    .space GPS_STRUCT_SIZE
.Lrep_ui_state:     .space UI_STRUCT_SIZE
.Lrep_ina_out:      .space 12
.Lrep_bme_out:      .space 12
.Lrep_ds_epoch:     .space 4
.Lrep_lpp_buf:      .space 128
.Lrep_inplace_plan: .space INPLACE_PLAN_CAP
.Lrep_ina_regs:     .space 8            /* die_id u16, bus u16, cur i16, pwr u16 */
.Lrep_bme_tp26:     .space 26
.Lrep_bme_hum7:     .space 7
.Lrep_bme_raw8:     .space 8
.Lrep_ds_cal7:      .space 8

.align 2
.Lrep_ota_sess:     .space OTA_STRUCT_SIZE
.Lrep_ble_host:     .space BLE_HOST_SIZE
.Lrep_ble_ntf:      .space 260
.Lrep_room_state:   .space ROOM_STRUCT_SIZE
.Lrep_region_tbl:   .space REG_STRUCT_SIZE
.Lrep_bridge_state: .space BR_STRUCT_SIZE
.Lrep_fb1024:       .space 1024
.Lrep_uplink_buf:   .space 512

/* ============================================================================
 * Small helpers + Board FlashOps & OtaTargetVtable backends
 * ============================================================================ */
.section .text.app_repeater_helpers, "ax", @progbits

/* Format 32-bit hex word a1 into dst=a0 (8 chars, returns dst+8) */
.Lrep_put_hex8:
    la      t0, .Lrep_hex_dig
    li      t1, 28
1:  srl     t2, a1, t1
    andi    t2, t2, 0x0F
    add     t2, t0, t2
    lbu     t2, 0(t2)
    sb      t2, 0(a0)
    addi    a0, a0, 1
    addi    t1, t1, -4
    bgez    t1, 1b
    ret

/* Native ESP32-C6 BLE Poll & NUS Frame Dispatcher (a0=node, a1=now_ms) */
.Lrep_poll_ble:
    addi    sp, sp, -32
    sw      ra, 28(sp)
    sw      s0, 24(sp)
    sw      s1, 20(sp)
    mv      s0, a0                          /* node */
    mv      s1, a1                          /* now_ms */

    mv      a0, s1
    call    hal_ble_poll

    la      t0, .Lrep_ble_active
    lw      t1, 0(t0)
    beqz    t1, .Lrpb_ret

    /* Auto-close 300s BLE OTA window if expired and disconnected */
    la      t2, .Lrep_ble_until
    lw      t3, 0(t2)
    beqz    t3, .Lrpb_rx_loop
    sub     t4, s1, t3
    bltz    t4, .Lrpb_rx_loop
    call    hal_ble_is_connected
    bnez    a0, .Lrpb_rx_loop
    call    hal_ble_stop
    la      t0, .Lrep_ble_active
    sw      zero, 0(t0)
    la      t2, .Lrep_ble_until
    sw      zero, 0(t2)
    j       .Lrpb_ret

.Lrpb_rx_loop:
    la      a0, .Lrep_ble_rx_frame
    li      a1, 256
    call    hal_ble_recv_frame
    beqz    a0, .Lrpb_ret
    mv      t6, a0                          /* frame len */
    la      t5, .Lrep_ble_rx_frame
    lbu     t4, 0(t5)

    /* Binary OTA 0xF0..0xF6 -> mc_ota_handle_req */
    li      t0, REQ_TYPE_OTA_BEGIN
    bltu    t4, t0, .Lrpb_cli
    li      t0, REQ_TYPE_OTA_MANIFEST
    bltu    t0, t4, .Lrpb_cli
    la      a0, .Lrep_ota_sess
    mv      a1, t5
    mv      a2, t6
    la      a3, .Lrep_ble_tx_frame
    li      a4, 256
    call    mc_ota_handle_req
    blez    a0, .Lrpb_rx_loop
    mv      a1, a0
    la      a0, .Lrep_ble_tx_frame
    call    hal_ble_send_frame
    j       .Lrpb_rx_loop

.Lrpb_cli:
    /* Strip trailing \r / \n from text CLI over BLE NUS */
1:  beqz    t6, .Lrpb_rx_loop
    addi    t0, t6, -1
    add     t1, t5, t0
    lbu     t2, 0(t1)
    li      t3, 10
    beq     t2, t3, 2f
    li      t3, 13
    bne     t2, t3, 3f
2:  mv      t6, t0
    j       1b
3:
    /* Try Wi-Fi CLI first, then core Repeater CLI */
    mv      a0, t5
    mv      a1, t6
    mv      a2, s1
    la      a3, .Lrep_ble_tx_frame
    li      a4, 256
    call    mc_wifi_rt_cli
    bnez    a0, .Lrpb_send_tx

    mv      a0, s0
    la      a1, .Lrep_ble_rx_frame
    mv      a2, t6
    la      a3, .Lrep_ble_tx_frame
    li      a4, 256
    call    mc_repeater_cli
    blez    a0, .Lrpb_rx_loop
.Lrpb_send_tx:
    mv      a1, a0
    la      a0, .Lrep_ble_tx_frame
    call    hal_ble_send_frame
    j       .Lrpb_rx_loop

.Lrpb_ret:
    lw      s1, 20(sp)
    lw      s0, 24(sp)
    lw      ra, 28(sp)
    addi    sp, sp, 32
    ret

/* Compare prefix a0 (len a1) with pfx a2 (len a3) -> 1 if match, 0 else */
.Lrep_has_pfx:
    bltu    a1, a3, .Lhp_no
    li      t0, 0
.Lhp_lp:
    bgeu    t0, a3, .Lhp_yes
    add     t1, a0, t0
    lbu     t1, 0(t1)
    add     t2, a2, t0
    lbu     t2, 0(t2)
    bne     t1, t2, .Lhp_no
    addi    t0, t0, 1
    j       .Lhp_lp
.Lhp_yes:
    li      a0, 1
    ret
.Lhp_no:
    li      a0, 0
    ret

/* Check bounds off(a1) + len(a2) <= cap(a3) -> 1=ok, 0=oob */
.Lrep_chk_bounds:
    bgtu    a1, a3, .Lcb_oob
    sub     t0, a3, a1
    bgtu    a2, t0, .Lcb_oob
    li      a0, 1
    ret
.Lcb_oob:
    li      a0, 0
    ret

/* ----------------------------------------------------------------------------
 * Boot Phase 2 pre-identity check:
 *   Returns a0 = 1 if upstream LittleFS key migrated, 0 if fresh TRNG key needed.
 * ---------------------------------------------------------------------------- */
.Lrep_phase2_pre_id:
    addi    sp, sp, -16
    sw      ra, 12(sp)
    sw      s0, 8(sp)
    mv      s0, a0                      /* node */

    /* Load trial FwState from redundant flash pair; init NO_TRIAL if absent */
    la      a0, g_app_flash_ops
    li      a1, 0x0000
    li      a2, 0x1000
    la      a3, .Lrep_fw_state
    li      a4, FWS_SIZE
    call    mc_storage_load_pair_safe
    bgtz    a0, .Lrp_fws_loaded
    la      t0, .Lrep_fw_state
    li      t1, FWS_NO_TRIAL
    sb      t1, FWS_TRIAL_SLOT(t0)
.Lrp_fws_loaded:
    la      a0, .Lrep_fw_state
    call    mc_fwstate_boot_trial
    la      t0, .Lrep_boot_act
    sw      a0, 0(t0)
    li      t1, 2                       /* rollback_triggered? */
    bne     a0, t1, .Lrp_save_init_fws
    la      a0, .Lrep_crash_log
    li      a1, CRASH_OTA_ROLLBACK
    li      a2, 0
    li      a3, 0
    li      a4, 2
    li      a5, 1
    call    mc_crash_record
.Lrp_save_init_fws:
    la      a0, g_app_flash_ops
    li      a1, 0x0000
    li      a2, 0x1000
    la      a3, .Lrep_fw_state
    li      a4, FWS_SIZE
    call    mc_storage_save_pair_safe
.Lrp_chk_old_crash:
    la      a0, .Lrep_crash_log
    la      a1, .Lrep_cli_out
    li      a2, 256
    call    mc_crash_format
    beqz    a0, .Lrp_init_ota
    mv      a1, a0
    la      a0, .Lrep_cli_out
    call    hal_serial_write
    la      a0, .Lrep_crlf
    li      a1, 2
    call    hal_serial_write

.Lrp_init_ota:
    call    hal_esp_ota_init
    call    hal_esp_ota_boot_trial
    li      t1, 2
    bne     a0, t1, .Lrp_esp_trial_done
    la      a0, .Lrep_crash_log
    li      a1, CRASH_OTA_ROLLBACK
    li      a2, 0
    li      a3, 0
    li      a4, 2
    li      a5, 1
    call    mc_crash_record
.Lrp_esp_trial_done:

    la      a0, .Lrep_ota_sess
    la      a1, g_esp_ota_vt
    li      a2, 0
    call    mc_ota_init
    la      t0, .Lrep_ota_sess
    li      t1, MCRS_ROLE_REPEATER
    sb      t1, OTA_POL_ROLE(t0)

    /* Load MCRS blobs (Identity, Clock+journal, Prefs, ACL) from ESP32 meshcore partition */
    la      t0, g_esp_mc_base
    lw      a2, 0(t0)
    mv      a0, s0
    la      a1, g_esp_flash_ops
    la      a3, g_app_ota_slot
    call    mc_repeater_load_mcrs_flash
    beqz    a0, .Lrp_try_lfs

    /* Copy pinned ota_root / ota_owner policy into OtaSession.policy (+128) */
    la      t0, g_rptr_ota_policy
    la      t1, (.Lrep_ota_sess + OTA_POLICY)
    lw      t2, 0(t0)
    sw      t2, 0(t1)
    lw      t2, 4(t0)
    sw      t2, 4(t1)
    lw      t2, 8(t0)
    sw      t2, 8(t1)
    lw      t2, 12(t0)
    sw      t2, 12(t1)
    li      a0, 1
    j       .Lrp_pre_ret

.Lrp_try_lfs:
    /* Upstream LittleFS v1 key migration */
    la      a0, g_app_nvm_flash
    li      a1, NVM_ARENA_SIZE
    addi    a2, s0, NODE_OFF_PUB_KEY
    addi    a3, s0, NODE_OFF_PRV_KEY
    call    mc_lfs_read_upstream_key

.Lrp_pre_ret:
    lw      ra, 12(sp)
    lw      s0, 8(sp)
    addi    sp, sp, 16
    ret

/* ----------------------------------------------------------------------------
 * Boot Phase 2 post-radio init:
 *   BLE init + TRNG PRNG seeding, Room, Bridge, Log/Storage, Confirm, UI render.
 * ---------------------------------------------------------------------------- */
.Lrep_phase2_post_init:
    addi    sp, sp, -32
    sw      ra, 28(sp)
    sw      s0, 24(sp)
    mv      s0, a0                      /* node */

    /* Derive BLE static random addr + TRNG passkey */
    addi    t0, s0, NODE_OFF_PUB_KEY
    lbu     t1, 0(t0)
    sb      t1, 0(sp)
    lbu     t1, 1(t0)
    sb      t1, 1(sp)
    lbu     t1, 2(t0)
    sb      t1, 2(sp)
    lbu     t1, 3(t0)
    sb      t1, 3(sp)
    lbu     t1, 4(t0)
    sb      t1, 4(sp)
    lbu     t1, 5(t0)
    ori     t1, t1, 0xC0
    sb      t1, 5(sp)

    addi    a0, sp, 8
    li      a1, 4
    call    hal_rng_fill
    lw      a2, 8(sp)
    li      t0, 1000000
    remu    a2, a2, t0
    la      a0, .Lrep_ble_host
    mv      a1, sp
    call    mc_ble_init

    /* Re-seed BLE PRNG state & local IRK directly from hardware TRNG */
    la      a0, (.Lrep_ble_host + BLE_OFF_RNG_LO)
    li      a1, 8
    call    hal_rng_fill
    la      t0, .Lrep_ble_host
    lw      t1, BLE_OFF_RNG_LO(t0)
    ori     t1, t1, 1
    sw      t1, BLE_OFF_RNG_LO(t0)
    addi    a0, t0, BLE_OFF_LOCAL_IRK
    li      a1, 16
    call    hal_rng_fill

    /* Initialize Room Server, ESP-NOW Bridge, MCRS queue & Ring Log bounds */
    la      a0, .Lrep_room_state
    la      a1, .Lrep_seed
    call    mc_room_init

    la      a0, .Lrep_bridge_state
    li      a1, 0
    li      a2, 0
    call    mc_bridge_init

    call    mc_mcrs_queue_reset

    la      t0, .Lrep_log_state
    li      t1, 0x2000
    sw      t1, 0(t0)                   /* start_addr */
    li      t1, 0x4000
    sw      t1, 4(t0)                   /* end_addr */
    la      a0, .Lrep_log_state
    la      a1, g_app_flash_ops
    addi    a2, s0, NODE_OFF_PUB_KEY
    li      a3, MC_PUB_KEY_SIZE
    call    mc_log_append_safe

    /* Confirm trial boot if action == 1 */
    la      t0, .Lrep_boot_act
    lw      t0, 0(t0)
    li      t1, 1
    bne     t0, t1, .Lrp2_ui
    la      a0, .Lrep_fw_state
    call    mc_fwstate_confirm
    la      a0, g_app_flash_ops
    li      a1, 0x0000
    li      a2, 0x1000
    la      a3, .Lrep_fw_state
    li      a4, FWS_SIZE
    call    mc_storage_save_pair_safe

.Lrp2_ui:
    call    hal_esp_ota_confirm
    la      t0, .Lrep_ui_state
    li      t1, 60000
    sw      t1, UI_TIMEOUT(t0)
    sw      t1, UI_LIT_UNTIL(t0)
    li      t1, 4
    sb      t1, UI_PAGE_CNT(t0)
    li      t1, MC_ADV_TYPE_REPEATER
    sb      t1, UI_ROLE(t0)
    mv      a0, t0
    mv      a1, s0
    la      a2, .Lrep_fb1024
    call    mc_ui_render

    lw      ra, 28(sp)
    lw      s0, 24(sp)
    addi    sp, sp, 32
    ret

/* ----------------------------------------------------------------------------
 * Post-commit / firmware pull helper: in-place plan + backoff calculation
 * ---------------------------------------------------------------------------- */
.Lrep_ota_plan_and_backoff:
    addi    sp, sp, -16
    sw      ra, 12(sp)

    li      a0, 0                       /* retry_idx */
    li      a1, 250                     /* rtt_ms */
    call    mc_fwpull_next_backoff_ms

    la      a0, g_app_ota_slot
    li      a1, 4096
    la      a2, g_app_ota_slot
    li      a3, 4096
    li      a4, 4096
    la      a5, .Lrep_inplace_plan
    li      a6, INPLACE_PLAN_CAP
    call    mc_inplace_build_plan

    la      a0, g_app_ota_slot
    li      a1, 4096
    la      a2, g_app_ota_slot
    li      a3, 4096
    li      a4, 4096
    la      a5, .Lrep_inplace_plan
    li      a6, INPLACE_PLAN_CAP
    call    mc_inplace_reverse_plan

    lw      ra, 12(sp)
    addi    sp, sp, 16
    ret

/* ----------------------------------------------------------------------------
 * Uplink MQTT / JWT / WebSocket telemetry encoder
 * ---------------------------------------------------------------------------- */
.Lrep_uplink_emit:
    addi    sp, sp, -32
    sw      ra, 28(sp)
    sw      s0, 24(sp)
    mv      s0, a0                      /* node */

    la      a0, .Lrep_mqtt_cid
    li      a1, 7
    li      a2, 0
    li      a3, 0
    li      a4, 0
    li      a5, 0
    li      a6, 60
    la      a7, .Lrep_uplink_buf
    li      t0, 512
    sw      t0, 0(sp)
    call    mc_mqtt_encode_connect

    addi    a0, s0, NODE_OFF_PRV_KEY
    addi    a1, s0, NODE_OFF_PUB_KEY
    la      a2, .Lrep_jwt_aud
    li      a3, 19
    lw      a4, NODE_OFF_RTC_SEC(s0)
    la      a5, .Lrep_uplink_buf
    li      a6, 512
    call    mc_jwt_build_ed25519
    beqz    a0, .Lrue_done
    mv      a3, a0                      /* jwt payload len */

    la      a0, .Lrep_mqtt_topic
    li      a1, 19
    la      a2, .Lrep_uplink_buf
    li      a4, 0
    la      a5, .Lrep_bin_out
    li      a6, 260
    call    mc_mqtt_encode_publish
    beqz    a0, .Lrue_done

    mv      a2, a0                      /* published MQTT frame len */
    li      a0, 0x82                    /* FIN | binary WS frame */
    la      a1, .Lrep_bin_out
    li      a3, 0
    la      a4, .Lrep_uplink_buf
    li      a5, 512
    call    mc_ws_frame_encode

.Lrue_done:
    lw      ra, 28(sp)
    lw      s0, 24(sp)
    addi    sp, sp, 32
    ret

/* ----------------------------------------------------------------------------
 * Periodic 1s Telemetry & OLED Refresh (sensors + CayenneLPP + UI + uplink)
 * ---------------------------------------------------------------------------- */
.Lrep_tick_1s:
    addi    sp, sp, -16
    sw      ra, 12(sp)
    sw      s0, 8(sp)
    mv      s0, a0                      /* node */

    lhu     a3, NODE_OFF_BATT_MV(s0)
    li      t0, 10
    divu    a3, a3, t0                  /* centi-volts */
    la      a0, .Lrep_lpp_buf
    li      a1, 128
    li      a2, 1
    call    mc_lpp_add_volt

    /* Refresh internal die temperature + I2C sensors every 60s */
    lw      t0, NODE_OFF_RTC_SEC(s0)
    li      t1, 60
    remu    t0, t0, t1
    bnez    t0, .Lrt1_lpp_temp
    call    hal_read_temp_dC
    li      t0, MC_TEMP_INVALID
    beq     a0, t0, .Lrt1_lpp_temp
    sh      a0, NODE_OFF_TEMP_DC(s0)
    li      t0, 1
    sb      t0, NODE_OFF_TEMP_VALID(s0)
.Lrt1_lpp_temp:
    li      a2, 4
    lbu     t0, NODE_OFF_TEMP_VALID(s0)
    beqz    t0, .Lrt1_lpp_done
    la      a0, .Lrep_lpp_buf
    addi    a0, a0, 4
    li      a1, 124
    li      a2, 1
    lh      a3, NODE_OFF_TEMP_DC(s0)
    call    mc_lpp_add_temp
    addi    a2, a0, 4
.Lrt1_lpp_done:
    /* Poll discovered I2C sensors every 60s (appends ch2+ CayenneLPP & syncs DS3231) */
    lw      t0, NODE_OFF_RTC_SEC(s0)
    li      t1, 60
    remu    t0, t0, t1
    bnez    t0, .Lrt1_chk_up
    la      a0, .Lrep_lpp_buf
    li      a1, 128
    call    hal_sensors_poll_lpp

.Lrt1_chk_up:
    la      t0, .Lrep_uplink_en
    lw      t0, 0(t0)
    beqz    t0, .Lrt1_ui
    mv      a0, s0
    call    .Lrep_uplink_emit

.Lrt1_ui:
    la      a0, .Lrep_ui_state
    mv      a1, s0
    la      a2, .Lrep_fb1024
    call    mc_ui_render

    lw      ra, 12(sp)
    lw      s0, 8(sp)
    addi    sp, sp, 16
    ret

/* ----------------------------------------------------------------------------
 * Radio RX Phase 2 filters & local handlers (Noise, Region, TimeSync, Room, OTA)
 *   Returns a0 = 1 if packet may continue to mc_mesh_route_rx, 0 = drop.
 * ---------------------------------------------------------------------------- */
.Lrep_rx_phase2:
    addi    sp, sp, -32
    sw      ra, 28(sp)
    sw      s0, 24(sp)
    sw      s1, 20(sp)
    mv      s0, a0                      /* node */
    mv      s1, a1                      /* pkt */

    /* Update EWMA noise floor with signed RSSI (-rssi_abs dBm) */
    la      a0, .Lrep_noise_state
    lbu     a1, PKT_OFF_RSSI(s1)
    neg     a1, a1
    call    mc_noise_floor_update
    beqz    a0, 1f
    call    mc_wifi_rt_set_noise_floor
1:

    /* Region flood filter */
    la      a0, .Lrep_region_tbl
    mv      a1, s1
    call    mc_region_filter_check
    beqz    a0, .Lrrx_drop

    /* Signed Network Time Sync (#time GRP_DATA beacon, ADVERT 0x4000, ANON_REQ 0x1E RESPONSE) */
    mv      a0, s0
    mv      a1, s1
    call    mc_timesync_rx_packet

    /* Inspect packet type */
    lbu     t0, PKT_OFF_HEADER(s1)
    srli    t0, t0, MC_PH_TYPE_SHIFT
    andi    t0, t0, MC_PH_TYPE_MASK

    li      t1, MC_PT_ACK
    beq     t0, t1, .Lrrx_ack
    li      t1, MC_PT_ANON_REQ
    beq     t0, t1, .Lrrx_auth
    li      t1, MC_PT_REQ
    beq     t0, t1, .Lrrx_auth
    li      t1, MC_PT_RAW_CUSTOM
    beq     t0, t1, .Lrrx_custom
    j       .Lrrx_allow

.Lrrx_ack:
    lhu     t2, PKT_OFF_PAYLOAD_LEN(s1)
    li      t3, 4
    bltu    t2, t3, .Lrrx_allow
    lbu     a1, (PKT_OFF_PAYLOAD + 0)(s1)
    lbu     t4, (PKT_OFF_PAYLOAD + 1)(s1)
    slli    t4, t4, 8
    or      a1, a1, t4
    lbu     t4, (PKT_OFF_PAYLOAD + 2)(s1)
    slli    t4, t4, 16
    or      a1, a1, t4
    lbu     t4, (PKT_OFF_PAYLOAD + 3)(s1)
    slli    t4, t4, 24
    or      a1, a1, t4
    la      a0, .Lrep_room_state
    call    mc_room_ack
    j       .Lrrx_allow

.Lrrx_auth:
    lw      a1, NODE_OFF_UPTIME_MS(s0)
    mv      a0, s0
    li      a2, 0
    call    mc_pass_throttle_check
    beqz    a0, .Lrrx_drop
    j       .Lrrx_allow

.Lrrx_custom:
    lhu     t2, PKT_OFF_PAYLOAD_LEN(s1)
    beqz    t2, .Lrrx_allow
    lbu     t3, PKT_OFF_PAYLOAD(s1)

    /* OTA request over LoRa (0xF0..0xF6) */
    li      t4, REQ_TYPE_OTA_BEGIN
    bltu    t3, t4, .Lrrx_chk_ts
    li      t4, REQ_TYPE_OTA_MANIFEST
    bgtu    t3, t4, .Lrrx_chk_ts
    la      t0, g_ui_ota_src
    beqz    t0, 1f
    li      t4, 'L'; sb t4, 0(t0)
    li      t4, 'o'; sb t4, 1(t0)
    li      t4, 'R'; sb t4, 2(t0)
    li      t4, 'a'; sb t4, 3(t0)
    sb      zero, 4(t0)
1:  la      a0, .Lrep_ota_sess
    mv      a1, t3
    addi    a2, s1, (PKT_OFF_PAYLOAD + 1)
    addi    a3, t2, -1
    la      a4, .Lrep_bin_out
    li      a5, 256
    call    mc_ota_handle_req
    la      t0, .Lrep_ota_sess
    lw      t0, OTA_COMMITTED(t0)
    beqz    t0, .Lrrx_drop
    call    .Lrep_ota_plan_and_backoff
    j       .Lrrx_drop

.Lrrx_chk_ts:
.Lrrx_chk_room:
    li      t4, 3
    bltu    t2, t4, .Lrrx_allow
    lbu     t4, (PKT_OFF_PAYLOAD + 0)(s1)
    li      t5, 'R'
    bne     t4, t5, .Lrrx_allow
    lbu     t4, (PKT_OFF_PAYLOAD + 1)(s1)
    li      t5, 'M'
    bne     t4, t5, .Lrrx_allow
    la      a0, .Lrep_room_state
    addi    a1, s0, NODE_OFF_PUB_KEY
    lw      a2, NODE_OFF_RTC_SEC(s0)
    addi    a3, s1, (PKT_OFF_PAYLOAD + 2)
    addi    a4, t2, -2
    call    mc_room_handle_post
    beqz    a0, .Lrrx_drop
    la      a0, .Lrep_room_state
    li      a1, 0
    la      a2, .Lrep_bin_out
    li      a3, 256
    call    mc_room_push_next
    j       .Lrrx_drop

.Lrrx_allow:
    li      a0, 1
    j       .Lrrx_ret
.Lrrx_drop:
    li      a0, 0
.Lrrx_ret:
    lw      ra, 28(sp)
    lw      s0, 24(sp)
    lw      s1, 20(sp)
    addi    sp, sp, 32
    ret

/* ----------------------------------------------------------------------------
 * Binary frame dispatcher (v14 '<' frames received over USB serial on repeater)
 * ---------------------------------------------------------------------------- */
.Lrep_dispatch_bin:
    addi    sp, sp, -32
    sw      ra, 28(sp)
    sw      s0, 24(sp)
    sw      s1, 20(sp)
    mv      s0, a0                      /* node */

    la      a1, .Lrep_bin_in
    lbu     t0, 1(a1)
    lbu     t1, 2(a1)
    slli    t1, t1, 8
    or      s1, t0, t1                  /* plen */
    beqz    s1, .Lrdb_done
    addi    t2, a1, 3                   /* payload ptr */
    lbu     t3, 0(t2)                   /* opcode */

    /* 1. MCRS v3 (0x70) */
    li      t4, MCRS_OPCODE
    bne     t3, t4, .Lrdb_chk_ota
    mv      a0, s0
    mv      a1, t2
    mv      a2, s1
    la      a3, (.Lrep_bin_out + 3)
    li      a4, 256
    call    mc_mcrs_handle_cmd
    j       .Lrdb_send_v14

.Lrdb_chk_ota:
    /* 2. OTA requests (0xF0..0xF6) — reply body starts with req_type */
    li      t4, REQ_TYPE_OTA_BEGIN
    bltu    t3, t4, .Lrdb_chk_devq
    li      t4, REQ_TYPE_OTA_MANIFEST
    bgtu    t3, t4, .Lrdb_chk_devq
    la      t0, g_ui_ota_src
    beqz    t0, 1f
    li      t4, 'U'; sb t4, 0(t0)
    li      t4, 'S'; sb t4, 1(t0)
    li      t4, 'B'; sb t4, 2(t0)
    sb      zero, 3(t0)
1:  la      t4, (.Lrep_bin_out + 3)
    sb      t3, 0(t4)
    la      a0, .Lrep_ota_sess
    mv      a1, t3
    addi    a2, t2, 1
    addi    a3, s1, -1
    addi    a4, t4, 1
    li      a5, 255
    call    mc_ota_handle_req
    blez    a0, .Lrdb_ota_post
    addi    a0, a0, 1
    call    .Lrdb_send_v14
.Lrdb_ota_post:
    la      t0, .Lrep_ota_sess
    lw      t0, OTA_COMMITTED(t0)
    beqz    t0, .Lrdb_done
    call    .Lrep_ota_plan_and_backoff
    la      t0, g_esp_ota_reboot_req
    lw      t1, 0(t0)
    beqz    t1, .Lrdb_done
    sw      zero, 0(t0)
    la      t0, g_esp_sim_flash_ptr
    lw      t0, 0(t0)
    bnez    t0, .Lrdb_done
    li      a0, 100
    call    hal_delay_ms
    call    hal_reboot
    j       .Lrdb_done

.Lrdb_chk_devq:
    /* 2b. CMD_DEVICE_QUERY (22) -> 82B RESP_CODE_DEVICE_INFO (13) */
    li      t4, CMD_DEVICE_QUERY
    bne     t3, t4, .Lrdb_chk_att
    la      t4, (.Lrep_bin_out + 3)
    li      t0, 82
    mv      t1, t4
1:  sb      zero, 0(t1)
    addi    t1, t1, 1
    addi    t0, t0, -1
    bnez    t0, 1b
    li      t0, RESP_CODE_DEVICE_INFO
    sb      t0, 0(t4)
    li      t0, 14
    sb      t0, 1(t4)
    li      t0, 100
    sb      t0, 2(t4)
    li      t0, 8
    sb      t0, 3(t4)
    addi    a0, t4, 8
    la      a1, .Lrep_build_date
    li      a2, 12
    call    app_strcpy
    la      a0, (.Lrep_bin_out + 3 + 20)
    la      a1, .Lrep_model_str
    li      a2, 40
    call    app_strcpy
    la      a0, (.Lrep_bin_out + 3 + 60)
    la      a1, .Lrep_ver_str
    li      a2, 20
    call    app_strcpy
    li      a0, 82
    j       .Lrdb_send_v14

.Lrdb_chk_att:
    /* 3. BLE ATT PDU ('A') when BLE OTA window active */
    li      t4, 'A'
    bne     t3, t4, .Lrdb_chk_smp
    la      t4, .Lrep_ble_active
    lw      t4, 0(t4)
    beqz    t4, .Lrdb_done
    la      t0, g_ui_ota_src
    beqz    t0, 1f
    li      t4, 'B'; sb t4, 0(t0)
    li      t4, 'L'; sb t4, 1(t0)
    li      t4, 'E'; sb t4, 2(t0)
    sb      zero, 3(t0)
1:  la      a0, .Lrep_ble_host
    addi    a1, t2, 1
    addi    a2, s1, -1
    la      a3, (.Lrep_bin_out + 3)
    li      a4, 256
    call    mc_ble_handle_att
    la      t0, .Lrep_ble_host
    lw      t1, BLE_OFF_RX_LEN(t0)
    beqz    t1, .Lrdb_send_v14
    sw      zero, BLE_OFF_RX_LEN(t0)
    addi    sp, sp, -16
    sw      a0, 12(sp)
    mv      a0, t0
    addi    a1, t0, BLE_OFF_RX_BUF
    mv      a2, t1
    la      a3, .Lrep_ble_ntf
    li      a4, 260
    call    mc_ble_build_notify
    lw      a0, 12(sp)
    addi    sp, sp, 16
    j       .Lrdb_send_v14

.Lrdb_chk_smp:
    /* 4. BLE SMP PDU ('S') when BLE OTA window active */
    li      t4, 'S'
    bne     t3, t4, .Lrdb_chk_br
    la      t4, .Lrep_ble_active
    lw      t4, 0(t4)
    beqz    t4, .Lrdb_done
    lw      a1, NODE_OFF_UPTIME_MS(s0)
    la      a0, .Lrep_ble_host
    addi    a2, t2, 1
    addi    a3, s1, -1
    la      a4, (.Lrep_bin_out + 3)
    li      a5, 256
    call    mc_ble_handle_smp
    j       .Lrdb_send_v14

.Lrdb_chk_br:
    /* 5. ESP-NOW Bridge frame ('B') */
    li      t4, 'B'
    bne     t3, t4, .Lrdb_done
    la      a0, .Lrep_bridge_state
    addi    a1, t2, 1
    addi    a2, s1, -1
    la      a3, .Lrep_pkt
    call    mc_bridge_unwrap
    beqz    a0, .Lrdb_done
    mv      a0, s0
    la      a1, .Lrep_pkt
    call    mc_mesh_route_rx
    j       .Lrdb_done

.Lrdb_send_v14:
    beqz    a0, .Lrdb_done
    la      t0, .Lrep_bin_out
    li      t1, COMP_FRAME_OUT
    sb      t1, 0(t0)
    sb      a0, 1(t0)
    srli    t1, a0, 8
    sb      t1, 2(t0)
    addi    a1, a0, 3
    mv      a0, t0
    call    hal_serial_write

.Lrdb_done:
    lw      ra, 28(sp)
    lw      s0, 24(sp)
    lw      s1, 20(sp)
    addi    sp, sp, 32
    ret

/* ----------------------------------------------------------------------------
 * void app_main() — Repeater main event loop (never returns)
 * ---------------------------------------------------------------------------- */
/* Register map (main loop): s0=&node, s1=&pkt, s2=raw_buf, s3=cli_in_len, s4=last_sec_ms. */
.section .text.app_main, "ax", @progbits
.balign 4
.globl app_main
.type app_main, @function
app_main:
    addi    sp, sp, -64
    sw      ra, 60(sp)
    sw      s0, 56(sp)
    sw      s1, 52(sp)
    sw      s2, 48(sp)
    sw      s3, 44(sp)
    sw      s4, 40(sp)
    sw      s5, 36(sp)

    la      s0, .Lrep_node              /* s0 = &node */
    la      s1, .Lrep_pkt               /* s1 = &pkt */
    la      s2, .Lrep_raw               /* s2 = raw_buf */
    li      s3, 0                       /* s3 = cli_in_len */
    call    hal_millis
    mv      s4, a0                      /* s4 = last_sec_ms */

    /* Initialize default name, admin password, RadioParams, and NodeState FIRST (before MCRS load) */
    addi    a0, s0, NODE_OFF_NAME
    la      a1, .Lrep_default_name
    li      a2, 32
    call    app_strcpy

    addi    a0, s0, NODE_OFF_ADMIN_PASS
    la      a1, .Lrep_admin_pass
    li      a2, 16
    call    app_strcpy

    li      t0, DEFAULT_FREQ_HZ
    sw      t0, (NODE_OFF_RADIO + RCFG_OFF_FREQ_HZ)(s0)
    li      t0, DEFAULT_BW_HZ
    sw      t0, (NODE_OFF_RADIO + RCFG_OFF_BW_HZ)(s0)
    li      t0, DEFAULT_SF
    sb      t0, (NODE_OFF_RADIO + RCFG_OFF_SF)(s0)
    li      t0, DEFAULT_CR
    sb      t0, (NODE_OFF_RADIO + RCFG_OFF_CR)(s0)
    li      t0, DEFAULT_TX_DBM
    sb      t0, (NODE_OFF_RADIO + RCFG_OFF_TX_POWER)(s0)
    li      t0, 0x01                    /* rx_boost=1, crystal (no TCXO), no FEM */
    sb      t0, (NODE_OFF_RADIO + RCFG_OFF_FLAGS)(s0)
    li      t0, 32
    sh      t0, (NODE_OFF_RADIO + RCFG_OFF_PREAMBLE)(s0)
    li      t0, 0x12
    sb      t0, (NODE_OFF_RADIO + RCFG_OFF_SW_HI)(s0)
    sb      zero, (NODE_OFF_RADIO + RCFG_OFF_SW_LO)(s0)

    li      t0, DEFAULT_EPOCH
    sw      t0, NODE_OFF_RTC_SEC(s0)
    li      t0, MC_ADV_TYPE_REPEATER
    sb      t0, NODE_OFF_ROLE(s0)
    li      t0, 64
    sb      t0, NODE_OFF_MAX_HOPS(s0)
    li      t0, 10
    sb      t0, NODE_OFF_TX_DELAY(s0)
    li      t0, BOARD_XIAO_C6
    sb      t0, NODE_OFF_BOARD_ID(s0)
    li      t0, (NODE_FLAG_REPEAT_EN | NODE_FLAG_ADVERT_PENDING)
    sh      t0, NODE_OFF_FLAGS(s0)

    /* Boot ESP32 otadata/trial rollback + MCRS flash load / LittleFS migration */
    mv      a0, s0
    call    .Lrep_phase2_pre_id
    bnez    a0, .Lrep_id_ready

    /* Generate Ed25519 identity from hardware TRNG */
    la      a0, .Lrep_seed
    li      a1, MC_SEED_SIZE
    call    hal_rng_fill
    la      a0, .Lrep_seed
    addi    a1, s0, NODE_OFF_PRV_KEY
    addi    a2, s0, NODE_OFF_PUB_KEY
    call    mc_ed25519_from_seed

.Lrep_id_ready:

    /* Sample initial internal die temperature & auto-detect I2C sensors (D4/D5) */
    call    hal_read_temp_dC
    li      t0, MC_TEMP_INVALID
    beq     a0, t0, 1f
    sh      a0, NODE_OFF_TEMP_DC(s0)
    li      t0, 1
    sb      t0, NODE_OFF_TEMP_VALID(s0)
1:
    mv      a0, s0
    call    hal_sensors_init
    /* Print startup banner */
    la      a0, .Lrep_banner
    li      a1, (.Lrep_banner_end - .Lrep_banner)
    call    hal_serial_write

    /* Bring up Semtech LR2021 radio */
    addi    a0, s0, NODE_OFF_RADIO
    call    lr2021_init

    /* Initialize BLE + TRNG PRNG, Room Server, Bridge, Logs & initial UI screen */
    mv      a0, s0
    call    .Lrep_phase2_post_init
    mv      a0, s0
    call    mc_wifi_rt_set_node
    call    hal_millis
    call    mc_powersave_init

    /* ---- Main Event Loop ---- */
.Lrep_loop:
    /* 1. Maintain uptime_ms, UI button poll & 1-second RTC/telemetry tick */
    call    hal_millis
    sw      a0, NODE_OFF_UPTIME_MS(s0)

    /* Poll active-low GPIO9 BOOT button for UI navigation */
    mv      a1, a0
    la      a0, .Lrep_ui_state
    call    app_poll_button
    beqz    a0, .Lrep_chk_sec
    lw      a0, NODE_OFF_UPTIME_MS(s0)
    li      a1, 3000
    call    mc_powersave_note_activity
    la      a0, .Lrep_ui_state
    mv      a1, s0
    la      a2, .Lrep_fb1024
    call    mc_ui_render

.Lrep_chk_sec:
    la      t2, g_rptr_screen_dirty
    lbu     t3, 0(t2)
    beqz    t3, 1f
    sb      zero, 0(t2)
    la      t2, g_rptr_screen_mode
    lbu     t3, 0(t2)
    la      t4, .Lrep_ui_state
    sb      t3, UI_SCREEN_MODE(t4)
    li      t5, 1
    beq     t3, t5, 2f
    sb      zero, UI_MANUAL_OFF(t4)
    li      t5, 60000
    lw      t6, NODE_OFF_UPTIME_MS(s0)
    add     t6, t6, t5
    bnez    t6, 3f; li t6, 1
3:  sw      t6, UI_LIT_UNTIL(t4)
    j       1f
2:  sb      t5, UI_MANUAL_OFF(t4)
    sw      zero, UI_LIT_UNTIL(t4)
1:  lw      a0, NODE_OFF_UPTIME_MS(s0)
    sub     t0, a0, s4
    li      t1, 1000
    bltu    t0, t1, .Lrep_rtc_ok
    addi    s4, s4, 1000
    lw      t0, NODE_OFF_RTC_SEC(s0)
    addi    t0, t0, 1
    sw      t0, NODE_OFF_RTC_SEC(s0)
    call    hal_read_batt_mv
    sh      a0, NODE_OFF_BATT_MV(s0)
    mv      a0, s0
    call    .Lrep_tick_1s
.Lrep_rtc_ok:
    /* 1a. Deferred auto-start Wi-Fi STA at t=2s from MCRS Prefs */
    la      t0, .Lrep_wifi_auto
    lw      t1, 0(t0)
    bnez    t1, .Lrep_wifi_poll_go
    lw      t1, NODE_OFF_UPTIME_MS(s0)
    li      t2, 2000
    bltu    t1, t2, .Lrep_wifi_poll_go
    li      t1, 1
    sw      t1, 0(t0)
    la      t0, g_rptr_wifi_en; lw t0, 0(t0); beqz t0, .Lrep_wifi_poll_go
    la      a0, g_rptr_wifi_ssid; lbu t0, 0(a0); beqz t0, .Lrep_wifi_poll_go
    li      a1, 0
1:  add     t0, a0, a1; lbu t0, 0(t0); beqz t0, 2f; addi a1, a1, 1; j 1b
2:  la      a2, g_rptr_wifi_pwd
    li      a3, 0
3:  add     t0, a2, a3; lbu t0, 0(t0); beqz t0, 4f; addi a3, a3, 1; j 3b
4:  call    mc_wifi_rt_start_sta
.Lrep_wifi_poll_go:
    /* 1b. Poll pure-ASM Wi-Fi / TCP-IP / OTA / ESP-NOW / MQTT runtime (drain burst) */
    li      s5, 8
.Lrep_wpoll:
    lw      a0, NODE_OFF_UPTIME_MS(s0)
    call    mc_wifi_rt_poll
    beqz    a0, .Lrep_wpoll_done
    addi    s5, s5, -1
    bnez    s5, .Lrep_wpoll
.Lrep_wpoll_done:
    /* 1c. Poll native pure-ASM ESP32-C6 BLE 5.3 controller & NUS dispatcher */
    mv      a0, s0
    lw      a1, NODE_OFF_UPTIME_MS(s0)
    call    .Lrep_poll_ble

    /* 2. Poll LR2021 radio RX */
    mv      a0, s2                      /* raw_buf */
    li      a1, MC_MAX_TRANS_UNIT
    addi    a2, sp, 0                   /* &snr */
    addi    a3, sp, 1                   /* &rssi */
    call    lr2021_poll_rx
    blez    a0, .Lrep_serial_poll
    mv      s5, a0                          /* preserve raw_len */
    lw      a0, NODE_OFF_UPTIME_MS(s0)
    li      a1, 1000
    call    mc_powersave_note_activity

    /* Parse received packet */
    mv      a1, s5                          /* raw_len */
    mv      a0, s2                          /* raw_buf */
    mv      a2, s1                          /* &pkt */
    call    mc_packet_parse
    beqz    a0, .Lrep_serial_poll

    lbu     t0, 0(sp)
    sb      t0, PKT_OFF_SNR(s1)
    lbu     t1, 1(sp)
    sb      t1, PKT_OFF_RSSI(s1)

    /* Queue every valid received LoRa packet for MQTT observer uplink (nw.ommesh.ru) */
    slli    a2, t1, 8
    or      a2, a2, t0                      /* rx_meta = (0<<16) | (rssi_abs<<8) | snr_x4 */
    mv      a0, s2
    mv      a1, s5
    call    mc_wifi_rt_mqtt_push

    lbu     t0, PKT_OFF_PATH_LEN(s1)
    la      t1, .Lrep_orig_plen
    sb      t0, 0(t1)

    /* Deduplicate & route received packet first */
    mv      a0, s0
    mv      a1, s1
    call    mc_mesh_route_rx
    beqz    a0, .Lrep_serial_poll
    mv      s5, a0                      /* save route action */

    lbu     t0, PKT_OFF_PATH_LEN(s1)
    la      t1, .Lrep_fwd_plen
    sb      t0, 0(t1)
    la      t1, .Lrep_orig_plen
    lbu     t0, 0(t1)
    sb      t0, PKT_OFF_PATH_LEN(s1)

    /* Phase 2 RX checks: noise floor, region filter, timesync, room, OTA */
    mv      a0, s0
    mv      a1, s1
    call    .Lrep_rx_phase2
    beqz    a0, .Lrep_serial_poll

    /* Over-the-Air Admin Login, CLI, Status/Telemetry/MCRS REQ & Node Discover */
    mv      a0, s0
    mv      a1, s1
    la      a2, .Lrep_reply_pkt
    la      a3, .Lrep_ack_pkt
    call    mc_repeater_rx_admin_pkt
    beqz    a0, .Lrep_restore_fwd

    /* Transmit admin ACK if generated */
    la      t0, .Lrep_ack_pkt
    lhu     t1, PKT_OFF_PAYLOAD_LEN(t0)
    beqz    t1, .Lrep_chk_adm_reply
    mv      a0, t0
    mv      a1, s2
    call    mc_packet_encode
    blez    a0, .Lrep_chk_adm_reply
    mv      a1, a0
    mv      a0, s2
    call    lr2021_tx
    call    lr2021_set_rx

.Lrep_chk_adm_reply:
    la      t0, .Lrep_reply_pkt
    lhu     t1, PKT_OFF_PAYLOAD_LEN(t0)
    beqz    t1, .Lrep_serial_poll
    mv      a0, t0
    mv      a1, s2
    call    mc_packet_encode
    blez    a0, .Lrep_serial_poll
    mv      a1, a0
    mv      a0, s2
    call    lr2021_tx
    bnez    a0, 1f
    lw      t0, NODE_OFF_TX_COUNT(s0)
    addi    t0, t0, 1
    sw      t0, NODE_OFF_TX_COUNT(s0)
1:  call    lr2021_set_rx
    j       .Lrep_serial_poll

.Lrep_restore_fwd:
    la      t1, .Lrep_fwd_plen
    lbu     t0, 0(t1)
    sb      t0, PKT_OFF_PATH_LEN(s1)
    li      t0, ROUTE_FORWARD_FLOOD
    bltu    s5, t0, .Lrep_serial_poll

    /* Adapt coding rate margin dynamically from RX SNR */
    addi    a0, s0, NODE_OFF_RADIO
    lb      a1, PKT_OFF_SNR(s1)
    call    mc_radio_dynamic_cr

    /* Optional ESP-NOW bridge wrap */
    la      t0, .Lrep_bridge_en
    lw      t0, 0(t0)
    beqz    t0, .Lrep_chk_duty
    la      a0, .Lrep_bridge_state
    mv      a1, s1
    la      a2, .Lrep_bin_out
    li      a3, 250
    call    mc_bridge_wrap

.Lrep_chk_duty:
    /* Enforce airtime duty-cycle token bucket (#23/#28) before forwarding */
    li      a3, 1
    la      t0, g_rptr_af_set
    beqz    t0, .Lrep_af_ok
    lw      t1, 0(t0)
    beqz    t1, .Lrep_af_ok
    la      t0, g_rptr_af
    beqz    t0, .Lrep_af_ok
    lw      a3, 0(t0)
.Lrep_af_ok:
    la      a0, .Lrep_duty_state
    lw      a1, NODE_OFF_UPTIME_MS(s0)
    li      a2, 80                      /* nominal packet airtime_ms */
    call    mc_dutycycle_allow
    bnez    a0, .Lrep_serial_poll

    /* Re-encode and transmit forwarded packet */
    mv      a0, s1
    mv      a1, s2
    call    mc_packet_encode
    blez    a0, .Lrep_serial_poll
    mv      s5, a0                      /* enc_len */

    /* Perform CAD check before transmit */
    call    lr2021_cad
    bnez    a0, .Lrep_serial_poll       /* channel busy */

    li      a0, 1
    call    hal_led_set
    mv      a0, s2
    mv      a1, s5
    call    lr2021_tx
    bnez    a0, .Lrep_fwd_done
    lw      t0, NODE_OFF_TX_COUNT(s0)
    addi    t0, t0, 1
    sw      t0, NODE_OFF_TX_COUNT(s0)
.Lrep_fwd_done:
    li      a0, 0
    call    hal_led_set
    call    lr2021_set_rx

    /* 3. Poll USB Serial/JTAG CLI + binary OTA/MCRS/BLE/Bridge framing */
.Lrep_serial_poll:
    call    hal_serial_read_byte
    bltz    a0, .Lrep_flags_check
    mv      s5, a0
    lw      a0, NODE_OFF_UPTIME_MS(s0)
    li      a1, 3000
    call    mc_powersave_note_activity
    mv      a0, s5

    la      t0, .Lrep_bin_len
    lw      t1, 0(t0)
    bnez    t1, .Lrep_bin_rx
    bnez    s3, .Lrep_cli_char

    li      t2, COMP_FRAME_IN
    bne     a0, t2, .Lrep_cli_char
    la      t3, .Lrep_bin_in
    sb      a0, 0(t3)
    li      t1, 1
    sw      t1, 0(t0)
    la      t3, .Lrep_bin_exp
    li      t1, 3
    sw      t1, 0(t3)
    j       .Lrep_serial_poll

.Lrep_bin_rx:
    li      t2, (COMP_MAX_FRAME_SIZE + 3)
    bgeu    t1, t2, .Lrep_bin_reset
    la      t3, .Lrep_bin_in
    add     t4, t3, t1
    sb      a0, 0(t4)
    addi    t1, t1, 1
    sw      t1, 0(t0)
    li      t2, 3
    bne     t1, t2, .Lrep_bin_chk
    lbu     t4, 1(t3)
    lbu     t5, 2(t3)
    slli    t5, t5, 8
    or      t4, t4, t5
    beqz    t4, .Lrep_bin_reset
    li      t2, COMP_MAX_FRAME_SIZE
    bgtu    t4, t2, .Lrep_bin_reset
    addi    t4, t4, 3
    la      t5, .Lrep_bin_exp
    sw      t4, 0(t5)
    j       .Lrep_serial_poll
.Lrep_bin_chk:
    la      t5, .Lrep_bin_exp
    lw      t4, 0(t5)
    bltu    t1, t4, .Lrep_serial_poll
    sw      zero, 0(t0)
    sw      zero, 0(t5)
    mv      a0, s0
    call    .Lrep_dispatch_bin
    j       .Lrep_flags_check
.Lrep_bin_reset:
    sw      zero, 0(t0)
    la      t5, .Lrep_bin_exp
    sw      zero, 0(t5)
    j       .Lrep_flags_check

.Lrep_cli_char:
    li      t0, '\r'
    beq     a0, t0, .Lrep_cli_exec
    li      t0, '\n'
    beq     a0, t0, .Lrep_cli_exec

    /* Append byte if room in 128-byte CLI line buffer */
    li      t0, 127
    bgeu    s3, t0, .Lrep_serial_poll
    la      t1, .Lrep_cli_in
    add     t1, t1, s3
    sb      a0, 0(t1)
    addi    s3, s3, 1
    j       .Lrep_serial_poll

.Lrep_cli_exec:
    beqz    s3, .Lrep_flags_check

    /* 3a. GPS NMEA sentence ($G...) */
    la      a0, .Lrep_cli_in
    mv      a1, s3
    la      a2, .Lrep_cmd_nmea_pfx
    li      a3, 2
    call    .Lrep_has_pfx
    beqz    a0, .Lrep_cli_chk_room
    la      a0, .Lrep_gps_state
    la      a1, .Lrep_cli_in
    mv      a2, s3
    lw      a3, NODE_OFF_UPTIME_MS(s0)
    call    mc_gps_parse_nmea
    beqz    a0, .Lrep_cli_clr
    la      t0, .Lrep_gps_state
    lbu     t1, GPS_UTC_VALID(t0)
    beqz    t1, .Lrep_cli_clr
    lw      t1, GPS_UTC_EPOCH(t0)
    sw      t1, NODE_OFF_RTC_SEC(s0)
    j       .Lrep_cli_clr

.Lrep_cli_chk_room:
    /* 3b. Room Server CLI ("room." or "room room....") */
    la      a0, .Lrep_cli_in
    mv      a1, s3
    la      a2, .Lrep_cmd_room_dot
    li      a3, 5
    call    .Lrep_has_pfx
    bnez    a0, .Lrep_cli_do_room
    la      a0, .Lrep_cli_in
    mv      a1, s3
    la      a2, .Lrep_cmd_room_sp
    li      a3, 5
    call    .Lrep_has_pfx
    beqz    a0, .Lrep_cli_chk_ble
    la      a1, (.Lrep_cli_in + 5)
    addi    a2, s3, -5
    j       .Lrep_cli_run_room
.Lrep_cli_do_room:
    la      a1, .Lrep_cli_in
    mv      a2, s3
.Lrep_cli_run_room:
    la      a0, .Lrep_room_state
    la      a3, .Lrep_cli_out
    li      a4, 256
    call    mc_room_cli
    j       .Lrep_cli_print

.Lrep_cli_chk_ble:
    /* 3c0. "ble diag" -> print live ESP32-C6 BLE 5.3 HW MAC diagnostic words */
    la      a0, .Lrep_cli_in
    mv      a1, s3
    la      a2, .Lrep_cmd_ble_diag
    li      a3, 8
    call    .Lrep_has_pfx
    beqz    a0, .Lrep_cli_chk_ble_open
    la      a0, .Lrep_bin_out
    call    hal_ble_diag
    la      t6, .Lrep_cli_out
    li      t0, 'B'; sb t0, 0(t6)
    li      t0, 'L'; sb t0, 1(t6)
    li      t0, 'E'; sb t0, 2(t6)
    li      t0, ' '; sb t0, 3(t6)
    addi    a0, t6, 4
    la      t5, .Lrep_bin_out
    lw      a1, 0(t5);  call .Lrep_put_hex8
    li      t0, ' '; sb t0, 0(a0); addi a0, a0, 1
    lw      a1, 4(t5);  call .Lrep_put_hex8
    li      t0, ' '; sb t0, 0(a0); addi a0, a0, 1
    lw      a1, 8(t5);  call .Lrep_put_hex8
    li      t0, ' '; sb t0, 0(a0); addi a0, a0, 1
    lw      a1, 12(t5); call .Lrep_put_hex8
    la      t6, .Lrep_cli_out
    sub     a1, a0, t6
    mv      a0, t6
    call    hal_serial_write
    la      a0, .Lrep_crlf
    li      a1, 2
    call    hal_serial_write
    j       .Lrep_cli_clr

.Lrep_cli_chk_ble_open:
    /* 3c1. "fw ble open" -> start native BLE OTA window with pin=0 */
    la      a0, .Lrep_cli_in
    mv      a1, s3
    la      a2, .Lrep_cmd_fw_ble_open
    li      a3, 11
    call    .Lrep_has_pfx
    beqz    a0, .Lrep_cli_chk_ble_stop
    li      a1, 0                           /* pin = 0 (open NUS) */
    j       .Lrep_do_fw_ble

.Lrep_cli_chk_ble_stop:
    /* 3c2. "fw ble stop" -> stop native BLE controller */
    la      a0, .Lrep_cli_in
    mv      a1, s3
    la      a2, .Lrep_cmd_fw_ble_stop
    li      a3, 11
    call    .Lrep_has_pfx
    beqz    a0, .Lrep_cli_chk_ble6
    call    hal_ble_stop
    la      t0, .Lrep_ble_active
    sw      zero, 0(t0)
    la      t0, .Lrep_ble_until
    sw      zero, 0(t0)
    la      a0, .Lrep_ble_stop_msg
    li      a1, (.Lrep_ble_stop_end - .Lrep_ble_stop_msg)
    call    hal_serial_write
    j       .Lrep_cli_clr

.Lrep_cli_chk_ble6:
    /* 3c3. "fw ble" -> activate native BLE OTA window (pin=123456, 300s timeout) */
    la      a0, .Lrep_cli_in
    mv      a1, s3
    la      a2, .Lrep_cmd_fw_ble
    li      a3, 6
    call    .Lrep_has_pfx
    beqz    a0, .Lrep_cli_chk_pull
    li      a1, 123456
.Lrep_do_fw_ble:
    addi    a0, s0, NODE_OFF_NAME
    li      a2, 0
    li      a3, 0
    li      a4, 1                           /* is_ota = 1 -> "MeshCore-OTA-<name>" */
    call    hal_ble_start
    la      t0, .Lrep_ble_active
    li      t1, 1
    sw      t1, 0(t0)
    lw      t1, NODE_OFF_UPTIME_MS(s0)
    li      t2, 300000
    add     t1, t1, t2
    la      t0, .Lrep_ble_until
    sw      t1, 0(t0)
    la      a0, .Lrep_ble_msg
    li      a1, (.Lrep_ble_msg_end - .Lrep_ble_msg)
    call    hal_serial_write
    j       .Lrep_cli_clr

.Lrep_cli_chk_pull:
    /* 3d. "fw pull" -> compute OTA backoff & build/reverse in-place plan */
    la      a0, .Lrep_cli_in
    mv      a1, s3
    la      a2, .Lrep_cmd_fw_pull
    li      a3, 7
    call    .Lrep_has_pfx
    beqz    a0, .Lrep_cli_chk_uplink
    call    .Lrep_ota_plan_and_backoff
    la      a0, .Lrep_pull_msg
    li      a1, (.Lrep_pull_msg_end - .Lrep_pull_msg)
    call    hal_serial_write
    j       .Lrep_cli_clr

.Lrep_cli_chk_uplink:
    /* 3e. "uplink" -> build MQTT+JWT+WS telemetry frame */
    la      a0, .Lrep_cli_in
    mv      a1, s3
    la      a2, .Lrep_cmd_uplink
    li      a3, 6
    call    .Lrep_has_pfx
    beqz    a0, .Lrep_cli_core
    la      t0, .Lrep_uplink_en
    li      t1, 1
    sw      t1, 0(t0)
    mv      a0, s0
    call    .Lrep_uplink_emit
    la      a0, .Lrep_up_msg
    li      a1, (.Lrep_up_msg_end - .Lrep_up_msg)
    call    hal_serial_write
    j       .Lrep_cli_clr

.Lrep_cli_core:
    /* 3f. Pure-ASM Wi-Fi CLI ("start ota", "wifi sta/espnow/status/stop") */
    la      a0, .Lrep_cli_in
    mv      a1, s3
    lw      a2, NODE_OFF_UPTIME_MS(s0)
    la      a3, .Lrep_cli_out
    li      a4, 256
    call    mc_wifi_rt_cli
    bnez    a0, .Lrep_cli_print

    mv      a0, s0
    la      a1, .Lrep_cli_in
    mv      a2, s3
    la      a3, .Lrep_cli_out
    li      a4, 256
    call    mc_repeater_cli
.Lrep_cli_print:
    li      s3, 0
    beqz    a0, .Lrep_flags_check
    mv      a1, a0
    la      a0, .Lrep_cli_out
    call    hal_serial_write
    la      a0, .Lrep_crlf
    li      a1, 2
    call    hal_serial_write
    j       .Lrep_flags_check

.Lrep_cli_clr:
    li      s3, 0

.Lrep_flags_check:
    /* Transmit pending TimeSync ANON_REQ (from CLI "time sync" or auto mode) */
    la      t0, g_rptr_ts_tx_ready
    beqz    t0, .Lrep_ts_poll
    lw      t1, 0(t0)
    beqz    t1, .Lrep_ts_poll
    sw      zero, 0(t0)
    j       .Lrep_ts_tx
.Lrep_ts_poll:
    .weak mc_timeserve_poll
    la      a1, g_rptr_ts_tx_pkt
    beqz    a1, .Lrep_chk_flags_word
    mv      a0, s0
    call    mc_timesync_poll
    bnez    a0, .Lrep_ts_tx
    la      t0, mc_timeserve_poll
    beqz    t0, .Lrep_chk_flags_word
    mv      a0, s0
    la      a1, g_rptr_ts_tx_pkt
    jalr    ra, t0, 0
    beqz    a0, .Lrep_chk_flags_word
.Lrep_ts_tx:
    la      a0, g_rptr_ts_tx_pkt
    mv      a1, s2
    call    mc_packet_encode
    blez    a0, .Lrep_chk_flags_word
    mv      a1, a0
    mv      a0, s2
    call    lr2021_tx
    bnez    a0, 1f
    lw      t0, NODE_OFF_TX_COUNT(s0)
    addi    t0, t0, 1
    sw      t0, NODE_OFF_TX_COUNT(s0)
1:  call    lr2021_set_rx

.Lrep_chk_flags_word:
    lhu     s5, NODE_OFF_FLAGS(s0)

    /* Radio config updated? */
    andi    t0, s5, NODE_FLAG_RADIO_DIRTY
    beqz    t0, .Lrep_chk_adv
    li      t1, ~NODE_FLAG_RADIO_DIRTY
    and     s5, s5, t1
    sh      s5, NODE_OFF_FLAGS(s0)
    addi    a0, s0, NODE_OFF_RADIO
    call    lr2021_init

.Lrep_chk_adv:
    andi    t0, s5, NODE_FLAG_ADVERT_PENDING
    beqz    t0, .Lrep_chk_reb
    li      t1, ~(NODE_FLAG_ADVERT_PENDING | NODE_FLAG_ADVERT_FLOOD)
    and     t1, s5, t1
    sh      t1, NODE_OFF_FLAGS(s0)

    mv      a0, s0
    mv      a1, s1
    call    mc_advert_build_packet
    beqz    a0, .Lrep_chk_reb

    /* If non-flood requested, switch route to DIRECT zero-hop */
    li      t1, NODE_FLAG_ADVERT_FLOOD
    and     t0, s5, t1
    bnez    t0, .Lrep_adv_send
    lbu     t0, PKT_OFF_HEADER(s1)
    andi    t0, t0, ~MC_PH_ROUTE_MASK
    ori     t0, t0, MC_ROUTE_DIRECT
    sb      t0, PKT_OFF_HEADER(s1)

.Lrep_adv_send:
    mv      a0, s1
    mv      a1, s2
    call    mc_packet_encode
    blez    a0, .Lrep_chk_reb
    mv      t6, a0
    li      a0, 1
    call    hal_led_set
    mv      a0, s2
    mv      a1, t6
    call    lr2021_tx
    bnez    a0, .Lrep_adv_done
    lw      t0, NODE_OFF_TX_COUNT(s0)
    addi    t0, t0, 1
    sw      t0, NODE_OFF_TX_COUNT(s0)
.Lrep_adv_done:
    li      a0, 0
    call    hal_led_set
    call    lr2021_set_rx

.Lrep_chk_reb:
    la      t0, g_esp_ota_reboot_req
    lw      t1, 0(t0)
    beqz    t1, .Lrep_chk_reb_flg
    sw      zero, 0(t0)
    la      t0, g_esp_sim_flash_ptr
    lw      t1, 0(t0)
    bnez    t1, .Lrep_loop
    li      a0, 100
    call    hal_delay_ms
    call    hal_reboot
    j       .Lrep_loop
.Lrep_chk_reb_flg:
    lhu     s5, NODE_OFF_FLAGS(s0)
    andi    t0, s5, NODE_FLAG_REBOOT_PENDING
    beqz    t0, .Lrep_ps_persist
    li      a0, 100
    call    hal_delay_ms
    call    hal_reboot
    j       .Lrep_loop

.Lrep_ps_persist:
    /* Persist powersaving toggle or path.hash.mode into Blob::Prefs if dirty */
    la      t0, g_ps_state
    beqz    t0, .Lrep_idle_sleep
    lbu     t1, PS_OFF_PREFS_DIRTY(t0)
    la      t2, g_rptr_hash_dirty
    lbu     t3, 0(t2)
    or      t1, t1, t3
    beqz    t1, .Lrep_idle_sleep
    sb      zero, PS_OFF_PREFS_DIRTY(t0)
    sb      zero, 0(t2)
    la      t1, g_esp_sim_flash_ptr
    lw      t1, 0(t1)
    bnez    t1, .Lrep_idle_sleep
    la      t1, g_esp_mc_base
    lw      a2, 0(t1)
    beqz    a2, .Lrep_idle_sleep
    mv      a0, s0
    la      a1, g_esp_flash_ops
    la      a3, g_app_ota_slot
    call    mc_repeater_save_powersaving

.Lrep_idle_sleep:
    /* Skip sleep if mid-line CLI or binary serial frame is being received */
    bnez    s3, .Lrep_loop
    la      t0, .Lrep_bin_len
    lw      t0, 0(t0)
    bnez    t0, .Lrep_loop

    lhu     t0, NODE_OFF_FLAGS(s0)
    andi    t0, t0, NODE_FLAG_POWERSAVING
    beqz    t0, .Lrep_sleep_base

    /* Powersaving ON: respect activity/boot grace deadline */
    call    hal_millis
    la      t0, g_ps_state
    lw      t1, PS_OFF_AWAKE_UNTIL_MS(t0)
    sub     t2, a0, t1
    bltz    t2, .Lrep_sleep_grace

    /* Keep SPLL 160 MHz when Wi-Fi is active */
    la      t0, g_c6_wifi_up
    beqz    t0, 1f
    lw      t0, 0(t0)
    bnez    t0, .Lrep_sleep_wifi
1:  /* Keep SPLL 160 MHz when BLE is active (IRQ 1 wakes WFI instantly) */
    la      t0, g_c6_ble_up
    beqz    t0, 2f
    lw      t0, 0(t0)
    bnez    t0, .Lrep_sleep_ble
2:  /* Radio-only idle: scale to XTAL 20 MHz + WFI up to 250ms(USB)/1000ms(batt) */
    call    hal_usb_host_active
    li      s5, 1000
    beqz    a0, 3f
    li      s5, 250
3:  call    hal_cpu_set_xtal20
    mv      a0, s5
    call    hal_idle_sleep_ms
    mv      s5, a0
    call    hal_cpu_set_pll160
    beqz    s5, .Lrep_loop
    call    hal_millis
    mv      a1, a0
    mv      a0, s5
    call    mc_powersave_record
    j       .Lrep_loop

.Lrep_sleep_ble:
    call    hal_ble_is_connected
    li      s5, 100
    beqz    a0, 1f
    li      s5, 15
1:  mv      a0, s5
    call    hal_idle_sleep_ms
    beqz    a0, .Lrep_loop
    mv      s5, a0
    call    hal_millis
    mv      a1, a0
    mv      a0, s5
    call    mc_powersave_record
    j       .Lrep_loop

.Lrep_sleep_wifi:
    li      a0, 5
    call    hal_idle_sleep_ms
    j       .Lrep_loop

.Lrep_sleep_grace:
    li      a0, 2
    call    hal_idle_sleep_ms
    j       .Lrep_loop

.Lrep_sleep_base:
    /* Powersaving OFF: baseline WFI sleep (eliminates 100% CPU busy-spin) */
    call    hal_ble_is_connected
    li      t0, 10
    beqz    a0, 1f
    li      t0, 2
1:  mv      a0, t0
    call    hal_idle_sleep_ms
    j       .Lrep_loop
.size app_main, .-app_main
