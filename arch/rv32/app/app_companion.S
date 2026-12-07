/* ============================================================================
 * MeshCore Pure Assembly (RV32IMAC) — Companion Radio Application (XIAO ESP32-C6)
 * Uses: Semtech LR2021 driver + MeshCore protocol core + v14 Binary Framing
 *       + Phase 2 Subsystems (OTA, BLE NUS/LESC, MCRS v3, AckTable, FloodGuard,
 *         TimeSync, Storage/LittleFS/Crash, CayenneLPP, GPS NMEA, OLED UI)
 * Exports: app_main
 * ============================================================================ */

#ifdef BOARD_XIAO_C6
#undef BOARD_XIAO_C6
#endif
.include "meshcore_consts.inc"

.equ NODE_FLAG_ADVERT_PENDING,  0x0100
.equ NODE_FLAG_REBOOT_PENDING,  0x0200
.equ NODE_FLAG_RADIO_DIRTY,     0x0400

.weak g_ui_ota_src
.weak g_c6_ble_up
.weak g_c6_wifi_up
.weak g_ps_state

.equ DEFAULT_FREQ_HZ,           869618000
.equ DEFAULT_BW_HZ,             62500
.equ DEFAULT_SF,                8
.equ DEFAULT_CR,                5
.equ DEFAULT_TX_DBM,            22
.equ DEFAULT_EPOCH,             1735689600

/* Phase 2 state sizes & offsets */
.equ OTA_STRUCT_SIZE,           1872
.equ OTA_COMMITTED,             12
.equ OTA_POLICY,                128
.equ OTA_POL_ROLE,              145
.equ OTA_SCRATCH_BUF,           1848
.equ OTA_SCRATCH_CAP,           1852
.equ FWS_SIZE,                  16
.equ FWS_TRIAL_SLOT,            0
.equ FWS_NO_TRIAL,              0xFF
.equ BLE_HOST_SIZE,             720
.equ BLE_OFF_RNG_LO,            60
.equ BLE_OFF_RX_LEN,            336
.equ BLE_OFF_RX_BUF,            340
.equ BLE_OFF_LOCAL_IRK,         700
.equ ACK_TABLE_SIZE,            1416
.equ FG_STRUCT_SIZE,            912
.equ TIMESYNC_STRUCT_SIZE,      12
.equ LOG_STRUCT_SIZE,           32
.equ CRASH_STRUCT_SIZE,         24
.equ GPS_STRUCT_SIZE,           32
.equ GPS_UTC_EPOCH,             12
.equ GPS_UTC_VALID,             26
.equ UI_STRUCT_SIZE,            32
.equ UI_LIT_UNTIL,              8
.equ UI_TIMEOUT,                12
.equ UI_SCREEN_MODE,            20
.equ UI_PAGE_IDX,               21
.equ UI_PAGE_CNT,               22
.equ UI_ROLE,                   23
.equ UI_MANUAL_OFF,             30

.equ NVM_ARENA_SIZE,            16384   /* 4 x 4KB sectors */
.equ OTA_SLOT_SIZE,             16384   /* 4 x 4KB sectors */
.equ INPLACE_PLAN_CAP,          8192

.equ GPIO_BASE,                 0x60091000
.equ GPIO_IN,                   0x3C
.equ PIN_BOOT,                  9

.section .rodata.app_companion, "a", @progbits
.Lcmp_default_name: .asciz "XIAO-C6-Comp"

.section .bss.app_companion, "aw", @nobits
.align 2
.Lcmp_node:         .space NODE_STRUCT_SIZE
.Lcmp_pkt:          .space PKT_STRUCT_SIZE
.Lcmp_ack_pkt:      .space PKT_STRUCT_SIZE
.Lcmp_orig_plen:    .byte 0
.Lcmp_fwd_plen:     .byte 0
.globl g_ui_gps_valid
g_ui_gps_valid:     .byte 0
.balign 4
.Lcmp_gps_nv:       .space 8
.Lcmp_raw:          .space 260
.Lcmp_in_frame:     .space 260
.Lcmp_out_frame:    .space 260
.Lcmp_seed:         .space 32

.Lcmp_nmea_buf:     .space 128
.Lcmp_nmea_len:     .space 4
.Lcmp_boot_act:     .space 4
.Lcmp_ble_ntf:      .space 260
.Lcmp_ble_rx_frame: .space 264
.Lcmp_ble_tx_frame: .space 264
.Lcmp_ble_last_pin: .space 4
.Lcmp_ble_last_name:.space 32
.Lcmp_ble_bonds_buf:.space 204

.align 2
.Lcmp_fw_state:     .space FWS_SIZE
.Lcmp_crash_log:    .space CRASH_STRUCT_SIZE
.Lcmp_log_state:    .space LOG_STRUCT_SIZE
.Lcmp_ts_state:     .space TIMESYNC_STRUCT_SIZE
.Lcmp_gps_state:    .space GPS_STRUCT_SIZE
.Lcmp_ui_state:     .space UI_STRUCT_SIZE
.Lcmp_lpp_buf:      .space 64

.align 2
.Lcmp_ota_sess:     .space OTA_STRUCT_SIZE
.Lcmp_ble_host:     .space BLE_HOST_SIZE
.Lcmp_ack_table:    .space ACK_TABLE_SIZE
.Lcmp_flood_guard:  .space FG_STRUCT_SIZE
.Lcmp_fb1024:       .space 1024
.Lcmp_rx_last_ms:   .word 0
.Lcmp_inplace_plan: .space INPLACE_PLAN_CAP

/* ============================================================================
 * Small helpers + Board FlashOps & OtaTargetVtable backends
 * ============================================================================ */
.section .text.app_companion_helpers, "ax", @progbits
/* Emit v14 '>' response of payload len a0 from .Lcmp_out_frame+3 */
.Lcmp_send_v14:
    beqz    a0, .Lcsv_ret
    la      t0, .Lcmp_out_frame
    li      t1, COMP_FRAME_OUT
    sb      t1, 0(t0)
    sb      a0, 1(t0)
    srli    t1, a0, 8
    sb      t1, 2(t0)
    addi    a1, a0, 3
    mv      a0, t0
    tail    hal_serial_write
.Lcsv_ret:
    ret

/* Post-commit rollback plan & pull backoff helper */
.Lcmp_ota_plan_and_backoff:
    addi    sp, sp, -16
    sw      ra, 12(sp)
    li      a0, 0
    li      a1, 200
    call    mc_fwpull_next_backoff_ms
    la      a0, g_app_ota_slot
    li      a1, 4096
    la      a2, g_app_ota_slot
    li      a3, 4096
    li      a4, 4096
    la      a5, .Lcmp_inplace_plan
    li      a6, INPLACE_PLAN_CAP
    call    mc_inplace_build_plan
    lw      ra, 12(sp)
    addi    sp, sp, 16
    ret

/* ----------------------------------------------------------------------------
 * Boot Phase 2 pre-identity check:
 *   FwState 3-boot rollback (#29), Crash log, OTA init, LittleFS key migration.
 *   Returns a0 = 1 if upstream key migrated, 0 otherwise.
 * ---------------------------------------------------------------------------- */
.Lcmp_phase2_pre_id:
    addi    sp, sp, -16
    sw      ra, 12(sp)
    sw      s0, 8(sp)
    mv      s0, a0

    la      a0, g_app_flash_ops
    li      a1, 0x0000
    li      a2, 0x1000
    la      a3, .Lcmp_fw_state
    li      a4, FWS_SIZE
    call    mc_storage_load_pair_safe
    bgtz    a0, .Lcp_fws_ok
    la      t0, .Lcmp_fw_state
    li      t1, FWS_NO_TRIAL
    sb      t1, FWS_TRIAL_SLOT(t0)
.Lcp_fws_ok:
    la      a0, .Lcmp_fw_state
    call    mc_fwstate_boot_trial
    la      t0, .Lcmp_boot_act
    sw      a0, 0(t0)
    li      t1, 2
    bne     a0, t1, .Lcp_save_fws
    la      a0, .Lcmp_crash_log
    li      a1, CRASH_OTA_ROLLBACK
    li      a2, 0
    li      a3, 0
    li      a4, 2
    li      a5, 1
    call    mc_crash_record
.Lcp_save_fws:
    la      a0, g_app_flash_ops
    li      a1, 0x0000
    li      a2, 0x1000
    la      a3, .Lcmp_fw_state
    li      a4, FWS_SIZE
    call    mc_storage_save_pair_safe

    la      a0, .Lcmp_crash_log
    la      a1, .Lcmp_out_frame
    li      a2, 256
    call    mc_crash_format

    call    hal_esp_ota_init
    call    hal_esp_ota_boot_trial
    li      t1, 2
    bne     a0, t1, .Lcp_esp_trial_done
    la      a0, .Lcmp_crash_log
    li      a1, CRASH_OTA_ROLLBACK
    li      a2, 0
    li      a3, 0
    li      a4, 2
    li      a5, 1
    call    mc_crash_record
