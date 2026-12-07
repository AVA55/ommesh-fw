/* ============================================================================
 * MeshCore Pure ARM Thumb-2 — Bare-Metal nRF52840 Repeater Application
 * Full Phase 2 integration:
 *   - OTA engine (0xF0..0xF6), signed release verification, zlib, in-place
 *     upgrade/rollback planning, 3-boot trial rollback FSM, pull backoff
 *   - BLE ATT/GATT (NUS) + LESC SMP with hardware-TRNG PRNG seeding + bond table
 *   - MCRS v3 (0x70), Room Server CLI & posts, Regions, TimeSync, Bridge,
 *     MQTT + Ed25519 JWT uplink, Password throttle, Shared duty-cycle, Dynamic CR
 *   - Power-fail-safe NOR log & pair storage, LittleFS v1 _main.id migrator,
 *     Crash log (E01..E08), Noise floor, CayenneLPP, I2C Sensors, Coherent GPS,
 *     Role-split 128x64 UI, nRF52840 Errata 87 WFE sleep fix
 * ============================================================================ */
    .syntax unified
    .cpu cortex-m4
    .fpu fpv4-sp-d16
    .thumb
    .include "meshcore_consts.inc"

    .equ BCFG_BOARD_ID,         0
    .equ BCFG_RADIO_FLAGS,      1
    .equ BCFG_TX_POWER,         2
    .equ BCFG_DISP_TYPE,        3
    .equ BCFG_BTN_PIN,          20
    .equ BCFG_FLASH_ADDR,       48
    .equ BCFG_FLASH_SIZE,       52

    .equ ADVERT_INTERVAL_MS,    300000  /* 5 minutes */
    .equ SD_APP_VECTORS,        0x00026000
    .equ LFS_UPSTREAM_ADDR,     0x000ED000
    .equ LFS_UPSTREAM_SIZE,     0x00007000
    .equ FLASH_LOG_BYTES,       16384
    .equ BLE_OFF_PRNG_STATE,    76
    .equ UI_OFF_MODE,           0
    .equ UI_OFF_WAKING,         2
    .equ UI_OFF_LIT_UNTIL,      8
    .equ UI_OFF_MANUAL_OFF,     16
    .equ BTN_OFF_IS_DOWN,       8
    .equ UI_SCREEN_TIMEOUT_MS,  60000

    .bss
    .align 3
    .global g_node_state
g_node_state:   .space NODE_STRUCT_SIZE
g_pkt:          .space PKT_STRUCT_SIZE
g_pkt2:         .space PKT_STRUCT_SIZE
g_radio_buf:    .space 264
g_cli_line:     .space 128
g_cli_resp:     .space 264
g_frm_in:       .space 200
g_frm_out:      .space 264
g_frm_state:    .word 0             /* 0=wait '<'/text, 1=len_lo, 2=len_hi, 3=body */
g_frm_need:     .word 0
g_frm_pos:      .word 0
g_cli_len:      .word 0
g_last_sec_ms:  .word 0
g_last_adv_ms:  .word 0
g_ble_ota_until: .word 0
g_pull_retry:   .word 0

/* Phase 2 subsystem states */
g_ble_host:     .space 768
g_room_state:   .space 3024
g_ui_fb:        .space 1024
g_rtbl:         .space 136
g_log_st:       .space 32
g_gps_st:       .space 48
g_duty_st:      .space 16
g_nf_st:        .space 16
g_ui_btn:       .space 16
g_ui_st:        .space 24
g_sensor_raw:   .space 48
g_telem_buf:    .space 384
    .balign 4
g_rptr_trial:   .word 0
g_rptr_reply_link: .word 0

    .text

/* Send encoded Packet *pkt (r0) subject to shared duty-cycle & dynamic CR */
    .type _app_tx_packet, %function
    .thumb_func