.Lcp_esp_trial_done:

    la      a0, .Lcmp_ota_sess
    la      a1, g_esp_ota_vt
    li      a2, 0
    call    mc_ota_init
    la      t0, .Lcmp_ota_sess
    li      t1, MCRS_ROLE_COMPANION
    sb      t1, OTA_POL_ROLE(t0)

    /* Load MCRS blobs + MCLG contacts from ESP32 companion partition */
    la      t0, g_esp_comp_base
    lw      a2, 0(t0)
    la      t0, g_esp_comp_size
    lw      a3, 0(t0)
    mv      a0, s0
    la      a1, g_esp_flash_ops
    la      a4, g_app_ota_slot
    call    mc_companion_load_mcrs_flash
    mv      t5, a0

    /* Restore persisted GPS state ("MCUI") from g_esp_comp_base + 0xC000/+0xD000 */
    la      t0, g_esp_sim_flash_ptr
    lw      t0, 0(t0)
    bnez    t0, .Lcp_after_gps_nv
    la      t0, g_esp_comp_base
    lw      t1, 0(t0)
    beqz    t1, .Lcp_after_gps_nv
    la      t0, g_esp_comp_size
    lw      t2, 0(t0)
    li      t3, 0xE000
    bltu    t2, t3, .Lcp_after_gps_nv
    addi    sp, sp, -16
    sw      t5, 0(sp)
    la      a0, g_esp_flash_ops
    li      t3, 0xC000
    add     a1, t1, t3
    li      t3, 0xD000
    add     a2, t1, t3
    la      a3, .Lcmp_gps_nv
    li      a4, 8
    call    mc_storage_load_pair_safe
    lw      t5, 0(sp)
    addi    sp, sp, 16
    li      t0, 6
    blt     a0, t0, .Lcp_after_gps_nv
    la      t1, .Lcmp_gps_nv
    lw      t0, 0(t1)
    li      t2, 0x4955434D          /* "MCUI" LE */
    bne     t0, t2, .Lcp_after_gps_nv
    lbu     t4, 4(t1)               /* version (1 or 2) */
    li      t2, 1
    bltu    t4, t2, .Lcp_after_gps_nv
    li      t2, 2
    bgtu    t4, t2, .Lcp_after_gps_nv
    lbu     t6, 5(t1)
    andi    t0, t6, 1
    la      t2, g_comp_gps_en
    sb      t0, 0(t2)
    la      t2, g_ui_gps_valid
    li      t3, 0xFF
    beqz    t0, 1f
    li      t3, 0
1:  sb      t3, 0(t2)
    li      t2, 2
    bltu    t4, t2, .Lcp_after_gps_nv
    li      t2, 7
    blt     a0, t2, .Lcp_after_gps_nv
    srli    t0, t6, 1
    andi    t0, t0, 1
    la      t2, g_comp_ui_show_clock
    sb      t0, 0(t2)
    srli    t0, t6, 2
    andi    t0, t0, 3
    li      t2, 2
    bgtu    t0, t2, 2f
    la      t2, g_comp_screen_mode
    sb      t0, 0(t2)
    la      t2, g_comp_screen_dirty
    li      t3, 1
    sb      t3, 0(t2)
2:  /* Restore bit 4 (0x10) of MCUI[5] -> NODE_FLAG_POWERSAVING */
    lhu     t2, NODE_OFF_FLAGS(s0)
    andi    t2, t2, ~NODE_FLAG_POWERSAVING
    andi    t0, t6, 0x10
    beqz    t0, 3f
    ori     t2, t2, NODE_FLAG_POWERSAVING
3:  sh      t2, NODE_OFF_FLAGS(s0)
    lb      t0, 6(t1)               /* tz_quarter_hrs (i8, -48..+56) */
    li      t2, -48
    blt     t0, t2, .Lcp_after_gps_nv
    li      t2, 56
    bgt     t0, t2, .Lcp_after_gps_nv
    sb      t0, NODE_OFF_TZ_QUARTER_HRS(s0)
    li      t2, 900
    mul     t0, t0, t2
    la      t2, g_comp_tz_sec
    sw      t0, 0(t2)
.Lcp_after_gps_nv:
    mv      a0, t5
    beqz    a0, .Lcp_try_lfs

    /* Copy pinned ota_root / ota_owner policy into OtaSession.policy (+128) */
    la      t0, g_comp_ota_policy
    la      t1, (.Lcmp_ota_sess + OTA_POLICY)
    lw      t2, 0(t0)
    sw      t2, 0(t1)
    lw      t2, 4(t0)
    sw      t2, 4(t1)
    lw      t2, 8(t0)
    sw      t2, 8(t1)
    lw      t2, 12(t0)
    sw      t2, 12(t1)
    li      a0, 1
    j       .Lcp_pre_ret

.Lcp_try_lfs:
    la      a0, g_app_nvm_flash
    li      a1, NVM_ARENA_SIZE
    addi    a2, s0, NODE_OFF_PUB_KEY
    addi    a3, s0, NODE_OFF_PRV_KEY
    call    mc_lfs_read_upstream_key

.Lcp_pre_ret:
    lw      ra, 12(sp)
    lw      s0, 8(sp)
    addi    sp, sp, 16
    ret

/* ----------------------------------------------------------------------------
 * Boot Phase 2 post-radio init:
 *   BLE NUS+LESC + TRNG PRNG seeding, AckTable, FloodGuard, RingLog, UI render.
 * ---------------------------------------------------------------------------- */
.Lcmp_phase2_post_init:
    addi    sp, sp, -32
    sw      ra, 28(sp)
    sw      s0, 24(sp)
    mv      s0, a0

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
    la      a0, .Lcmp_ble_host
    mv      a1, sp
    call    mc_ble_init

    /* Seed BLE PRNG and local IRK from hardware TRNG */
    la      a0, (.Lcmp_ble_host + BLE_OFF_RNG_LO)
    li      a1, 8
    call    hal_rng_fill
    la      t0, .Lcmp_ble_host
    lw      t1, BLE_OFF_RNG_LO(t0)
    ori     t1, t1, 1
    sw      t1, BLE_OFF_RNG_LO(t0)
    addi    a0, t0, BLE_OFF_LOCAL_IRK
    li      a1, 16
    call    hal_rng_fill

    la      a0, .Lcmp_ack_table
    call    mc_ack_table_init
    la      a0, .Lcmp_flood_guard
    call    mc_flood_guard_init

    la      t0, .Lcmp_log_state
    li      t1, 0x2000
    sw      t1, 0(t0)
    li      t1, 0x4000
    sw      t1, 4(t0)
    la      a0, .Lcmp_log_state
    la      a1, g_app_flash_ops
    addi    a2, s0, NODE_OFF_PUB_KEY
    li      a3, MC_PUB_KEY_SIZE
    call    mc_log_append_safe

    la      t0, .Lcmp_boot_act
    lw      t0, 0(t0)
    li      t1, 1
    bne     t0, t1, .Lcp2_ui
    la      a0, .Lcmp_fw_state
    call    mc_fwstate_confirm
    la      a0, g_app_flash_ops
    li      a1, 0x0000
    li      a2, 0x1000
    la      a3, .Lcmp_fw_state
    li      a4, FWS_SIZE
    call    mc_storage_save_pair_safe

.Lcp2_ui:
    call    hal_esp_ota_confirm
    la      t0, .Lcmp_ui_state
    li      t1, 60000
    sw      t1, UI_TIMEOUT(t0)
    sw      t1, UI_LIT_UNTIL(t0)
    li      t1, 7
    sb      t1, UI_PAGE_CNT(t0)
    li      t1, MC_ADV_TYPE_CHAT
    sb      t1, UI_ROLE(t0)
    mv      a0, t0
    mv      a1, s0
    la      a2, .Lcmp_fb1024
    call    mc_ui_render

    lw      ra, 28(sp)
    lw      s0, 24(sp)
    addi    sp, sp, 32
    ret

/* ----------------------------------------------------------------------------
 * Radio RX Phase 2 checks: 32-slot ACK match, FloodGuard, TimeSync, LoRa OTA.
 *   Returns a0 = 1 if standard processing may continue, 0 if consumed/suppressed.
 * ---------------------------------------------------------------------------- */