_app_tx_packet:
    push    {r4-r6, lr}
    ldr     r4, =g_radio_buf
    mov     r1, r4
    bl      mc_packet_encode
    cmp     r0, #0
    ble     .Ltxp_done
    mov     r5, r0                  /* encoded len */

    /* Dynamic coding rate adaptation from last RX SNR */
    ldr     r6, =g_node_state
    add     r0, r6, #NODE_OFF_RADIO
    ldrb    r1, [r6, #(NODE_OFF_NEIGHBORS + 36)]
    bl      mc_radio_dynamic_cr

    /* Shared Repeater + Room Server duty-cycle enforcement (#23/#28) */
    add     r0, r6, #NODE_OFF_RADIO
    mov     r1, r5
    bl      mc_radio_airtime_ms
    mov     r6, r0                  /* airtime_ms */
    bl      hal_millis
    mov     r1, r0                  /* now_ms */
    ldr     r0, =g_duty_st
    mov     r2, r6
    ldr     r3, =g_rptr_af
    ldr     r3, [r3]
    bl      mc_dutycycle_allow
    cmp     r0, #0
    bne     .Ltxp_done              /* airtime budget exhausted -> defer TX */

    movs    r0, #1
    bl      hal_led_set

    /* Brief CAD check (up to 3 attempts) */
    movs    r4, #3
.Ltxp_cad:
    bl      sx1262_cad
    cmp     r0, #0
    beq     .Ltxp_send
    movs    r0, #20
    bl      hal_delay_ms
    subs    r4, r4, #1
    bne     .Ltxp_cad

.Ltxp_send:
    ldr     r0, =g_radio_buf
    mov     r1, r5
    bl      sx1262_tx
    cmp     r0, #0
    bne     .Ltxp_rx
    ldr     r1, =g_node_state
    ldr     r2, [r1, #NODE_OFF_TX_COUNT]
    adds    r2, r2, #1
    str     r2, [r1, #NODE_OFF_TX_COUNT]

.Ltxp_rx:
    bl      sx1262_set_rx
    movs    r0, #0
    bl      hal_led_set
.Ltxp_done:
    pop     {r4-r6, pc}


/* Build CayenneLPP + sensor telemetry & MQTT/JWT uplink payload (non-blocking) */
    .type _rptr_telemetry_step, %function
    .thumb_func
_rptr_telemetry_step:
    push    {r4-r6, lr}
    sub     sp, sp, #24             /* sp+0..7: stack args, sp+8..23: reading scratch */
    ldr     r4, =g_node_state

    /* Refresh battery mV and push CayenneLPP voltage + internal die temp */
    bl      hal_read_batt_mv
    strh    r0, [r4, #NODE_OFF_BATT_MV]
    str     r0, [sp, #0]
    ldr     r0, =g_telem_buf
    movs    r1, #128
    movs    r2, #0
    movs    r3, #1                  /* CHANNEL_SELF */
    bl      mc_lpp_add_volt
    mov     r5, r0                  /* lpp_len */

    bl      hal_read_temp_dC
    ldr     r1, =MC_TEMP_INVALID
    cmp     r0, r1
    beq     .Lrt_no_temp
    strh    r0, [r4, #NODE_OFF_TEMP_DC]
    movs    r1, #1
    strb    r1, [r4, #NODE_OFF_TEMP_VALID]
    str     r0, [sp, #0]
    ldr     r0, =g_telem_buf
    movs    r1, #128
    mov     r2, r5
    movs    r3, #1                  /* CHANNEL_SELF */
    bl      mc_lpp_add_temp
    cmp     r0, #0
    it      ne
    movne   r5, r0
.Lrt_no_temp:

    /* Poll live I2C sensors into CayenneLPP channels 2+ (BMP280, INA219, etc.) */
    ldr     r0, =g_telem_buf
    movs    r1, #128
    mov     r2, r5
    bl      hal_sensors_poll_lpp
    mov     r5, r0

    /* If fresh coherent GPS UTC available, keep NodeState lat/lon/rtc_sec synced */
    bl      hal_millis
    mov     r1, r0
    ldr     r0, =g_gps_st
    bl      mc_gps_get_fresh_utc
    cmp     r0, #0
    beq     2f
    str     r0, [r4, #NODE_OFF_RTC_SEC]
    ldr     r1, =g_gps_st
    ldr     r2, [r1, #0]; str r2, [r4, #NODE_OFF_LAT]
    ldr     r2, [r1, #4]; str r2, [r4, #NODE_OFF_LON]
2:
    /* Build Ed25519 MQTT JWT + MQTT PUBLISH frame in g_telem_buf + 128 */
    ldr     r0, =g_telem_buf + 128
    str     r0, [sp, #0]
    movs    r0, #255
    str     r0, [sp, #4]
    add     r0, r4, #NODE_OFF_PRV_KEY
    add     r1, r4, #NODE_OFF_PUB_KEY
    ldr     r2, =.Ls_mqtt_aud
    ldr     r3, [r4, #NODE_OFF_RTC_SEC]
    bl      mc_jwt_build_ed25519

    ldr     r0, =g_telem_buf + 128
    str     r0, [sp, #0]
    movs    r0, #255
    str     r0, [sp, #4]
    ldr     r0, =.Ls_mqtt_topic
    ldr     r1, =g_telem_buf
    mov     r2, r5
    movs    r3, #0
    bl      mc_mqtt_encode_publish

    add     sp, sp, #24
    pop     {r4-r6, pc}

/* Sync g_rptr_screen_mode -> g_ui_st, render Repeater UI, and blit OR power off display */
    .type _rptr_refresh_ui, %function
    .thumb_func
_rptr_refresh_ui:
    push    {r4-r5, lr}
    mov     r4, r0                  /* now_ms */
    ldr     r5, =g_ui_st

    ldr     r0, =g_rptr_screen_dirty
    ldrb    r1, [r0]
    cmp     r1, #0
    beq     .Lrru_render
    movs    r1, #0
    strb    r1, [r0]

    ldr     r0, =g_rptr_screen_mode
    ldrb    r1, [r0]
    ldr     r2, =board_config
    ldrb    r2, [r2, #BCFG_DISP_TYPE]
    cmp     r1, #2
    beq     .Lrru_set_off
    cmp     r1, #1
    beq     .Lrru_set_man
    cmp     r2, #4
    bhs     .Lrru_set_epd_auto
    movs    r1, #0
    strb    r1, [r5, #UI_OFF_MODE]
    strb    r1, [r5, #UI_OFF_MANUAL_OFF]
    strb    r1, [r5, #UI_OFF_WAKING]
    ldr     r1, =UI_SCREEN_TIMEOUT_MS
    adds    r1, r4, r1
    str     r1, [r5, #UI_OFF_LIT_UNTIL]
    b       .Lrru_render
.Lrru_set_epd_auto:
    movs    r1, #1
    strb    r1, [r5, #UI_OFF_MODE]
    movs    r1, #0
    strb    r1, [r5, #UI_OFF_MANUAL_OFF]
    str     r1, [r5, #UI_OFF_LIT_UNTIL]
    b       .Lrru_render
.Lrru_set_man:
    movs    r1, #1
    strb    r1, [r5, #UI_OFF_MODE]
    strb    r1, [r5, #UI_OFF_MANUAL_OFF]
    movs    r1, #0
    str     r1, [r5, #UI_OFF_LIT_UNTIL]
    strb    r1, [r5, #UI_OFF_WAKING]
    b       .Lrru_render
.Lrru_set_off:
    movs    r1, #2
    strb    r1, [r5, #UI_OFF_MODE]
    movs    r1, #0
    str     r1, [r5, #UI_OFF_LIT_UNTIL]

.Lrru_render:
    mov     r0, r5
    ldr     r1, =g_node_state
    mov     r2, r4
    ldr     r3, =g_ui_fb
    bl      mc_ui_render
    cmp     r0, #0
    beq     .Lrru_off
    ldr     r0, =g_ui_fb
    bl      hal_display_blit_1bit
    pop     {r4-r5, pc}
.Lrru_off:
    bl      hal_display_off
    pop     {r4-r5, pc}


/* Dispatch binary frame g_frm_in[0 .. need+3) and reply as '>' LE16 frame */
    .type _rptr_dispatch_frame, %function
    .thumb_func
_rptr_dispatch_frame:
    push    {r4-r7, lr}
    sub     sp, sp, #16
    ldr     r4, =g_frm_in
    ldr     r5, =g_frm_out
    ldr     r0, =g_frm_need
    ldr     r6, [r0]                /* plen */
    ldrb    r7, [r4, #3]            /* cmd = body[0] */

    /* 0xF0..0xF6 -> OTA request handler (reply prefixed with req_type!) */
    cmp     r7, #REQ_TYPE_OTA_BEGIN
    blo     .Ldf_chk_devq
    cmp     r7, #REQ_TYPE_OTA_MANIFEST
    bhi     .Ldf_chk_devq
    ldr     r0, =g_ui_ota_src
    cmp     r0, #0
    beq     10f
    ldr     r1, =g_rptr_reply_link; ldr r1, [r1]
    cmp     r1, #0
    beq     11f
    movs    r1, #'B'; strb r1, [r0, #0]
    movs    r1, #'L'; strb r1, [r0, #1]
    movs    r1, #'E'; strb r1, [r0, #2]
    movs    r1, #0;   strb r1, [r0, #3]
    b       10f
11: movs    r1, #'U'; strb r1, [r0, #0]
    movs    r1, #'S'; strb r1, [r0, #1]
    movs    r1, #'B'; strb r1, [r0, #2]
    movs    r1, #0;   strb r1, [r0, #3]
10: strb    r7, [r5, #3]
    adds    r0, r5, #4
    str     r0, [sp, #0]            /* out */
    movw    r0, #255
    str     r0, [sp, #4]            /* out_cap */
    ldr     r0, =g_ota_sess
    mov     r1, r7                  /* req_type */
    adds    r2, r4, #4              /* in = body + 1 */
    subs    r3, r6, #1              /* in_len */
    bl      mc_ota_handle_req
    push    {r0}
    cmp     r7, #REQ_TYPE_OTA_DATA
    bne     12f
    ldr     r1, =g_ota_sess
    ldr     r1, [r1, #44]           /* OS_RECEIVED_CNT */
    tst     r1, #15
    bne     13f
12: bl      hal_millis
    bl      _rptr_refresh_ui
13: pop     {r0}
    cmp     r0, #0
    beq     .Ldf_done
    adds    r0, r0, #1
    movs    r1, #COMP_FRAME_OUT
    strb    r1, [r5, #0]
    strb    r0, [r5, #1]
    lsrs    r1, r0, #8
    strb    r1, [r5, #2]
    adds    r1, r0, #3
    mov     r0, r5
    ldr     r2, =g_rptr_reply_link
    ldr     r2, [r2]
    cmp     r2, #0
    beq     1f
    adds    r0, r0, #3
    subs    r1, r1, #3
    bl      sd_ble_send_frame
    b       2f
1:  bl      hal_serial_write
2:  bl      _app_apply_ota_if_ready
    b       .Ldf_done

.Ldf_chk_devq:
    /* CMD_DEVICE_QUERY (22) -> 82B RESP_CODE_DEVICE_INFO (13) so ota_app.py works on Repeaters! */
    cmp     r7, #CMD_DEVICE_QUERY
    bne     .Ldf_chk_mcrs
    adds    r0, r5, #3
    movs    r1, #82
    movs    r2, #0
1:  strb    r2, [r0, r1]; subs r1, r1, #1; bpl 1b
    movs    r1, #RESP_CODE_DEVICE_INFO; strb r1, [r0, #0]
    movs    r1, #14;                    strb r1, [r0, #1]
    movs    r1, #8;                     strb r1, [r0, #2]
    ldr     r1, =.Ls_banner_rptr
    movs    r2, #0
2:  cmp     r2, #20; bhs 3f
    ldrb    r3, [r1, r2]; adds r12, r0, #20; strb r3, [r12, r2]; adds r2, r2, #1; b 2b
3:  ldr     r1, =.Ls_ver_rptr
    movs    r2, #0
4:  ldrb    r3, [r1, r2]; cbz r3, 5f
    adds    r12, r0, #60; strb r3, [r12, r2]; adds r2, r2, #1; b 4b
5:  movs    r1, #1; strb r1, [r0, #80]
    movs    r0, #82
    b       .Ldf_send

.Ldf_chk_mcrs:
    /* 0x70 -> MCRS v3 extension handler */
    cmp     r7, #MCRS_OPCODE
    bne     .Ldf_chk_ble
    movw    r0, #256
    str     r0, [sp, #0]
    ldr     r0, =g_node_state
    adds    r1, r4, #3
    mov     r2, r6
    adds    r3, r5, #3
    bl      mc_mcrs_handle_cmd
    b       .Ldf_send

.Ldf_chk_ble:
    /* BLE OTA / ATT / SMP tunnel frames (0xB0 = ATT, 0xB1 = SMP) when BLE active */
    ldr     r1, =g_ble_ota_until
    ldr     r1, [r1]
    cmp     r1, #0
    beq     .Ldf_chk_ble_cli
    adds    r2, r1, #1
    beq     1f
    push    {r1, r2}
    bl      hal_millis
    pop     {r1, r2}
    cmp     r0, r1
    bhs     .Ldf_chk_ble_cli
1:  cmp     r7, #0xB0
    bne     .Ldf_chk_smp
    movw    r0, #251
    str     r0, [sp, #0]
    ldr     r0, =g_ble_host
    adds    r1, r4, #4
    subs    r2, r6, #1
    adds    r3, r5, #3
    bl      mc_ble_handle_att
    b       .Ldf_send

.Ldf_chk_smp:
    cmp     r7, #0xB1
    bne     .Ldf_chk_ble_cli
    bl      hal_millis
    mov     r1, r0                  /* now_ms */
    adds    r0, r5, #3
    str     r0, [sp, #0]
    movs    r0, #128
    str     r0, [sp, #4]
    ldr     r0, =g_ble_host
    adds    r2, r4, #4
    subs    r3, r6, #1
    bl      mc_ble_handle_smp
    b       .Ldf_send

.Ldf_chk_ble_cli:
    /* Text CLI over BLE NUS: printable ASCII frames dispatch to mc_repeater_cli */
    ldr     r2, =g_rptr_reply_link
    ldr     r2, [r2]
    cmp     r2, #0
    beq     .Ldf_err
    cmp     r7, #0x20
    blo     .Ldf_err
    cmp     r7, #0x7E
    bhi     .Ldf_err
    movs    r0, #238
    str     r0, [sp, #0]
    ldr     r0, =g_node_state
    adds    r1, r4, #3
    mov     r2, r6
    adds    r3, r5, #3
    bl      mc_repeater_cli
    cmp     r0, #0
    beq     .Ldf_done
    /* Append CRLF for BLE UART terminal readability */
    adds    r1, r5, #3
    movs    r2, #'\r'; strb r2, [r1, r0]; adds r0, r0, #1
    movs    r2, #'\n'; strb r2, [r1, r0]; adds r0, r0, #1
    b       .Ldf_send

.Ldf_err:
    movs    r0, #0

.Ldf_send:
    cmp     r0, #0
    beq     .Ldf_done
    movs    r1, #COMP_FRAME_OUT
    strb    r1, [r5, #0]
    strb    r0, [r5, #1]
    lsrs    r1, r0, #8
    strb    r1, [r5, #2]
    adds    r1, r0, #3
    mov     r0, r5
    ldr     r2, =g_rptr_reply_link
    ldr     r2, [r2]
    cmp     r2, #0
    beq     1f
    adds    r0, r0, #3
    subs    r1, r1, #3
    bl      sd_ble_send_frame
    b       .Ldf_done
1:  bl      hal_serial_write
.Ldf_done:
    add     sp, sp, #16
    pop     {r4-r7, pc}


/* ============================================================================
 * void app_main() — Repeater Firmware Entry & Main Loop
 * Register map (main loop): r4=&g_node_state, r5=&board_config, r6=now_ms,
 *   sp+0..95=seed/id_blob, sp+96=snr, sp+100=rssi.
 * ============================================================================ */
    .global app_main
    .type app_main, %function
    .thumb_func
app_main:
    push    {r4-r7, lr}
    sub     sp, sp, #112            /* sp+0..95: seed/id_blob (96B); sp+96: snr, sp+100: rssi */

    /* Zero NodeState & Phase 2 states */
    ldr     r4, =g_node_state
    mov     r0, r4
    movw    r1, #NODE_STRUCT_SIZE
    movs    r2, #0
1:  strb    r2, [r0], #1; subs r1, r1, #1; bne 1b

    /* Populate defaults from board_config */
    ldr     r5, =board_config
    ldrb    r0, [r5, #BCFG_BOARD_ID]
    strb    r0, [r4, #NODE_OFF_BOARD_ID]
    movs    r0, #MC_ADV_TYPE_REPEATER
    strb    r0, [r4, #NODE_OFF_ROLE]
    movs    r0, #64
    strb    r0, [r4, #NODE_OFF_MAX_HOPS]
    movs    r0, #10
    strb    r0, [r4, #NODE_OFF_TX_DELAY]
    movs    r0, #1                  /* repeat_enabled = 1 */
    strh    r0, [r4, #NODE_OFF_FLAGS]
    ldr     r0, =1700000000
    str     r0, [r4, #NODE_OFF_RTC_SEC]

    /* Default RadioParams */
    ldr     r0, =869618000; str  r0, [r4, #(NODE_OFF_RADIO + RCFG_OFF_FREQ_HZ)]
    ldr     r0, =62500;     str  r0, [r4, #(NODE_OFF_RADIO + RCFG_OFF_BW_HZ)]
    movs    r0, #8;         strb r0, [r4, #(NODE_OFF_RADIO + RCFG_OFF_SF)]
    movs    r0, #5;         strb r0, [r4, #(NODE_OFF_RADIO + RCFG_OFF_CR)]
    ldrb    r0, [r5, #BCFG_TX_POWER]
    strb    r0, [r4, #(NODE_OFF_RADIO + RCFG_OFF_TX_POWER)]
    ldrb    r0, [r5, #BCFG_RADIO_FLAGS]
    strb    r0, [r4, #(NODE_OFF_RADIO + RCFG_OFF_FLAGS)]
    movs    r0, #32;        strh r0, [r4, #(NODE_OFF_RADIO + RCFG_OFF_PREAMBLE)]
    movs    r0, #0x14;      strb r0, [r4, #(NODE_OFF_RADIO + RCFG_OFF_SW_HI)]
    movs    r0, #0x24;      strb r0, [r4, #(NODE_OFF_RADIO + RCFG_OFF_SW_LO)]

    /* Default node_name & admin_pass */
    ldr     r0, =.Ls_def_name
    add     r1, r4, #NODE_OFF_NAME
2:  ldrb    r2, [r0], #1; strb r2, [r1], #1; cmp r2, #0; bne 2b

    ldr     r0, =.Ls_def_pass
    add     r1, r4, #NODE_OFF_ADMIN_PASS
3:  ldrb    r2, [r0], #1; strb r2, [r1], #1; cmp r2, #0; bne 3b

    /* Init serial console early so crash/rollback logs print cleanly */
    bl      hal_serial_init

    /* Configure FlashOps base from board_config[48] */
    ldr     r0, =g_app_flash_ops
    ldr     r1, [r5, #BCFG_FLASH_ADDR]
    str     r1, [r0, #16]

    /* Clear residual RECORD page & check Blob::OtaTrial in flash */
    ldrb    r0, [r5, #BCFG_BOARD_ID]
    ldr     r1, =0x000D9000
    ldr     r6, =0x000E2000
    cmp     r0, #BOARD_TECHO
    bne     .Lrbt_chk_rec
    movs    r1, #0
    ldr     r6, =0x01008000
.Lrbt_chk_rec:
    cmp     r1, #0
    beq     .Lrbt_chk_trial
    movs    r0, #0
    mov     r2, sp
    movs    r3, #4
    str     r1, [sp, #8]
    bl      _app_fl_read
    ldr     r0, [sp, #0]
    adds    r0, r0, #1
    beq     .Lrbt_chk_trial
    movs    r0, #0
    ldr     r1, [sp, #8]
    mov     r2, #OTA_SECTOR_SIZE
    bl      _app_fl_erase

.Lrbt_chk_trial:
    cmp     r6, #0
    beq     .Lrbt_ram_fws
    movw    r0, #256
    str     r0, [sp, #0]
    ldr     r0, =g_app_flash_ops
    mov     r1, r6
    add     r2, r6, #0x1000
    ldr     r3, =g_plan_buf
    bl      mc_storage_load_pair_safe
    cmp     r0, #1
    blt     .Lrbt_ram_fws
    ldr     r3, =g_plan_buf
    ldrb    r1, [r3, #0]
    cmp     r1, #0xFF
    beq     .Lrbt_ram_fws
    cmp     r1, #3
    bhs     .Lrbt_rb_hit
    adds    r1, r1, #1
    strb    r1, [r3, #0]
    cmp     r0, #3
    it      lt
    movlt   r0, #3
    str     r0, [sp, #0]
    ldr     r0, =g_app_flash_ops
    mov     r1, r6
    add     r2, r6, #0x1000
    ldr     r3, =g_plan_buf
    bl      mc_storage_save_pair_safe
    ldr     r0, =g_fw_st
    movs    r1, #1
    strb    r1, [r0, #0]
    b       .Lrbt_ram_fws
.Lrbt_rb_hit:
    ldr     r1, =g_rptr_trial
    movs    r0, #2
    str     r0, [r1]
    b       .Lrbt_do_rb_crash

.Lrbt_ram_fws:
    /* Check 3-boot trial rollback FSM (#29) + Crash Log */
    ldr     r0, =g_fw_st
    bl      mc_fwstate_boot_trial
    ldr     r1, =g_rptr_trial
    str     r0, [r1]
    cmp     r0, #2
    bne     .Lrptr_chk_crash
.Lrbt_do_rb_crash:
    movs    r0, #0
    str     r0, [sp, #0]
    str     r0, [sp, #4]
    str     r0, [sp, #8]
    movs    r0, #0                  /* g_crash_record */
    movs    r1, #CRASH_OTA_ROLLBACK
    ldr     r2, =app_main
    mov     r3, pc
    bl      mc_crash_record

.Lrptr_chk_crash:
    movs    r0, #0
    ldr     r1, =g_cli_resp
    movs    r2, #128
    bl      mc_crash_format
    cmp     r0, #0
    beq     .Lrptr_init_ota
    mov     r1, r0
    ldr     r0, =g_cli_resp
    bl      hal_serial_write

.Lrptr_init_ota:
    /* Init OTA engine with board flash vtable */
    ldr     r0, =g_ota_sess
    ldr     r1, =g_app_ota_vt
    mov     r2, r5
    bl      mc_ota_init

    /* Compute initial adaptive backoff seed & setup regions (#Europe allowed + wildcard) */
    movs    r0, #0
    movs    r1, #0
    bl      mc_fwpull_next_backoff_ms
    ldr     r1, =g_pull_retry
    str     r0, [r1]

    ldr     r0, =.Ls_reg_eu
    movs    r1, #7
    bl      mc_region_transport_code
    ldr     r1, =g_rtbl
    strh    r0, [r1, #8]
    movs    r0, #1
    str     r0, [r1, #0]

    /* Load MCRS DATA_REGION blobs (Identity, Prefs, ACL, Clock+journal, ota_root/owner) FIRST! */
    ldrb    r0, [r5, #BCFG_BOARD_ID]
    ldr     r2, =0x000DA000
    cmp     r0, #BOARD_TECHO
    bne     .Lrptr_do_mcrs_ld
    ldr     r2, =0x01000000
.Lrptr_do_mcrs_ld:
    mov     r0, r4
    ldr     r1, =g_app_flash_ops
    ldr     r3, =g_plan_buf
    bl      mc_repeater_load_mcrs_flash
    mov     r6, r0
    ldr     r0, =g_ota_sess
    ldr     r1, =g_rptr_ota_policy
    ldrb    r2, [r0, #58]
    strb    r2, [r1, #16]
    str     r1, [r0, #8]
    cmp     r6, #1
    beq     .Lrptr_id_ready

.Lrptr_fallback_log:
    /* Load saved identity from safe NOR log -> else LittleFS v1 _main.id -> else hardware TRNG */
    ldr     r0, =g_app_flash_ops
    mov     r1, sp
    movs    r2, #96
    bl      mc_log_read_latest
    cmp     r0, #96
    bne     .Lrptr_try_lfs
    /* Copy pub32 + prv64 from id_blob */
    movs    r0, #0
4:
    ldrb    r1, [sp, r0]
    add     r2, r4, #NODE_OFF_PUB_KEY
    strb    r1, [r2, r0]
    adds    r0, r0, #1; cmp r0, #32; blo 4b
    movs    r0, #0
5:
    adds    r3, r0, #32
    ldrb    r1, [sp, r3]
    strb    r1, [r4, r0]
    adds    r0, r0, #1; cmp r0, #64; blo 5b
    b       .Lrptr_id_ready

.Lrptr_try_lfs:
    ldr     r0, =LFS_UPSTREAM_ADDR
    ldr     r1, =LFS_UPSTREAM_SIZE
    add     r2, r4, #NODE_OFF_PUB_KEY
    add     r3, r4, #NODE_OFF_PRV_KEY
    bl      mc_lfs_read_upstream_key
    cmp     r0, #1
    beq     .Lrptr_persist_id

    /* Fresh keypair from hardware TRNG */
    mov     r0, sp
    movs    r1, #MC_SEED_SIZE
    bl      hal_rng_fill
    mov     r0, sp
    add     r1, r4, #NODE_OFF_PRV_KEY
    add     r2, r4, #NODE_OFF_PUB_KEY
    bl      mc_ed25519_from_seed

.Lrptr_persist_id:
    /* Pack [pub32 || prv64] on stack & persist via pair + safe ring log */
    movs    r0, #0
6:  add     r2, r4, #NODE_OFF_PUB_KEY; ldrb r1, [r2, r0]; strb r1, [sp, r0]
    adds    r0, r0, #1; cmp r0, #32; blo 6b
    movs    r0, #0
7:  adds    r3, r0, #32; ldrb r1, [r4, r0]; strb r1, [sp, r3]
    adds    r0, r0, #1; cmp r0, #64; blo 7b

    movs    r0, #96
    str     r0, [sp, #96]
    /* save into pair sectors base+8192 / base+12288 if flash configured */
    ldr     r0, [r5, #BCFG_FLASH_ADDR]
    cmp     r0, #0
    beq     .Lrptr_id_ready
    ldr     r1, [r0, #0]
    adds    r1, r1, #1
    bne     .Lrptr_id_ready
    add     r1, r0, #8192
    add     r2, r0, #12288
    str     r1, [sp, #100]
    ldr     r0, =g_app_flash_ops
    mov     r3, sp
    str     r3, [sp, #104]
    sub     sp, sp, #8
    movs    r6, #96
    str     r6, [sp, #0]
    bl      mc_storage_save_pair_safe
    add     sp, sp, #8

    ldr     r0, =g_app_flash_ops
    ldr     r1, =g_log_st
    mov     r2, sp
    movs    r3, #96
    bl      mc_log_append_safe

.Lrptr_id_ready:
    /* Register self as default Room Server admin subscriber & init BLE Host w/ hardware TRNG PRNG */
    ldr     r0, =g_room_state
    add     r1, r4, #NODE_OFF_PUB_KEY
    movs    r2, #1
    bl      mc_room_add_sub

    mov     r0, sp
    movs    r1, #8
    bl      hal_rng_fill
    ldr     r2, [sp, #0]
    ldr     r0, =1000000
    udiv    r1, r2, r0
    mls     r2, r1, r0, r2          /* random 6-digit passkey */
    ldr     r0, =g_ble_host
    add     r1, r4, #NODE_OFF_PUB_KEY
    bl      mc_ble_init
    ldr     r0, =g_ble_host + BLE_OFF_PRNG_STATE
    movs    r1, #4
    bl      hal_rng_fill
    ldr     r0, =g_ble_host + BLE_OFF_PRNG_STATE
    ldr     r1, [r0]
    cmp     r1, #0
    it      eq
    moveq   r1, #1
    str     r1, [r0]
    ldr     r0, =g_ble_host
    movs    r1, #1
    add     r2, r4, #NODE_OFF_PUB_KEY
    bl      mc_ble_find_bond

    /* Read initial battery mV + internal die temp, init display & render initial UI page */
    bl      hal_read_batt_mv
    strh    r0, [r4, #NODE_OFF_BATT_MV]
    bl      hal_read_temp_dC
    ldr     r1, =MC_TEMP_INVALID
    cmp     r0, r1
    beq     .Lrptr_boot_notemp
    strh    r0, [r4, #NODE_OFF_TEMP_DC]
    movs    r1, #1
    strb    r1, [r4, #NODE_OFF_TEMP_VALID]
.Lrptr_boot_notemp:
    bl      hal_display_init
    mov     r0, r4
    bl      hal_sensors_init
    ldr     r0, =.Ls_disp_rptr
    movs    r1, #13
    bl      hal_display_status
    /* Unattended repeaters do NOT gate signed/admin OTA on a physical button press */
    ldr     r0, =g_ui_ota_prompt_en
    movs    r1, #0
    str     r1, [r0]
    ldr     r0, =g_rptr_screen_dirty
    movs    r1, #1
    strb    r1, [r0]
    bl      hal_millis
    bl      _rptr_refresh_ui

    ldr     r0, =.Ls_banner_rptr
    movs    r1, #22
    bl      hal_serial_write

    /* Init SX1262 radio and start continuous RX */
    add     r0, r4, #NODE_OFF_RADIO
    bl      sx1262_init
    cmp     r0, #0
    bne     .Lrptr_start_rx
    ldr     r0, =g_rptr_trial
    ldr     r0, [r0]
    cmp     r0, #1
    bne     .Lrptr_start_rx
    ldr     r0, =g_fw_st
    bl      mc_fwstate_confirm
    ldrb    r0, [r5, #BCFG_BOARD_ID]
    ldr     r6, =0x000E2000
    cmp     r0, #BOARD_TECHO
    bne     1f
    ldr     r6, =0x01008000
1:  movw    r0, #256
    str     r0, [sp, #0]
    ldr     r0, =g_app_flash_ops
    mov     r1, r6
    add     r2, r6, #0x1000
    ldr     r3, =g_plan_buf
    bl      mc_storage_load_pair_safe
    cmp     r0, #3
    bge     2f
    ldr     r3, =g_plan_buf
    movs    r1, #0
    strb    r1, [r3, #1]
    strb    r1, [r3, #2]
    movs    r0, #3
2:  ldr     r3, =g_plan_buf
    movs    r1, #0xFF
    strb    r1, [r3, #0]
    str     r0, [sp, #0]
    ldr     r0, =g_app_flash_ops
    mov     r1, r6
    add     r2, r6, #0x1000
    bl      mc_storage_save_pair_safe
.Lrptr_start_rx:
    bl      sx1262_set_rx

    /* Initial boot advert */
    mov     r0, r4
    ldr     r1, =g_pkt
    bl      mc_advert_build_packet
    ldr     r0, =g_pkt
    bl      _app_tx_packet

    /* Start BLE peripheral at boot if SoftDevice S140 is present (always ready for CLI/OTA) */
    sub     sp, sp, #8
    movs    r0, #0
    str     r0, [sp, #0]            /* is_ota = 0 ("MeshCore-<node_name>") */
    add     r0, r4, #NODE_OFF_NAME
    ldr     r1, =123456
    movs    r2, #0
    movs    r3, #0
    bl      sd_ble_start
    add     sp, sp, #8
    cmp     r0, #0
    beq     1f
    ldr     r1, =g_ble_ota_until
    mvn     r0, #0                  /* 0xFFFFFFFF = persistent always-on until "ble off" */
    str     r0, [r1]
1:
    bl      hal_millis
    ldr     r1, =g_last_sec_ms; str r0, [r1]
    ldr     r1, =g_last_adv_ms; str r0, [r1]
    bl      mc_powersave_init

/* --- Main Event Loop --- */
.Lrptr_loop:
    bl      hal_wdt_feed
    bl      hal_usbd_poll

    bl      hal_millis
    mov     r6, r0
    str     r6, [r4, #NODE_OFF_UPTIME_MS]

    /* Poll BLE if active (0=off, 0xFFFFFFFF=always-on, else timed window) */
    ldr     r1, =g_ble_ota_until
    ldr     r2, [r1]
    cmp     r2, #0
    beq     .Lrptr_after_ble
    adds    r3, r2, #1
    beq     1f
    subs    r3, r2, r6
    cmp     r3, #0
    bgt     1f
    movs    r0, #0
    str     r0, [r1]
    bl      sd_ble_stop
    b       .Lrptr_after_ble
1:  mov     r0, r6
    bl      sd_ble_poll
2:  ldr     r0, =g_frm_in
    adds    r0, r0, #3
    movs    r1, #244
    bl      sd_ble_recv_frame
    cmp     r0, #0
    beq     .Lrptr_after_ble
    ldr     r1, =g_frm_in
    movs    r2, #COMP_FRAME_IN
    strb    r2, [r1, #0]
    strb    r0, [r1, #1]
    lsrs    r2, r0, #8
    strb    r2, [r1, #2]
    ldr     r1, =g_frm_need
    str     r0, [r1]
    ldr     r1, =g_rptr_reply_link
    movs    r0, #1
    str     r0, [r1]
    bl      _rptr_dispatch_frame
    mov     r0, r6
    movw    r1, #2000
    bl      mc_powersave_note_activity
    b       2b
.Lrptr_after_ble:

    /* Poll user button -> UI intent -> render */
    mov     r0, r5
    ldr     r1, =g_ui_btn
    ldr     r2, =g_ui_st
    mov     r3, r6
    bl      app_poll_button
    cmp     r0, #0
    beq     .Lrptr_1hz
    push    {r0, r1}
    mov     r0, r6
    movw    r1, #3000
    bl      mc_powersave_note_activity
    pop     {r0, r1}
    cmp     r0, #0
    bgt     .Lrptr_btn_act
    mov     r0, r6
    bl      _rptr_refresh_ui
    b       .Lrptr_1hz
.Lrptr_btn_act:
    mov     r1, r0
    ldr     r0, =g_ui_st
    movs    r2, #MC_ADV_TYPE_REPEATER
    mov     r3, r6
    bl      mc_ui_handle_intent
    cmp     r0, #5                  /* Long-press on Repeater page 4 ("Окно BLE") -> open BLE OTA window! */
    bne     1f
    sub     sp, sp, #8
    movs    r0, #1; str r0, [sp, #0]
    add     r0, r4, #NODE_OFF_NAME
    ldr     r1, =123456
    movs    r2, #0
    movs    r3, #0
    bl      sd_ble_start
    add     sp, sp, #8
    ldr     r0, =300000
    adds    r0, r6, r0
    ldr     r1, =g_ble_ota_until
    str     r0, [r1]
1:  mov     r0, r6
    bl      _rptr_refresh_ui

.Lrptr_1hz:
    ldr     r1, =g_last_sec_ms
    ldr     r2, [r1]
    subs    r3, r6, r2
    movw    r0, #1000
    cmp     r3, r0
    blo     .Lrptr_chk_adv
    add     r2, r2, r0
    str     r2, [r1]
    ldr     r0, [r4, #NODE_OFF_RTC_SEC]
    adds    r0, r0, #1
    str     r0, [r4, #NODE_OFF_RTC_SEC]
    mov     r0, r6
    bl      _rptr_refresh_ui

.Lrptr_chk_adv:
    ldrh    r0, [r4, #NODE_OFF_FLAGS]
    tst     r0, #0x0100
    bne     .Lrptr_do_adv
    ldr     r1, =g_last_adv_ms
    ldr     r2, [r1]
    subs    r3, r6, r2
    ldr     r0, =ADVERT_INTERVAL_MS
    cmp     r3, r0
    blo     .Lrptr_poll_rx

.Lrptr_do_adv:
    ldrh    r0, [r4, #NODE_OFF_FLAGS]
    bic     r0, r0, #0x0100
    strh    r0, [r4, #NODE_OFF_FLAGS]
    ldr     r1, =g_last_adv_ms
    str     r6, [r1]
    bl      _rptr_telemetry_step
    mov     r0, r4
    ldr     r1, =g_pkt
    bl      mc_advert_build_packet
    ldr     r0, =g_pkt
    bl      _app_tx_packet

.Lrptr_poll_rx:
    ldr     r0, =g_radio_buf
    movs    r1, #255
    add     r2, sp, #96
    add     r3, sp, #100
    bl      sx1262_poll_rx
    cmp     r0, #0
    ble     .Lrptr_poll_cli

    mov     r7, r0                  /* raw_len */
    mov     r0, r6
    movw    r1, #1500
    bl      mc_powersave_note_activity
    /* Update noise floor from packet RSSI (-rssi_abs) */
    ldrb    r1, [sp, #100]
    rsbs    r1, r1, #0
    ldr     r0, =g_nf_st
    bl      mc_noise_floor_update

    ldr     r0, =g_radio_buf
    mov     r1, r7
    ldr     r2, =g_pkt
    bl      mc_packet_parse
    cmp     r0, #0
    beq     .Lrptr_poll_cli

    ldr     r7, =g_pkt
    ldrb    r0, [sp, #96];  strb r0, [r7, #PKT_OFF_SNR]
    ldrb    r0, [sp, #100]; strb r0, [r7, #PKT_OFF_RSSI]

    /* Region flood filter before forwarding */
    ldr     r0, =g_rtbl
    mov     r1, r7
    bl      mc_region_filter_check
    cmp     r0, #0
    beq     .Lrptr_poll_cli

    /* Save incoming path_len BEFORE mc_mesh_route_rx appends our flood hop */
    ldrb    r8, [r7, #PKT_OFF_PATH_LEN]

    mov     r0, r4
    mov     r1, r7
    bl      mc_mesh_route_rx
    cmp     r0, #ROUTE_DROP
    beq     .Lrptr_poll_cli
    mov     r9, r0                  /* save route action */
    ldrb    r10, [r7, #PKT_OFF_PATH_LEN] /* save post-route path_len */
    strb    r8, [r7, #PKT_OFF_PATH_LEN]  /* restore incoming path_len for local inspection */

    /* 1. Signed Network Time Sync (#time GRP_DATA beacon, ADVERT 0x4000, ANON_REQ 0x1E RESPONSE) */
    mov     r0, r4
    mov     r1, r7
    bl      mc_timesync_rx_packet

    /* 2. Over-the-Air Admin Login (ANON_REQ) & Admin CLI / "clock sync" (TXT_MSG) */
    mov     r0, r4
    mov     r1, r7
    ldr     r2, =g_pkt2
    ldr     r3, =g_rptr_ts_tx_pkt
    bl      mc_repeater_rx_admin_pkt
    cbz     r0, .Lrptr_after_admin
    ldr     r0, =g_rptr_ts_tx_pkt
    ldrh    r1, [r0, #PKT_OFF_PAYLOAD_LEN]
    cbz     r1, 1f
    movs    r0, #200
    bl      hal_delay_ms
    ldr     r0, =g_rptr_ts_tx_pkt
    bl      _app_tx_packet
    ldr     r0, =g_rptr_ts_tx_pkt
    movs    r1, #0
    strh    r1, [r0, #PKT_OFF_PAYLOAD_LEN]
1:  ldr     r0, =g_pkt2
    ldrh    r1, [r0, #PKT_OFF_PAYLOAD_LEN]
    cbz     r1, .Lrptr_after_admin
    movw    r0, #300
    bl      hal_delay_ms
    ldr     r0, =g_pkt2
    bl      _app_tx_packet
    ldr     r0, =g_pkt2
    movs    r1, #0
    strh    r1, [r0, #PKT_OFF_PAYLOAD_LEN]

.Lrptr_after_admin:
    strb    r10, [r7, #PKT_OFF_PATH_LEN] /* restore post-route path_len */
    cmp     r9, #ROUTE_LOCAL
    beq     .Lrptr_rx_local
    cmp     r9, #ROUTE_FORWARD_FLOOD
    blo     .Lrptr_poll_cli

    add     r0, r4, #NODE_OFF_RADIO
    ldrh    r1, [r7, #PKT_OFF_PAYLOAD_LEN]
    adds    r1, r1, #8
    bl      mc_radio_airtime_ms
    lsrs    r0, r0, #2
    bl      hal_delay_ms
    mov     r0, r7
    bl      _app_tx_packet
    b       .Lrptr_poll_cli

.Lrptr_rx_local:
    /* Local packets: Room post, ACK push, Bridge wrap/unwrap, auth throttle */
    ldrb    r0, [r7, #PKT_OFF_HEADER]
    lsrs    r0, r0, #MC_PH_TYPE_SHIFT
    ands    r0, r0, #MC_PH_TYPE_MASK

.Lrl_chk_txt:
    cmp     r0, #MC_PT_TXT_MSG
    bne     .Lrl_chk_ack
    mov     r0, r4
    mov     r1, r6
    movs    r2, #0
    bl      mc_pass_throttle_check
    cmp     r0, #0
    beq     .Lrptr_poll_cli
    ldrh    r0, [r7, #PKT_OFF_PAYLOAD_LEN]
    cmp     r0, #2
    blo     .Lrptr_poll_cli
    str     r0, [sp, #0]
    ldr     r0, =g_room_state
    add     r1, r4, #NODE_OFF_PUB_KEY
    ldr     r2, [r4, #NODE_OFF_RTC_SEC]
    add     r3, r7, #PKT_OFF_PAYLOAD
    bl      mc_room_handle_post
    b       .Lrptr_poll_cli

.Lrl_chk_ack:
    cmp     r0, #MC_PT_ACK
    bne     .Lrl_chk_raw
    ldr     r1, [r7, #PKT_OFF_PAYLOAD]
    ldr     r0, =g_room_state
    bl      mc_room_ack_push
    b       .Lrptr_poll_cli

.Lrl_chk_raw:
    cmp     r0, #MC_PT_RAW_CUSTOM
    bne     .Lrptr_poll_cli
    ldrh    r0, [r7, #PKT_OFF_PAYLOAD_LEN]
    str     r0, [sp, #0]
    ldr     r0, =g_pkt2
    str     r0, [sp, #4]
    add     r0, r4, #NODE_OFF_SEEN
    movs    r1, #0
    movs    r2, #0
    add     r3, r7, #PKT_OFF_PAYLOAD
    bl      mc_bridge_unwrap
    cmp     r0, #1
    bne     .Lrptr_poll_cli
    ldr     r0, =g_telem_buf
    str     r0, [sp, #0]
    add     r0, r4, #NODE_OFF_SEEN
    movs    r1, #0
    movs    r2, #0
    ldr     r3, =g_pkt2
    bl      mc_bridge_wrap

.Lrptr_poll_cli:
    bl      hal_serial_read_byte
    cmp     r0, #0
    blt     .Lrptr_chk_reboot

    push    {r0, r1}
    mov     r0, r6
    movw    r1, #2000
    bl      mc_powersave_note_activity
    pop     {r0, r1}

    /* Multiplexed binary frame ('<' at idle) or NMEA GPS ('$') or text CLI */
    ldr     r1, =g_frm_state
    ldr     r2, [r1]
    cmp     r2, #0
    bne     .Lrptr_frm_byte

    ldr     r7, =g_cli_len
    ldr     r3, [r7]
    cmp     r3, #0
    bne     .Lrptr_cli_byte
    cmp     r0, #COMP_FRAME_IN
    bne     .Lrptr_cli_byte
    ldr     r2, =g_frm_in
    strb    r0, [r2, #0]
    movs    r0, #1
    str     r0, [r1]
    b       .Lrptr_poll_cli

.Lrptr_frm_byte:
    ldr     r7, =g_frm_in
    cmp     r2, #1
    bne     1f
    strb    r0, [r7, #1]
    ldr     r3, =g_frm_need; str r0, [r3]
    movs    r0, #2; str r0, [r1]
    b       .Lrptr_poll_cli
1:
    cmp     r2, #2
    bne     2f
    strb    r0, [r7, #2]
    ldr     r3, =g_frm_need
    ldr     r12, [r3]
    orr     r12, r12, r0, lsl #8
    cmp     r12, #0
    beq     3f
    cmp     r12, #COMP_MAX_FRAME_SIZE
    bhi     3f
    str     r12, [r3]
    ldr     r3, =g_frm_pos; movs r0, #3; str r0, [r3]
    movs    r0, #3; str r0, [r1]
    b       .Lrptr_poll_cli
2:
    ldr     r3, =g_frm_pos
    ldr     r12, [r3]
    strb    r0, [r7, r12]
    adds    r12, r12, #1
    str     r12, [r3]
    ldr     r0, =g_frm_need; ldr r0, [r0]; adds r0, r0, #3
    cmp     r12, r0
    blo     .Lrptr_poll_cli
    movs    r0, #0; str r0, [r1]
    ldr     r1, =g_rptr_reply_link
    str     r0, [r1]
    bl      _rptr_dispatch_frame
    b       .Lrptr_poll_cli
3:
    movs    r0, #0; str r0, [r1]
    b       .Lrptr_poll_cli

.Lrptr_cli_byte:
    cmp     r0, #'\r'
    beq     .Lrptr_exec_cli
    cmp     r0, #'\n'
    beq     .Lrptr_exec_cli
    cmp     r3, #126
    bhs     .Lrptr_poll_cli
    ldr     r1, =g_cli_line
    strb    r0, [r1, r3]
    adds    r3, r3, #1
    str     r3, [r7]
    b       .Lrptr_poll_cli

.Lrptr_exec_cli:
    cmp     r3, #0
    beq     .Lrptr_chk_reboot
    movs    r0, #0
    str     r0, [r7]
    mov     r7, r3                  /* line len */

    /* If GPS NMEA line ($...), feed coherent parser */
    ldr     r1, =g_cli_line
    ldrb    r0, [r1, #0]
    cmp     r0, #'$'
    bne     .Lrptr_chk_room_cli
    ldr     r0, =g_gps_st
    mov     r2, r7
    mov     r3, r6
    bl      mc_gps_parse_nmea
    b       .Lrptr_poll_cli

.Lrptr_chk_room_cli:
    /* Check BLE commands: "fw ble" (6B), "ble" (3B), "ble on" (6B), "ble off" (7B), "ble status" (10B) */
    cmp     r7, #6
    bne     .Lrc_chk_ble3
    ldr     r0, [r1, #0]
    ldr     r2, =0x62207766         /* "fw b" */
    cmp     r0, r2
    bne     .Lrc_chk_ble_on
    ldrh    r0, [r1, #4]
    movw    r2, #0x656C             /* "le" */
    cmp     r0, r2
    bne     .Lrc_chk_ble_on
.Lrc_do_ble300:
    sub     sp, sp, #8
    movs    r0, #1; str r0, [sp, #0]
    add     r0, r4, #NODE_OFF_NAME
    ldr     r1, =123456
    movs    r2, #0
    movs    r3, #0
    bl      sd_ble_start
    add     sp, sp, #8
    ldr     r0, =300000
    adds    r0, r6, r0
    ldr     r1, =g_ble_ota_until
    str     r0, [r1]
    ldr     r0, =.Ls_ble_open
    movs    r1, #25
    bl      hal_serial_write
    b       .Lrptr_chk_reboot

.Lrc_chk_ble_on:
    ldr     r0, [r1, #0]
    ldr     r2, =0x20656C62         /* "ble " */
    cmp     r0, r2
    bne     .Lrc_chk_ble3
    ldrh    r0, [r1, #4]
    movw    r2, #0x6E6F             /* "on" */
    cmp     r0, r2
    bne     .Lrc_chk_ble3
    sub     sp, sp, #8
    movs    r0, #0; str r0, [sp, #0]
    add     r0, r4, #NODE_OFF_NAME
    ldr     r1, =123456
    movs    r2, #0
    movs    r3, #0
    bl      sd_ble_start
    add     sp, sp, #8
    ldr     r1, =g_ble_ota_until
    mvn     r0, #0
    str     r0, [r1]
    ldr     r0, =.Ls_ble_on
    movs    r1, #24
    bl      hal_serial_write
    b       .Lrptr_chk_reboot

.Lrc_chk_ble3:
    cmp     r7, #3
    bne     .Lrc_chk_ble_off
    ldrb    r0, [r1, #0]; cmp r0, #'b'; bne .Lrc_chk_ble_off
    ldrb    r0, [r1, #1]; cmp r0, #'l'; bne .Lrc_chk_ble_off
    ldrb    r0, [r1, #2]; cmp r0, #'e'; beq .Lrc_do_ble300

.Lrc_chk_ble_off:
    cmp     r7, #7
    bne     .Lrc_chk_ble_st
    ldr     r0, [r1, #0]
    ldr     r2, =0x20656C62         /* "ble " */
    cmp     r0, r2
    bne     .Lrc_chk_ble_st
    ldrb    r0, [r1, #4]; cmp r0, #'o'; bne .Lrc_chk_ble_st
    ldrb    r0, [r1, #5]; cmp r0, #'f'; bne .Lrc_chk_ble_st
    ldrb    r0, [r1, #6]; cmp r0, #'f'; bne .Lrc_chk_ble_st
    ldr     r1, =g_ble_ota_until
    movs    r0, #0
    str     r0, [r1]
    bl      sd_ble_stop
    ldr     r0, =.Ls_ble_off
    movs    r1, #12
    bl      hal_serial_write
    b       .Lrptr_chk_reboot

.Lrc_chk_ble_st:
    cmp     r7, #10
    bne     1f
    ldr     r0, [r1, #0]
    ldr     r2, =0x20656C62         /* "ble " */
    cmp     r0, r2
    bne     1f
    ldr     r0, [r1, #4]
    ldr     r2, =0x74617473         /* "stat" */
    cmp     r0, r2
    bne     1f
    ldr     r0, =g_ble_ota_until
    ldr     r0, [r0]
    cmp     r0, #0
    beq     .Lrc_bst_off
    bl      sd_ble_is_connected
    cmp     r0, #0
    bne     .Lrc_bst_conn
    ldr     r0, =.Ls_ble_st_adv
    movs    r1, #35
    bl      hal_serial_write
    b       .Lrptr_chk_reboot
.Lrc_bst_conn:
    ldr     r0, =.Ls_ble_st_conn
    movs    r1, #33
    bl      hal_serial_write
    b       .Lrptr_chk_reboot
.Lrc_bst_off:
    ldr     r0, =.Ls_ble_st_off
    movs    r1, #11
    bl      hal_serial_write
    b       .Lrptr_chk_reboot
1:
    cmp     r7, #10
    bne     2f
    ldr     r0, [r1, #0]
    ldr     r2, =0x63207766         /* "fw c" */
    cmp     r0, r2
    bne     2f
    ldr     r0, =g_fw_st
    bl      mc_fwstate_confirm
    ldr     r0, =.Ls_fw_conf
    movs    r1, #15
    bl      hal_serial_write
    b       .Lrptr_chk_reboot
2:
    /* Check Room Server CLI before generic repeater CLI */
    ldr     r0, =g_cli_resp
    str     r0, [sp, #0]
    movw    r0, #260
    str     r0, [sp, #4]
    ldr     r0, =g_room_state
    ldr     r1, [r4, #NODE_OFF_RTC_SEC]
    ldr     r2, =g_cli_line
    mov     r3, r7
    bl      mc_room_cli
    cmp     r0, #0
    bne     .Lrptr_cli_tx

    movw    r0, #260
    str     r0, [sp, #0]
    mov     r0, r4
    ldr     r1, =g_cli_line
    mov     r2, r7
    ldr     r3, =g_cli_resp
    bl      mc_repeater_cli
    cmp     r0, #0
    beq     .Lrptr_chk_reboot

.Lrptr_cli_tx:
    mov     r1, r0
    ldr     r0, =g_cli_resp
    bl      hal_serial_write
    ldr     r0, =.Ls_crlf
    movs    r1, #2
    bl      hal_serial_write

.Lrptr_chk_reboot:
    /* Transmit pending TimeSync ANON_REQ or TimeServe beacon/RESPONSE */
    .weak mc_timeserve_poll
    ldr     r1, =g_rptr_ts_tx_ready
    ldr     r0, [r1]
    cbnz    r0, 1f
    mov     r0, r4
    ldr     r1, =g_rptr_ts_tx_pkt
    bl      mc_timesync_poll
    cbnz    r0, 3f
    ldr     r12, =mc_timeserve_poll
    cmp     r12, #0
    beq     2f
    mov     r0, r4
    ldr     r1, =g_rptr_ts_tx_pkt
    blx     r12
    cbz     r0, 2f
    b       3f
1:  movs    r0, #0
    str     r0, [r1]
3:  ldr     r0, =g_rptr_ts_tx_pkt
    bl      _app_tx_packet
2:
    ldr     r0, =g_rptr_screen_dirty
    ldrb    r0, [r0]
    cbz     r0, 4f
    mov     r0, r6
    bl      _rptr_refresh_ui
4:
    ldr     r0, =g_ota_apply_len
    ldr     r0, [r0]
    cmp     r0, #0
    beq     5f
    bl      _app_apply_ota_if_ready
5:
    /* Persist clock to MCRS Blob::Clock (+0x6000/+0x7000) when dirty (clock sync / time / clkreboot) */
    ldrh    r0, [r4, #NODE_OFF_FLAGS]
    tst     r0, #0x0800
    beq     6f
    bic     r0, r0, #0x0800
    strh    r0, [r4, #NODE_OFF_FLAGS]
    ldr     r1, [r5, #BCFG_FLASH_ADDR]
    cmp     r1, #0
    beq     6f
    ldr     r0, [r4, #NODE_OFF_RTC_SEC]
    str     r0, [sp, #16]
    movs    r0, #4
    str     r0, [sp, #0]
    ldr     r0, =g_app_flash_ops
    add     r2, r1, #0x7000
    add     r1, r1, #0x6000
    add     r3, sp, #16
    bl      mc_storage_save_pair_safe
6:
    /* Persist powersaving=on|off & hash_mode=<N> to MCRS Blob::Prefs (+0x2000/+0x3000) when dirty */
    ldr     r0, =g_ps_state
    ldrb    r1, [r0, #PS_OFF_PREFS_DIRTY]
    ldr     r2, =g_rptr_hash_dirty
    ldrb    r3, [r2]
    orrs    r1, r1, r3
    beq     7f
    movs    r1, #0
    strb    r1, [r0, #PS_OFF_PREFS_DIRTY]
    strb    r1, [r2]
    ldr     r1, =g_nrf_sim_flash_ptr
    ldr     r1, [r1]
    cmp     r1, #0
    bne     7f
    ldrb    r0, [r5, #BCFG_BOARD_ID]
    ldr     r2, =0x000DA000
    cmp     r0, #BOARD_TECHO
    it      eq
    ldreq   r2, =0x01000000
    mov     r0, r4
    ldr     r1, =g_app_flash_ops
    ldr     r3, =g_plan_buf
    bl      mc_repeater_save_powersaving
7:
    ldrh    r0, [r4, #NODE_OFF_FLAGS]
    tst     r0, #0x0200
    beq     .Lrptr_sleep
    movs    r0, #100
    bl      hal_delay_ms
    bl      hal_reboot

.Lrptr_sleep:
    /* Power saving sleep policy:
     *   - powersaving OFF or busy/in-grace -> normal hal_sleep_wfe (10ms tick)
     *   - powersaving ON & idle -> dynamic RTC1 hal_sleep_wfe_ms(1000..2000)
     *     (USBD IRQ 39, BLE SWI2, GPIOTE DIO1 & BTN remain 100% live!) */
    ldrh    r0, [r4, #NODE_OFF_FLAGS]
    tst     r0, #NODE_FLAG_POWERSAVING
    beq     .Lrptr_sleep_std
    ldr     r0, =g_ps_state
    ldr     r1, [r0, #PS_OFF_AWAKE_UNTIL_MS]
    subs    r1, r6, r1
    cmp     r1, #0
    blt     .Lrptr_sleep_std
    ldr     r0, =g_cli_len
    ldr     r0, [r0]
    ldr     r1, =g_frm_state
    ldr     r1, [r1]
    orrs    r0, r0, r1
    bne     .Lrptr_sleep_std
    ldr     r0, =g_ui_ota_state
    ldr     r0, [r0]
    cmp     r0, #0
    bne     .Lrptr_sleep_std

    /* Choose 1000ms default, or 2000ms on battery + BLE disconnected + dark/e-paper screen */
    movw    r7, #1000
    bl      sd_usbregstatus_get
    tst     r0, #1
    bne     .Lrptr_do_ps_sleep
    bl      sd_ble_is_connected
    cmp     r0, #0
    bne     .Lrptr_do_ps_sleep
    ldrb    r0, [r5, #BCFG_DISP_TYPE]
    cmp     r0, #4
    bhs     1f
    ldr     r0, =g_ui_st
    ldrb    r1, [r0, #UI_OFF_MANUAL_OFF]
    cmp     r1, #0
    bne     1f
    ldr     r1, [r0, #UI_OFF_LIT_UNTIL]
    cmp     r1, #0
    beq     1f
    subs    r1, r6, r1
    cmp     r1, #0
    blt     .Lrptr_do_ps_sleep
1:  movw    r7, #2000

.Lrptr_do_ps_sleep:
    movs    r0, #1
    bl      hal_btn_wake_arm
    mov     r0, r7
    bl      hal_sleep_wfe_ms
    mov     r7, r0
    movs    r0, #0
    bl      hal_btn_wake_arm
    bl      hal_millis
    mov     r1, r0
    mov     r0, r7
    bl      mc_powersave_record
    b       .Lrptr_loop

.Lrptr_sleep_std:
    /* nRF52840 Errata 87 FPU sleep fix (dev.16): FPSCR + NVIC FPU pending clear before WFE */
    bl      hal_sleep_wfe
    b       .Lrptr_loop
    .size app_main, . - app_main

.Ls_def_name:    .asciz "ommesh-fw"
.Ls_def_pass:    .asciz "password"
.Ls_reg_eu:      .ascii "#Europe"
.Ls_mqtt_aud:    .asciz "agent.ommesh.ru"
.Ls_mqtt_topic:  .asciz "mesh/telemetry"
.Ls_disp_rptr:   .asciz "MeshCore Rptr"
.Ls_ver_rptr:    .asciz "ommesh-fw 1-rs"
.Ls_banner_rptr: .ascii "ommesh-fw 1 Repeater\r\n"
.Ls_ble_open:    .ascii "OK BLE 300s PIN: 123456\r\n"
.Ls_ble_on:      .ascii "OK BLE ON  PIN: 123456\r\n"
.Ls_ble_off:     .ascii "OK BLE OFF\r\n"
.Ls_ble_st_adv:  .ascii "> ble=on (advertising) pin=123456\r\n"
.Ls_ble_st_conn: .ascii "> ble=on (connected) pin=123456\r\n"
.Ls_ble_st_off:  .ascii "> ble=off\r\n"
.Ls_fw_conf:     .ascii "OK FW CONFIRM\r\n"
.Ls_crlf:        .ascii "\r\n"