.Lcmp_rx_phase2:
    addi    sp, sp, -64
    sw      ra, 60(sp)
    sw      s0, 56(sp)
    sw      s1, 52(sp)
    mv      s0, a0                      /* node */
    mv      s1, a1                      /* pkt */

    lbu     t0, PKT_OFF_HEADER(s1)
    srli    t0, t0, MC_PH_TYPE_SHIFT
    andi    t0, t0, MC_PH_TYPE_MASK

    /* Offer packet to Signed Network Time Sync (#time GRP_DATA, ADVERT 0x4000, ANON_REQ 0x1E RESPONSE) */
    mv      a0, s0
    mv      a1, s1
    call    mc_timesync_rx_packet
    beqz    a0, .Lcrx_disp
    li      t2, 2
    bne     a0, t2, 1f
    la      a0, .Lcmp_ui_state
    mv      a1, s0
    la      a2, .Lcmp_fb1024
    call    mc_ui_render
1:  lbu     t0, PKT_OFF_HEADER(s1)
    srli    t0, t0, MC_PH_TYPE_SHIFT
    andi    t0, t0, MC_PH_TYPE_MASK
    li      t1, MC_PT_GRP_DATA; beq t0, t1, .Lcrx_drop
    li      t1, MC_PT_RESPONSE; beq t0, t1, .Lcrx_drop
    li      t1, MC_PT_PATH;     beq t0, t1, .Lcrx_drop

.Lcrx_disp:
    lbu     t0, PKT_OFF_HEADER(s1)
    srli    t0, t0, MC_PH_TYPE_SHIFT
    andi    t0, t0, MC_PH_TYPE_MASK
    li      t1, MC_PT_TXT_MSG
    beq     t0, t1, .Lcrx_txt
    li      t1, MC_PT_RAW_CUSTOM
    beq     t0, t1, .Lcrx_custom
    j       .Lcrx_allow

.Lcrx_txt:
    lhu     t2, PKT_OFF_PAYLOAD_LEN(s1)
    li      t3, 6
    bltu    t2, t3, .Lcrx_allow
    la      a0, .Lcmp_flood_guard
    li      a1, 1                       /* op=path_allow */
    addi    a2, s1, PKT_OFF_PAYLOAD
    lw      a3, NODE_OFF_UPTIME_MS(s0)
    li      a4, 0
    li      a5, 0
    call    mc_flood_guard_check
    j       .Lcrx_allow

.Lcrx_custom:
    lhu     t2, PKT_OFF_PAYLOAD_LEN(s1)
    beqz    t2, .Lcrx_allow
    lbu     t3, PKT_OFF_PAYLOAD(s1)

.Lcrx_chk_ota:
    li      t4, REQ_TYPE_OTA_BEGIN
    bltu    t3, t4, .Lcrx_allow
    li      t4, REQ_TYPE_OTA_MANIFEST
    bgtu    t3, t4, .Lcrx_allow
    la      t0, g_ui_ota_src
    beqz    t0, 1f
    li      t1, 'L'; sb t1, 0(t0)
    li      t1, 'o'; sb t1, 1(t0)
    li      t1, 'R'; sb t1, 2(t0)
    li      t1, 'a'; sb t1, 3(t0)
    sb      zero, 4(t0)
1:  la      t4, (.Lcmp_out_frame + 3)
    sb      t3, 0(t4)
    la      a0, .Lcmp_ota_sess
    mv      a1, t3
    addi    a2, s1, (PKT_OFF_PAYLOAD + 1)
    addi    a3, t2, -1
    addi    a4, t4, 1
    li      a5, 255
    call    mc_ota_handle_req
    blez    a0, .Lcrx_ota_post
    addi    a0, a0, 1
    call    .Lcmp_send_v14
.Lcrx_ota_post:
    la      t0, .Lcmp_ota_sess
    lw      t0, OTA_COMMITTED(t0)
    beqz    t0, .Lcrx_drop
    call    .Lcmp_ota_plan_and_backoff
    j       .Lcrx_drop

.Lcrx_allow:
    li      a0, 1
    j       .Lcrx_ret
.Lcrx_drop:
    li      a0, 0
.Lcrx_ret:
    lw      ra, 60(sp)
    lw      s0, 56(sp)
    lw      s1, 52(sp)
    addi    sp, sp, 64
    ret

/* ----------------------------------------------------------------------------
 * Helper: flush pending g_comp_tx_pkt over LR2021 radio if NODE_FLAG_TX_PENDING
 *   a0 = node
 * ---------------------------------------------------------------------------- */
.Lcmp_flush_pending_tx:
    addi    sp, sp, -16
    sw      ra, 12(sp)
    sw      s0, 8(sp)
    sw      s1, 4(sp)
    mv      s0, a0
    lhu     t0, NODE_OFF_FLAGS(s0)
    li      t1, NODE_FLAG_TX_PENDING
    and     t1, t0, t1
    beqz    t1, .Lcft_ret
    li      t1, ~NODE_FLAG_TX_PENDING
    and     t0, t0, t1
    sh      t0, NODE_OFF_FLAGS(s0)
    la      a0, g_comp_tx_pkt
    la      a1, .Lcmp_raw
    call    mc_packet_encode
    blez    a0, .Lcft_ret
    mv      s1, a0
    la      a0, .Lcmp_raw
    mv      a1, s1
    call    lr2021_tx
    bnez    a0, 1f
    lw      t0, NODE_OFF_TX_COUNT(s0)
    addi    t0, t0, 1
    sw      t0, NODE_OFF_TX_COUNT(s0)
1:  call    lr2021_set_rx
.Lcft_ret:
    lw      s1, 4(sp)
    lw      s0, 8(sp)
    lw      ra, 12(sp)
    addi    sp, sp, 16
    ret

/* ----------------------------------------------------------------------------
 * Dispatch complete v14 frame in .Lcmp_in_frame (len a1)
 * ---------------------------------------------------------------------------- */
.Lcmp_dispatch_frame:
    addi    sp, sp, -32
    sw      ra, 28(sp)
    sw      s0, 24(sp)
    sw      s1, 20(sp)
    sw      s2, 16(sp)
    mv      s0, a0                      /* node */
    mv      s1, a1                      /* total_frame_len (3 + plen) */

    /* Flush any pending g_comp_tx_pkt before dispatching a new command */
    mv      a0, s0
    call    .Lcmp_flush_pending_tx

.Lcdf_after_flush:
    la      t0, .Lcmp_in_frame
    addi    s2, t0, 3                   /* payload ptr */
    addi    t1, s1, -3                  /* plen */
    blez    t1, .Lcdf_done
    lbu     t2, 0(s2)                   /* opcode */

    /* 1. OTA requests (0xF0..0xF6) — reply body starts with req_type */
    li      t3, REQ_TYPE_OTA_BEGIN
    bltu    t2, t3, .Lcdf_chk_mcrs
    li      t3, REQ_TYPE_OTA_MANIFEST
    bgtu    t2, t3, .Lcdf_chk_mcrs
    la      t0, g_ui_ota_src
    beqz    t0, 1f
    li      t3, 'U'; sb t3, 0(t0)
    li      t3, 'S'; sb t3, 1(t0)
    li      t3, 'B'; sb t3, 2(t0)
    sb      zero, 3(t0)
1:  la      t4, (.Lcmp_out_frame + 3)
    sb      t2, 0(t4)
    la      a0, .Lcmp_ota_sess
    mv      a1, t2
    addi    a2, s2, 1
    addi    a3, t1, -1
    addi    a4, t4, 1
    li      a5, 255
    call    mc_ota_handle_req
    blez    a0, .Lcdf_ota_post
    addi    a0, a0, 1
    call    .Lcmp_send_v14
.Lcdf_ota_post:
    la      a0, .Lcmp_ui_state
    mv      a1, s0
    la      a2, .Lcmp_fb1024
    call    mc_ui_render
    la      t0, .Lcmp_ota_sess
    lw      t0, OTA_COMMITTED(t0)
    beqz    t0, .Lcdf_done
    call    .Lcmp_ota_plan_and_backoff
    la      t0, g_esp_ota_reboot_req
    lw      t1, 0(t0)
    beqz    t1, .Lcdf_done
    sw      zero, 0(t0)
    la      t0, g_esp_sim_flash_ptr
    lw      t0, 0(t0)
    bnez    t0, .Lcdf_done
    li      a0, 100
    call    hal_delay_ms
    call    hal_reboot
    j       .Lcdf_done

.Lcdf_chk_mcrs:
    /* 2. MCRS v3 extension (0x70) */
    li      t3, MCRS_OPCODE
    bne     t2, t3, .Lcdf_chk_att
    mv      a0, s0
    mv      a1, s2
    mv      a2, t1
    la      a3, (.Lcmp_out_frame + 3)
    li      a4, 256
    call    mc_mcrs_handle_cmd
    call    .Lcmp_send_v14
    j       .Lcdf_done

.Lcdf_chk_att:
    /* 3. BLE ATT PDU ('A') + drain NUS RX notify */
    li      t3, 'A'
    bne     t2, t3, .Lcdf_chk_smp
    la      t0, g_ui_ota_src
    beqz    t0, 1f
    li      t3, 'B'; sb t3, 0(t0)
    li      t3, 'L'; sb t3, 1(t0)
    li      t3, 'E'; sb t3, 2(t0)
    sb      zero, 3(t0)
1:  la      a0, .Lcmp_ble_host
    addi    a1, s2, 1
    addi    a2, t1, -1
    la      a3, (.Lcmp_out_frame + 3)
    li      a4, 256
    call    mc_ble_handle_att
    call    .Lcmp_send_v14

    la      t0, .Lcmp_ble_host
    lw      t1, BLE_OFF_RX_LEN(t0)
    beqz    t1, .Lcdf_done
    sw      zero, BLE_OFF_RX_LEN(t0)
    mv      a0, t0
    addi    a1, t0, BLE_OFF_RX_BUF
    mv      a2, t1
    la      a3, .Lcmp_ble_ntf
    li      a4, 260
    call    mc_ble_build_notify
    j       .Lcdf_done

.Lcdf_chk_smp:
    /* 4. BLE SMP LESC PDU ('S') */
    li      t3, 'S'
    bne     t2, t3, .Lcdf_core
    la      a0, .Lcmp_ble_host
    lw      a1, NODE_OFF_UPTIME_MS(s0)
    addi    a2, s2, 1
    addi    a3, t1, -1
    la      a4, (.Lcmp_out_frame + 3)
    li      a5, 256
    call    mc_ble_handle_smp
    call    .Lcmp_send_v14
    j       .Lcdf_done

.Lcdf_core:
    /* 5. Standard v14 companion commands (CMD_SEND_TXT_MSG records real SHA-256 ACK inside companion.S) */
    mv      a0, s0
    la      a1, .Lcmp_in_frame
    mv      a2, s1
    la      a3, .Lcmp_out_frame
    li      a4, 260
    call    mc_companion_handle_frame
    beqz    a0, .Lcdf_done
    mv      a1, a0
    la      a0, .Lcmp_out_frame
    call    hal_serial_write
    mv      a0, s0
    call    .Lcmp_sync_ble_cfg

.Lcdf_done:
    lw      ra, 28(sp)
    lw      s0, 24(sp)
    lw      s1, 20(sp)
    lw      s2, 16(sp)
    addi    sp, sp, 32
    ret

/* ----------------------------------------------------------------------------
 * Native ESP32-C6 BLE Config Sync & NUS Frame Dispatcher (Companion)
 *   void .Lcmp_sync_ble_cfg(Node *node=a0)
 *   void .Lcmp_poll_ble(Node *node=a0, u32 now_ms=a1)
 * ---------------------------------------------------------------------------- */
.balign 4
.Lcmp_sync_ble_cfg:
    addi    sp, sp, -16
    sw      ra, 12(sp)
    sw      s0, 8(sp)
    mv      s0, a0

    /* Sync PIN changes (CMD_SET_DEVICE_PIN) */
    la      t0, g_comp_ble_pin
    lw      t1, 0(t0)
    bnez    t1, 1f
    li      t1, 123456
1:  la      t2, .Lcmp_ble_last_pin
    lw      t3, 0(t2)
    beq     t1, t3, 2f
    sw      t1, 0(t2)
    mv      a0, t1
    call    hal_ble_set_pin

2:  /* Sync advertising name changes (set name / set ble.name) */
    la      t0, g_comp_ble_name
    lbu     t1, 0(t0)
    bnez    t1, 3f
    addi    t0, s0, NODE_OFF_NAME
3:  la      t2, .Lcmp_ble_last_name
    li      t3, 0
4:  add     t4, t0, t3
    lbu     t4, 0(t4)
    add     t5, t2, t3
    lbu     t5, 0(t5)
    bne     t4, t5, 5f
    beqz    t4, .Lcsbc_ret
    addi    t3, t3, 1
    li      t6, 31
    bltu    t3, t6, 4b
    j       .Lcsbc_ret
5:  li      t3, 0
6:  add     t4, t0, t3
    lbu     t4, 0(t4)
    add     t5, t2, t3
    sb      t4, 0(t5)
    beqz    t4, 7f
    addi    t3, t3, 1
    li      t6, 31
    bltu    t3, t6, 6b
    sb      zero, 31(t2)
7:  addi    a0, s0, NODE_OFF_NAME
    li      a1, 0
    call    hal_ble_update_name
.Lcsbc_ret:
    lw      s0, 8(sp)
    lw      ra, 12(sp)
    addi    sp, sp, 16
    ret

.balign 4
.Lcmp_poll_ble:
    addi    sp, sp, -32
    sw      ra, 28(sp)
    sw      s0, 24(sp)
    sw      s1, 20(sp)
    sw      s2, 16(sp)
    mv      s0, a0                      /* node */
    mv      s1, a1                      /* now_ms */

    mv      a0, s1
    call    hal_ble_poll

    /* Persist newly paired/updated BLE LESC bonds to g_esp_comp_base + 0x8000/+0x9000 */
    addi    a0, sp, 0                   /* const u8 *ptr out */
    call    hal_ble_take_bonds_dirty
    beqz    a0, .Lcpbl_rx
    mv      s2, a0                      /* byte_len */
    la      t0, g_esp_sim_flash_ptr
    lw      t0, 0(t0)
    bnez    t0, .Lcpbl_rx
    la      t0, g_esp_comp_base
    lw      t1, 0(t0)
    beqz    t1, .Lcpbl_rx
    la      t0, g_esp_comp_size
    lw      t2, 0(t0)
    li      t3, 0xA000
    bltu    t2, t3, .Lcpbl_rx
    la      a0, g_esp_flash_ops
    li      t3, 0x8000
    add     a1, t1, t3
    li      t3, 0x9000
    add     a2, t1, t3
    lw      a3, 0(sp)                   /* exported bonds ptr */
    mv      a4, s2                      /* byte_len */
    call    mc_storage_save_pair_safe

.Lcpbl_rx:
    la      a0, .Lcmp_ble_rx_frame
    li      a1, 256
    call    hal_ble_recv_frame
    beqz    a0, .Lcpbl_ret
    mv      s2, a0                      /* payload len */
    lw      a0, NODE_OFF_UPTIME_MS(s0)
    li      a1, 2000
    call    mc_powersave_note_activity
    la      t0, .Lcmp_ble_rx_frame
    lbu     t1, 0(t0)                   /* opcode */

    /* 1. Binary OTA 0xF0..0xF6 -> mc_ota_handle_req */
    li      t2, REQ_TYPE_OTA_BEGIN
    bltu    t1, t2, .Lcpbl_mcrs
    li      t2, REQ_TYPE_OTA_MANIFEST
    bgtu    t1, t2, .Lcpbl_mcrs
    la      t2, .Lcmp_ble_tx_frame
    sb      t1, 0(t2)
    la      a0, .Lcmp_ota_sess
    mv      a1, t1
    addi    a2, t0, 1
    addi    a3, s2, -1
    addi    a4, t2, 1
    li      a5, 255
    call    mc_ota_handle_req
    beqz    a0, .Lcpbl_rx
    addi    a1, a0, 1
    la      a0, .Lcmp_ble_tx_frame
    call    hal_ble_send_frame
    j       .Lcpbl_rx

.Lcpbl_mcrs:
    /* 2. MCRS v3 (0x70) -> mc_mcrs_handle_cmd (flush any pending TX first!) */
    li      t2, MCRS_OPCODE
    bne     t1, t2, .Lcpbl_std
    mv      a0, s0
    call    .Lcmp_flush_pending_tx
    mv      a0, s0
    la      a1, .Lcmp_ble_rx_frame
    mv      a2, s2
    la      a3, .Lcmp_ble_tx_frame
    li      a4, 256
    call    mc_mcrs_handle_cmd
    beqz    a0, .Lcpbl_mcrs_post
    mv      a1, a0
    la      a0, .Lcmp_ble_tx_frame
    call    hal_ble_send_frame
.Lcpbl_mcrs_post:
    mv      a0, s0
    call    .Lcmp_flush_pending_tx
    j       .Lcpbl_rx

.Lcpbl_std:
    /* 3. Standard Companion v14 frame: wrap raw NUS body with '<' len_lo len_hi */
    li      t2, COMP_MAX_FRAME_SIZE
    bgtu    s2, t2, .Lcpbl_rx
    mv      a0, s0
    call    .Lcmp_flush_pending_tx
    la      t0, .Lcmp_ble_rx_frame
    la      t2, .Lcmp_in_frame
    li      t3, COMP_FRAME_IN
    sb      t3, 0(t2)
    sb      s2, 1(t2)
    srli    t3, s2, 8
    sb      t3, 2(t2)
    li      t3, 0
1:  bgeu    t3, s2, 2f
    add     t4, t0, t3
    lbu     t4, 0(t4)
    add     t5, t2, t3
    sb      t4, 3(t5)
    addi    t3, t3, 1
    j       1b
2:  mv      a0, s0
    mv      a1, t2
    addi    a2, s2, 3
    la      a3, .Lcmp_out_frame
    li      a4, 260
    call    mc_companion_handle_frame
    li      t0, 4
    bltu    a0, t0, .Lcpbl_post
    addi    a1, a0, -3
    la      a0, (.Lcmp_out_frame + 3)
    call    hal_ble_send_frame
.Lcpbl_post:
    mv      a0, s0
    call    .Lcmp_sync_ble_cfg
    mv      a0, s0
    call    .Lcmp_flush_pending_tx
    j       .Lcpbl_rx

.Lcpbl_ret:
    lw      s2, 16(sp)
    lw      s1, 20(sp)
    lw      s0, 24(sp)
    lw      ra, 28(sp)
    addi    sp, sp, 32
    ret

/* ----------------------------------------------------------------------------
 * void app_main() — Companion v14 framing + LR2021 radio loop
 * Register map (main loop): s0=&node, s1=&pkt, s2=raw_buf,
 *   s3=rx_frame_pos, s4=rx_frame_expected_total, s5=last_sec_ms.
 * ---------------------------------------------------------------------------- */
.section .text.app_main, "ax", @progbits
.balign 4
.globl app_main
.type app_main, @function
app_main:
    addi    sp, sp, -48
    sw      ra, 44(sp)
    sw      s0, 40(sp)
    sw      s1, 36(sp)
    sw      s2, 32(sp)
    sw      s3, 28(sp)
    sw      s4, 24(sp)
    sw      s5, 20(sp)
    sw      s6, 16(sp)

    la      s0, .Lcmp_node              /* s0 = &node */
    la      s1, .Lcmp_pkt               /* s1 = &pkt */
    la      s2, .Lcmp_raw               /* s2 = raw_buf */
    li      s3, 0                       /* s3 = rx_frame_pos */
    li      s4, 0                       /* s4 = rx_frame_expected_total */
    call    hal_millis
    mv      s5, a0                      /* s5 = last_sec_ms */

    /* Default node name, RadioParams, and NodeState metadata FIRST (before MCRS load) */
    addi    a0, s0, NODE_OFF_NAME
    la      a1, .Lcmp_default_name
    li      a2, 32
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
    li      t0, 0x01
    sb      t0, (NODE_OFF_RADIO + RCFG_OFF_FLAGS)(s0)
    li      t0, 32
    sh      t0, (NODE_OFF_RADIO + RCFG_OFF_PREAMBLE)(s0)
    li      t0, 0x12
    sb      t0, (NODE_OFF_RADIO + RCFG_OFF_SW_HI)(s0)
    sb      zero, (NODE_OFF_RADIO + RCFG_OFF_SW_LO)(s0)

    li      t0, DEFAULT_EPOCH
    sw      t0, NODE_OFF_RTC_SEC(s0)
    li      t0, MC_ADV_TYPE_CHAT
    sb      t0, NODE_OFF_ROLE(s0)
    li      t0, 64
    sb      t0, NODE_OFF_MAX_HOPS(s0)
    li      t0, 10
    sb      t0, NODE_OFF_TX_DELAY(s0)
    li      t0, BOARD_XIAO_C6
    sb      t0, NODE_OFF_BOARD_ID(s0)
    sh      zero, NODE_OFF_FLAGS(s0)

    /* Check ESP32 otadata/trial rollback, OTA init, MCRS flash load / LittleFS migration */
    mv      a0, s0
    call    .Lcmp_phase2_pre_id
    bnez    a0, .Lcmp_id_ready

    /* Derive Ed25519 identity from hardware TRNG */
    la      a0, .Lcmp_seed
    li      a1, MC_SEED_SIZE
    call    hal_rng_fill
    la      a0, .Lcmp_seed
    addi    a1, s0, NODE_OFF_PRV_KEY
    addi    a2, s0, NODE_OFF_PUB_KEY
    call    mc_ed25519_from_seed

.Lcmp_id_ready:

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
    /* Initialize Semtech LR2021 radio */
    addi    a0, s0, NODE_OFF_RADIO
    call    lr2021_init

    /* Initialize BLE + TRNG PRNG, AckTable, FloodGuard, Logs & initial UI */
    mv      a0, s0
    call    .Lcmp_phase2_post_init

    /* Load persisted BLE LESC bonds (CompBlob::Bonds at +0x8000/+0x9000) & auto-start native C6 BLE */
    li      s6, 0                       /* bonds_len = 0 */
    la      t0, g_esp_sim_flash_ptr
    lw      t0, 0(t0)
    bnez    t0, .Lcmp_ble_start
    la      t0, g_esp_comp_base
    lw      t1, 0(t0)
    beqz    t1, .Lcmp_ble_start
    la      t0, g_esp_comp_size
    lw      t2, 0(t0)
    li      t3, 0xA000
    bltu    t2, t3, .Lcmp_ble_start
    la      a0, g_esp_flash_ops
    li      t3, 0x8000
    add     a1, t1, t3
    li      t3, 0x9000
    add     a2, t1, t3
    la      a3, .Lcmp_ble_bonds_buf
    li      a4, 200
    call    mc_storage_load_pair_safe
    li      t0, 50
    blt     a0, t0, .Lcmp_ble_start
    li      t0, 200
    bleu    a0, t0, 1f
    mv      a0, t0
1:  mv      s6, a0
.Lcmp_ble_start:
    la      t0, g_comp_ble_pin
    lw      a1, 0(t0)
    bnez    a1, 2f
    li      a1, 123456
2:  la      t0, .Lcmp_ble_last_pin
    sw      a1, 0(t0)
    /* Seed .Lcmp_ble_last_name so boot does not trigger a redundant update_name */
    la      t0, g_comp_ble_name
    lbu     t1, 0(t0)
    bnez    t1, 3f
    addi    t0, s0, NODE_OFF_NAME
3:  la      t2, .Lcmp_ble_last_name
    li      t3, 0
4:  add     t4, t0, t3
    lbu     t4, 0(t4)
    add     t5, t2, t3
    sb      t4, 0(t5)
    beqz    t4, 5f
    addi    t3, t3, 1
    li      t6, 31
    bltu    t3, t6, 4b
    sb      zero, 31(t2)
5:  addi    a0, s0, NODE_OFF_NAME
    la      a2, .Lcmp_ble_bonds_buf
    mv      a3, s6
    bnez    s6, 6f
    li      a2, 0
6:  li      a4, 0                       /* is_ota = 0 -> "MeshCore-<name>" */
    call    hal_ble_start
    call    hal_millis
    call    mc_powersave_init

    /* ---- Main Event Loop ---- */
.Lcmp_loop:
    /* 1. Maintain uptime_ms, Wi-Fi/BLE poll, UI button polling & 1-second RTC/LPP/UI tick */
    call    hal_millis
    sw      a0, NODE_OFF_UPTIME_MS(s0)
    call    mc_wifi_rt_poll
    mv      a0, s0
    lw      a1, NODE_OFF_UPTIME_MS(s0)
    call    .Lcmp_poll_ble
    lw      a0, NODE_OFF_UPTIME_MS(s0)

    mv      a1, a0
    la      a0, .Lcmp_ui_state
    call    app_poll_button
    beqz    a0, .Lcmp_chk_sec
    mv      s6, a0
    lw      a0, NODE_OFF_UPTIME_MS(s0)
    li      a1, 3000
    call    mc_powersave_note_activity
    mv      a0, s6
    li      t0, 3
    bne     a0, t0, 2f
    la      t1, .Lcmp_ui_state
    lbu     t0, UI_PAGE_IDX(t1)
    li      t2, 4
    bne     t0, t2, 0f
    la      t1, g_ui_gps_valid
    lbu     t2, 0(t1)
    la      t3, g_comp_gps_en
    li      t4, 0xFF
    beq     t2, t4, .Lcmp_gps_on
    sb      t4, 0(t1)
    sb      zero, 0(t3)
    la      t1, g_comp_gps_dirty
    li      t4, 1
    sb      t4, 0(t1)
    j       2f
.Lcmp_gps_on:
    sb      zero, 0(t1)
    li      t4, 1
    sb      t4, 0(t3)
    la      t1, g_comp_gps_dirty
    sb      t4, 0(t1)
    j       2f
0:  li      t2, 5
    bne     t0, t2, 1f
    la      t1, g_ui_ota_state
    lbu     t2, 0(t1)
    li      t3, OTA_UI_READY
    bne     t2, t3, .Lcmp_ota_probe
    lhu     t0, NODE_OFF_FLAGS(s0)
    ori     t0, t0, NODE_FLAG_REBOOT_PENDING
    sh      t0, NODE_OFF_FLAGS(s0)
    j       2f
.Lcmp_ota_probe:
    mv      a0, s0
    la      a1, .Lcmp_ota_sess
    la      a2, g_comp_tx_pkt
    call    mc_companion_ota_check_trigger
    j       2f
1:  li      t2, 6
    bne     t0, t2, 2f
    lhu     t0, NODE_OFF_FLAGS(s0)
    ori     t0, t0, NODE_FLAG_ADVERT_PENDING
    sh      t0, NODE_OFF_FLAGS(s0)
    mv      a0, s0
    call    mc_companion_note_advert
2:  la      a0, .Lcmp_ui_state
    mv      a1, s0
    la      a2, .Lcmp_fb1024
    call    mc_ui_render

.Lcmp_chk_sec:
    /* Sync powersave prefs_dirty -> g_comp_gps_dirty ("MCUI" v2 bit 4) */
    la      t0, g_ps_state
    beqz    t0, 1f
    lbu     t1, PS_OFF_PREFS_DIRTY(t0)
    beqz    t1, 1f
    sb      zero, PS_OFF_PREFS_DIRTY(t0)
    la      t2, g_comp_gps_dirty
    sb      t1, 0(t2)
1:  /* Persist UI/GPS/TZ preferences ("MCUI" v2) if dirty */
    la      t0, g_comp_gps_dirty
    lbu     t1, 0(t0)
    beqz    t1, .Lcmp_after_gps_save
    sb      zero, 0(t0)
    la      t0, g_esp_sim_flash_ptr
    lw      t0, 0(t0)
    bnez    t0, .Lcmp_after_gps_save
    la      t0, g_esp_comp_base
    lw      t1, 0(t0)
    beqz    t1, .Lcmp_after_gps_save
    la      t0, g_esp_comp_size
    lw      t2, 0(t0)
    li      t3, 0xE000
    bltu    t2, t3, .Lcmp_after_gps_save
    la      a3, .Lcmp_gps_nv
    li      t0, 0x4955434D          /* "MCUI" LE */
    sw      t0, 0(a3)
    li      t0, 2                   /* version = 2 */
    sb      t0, 4(a3)
    la      t2, g_comp_gps_en
    lbu     t0, 0(t2)
    andi    t0, t0, 1
    la      t2, g_comp_ui_show_clock
    lbu     t3, 0(t2)
    andi    t3, t3, 1
    slli    t3, t3, 1
    or      t0, t0, t3
    la      t2, g_comp_screen_mode
    lbu     t3, 0(t2)
    andi    t3, t3, 3
    slli    t3, t3, 2
    or      t0, t0, t3
    /* Bit 4 (0x10) of MCUI[5] = NODE_FLAG_POWERSAVING */
    lhu     t3, NODE_OFF_FLAGS(s0)
    andi    t3, t3, NODE_FLAG_POWERSAVING
    beqz    t3, 1f
    ori     t0, t0, 0x10
1:  sb      t0, 5(a3)
    lbu     t0, NODE_OFF_TZ_QUARTER_HRS(s0)
    sb      t0, 6(a3)
    sb      zero, 7(a3)
    la      a0, g_esp_flash_ops
    li      t3, 0xC000
    add     a1, t1, t3
    li      t3, 0xD000
    add     a2, t1, t3
    li      a4, 8
    call    mc_storage_save_pair_safe
.Lcmp_after_gps_save:
    mv      a0, s0
    call    mc_companion_ota_check_poll
    la      t2, g_comp_screen_dirty
    lbu     t3, 0(t2)
    beqz    t3, 1f
    sb      zero, 0(t2)
    la      t2, g_comp_screen_mode
    lbu     t3, 0(t2)
    la      t4, .Lcmp_ui_state
    sb      t3, UI_SCREEN_MODE(t4)
    li      t5, 1
    beq     t3, t5, 2f
    sb      zero, UI_MANUAL_OFF(t4)
    li      t5, 60000
    lw      t6, NODE_OFF_UPTIME_MS(s0)
    add     t6, t6, t5
    bnez    t6, 3f; li t6, 1
3:  sw      t6, UI_LIT_UNTIL(t4)
    j       4f
2:  sb      t5, UI_MANUAL_OFF(t4)
    sw      zero, UI_LIT_UNTIL(t4)
4:  la      a0, .Lcmp_ui_state
    mv      a1, s0
    la      a2, .Lcmp_fb1024
    call    mc_ui_render
1:  la      t2, g_comp_ts_dirty
    lbu     t3, 0(t2)
    beqz    t3, 5f
    sb      zero, 0(t2)
    la      a0, .Lcmp_ui_state
    mv      a1, s0
    la      a2, .Lcmp_fb1024
    call    mc_ui_render
5:  lw      a0, NODE_OFF_UPTIME_MS(s0)
    sub     t0, a0, s5
    li      t1, 1000
    bltu    t0, t1, .Lcmp_rtc_ok
    addi    s5, s5, 1000
    lw      t0, NODE_OFF_RTC_SEC(s0)
    addi    t0, t0, 1
    sw      t0, NODE_OFF_RTC_SEC(s0)
    call    hal_read_batt_mv
    sh      a0, NODE_OFF_BATT_MV(s0)
    li      t0, 10
    divu    a3, a0, t0
    la      a0, .Lcmp_lpp_buf
    li      a1, 64
    li      a2, 1
    call    mc_lpp_add_volt
    /* Refresh internal die temperature every 60s & append CayenneLPP temperature */
    lw      t0, NODE_OFF_RTC_SEC(s0)
    li      t1, 60
    remu    t0, t0, t1
    bnez    t0, .Lcmp_lpp_temp
    call    hal_read_temp_dC
    li      t0, MC_TEMP_INVALID
    beq     a0, t0, .Lcmp_lpp_temp
    sh      a0, NODE_OFF_TEMP_DC(s0)
    li      t0, 1
    sb      t0, NODE_OFF_TEMP_VALID(s0)
.Lcmp_lpp_temp:
    lbu     t0, NODE_OFF_TEMP_VALID(s0)
    beqz    t0, .Lcmp_lpp_done
    la      a0, .Lcmp_lpp_buf
    addi    a0, a0, 4
    li      a1, 60
    li      a2, 1
    lh      a3, NODE_OFF_TEMP_DC(s0)
    call    mc_lpp_add_temp
.Lcmp_lpp_done:
    la      a0, .Lcmp_ui_state
    mv      a1, s0
    la      a2, .Lcmp_fb1024
    call    mc_ui_render
.Lcmp_rtc_ok:

    /* 2. Poll LR2021 radio RX */
    mv      a0, s2
    li      a1, MC_MAX_TRANS_UNIT
    addi    a2, sp, 0                   /* &snr */
    addi    a3, sp, 1                   /* &rssi */
    call    lr2021_poll_rx
    blez    a0, .Lcmp_serial_poll
    mv      s6, a0                      /* save raw_len */

    /* Emit PUSH_CODE_LOG_RX_DATA (0x88) before SeenTable filter so repeater echoes reach app */
    li      t0, 173
    bgtu    s6, t0, .Lcmp_parse_rx
    la      t2, .Lcmp_out_frame
    li      t0, COMP_FRAME_OUT
    sb      t0, 0(t2)
    addi    t0, s6, 3
    sb      t0, 1(t2)
    sb      zero, 2(t2)
    li      t0, PUSH_CODE_LOG_RX_DATA
    sb      t0, 3(t2)
    lbu     t0, 0(sp)
    sb      t0, 4(t2)
    lbu     t0, 1(sp)
    sub     t0, zero, t0
    sb      t0, 5(t2)
    mv      t3, s2
    addi    t4, t2, 6
    mv      t5, s6
1:  lbu     t0, 0(t3)
    sb      t0, 0(t4)
    addi    t3, t3, 1
    addi    t4, t4, 1
    addi    t5, t5, -1
    bnez    t5, 1b
    mv      a0, t2
    addi    a1, s6, 6
    call    hal_serial_write
    la      a0, (.Lcmp_out_frame + 3)
    addi    a1, s6, 3
    call    hal_ble_send_frame

.Lcmp_parse_rx:
    lw      a0, NODE_OFF_UPTIME_MS(s0)
    li      a1, 1000
    call    mc_powersave_note_activity
    mv      a1, s6
    mv      a0, s2
    mv      a2, s1
    call    mc_packet_parse
    beqz    a0, .Lcmp_serial_poll

    lbu     t0, 0(sp)
    sb      t0, PKT_OFF_SNR(s1)
    lbu     t0, 1(sp)
    sb      t0, PKT_OFF_RSSI(s1)

    /* Save incoming path_len BEFORE mc_mesh_route_rx mutates pkt.path_len for client_repeat */
    lbu     t0, PKT_OFF_PATH_LEN(s1)
    la      t1, .Lcmp_orig_plen
    sb      t0, 0(t1)

    /* Deduplicate & route received packet (drops self-originated TX echoes after 0x88 log) */
    mv      a0, s0
    mv      a1, s1
    call    mc_mesh_route_rx
    beqz    a0, .Lcmp_serial_poll
    mv      s6, a0                      /* save route action */

    /* Preserve forwarding path_len, restore original incoming path_len for local delivery */
    lbu     t0, PKT_OFF_PATH_LEN(s1)
    la      t1, .Lcmp_fwd_plen
    sb      t0, 0(t1)
    la      t1, .Lcmp_orig_plen
    lbu     t0, 0(t1)
    sb      t0, PKT_OFF_PATH_LEN(s1)

    /* Companion Phase 2 RX checks (TimeSync, FloodGuard, LoRa OTA) */
    mv      a0, s0
    mv      a1, s1
    call    .Lcmp_rx_phase2
    beqz    a0, .Lcmp_restore_fwd

    /* Full Companion RX processor (GRP_DATA, GRP_TXT, TXT_MSG, ADVERT, ACK, REQ, RESPONSE, PATH, TRACE, CONTROL, RAW_CUSTOM) */
    mv      a0, s0
    mv      a1, s1
    la      a2, .Lcmp_out_frame
    la      a3, .Lcmp_ack_pkt
    call    mc_companion_rx_packet
    blez    a0, .Lcmp_chk_rx_ack
    mv      a1, a0
    la      a0, .Lcmp_out_frame
    call    hal_serial_write
    la      t0, .Lcmp_out_frame
    lbu     a1, 1(t0)
    lbu     t1, 2(t0)
    slli    t1, t1, 8
    or      a1, a1, t1
    beqz    a1, 1f
    addi    a0, t0, 3
    call    hal_ble_send_frame
1:  la      t0, .Lcmp_out_frame
    lbu     t0, 3(t0)
    li      t1, PUSH_CODE_MSG_WAITING
    bne     t0, t1, .Lcmp_chk_rx_ack
    la      a0, .Lcmp_ui_state
    mv      a1, s0
    la      a2, .Lcmp_fb1024
    call    mc_ui_render

.Lcmp_chk_rx_ack:
    /* Transmit auto-ACK / return PATH / self-REQ reply if generated */
    la      t0, .Lcmp_ack_pkt
    lhu     t1, PKT_OFF_PAYLOAD_LEN(t0)
    beqz    t1, .Lcmp_restore_fwd
    mv      a0, t0
    mv      a1, s2
    call    mc_packet_encode
    blez    a0, .Lcmp_restore_fwd
    mv      t6, a0
    li      a0, 1
    call    hal_led_set
    mv      a0, s2
    mv      a1, t6
    call    lr2021_tx
    bnez    a0, 1f
    lw      t0, NODE_OFF_TX_COUNT(s0)
    addi    t0, t0, 1
    sw      t0, NODE_OFF_TX_COUNT(s0)
1:  li      a0, 0
    call    hal_led_set
    call    lr2021_set_rx

.Lcmp_restore_fwd:
    la      t1, .Lcmp_fwd_plen
    lbu     t0, 0(t1)
    sb      t0, PKT_OFF_PATH_LEN(s1)

.Lcmp_chk_fwd:
    li      t0, ROUTE_FORWARD_FLOOD
    bltu    s6, t0, .Lcmp_serial_poll
    mv      a0, s1
    mv      a1, s2
    call    mc_packet_encode
    blez    a0, .Lcmp_serial_poll
    mv      s6, a0
    li      a0, 1
    call    hal_led_set
    mv      a0, s2
    mv      a1, s6
    call    lr2021_tx
    bnez    a0, .Lcmp_fwd_done
    lw      t0, NODE_OFF_TX_COUNT(s0)
    addi    t0, t0, 1
    sw      t0, NODE_OFF_TX_COUNT(s0)
.Lcmp_fwd_done:
    li      a0, 0
    call    hal_led_set
    call    lr2021_set_rx

    /* 3. Poll USB Serial/JTAG v14 binary frame parser + NMEA GPS sentences */
.Lcmp_serial_poll:
    call    hal_serial_read_byte
    bgez    a0, .Lcmp_ser_got

    /* 400 ms inter-byte timeout resets torn '<' / '$' parser state */
    la      t0, .Lcmp_nmea_len
    lw      t1, 0(t0)
    or      t2, s3, t1
    beqz    t2, .Lcmp_flags_check
    lw      t2, NODE_OFF_UPTIME_MS(s0)
    la      t3, .Lcmp_rx_last_ms
    lw      t3, 0(t3)
    sub     t2, t2, t3
    li      t3, 400
    bltu    t2, t3, .Lcmp_flags_check
    li      s3, 0
    li      s4, 0
    sw      zero, 0(t0)
    j       .Lcmp_flags_check

.Lcmp_ser_got:
    mv      s6, a0
    lw      a0, NODE_OFF_UPTIME_MS(s0)
    li      a1, 3000
    call    mc_powersave_note_activity
    mv      a0, s6
    lw      t2, NODE_OFF_UPTIME_MS(s0)
    la      t3, .Lcmp_rx_last_ms
    sw      t2, 0(t3)

    /* Handle active NMEA '$G...' collection when binary frame parser is idle */
    bnez    s3, .Lcmp_rx_body
    la      t0, .Lcmp_nmea_len
    lw      t1, 0(t0)
    bnez    t1, .Lcmp_nmea_char

    li      t2, '$'
    bne     a0, t2, .Lcmp_chk_bin_start
    la      t3, .Lcmp_nmea_buf
    sb      a0, 0(t3)
    li      t1, 1
    sw      t1, 0(t0)
    j       .Lcmp_serial_poll

.Lcmp_nmea_char:
    li      t2, '\r'
    beq     a0, t2, .Lcmp_nmea_exec
    li      t2, '\n'
    beq     a0, t2, .Lcmp_nmea_exec
    li      t2, 127
    bgeu    t1, t2, .Lcmp_nmea_clr
    la      t3, .Lcmp_nmea_buf
    add     t3, t3, t1
    sb      a0, 0(t3)
    addi    t1, t1, 1
    sw      t1, 0(t0)
    j       .Lcmp_serial_poll
.Lcmp_nmea_exec:
    sw      zero, 0(t0)
    la      a0, .Lcmp_gps_state
    la      a1, .Lcmp_nmea_buf
    mv      a2, t1
    lw      a3, NODE_OFF_UPTIME_MS(s0)
    call    mc_gps_parse_nmea
    beqz    a0, .Lcmp_flags_check
    la      t0, .Lcmp_gps_state
    lbu     t1, GPS_UTC_VALID(t0)
    beqz    t1, .Lcmp_flags_check
    lw      t1, GPS_UTC_EPOCH(t0)
    sw      t1, NODE_OFF_RTC_SEC(s0)
    mv      a0, s0
    li      a1, TIME_CLOCK_TRUSTED
    call    mc_timesync_note_set
    j       .Lcmp_flags_check
.Lcmp_nmea_clr:
    sw      zero, 0(t0)
    j       .Lcmp_serial_poll

.Lcmp_chk_bin_start:
    la      t0, .Lcmp_in_frame
    li      t1, COMP_FRAME_IN
    bne     a0, t1, .Lcmp_serial_poll
    sb      a0, 0(t0)
    li      s3, 1
    li      s4, 3
    j       .Lcmp_serial_poll

.Lcmp_rx_body:
    la      t0, .Lcmp_in_frame
    li      t1, (COMP_MAX_FRAME_SIZE + 3)
    bgeu    s3, t1, .Lcmp_rx_reset
    add     t2, t0, s3
    sb      a0, 0(t2)
    addi    s3, s3, 1

    /* Once 3 header bytes received, compute total expected length = 3 + len */
    li      t1, 3
    bne     s3, t1, .Lcmp_chk_complete
    lbu     t2, 1(t0)
    lbu     t3, 2(t0)
    slli    t3, t3, 8
    or      t2, t2, t3
    beqz    t2, .Lcmp_rx_reset
    /* FIX #49: drop frames > COMP_MAX_FRAME_SIZE (176 B) */
    li      t1, COMP_MAX_FRAME_SIZE
    bgtu    t2, t1, .Lcmp_rx_reset
    addi    s4, t2, 3
    j       .Lcmp_serial_poll

.Lcmp_chk_complete:
    bltu    s3, s4, .Lcmp_serial_poll

    /* Complete v14 frame received: dispatch! */
    mv      a0, s0
    mv      a1, s3
    li      s3, 0
    li      s4, 0
    call    .Lcmp_dispatch_frame
    j       .Lcmp_flags_check

.Lcmp_rx_reset:
    li      s3, 0
    li      s4, 0

.Lcmp_flags_check:
    lhu     s6, NODE_OFF_FLAGS(s0)

    /* Poll TimeSync auto-request timer / pending expiry when TX slot is free */
    li      t1, NODE_FLAG_TX_PENDING
    and     t0, s6, t1
    bnez    t0, .Lcmp_do_tx
    mv      a0, s0
    la      a1, g_comp_tx_pkt
    call    mc_timesync_poll
    beqz    a0, .Lcmp_chk_radio
    li      t1, NODE_FLAG_TX_PENDING
    or      s6, s6, t1
    sh      s6, NODE_OFF_FLAGS(s0)

.Lcmp_do_tx:
    /* Transmit pending Companion TX packet (g_comp_tx_pkt) */
    li      t1, ~NODE_FLAG_TX_PENDING
    and     s6, s6, t1
    sh      s6, NODE_OFF_FLAGS(s0)
    la      a0, g_comp_tx_pkt
    mv      a1, s2
    call    mc_packet_encode
    blez    a0, .Lcmp_chk_radio
    mv      t6, a0
    li      a0, 1
    call    hal_led_set
    mv      a0, s2
    mv      a1, t6
    call    lr2021_tx
    bnez    a0, 1f
    lw      t0, NODE_OFF_TX_COUNT(s0)
    addi    t0, t0, 1
    sw      t0, NODE_OFF_TX_COUNT(s0)
1:  li      a0, 0
    call    hal_led_set
    call    lr2021_set_rx

.Lcmp_chk_radio:
    lhu     s6, NODE_OFF_FLAGS(s0)
    andi    t0, s6, NODE_FLAG_RADIO_DIRTY
    beqz    t0, .Lcmp_chk_adv
    li      t1, ~NODE_FLAG_RADIO_DIRTY
    and     s6, s6, t1
    sh      s6, NODE_OFF_FLAGS(s0)
    addi    a0, s0, NODE_OFF_RADIO
    call    lr2021_init

.Lcmp_chk_adv:
    andi    t0, s6, NODE_FLAG_ADVERT_PENDING
    beqz    t0, .Lcmp_chk_reb
    li      t1, ~(NODE_FLAG_ADVERT_PENDING | NODE_FLAG_ADVERT_FLOOD)
    and     t1, s6, t1
    sh      t1, NODE_OFF_FLAGS(s0)

    mv      a0, s0
    mv      a1, s1
    call    mc_advert_build_packet
    beqz    a0, .Lcmp_chk_reb

    li      t1, NODE_FLAG_ADVERT_FLOOD
    and     t0, s6, t1
    bnez    t0, .Lcmp_adv_send
    lbu     t0, PKT_OFF_HEADER(s1)
    andi    t0, t0, ~MC_PH_ROUTE_MASK
    ori     t0, t0, MC_ROUTE_DIRECT
    sb      t0, PKT_OFF_HEADER(s1)

.Lcmp_adv_send:
    mv      a0, s1
    mv      a1, s2
    call    mc_packet_encode
    blez    a0, .Lcmp_chk_reb
    mv      t6, a0
    li      a0, 1
    call    hal_led_set
    mv      a0, s2
    mv      a1, t6
    call    lr2021_tx
    bnez    a0, .Lcmp_adv_done
    lw      t0, NODE_OFF_TX_COUNT(s0)
    addi    t0, t0, 1
    sw      t0, NODE_OFF_TX_COUNT(s0)
.Lcmp_adv_done:
    li      a0, 0
    call    hal_led_set
    call    lr2021_set_rx

.Lcmp_chk_reb:
    /* Stream pending CMD_GET_CONTACTS frames when BLE TX ready (or disconnected) */
    call    hal_ble_is_connected
    beqz    a0, 1f
    call    hal_ble_tx_has_room
    beqz    a0, .Lcmp_chk_reb_flag
1:  la      a0, .Lcmp_out_frame
    call    mc_companion_poll_iter_frame
    blez    a0, .Lcmp_chk_reb_flag
    mv      a1, a0
    la      a0, .Lcmp_out_frame
    call    hal_serial_write
    la      t0, .Lcmp_out_frame
    lbu     a1, 1(t0)
    lbu     t1, 2(t0)
    slli    t1, t1, 8
    or      a1, a1, t1
    beqz    a1, .Lcmp_chk_reb_flag
    addi    a0, t0, 3
    call    hal_ble_send_frame

.Lcmp_chk_reb_flag:
    lhu     s6, NODE_OFF_FLAGS(s0)
    andi    t0, s6, NODE_FLAG_REBOOT_PENDING
    beqz    t0, .Lcmp_idle_sleep
    li      a0, 50
    call    hal_delay_ms
    call    hal_reboot
    j       .Lcmp_loop

.Lcmp_idle_sleep:
    /* Skip sleep if mid-frame USB serial or NMEA RX is in progress */
    bnez    s3, .Lcmp_loop
    la      t0, .Lcmp_nmea_len
    lw      t0, 0(t0)
    bnez    t0, .Lcmp_loop

    lhu     t0, NODE_OFF_FLAGS(s0)
    andi    t0, t0, NODE_FLAG_POWERSAVING
    beqz    t0, .Lcmp_sleep_base

    /* Powersaving ON: respect activity/boot grace deadline */
    call    hal_millis
    la      t0, g_ps_state
    lw      t1, PS_OFF_AWAKE_UNTIL_MS(t0)
    sub     t2, a0, t1
    bltz    t2, .Lcmp_sleep_grace

    /* Keep SPLL 160 MHz when Wi-Fi is active */
    la      t0, g_c6_wifi_up
    beqz    t0, 1f
    lw      t0, 0(t0)
    bnez    t0, .Lcmp_sleep_wifi
1:  /* Keep SPLL 160 MHz when BLE is active (IRQ 1 wakes WFI instantly) */
    la      t0, g_c6_ble_up
    beqz    t0, 2f
    lw      t0, 0(t0)
    bnez    t0, .Lcmp_sleep_ble
2:  /* Radio-only idle: scale to XTAL 20 MHz + WFI up to 250ms(USB)/1000ms(batt) */
    call    hal_usb_host_active
    li      s6, 1000
    beqz    a0, 3f
    li      s6, 250
3:  call    hal_cpu_set_xtal20
    mv      a0, s6
    call    hal_idle_sleep_ms
    mv      s6, a0
    call    hal_cpu_set_pll160
    beqz    s6, .Lcmp_loop
    call    hal_millis
    mv      a1, a0
    mv      a0, s6
    call    mc_powersave_record
    j       .Lcmp_loop

.Lcmp_sleep_ble:
    call    hal_ble_is_connected
    li      s6, 100
    beqz    a0, 1f
    li      s6, 15
1:  mv      a0, s6
    call    hal_idle_sleep_ms
    beqz    a0, .Lcmp_loop
    mv      s6, a0
    call    hal_millis
    mv      a1, a0
    mv      a0, s6
    call    mc_powersave_record
    j       .Lcmp_loop

.Lcmp_sleep_wifi:
    li      a0, 5
    call    hal_idle_sleep_ms
    j       .Lcmp_loop

.Lcmp_sleep_grace:
    li      a0, 2
    call    hal_idle_sleep_ms
    j       .Lcmp_loop

.Lcmp_sleep_base:
    /* Powersaving OFF: baseline WFI sleep (eliminates 100% CPU busy-spin) */
    call    hal_ble_is_connected
    li      t0, 10
    beqz    a0, 1f
    li      t0, 2
1:  mv      a0, t0
    call    hal_idle_sleep_ms
    j       .Lcmp_loop
.size app_main, .-app_main
