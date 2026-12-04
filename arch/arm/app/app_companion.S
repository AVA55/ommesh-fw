/* ============================================================================
 * MeshCore Pure ARM Thumb-2 — Bare-Metal nRF52840 Companion Application
 * Full Phase 2 integration:
 *   - OTA engine (0xF0..0xF6), signed release verification, zlib, in-place
 *     upgrade/rollback planning, 3-boot trial rollback FSM (#29)
 *   - BLE ATT/GATT (NUS) + LESC SMP with hardware-TRNG PRNG seeding + bond table
 *   - Companion v14 frames + MCRS v3 (0x70), 32-ACK table, flood-guard dedup +
 *     20s PATH+ACK window + <=2-hop/180s short-route guard (#49/#57/#31)
 *   - Regions, TimeSync Ed25519 token, Shared duty-cycle, Dynamic CR
 *   - Power-fail-safe NOR log & pair storage, LittleFS v1 _main.id migrator,
 *     Crash log (E01..E08), Noise floor, CayenneLPP, Coherent GPS NMEA (#48),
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

    .equ SD_APP_VECTORS,        0x00026000
    .equ LFS_UPSTREAM_ADDR,     0x000ED000
    .equ LFS_UPSTREAM_SIZE,     0x00007000
    .equ FLASH_LOG_BYTES,       16384
    .equ BLE_OFF_PRNG_STATE,    76
    .equ UI_INTENT_NEXT,        1
    .equ UI_OFF_MODE,           0
    .equ UI_OFF_WAKING,         2
    .equ UI_OFF_UNREAD,         3
    .equ UI_OFF_LIT_UNTIL,      8
    .equ UI_OFF_MANUAL_OFF,     16
    .equ BTN_OFF_IS_DOWN,       8
    .equ UI_SCREEN_TIMEOUT_MS,  60000

    .bss
    .align 3
    .global g_node_state
g_node_state:   .space NODE_STRUCT_SIZE
g_pkt:          .space PKT_STRUCT_SIZE
g_ack_pkt:      .space PKT_STRUCT_SIZE
g_radio_buf:    .space 264
g_frm_in:       .space 200
g_frm_out:      .space 264
g_line_buf:     .space 128
g_frm_state:    .word 0             /* 0=wait '<'/NMEA, 1=len_lo, 2=len_hi, 3=body */
g_frm_need:     .word 0
g_frm_pos:      .word 0
g_frm_last_ms:  .word 0
g_line_len:     .word 0
g_last_sec_ms:  .word 0
g_trial_boot:   .word 0
g_unix_ms:      .space 8

/* Phase 2 subsystem states */
g_ota_sess:     .space 4096
g_ble_host:     .space 768
g_flood_guard:  .space 912
g_ui_fb:        .space 1024
g_plan_buf:     .space 4160
g_rtbl:         .space 136
g_log_st:       .space 32
g_gps_st:       .space 48
g_fw_st:        .space 16
g_duty_st:      .space 16
g_nf_st:        .space 16
g_ui_btn:       .space 16
g_ui_st:        .space 24
g_telem_buf:    .space 128
    .balign 4
g_ota_work_buf: .space 147456
g_ota_apply_len:.word 0
g_comp_reply_link: .word 0          /* 0 = USB serial, 1 = BLE NUS */
g_comp_msg_lit: .word 0
    .global g_nrf_sim_flash_ptr
g_nrf_sim_flash_ptr: .word 0
    .global g_nrf_sim_rebooted
g_nrf_sim_rebooted:  .word 0
    .global g_ui_gps_valid
g_ui_gps_valid:      .byte 0
    .balign 4

    .data
    .align 2
/* FlashOps vtable (storage_fs.S: read/write/erase return 0=ok, 1=err) */
g_comp_flash_ops:
    .word _comp_fl_read, _comp_fl_write, _comp_fl_erase, 0, 0, FLASH_LOG_BYTES

/* OtaTargetVtable (ota.S: read/write/erase return 1=ok, 0=err) */
g_comp_ota_vt:
    .word _comp_ota_cap
    .word _comp_ota_erase
    .word _comp_ota_write
    .word _comp_ota_read
    .word _comp_ota_activate
    .word _comp_ota_run_cap
    .word _comp_ota_run_read
    .word _comp_ota_fmt
    .word SD_APP_VECTORS
    .word OTA_NRF_CHIP_NRF52840

g_comp_af:
    .word 1                         /* default airtime factor = 1 (10%) */

    .text

/* ============================================================================
 * FlashOps & OtaTargetVtable HAL Wrappers
 * ============================================================================ */

    .equ OTA_NRF_STAGE_BASE,    0x00044000
    .equ OTA_NRF_STAGE_CAP,     0x00048000

    .type _comp_fl_read, %function
    .thumb_func
_comp_fl_read:
    /* (ctx=r0, addr=r1, out=r2, len=r3) -> 0=ok, 1=err */
    push    {r4-r5, lr}
    cmp     r1, #0
    beq     1f
    ldr     r4, =g_nrf_sim_flash_ptr
    ldr     r4, [r4]
    cmp     r4, #0
    beq     .Lcfr_hw
    /* Map QSPI 0x01000000+ -> +0x100000 in sim buffer */
    cmp     r1, #0x01000000
    blo     2f
    sub     r1, r1, #0x01000000
    add     r1, r1, #0x00100000
2:  add     r4, r4, r1
3:  cmp     r3, #0
    beq     4f
    ldrb    r5, [r4], #1
    strb    r5, [r2], #1
    subs    r3, r3, #1
    b       3b
4:  movs    r0, #0
    pop     {r4-r5, pc}
.Lcfr_hw:
    mov     r0, r1
    mov     r1, r2
    mov     r2, r3
    bl      hal_flash_read
    movs    r0, #0
    pop     {r4-r5, pc}
1:
    movs    r0, #1
    pop     {r4-r5, pc}

    .type _comp_fl_write, %function
    .thumb_func
_comp_fl_write:
    push    {r4-r6, lr}
    cmp     r1, #0
    beq     1f
    ldr     r4, =g_nrf_sim_flash_ptr
    ldr     r4, [r4]
    cmp     r4, #0
    beq     .Lcfw_hw
    cmp     r1, #0x01000000
    blo     2f
    sub     r1, r1, #0x01000000
    add     r1, r1, #0x00100000
2:  add     r4, r4, r1
3:  cmp     r3, #0
    beq     4f
    ldrb    r5, [r4]
    ldrb    r6, [r2], #1
    ands    r5, r5, r6
    strb    r5, [r4], #1
    subs    r3, r3, #1
    b       3b
4:  movs    r0, #0
    pop     {r4-r6, pc}
.Lcfw_hw:
    mov     r0, r1
    mov     r1, r2
    mov     r2, r3
    bl      hal_flash_write
    movs    r0, #0
    pop     {r4-r6, pc}
1:
    movs    r0, #1
    pop     {r4-r6, pc}

    .type _comp_fl_erase, %function
    .thumb_func
_comp_fl_erase:
    /* (ctx=r0, addr=r1, len=r2) -> 0=ok, 1=err */
    push    {r4-r6, lr}
    cmp     r1, #0
    beq     2f
    mov     r4, r1
    mov     r5, r2
    ldr     r6, =g_nrf_sim_flash_ptr
    ldr     r6, [r6]
    cmp     r6, #0
    beq     1f
    cmp     r4, #0x01000000
    blo     4f
    sub     r4, r4, #0x01000000
    add     r4, r4, #0x00100000
4:  add     r4, r6, r4
    mvn     r0, #0
5:  cmp     r5, #0
    ble     3f
    str     r0, [r4], #4
    subs    r5, r5, #4
    b       5b
1:
    cmp     r5, #0
    ble     3f
    bl      hal_wdt_feed
    mov     r0, r4
    bl      hal_flash_erase_page
    add     r4, r4, #OTA_SECTOR_SIZE
    subs    r5, r5, #OTA_SECTOR_SIZE
    b       1b
3:
    movs    r0, #0
    pop     {r4-r6, pc}
2:
    movs    r0, #1
    pop     {r4-r6, pc}

    .type _comp_ota_cap, %function
    .thumb_func
_comp_ota_cap:
    ldr     r0, =OTA_NRF_STAGE_CAP
    bx      lr

    .type _comp_ota_erase, %function
    .thumb_func
_comp_ota_erase:
    push    {r4-r5, lr}
    ldr     r4, =OTA_NRF_STAGE_CAP
    adds    r5, r1, r2
    cmp     r5, r4
    bhi     9f
    ldr     r4, =OTA_NRF_STAGE_BASE
    adds    r1, r4, r1
    movs    r0, #0
    bl      _comp_fl_erase
    rsbs    r0, r0, #1
    pop     {r4-r5, pc}
9:  movs    r0, #0
    pop     {r4-r5, pc}

    .type _comp_ota_write, %function
    .thumb_func
_comp_ota_write:
    push    {r4-r5, lr}
    ldr     r4, =OTA_NRF_STAGE_CAP
    adds    r5, r1, r3
    cmp     r5, r4
    bhi     9f
    ldr     r4, =OTA_NRF_STAGE_BASE
    adds    r1, r4, r1
    movs    r0, #0
    bl      _comp_fl_write
    rsbs    r0, r0, #1
    pop     {r4-r5, pc}
9:  movs    r0, #0
    pop     {r4-r5, pc}

    .type _comp_ota_read, %function
    .thumb_func
_comp_ota_read:
    push    {r4-r5, lr}
    ldr     r4, =OTA_NRF_STAGE_CAP
    adds    r5, r1, r3
    cmp     r5, r4
    bhi     9f
    ldr     r4, =OTA_NRF_STAGE_BASE
    adds    r1, r4, r1
    movs    r0, #0
    bl      _comp_fl_read
    rsbs    r0, r0, #1
    pop     {r4-r5, pc}
9:  movs    r0, #0
    pop     {r4-r5, pc}

    .type _comp_ota_activate, %function
    .thumb_func
_comp_ota_activate:
    push    {r4-r6, lr}
    sub     sp, sp, #32
    mov     r4, r0
    mov     r5, r1                  /* image size */
    ldr     r6, =OTA_NRF_STAGE_BASE

    /* Exercise inplace planner on first sector (retains symbol + sanity check) */
    ldr     r0, =g_nrf_sim_flash_ptr
    ldr     r0, [r0]
    cmp     r0, #0
    bne     .Lcoa_rec_trial
    mov     r0, #OTA_SECTOR_SIZE
    str     r0, [sp, #0]
    ldr     r0, =g_plan_buf
    str     r0, [sp, #4]
    movw    r0, #4160
    str     r0, [sp, #8]
    ldr     r0, =SD_APP_VECTORS
    mov     r1, #OTA_SECTOR_SIZE
    mov     r2, r6
    mov     r3, #OTA_SECTOR_SIZE
    bl      mc_inplace_build_plan

.Lcoa_rec_trial:
    /* Write Blob::OtaTrial = [0x00, 0x00, 0x00] to board trial sectors */
    ldrb    r0, [r4, #BCFG_BOARD_ID]
    ldr     r1, =0x000E2000
    cmp     r0, #BOARD_T096
    beq     1f
    cmp     r0, #BOARD_MESHPOCKET
    beq     1f
    cmp     r0, #BOARD_TECHO
    beq     2f
    b       3f
1:  ldr     r1, =0x00090000
    b       3f
2:  ldr     r0, =g_nrf_sim_flash_ptr
    ldr     r0, [r0]
    cmp     r0, #0
    beq     4f
    ldr     r1, =0x01008000
3:  movs    r0, #0
    str     r0, [sp, #16]
    movs    r0, #3
    str     r0, [sp, #0]
    ldr     r0, =g_comp_flash_ops
    add     r2, r1, #0x1000
    add     r3, sp, #16
    bl      mc_storage_save_pair_safe
4:
    ldr     r0, =g_ota_apply_len
    str     r5, [r0]
    ldr     r0, =g_fw_st
    movs    r1, #1
    strb    r1, [r0, #0]
    bl      mc_fwstate_boot_trial

    movs    r0, #OTA_ERR_OK
    add     sp, sp, #32
    pop     {r4-r6, pc}

    .type _comp_ota_run_cap, %function
    .thumb_func
_comp_ota_run_cap:
    ldrb    r1, [r0, #BCFG_BOARD_ID]
    cmp     r1, #BOARD_T096
    beq     1f
    cmp     r1, #BOARD_MESHPOCKET
    beq     2f
    cmp     r1, #BOARD_TECHO
    beq     3f
    ldr     r0, =0x00069000         /* promicro / t114: 0x8F000 - 0x26000 */
    bx      lr
1:  ldr     r0, =0x0005E000         /* t096: 0x84000 - 0x26000 */
    bx      lr
2:  ldr     r0, =0x00066000         /* mesh-pocket: 0x8C000 - 0x26000 */
    bx      lr
3:  ldr     r0, =0x000C7000         /* t-echo: 0xED000 - 0x26000 */
    bx      lr

    .type _comp_ota_run_read, %function
    .thumb_func
_comp_ota_run_read:
    push    {r4, lr}
    ldr     r4, =SD_APP_VECTORS
    adds    r1, r4, r1
    movs    r0, #0
    bl      _comp_fl_read
    rsbs    r0, r0, #1
    pop     {r4, pc}

    .type _comp_ota_fmt, %function
    .thumb_func
_comp_ota_fmt:
    movs    r0, #0
    bx      lr

/* SRAM-resident NVMC self-updater: copies 0x44000..0x44000+r0 -> 0x26000.. and resets */
    .section .data.sram_ota_apply, "awx", %progbits
    .balign 4
    .type _sram_nvmc_apply_comp, %function
    .thumb_func
_sram_nvmc_apply_comp:
    cpsid   i
    movw    r1, #0x6000
    movt    r1, #0x4001             /* NRF_WDT = 0x40010000, RR[0] = +0x600 */
    movw    r2, #0x4635
    movt    r2, #0x6E52             /* 0x6E524635 */
    movw    r1, #0x0600
    movt    r1, #0x4001
    str     r2, [r1, #0]

    movw    r3, #0xE000
    movt    r3, #0x4001             /* NRF_NVMC = 0x4001E000 */
    movw    r4, #0x6000
    movt    r4, #0x0002             /* dst = 0x00026000 */
    movw    r5, #0x4000
    movt    r5, #0x0004             /* src = 0x00044000 */
    adds    r6, r4, r0              /* dst_end */

.Lsac_page:
    cmp     r4, r6
    bhs     .Lsac_rst
    str     r2, [r1, #0]            /* feed WDT */
1:  ldr     r7, [r3, #0x400]; tst r7, #1; beq 1b
    movs    r7, #2; str r7, [r3, #0x504]        /* EEN */
2:  ldr     r7, [r3, #0x400]; tst r7, #1; beq 2b
    str     r4, [r3, #0x508]                    /* ERASEPAGE */
3:  ldr     r7, [r3, #0x400]; tst r7, #1; beq 3b
    movs    r7, #1; str r7, [r3, #0x504]        /* WEN */
4:  ldr     r7, [r3, #0x400]; tst r7, #1; beq 4b

    movw    r12, #1024              /* 1024 words = 4096B */
.Lsac_word:
    ldr     r7, [r5], #4
    str     r7, [r4], #4
5:  ldr     r7, [r3, #0x400]; tst r7, #1; beq 5b
    subs    r12, r12, #1
    bne     .Lsac_word

    movs    r7, #0; str r7, [r3, #0x504]        /* REN */
    b       .Lsac_page

.Lsac_rst:
    dsb
    movw    r1, #0xED0C
    movt    r1, #0xE000             /* SCB->AIRCR */
    movw    r2, #0x0004
    movt    r2, #0x05FA             /* 0x05FA0004 */
    str     r2, [r1, #0]
    dsb
6:  b       6b
    .size _sram_nvmc_apply_comp, . - _sram_nvmc_apply_comp

    .text
    .type _comp_apply_ota_if_ready, %function
    .thumb_func
_comp_apply_ota_if_ready:
    push    {r4-r6, lr}
    ldr     r0, =g_ota_sess
    ldr     r0, [r0, #12]           /* OS_STATE == 2 (committed) */
    cmp     r0, #2
    bne     .Lcaor_ret
    ldr     r4, =g_ota_apply_len
    ldr     r5, [r4]
    cmp     r5, #0
    beq     .Lcaor_ret
    movs    r0, #0
    str     r0, [r4]

    ldr     r6, =g_nrf_sim_flash_ptr
    ldr     r6, [r6]
    cmp     r6, #0
    beq     .Lcaor_hw

    /* QEMU sim: copy sim[0x44000..+r5] -> sim[0x26000..+r5] (4KB sector aligned) */
    movw    r2, #4095
    adds    r5, r5, r2
    bic     r5, r5, r2
    add     r0, r6, #0x26000
    add     r1, r6, #0x44000
1:  cmp     r5, #0
    beq     2f
    ldr     r2, [r1], #4
    str     r2, [r0], #4
    subs    r5, r5, #4
    b       1b
2:  ldr     r0, =g_nrf_sim_rebooted
    movs    r1, #1
    str     r1, [r0]
    pop     {r4-r6, pc}

.Lcaor_hw:
    bl      hal_usbd_poll
    movs    r0, #120
    bl      hal_delay_ms
    bl      hal_usbd_poll
    bl      sd_ble_stop
    adds    r0, r5, #3
    bic     r0, r0, #3
    bl      _sram_nvmc_apply_comp
.Lcaor_ret:
    pop     {r4-r6, pc}

    .ltorg

/* ============================================================================
 * Radio TX, Binary Framing & Telemetry Helpers
 * ============================================================================ */

    .type _comp_tx_packet, %function
    .thumb_func
_comp_tx_packet:
    push    {r4-r6, lr}
    ldr     r4, =g_radio_buf
    mov     r1, r4
    bl      mc_packet_encode
    cmp     r0, #0
    ble     .Lctx_done
    mov     r5, r0

    /* Dynamic coding rate adaptation from last RX SNR */
    ldr     r6, =g_node_state
    add     r0, r6, #NODE_OFF_RADIO
    ldrb    r1, [r6, #(NODE_OFF_NEIGHBORS + 36)]
    bl      mc_radio_dynamic_cr

    /* Charge airtime to duty-cycle tracker (do NOT drop self-originated Companion TX!) */
    add     r0, r6, #NODE_OFF_RADIO
    mov     r1, r5
    bl      mc_radio_airtime_ms
    mov     r6, r0
    bl      hal_millis
    mov     r1, r0
    ldr     r0, =g_duty_st
    mov     r2, r6
    ldr     r3, =g_comp_af
    ldr     r3, [r3]
    bl      mc_dutycycle_allow

    movs    r0, #1
    bl      hal_led_set

    movs    r4, #3
.Lctx_cad:
    bl      sx1262_cad
    cmp     r0, #0
    beq     .Lctx_send
    movs    r0, #20
    bl      hal_delay_ms
    subs    r4, r4, #1
    bne     .Lctx_cad

.Lctx_send:
    ldr     r0, =g_radio_buf
    mov     r1, r5
    bl      sx1262_tx
    cmp     r0, #0
    bne     .Lctx_rx
    ldr     r1, =g_node_state
    ldr     r2, [r1, #NODE_OFF_TX_COUNT]
    adds    r2, r2, #1
    str     r2, [r1, #NODE_OFF_TX_COUNT]

.Lctx_rx:
    bl      sx1262_set_rx
    movs    r0, #0
    bl      hal_led_set
.Lctx_done:
    pop     {r4-r6, pc}


/* Send v14-wrapped frame r0 (total len r1 = 3 + plen) to active request link (USB or BLE NUS) */
    .type _comp_send_reply, %function
    .thumb_func
_comp_send_reply:
    ldr     r2, =g_comp_reply_link
    ldr     r2, [r2]
    cmp     r2, #0
    beq     1f
    cmp     r1, #3
    bls     2f
    adds    r0, r0, #3
    subs    r1, r1, #3
    b       sd_ble_send_frame
1:  b       hal_serial_write
2:  bx      lr

/* Broadcast async push frame r0 (total len r1 = 3 + plen) to BOTH USB and BLE NUS */
    .type _comp_send_push, %function
    .thumb_func
_comp_send_push:
    push    {r4-r5, lr}
    mov     r4, r0
    mov     r5, r1
    bl      hal_serial_write
    cmp     r5, #3
    bls     1f
    adds    r0, r4, #3
    subs    r1, r5, #3
    bl      sd_ble_send_frame
1:  pop     {r4-r5, pc}

/* Sync g_comp_screen_mode / message wake -> g_ui_st, render UI, and blit OR power off display */
    .type _comp_refresh_ui, %function
    .thumb_func
_comp_refresh_ui:
    push    {r4-r5, lr}
    mov     r4, r0                  /* now_ms */
    ldr     r5, =g_ui_st

    ldr     r0, =g_comp_screen_dirty
    ldrb    r1, [r0]
    cmp     r1, #0
    beq     .Lcru_chk_msg
    movs    r1, #0
    strb    r1, [r0]

    ldr     r0, =g_comp_screen_mode
    ldrb    r1, [r0]
    ldr     r2, =board_config
    ldrb    r2, [r2, #BCFG_DISP_TYPE]
    cmp     r1, #2
    beq     .Lcru_set_off
    cmp     r1, #1
    beq     .Lcru_set_man
    /* Auto (0): E-Paper (type >= 4) stays always-on; OLED/TFT (1..3) wakes for 60s */
    cmp     r2, #4
    bhs     .Lcru_set_epd_auto
    movs    r1, #0
    strb    r1, [r5, #UI_OFF_MODE]
    strb    r1, [r5, #UI_OFF_MANUAL_OFF]
    strb    r1, [r5, #UI_OFF_WAKING]
    ldr     r1, =UI_SCREEN_TIMEOUT_MS
    adds    r1, r4, r1
    str     r1, [r5, #UI_OFF_LIT_UNTIL]
    b       .Lcru_chk_msg
.Lcru_set_epd_auto:
    movs    r1, #1
    strb    r1, [r5, #UI_OFF_MODE]
    movs    r1, #0
    strb    r1, [r5, #UI_OFF_MANUAL_OFF]
    str     r1, [r5, #UI_OFF_LIT_UNTIL]
    b       .Lcru_chk_msg
.Lcru_set_man:
    movs    r1, #1
    strb    r1, [r5, #UI_OFF_MODE]
    strb    r1, [r5, #UI_OFF_MANUAL_OFF]
    movs    r1, #0
    str     r1, [r5, #UI_OFF_LIT_UNTIL]
    strb    r1, [r5, #UI_OFF_WAKING]
    b       .Lcru_chk_msg
.Lcru_set_off:
    movs    r1, #2
    strb    r1, [r5, #UI_OFF_MODE]
    movs    r1, #0
    str     r1, [r5, #UI_OFF_LIT_UNTIL]

.Lcru_chk_msg:
    ldr     r0, =g_ui_msg_count
    ldr     r1, [r0]
    ldr     r2, =g_comp_msg_lit
    ldr     r3, [r2]
    cmp     r1, r3
    beq     .Lcru_render
    str     r1, [r2]
    ldr     r0, =g_comp_screen_mode
    ldrb    r0, [r0]
    cmp     r0, #0
    bne     .Lcru_render
    ldrb    r0, [r5, #UI_OFF_MODE]
    cmp     r0, #0
    bne     .Lcru_render
    ldr     r0, =UI_SCREEN_TIMEOUT_MS
    adds    r0, r4, r0
    str     r0, [r5, #UI_OFF_LIT_UNTIL]

.Lcru_render:
    mov     r0, r5
    ldr     r1, =g_node_state
    mov     r2, r4
    ldr     r3, =g_ui_fb
    bl      mc_ui_render
    cmp     r0, #0
    beq     .Lcru_off
    ldr     r0, =g_ui_fb
    bl      hal_display_blit_1bit
    pop     {r4-r5, pc}
.Lcru_off:
    bl      hal_display_off
    pop     {r4-r5, pc}

/* Sync dynamic BLE PIN / advertised name after Companion command */
    .type _comp_sync_ble_cfg, %function
    .thumb_func
_comp_sync_ble_cfg:
    push    {r4, lr}
    ldr     r4, =g_comp_pin_dirty
    ldr     r0, [r4]
    cmp     r0, #0
    beq     2f
    movs    r0, #0
    str     r0, [r4]
    ldr     r0, =g_comp_ble_pin
    ldr     r0, [r0]
    cmp     r0, #0
    bne     1f
    ldr     r1, =g_node_state
    ldrb    r1, [r1, #NODE_OFF_BOARD_ID]
    cmp     r1, #BOARD_PROMICRO
    it      eq
    ldreq   r0, =123456
1:  bl      sd_ble_set_pin
2:
    ldr     r4, =g_comp_name_dirty
    ldr     r0, [r4]
    cmp     r0, #0
    beq     3f
    movs    r0, #0
    str     r0, [r4]
    ldr     r0, =g_node_state
    add     r0, r0, #NODE_OFF_NAME
    movs    r1, #0
    bl      sd_ble_update_name
3:  pop     {r4, pc}

/* Dispatch received binary frame g_frm_in[0 .. need+3) */
    .type _comp_dispatch_frame, %function
    .thumb_func
_comp_dispatch_frame:
    push    {r4-r8, lr}
    sub     sp, sp, #16
    ldr     r4, =g_frm_in
    ldr     r5, =g_frm_out
    ldr     r0, =g_frm_need
    ldr     r6, [r0]                /* plen */
    ldrb    r7, [r4, #3]            /* body[0] */

    /* Flush any pending outbound packet BEFORE handling a new command frame so back-to-back
     * commands never overwrite g_comp_tx_pkt! */
    ldr     r0, =g_node_state
    ldrh    r1, [r0, #NODE_OFF_FLAGS]
    tst     r1, #NODE_FLAG_TX_PENDING
    beq     .Lcdf_after_flush
    bic     r1, r1, #NODE_FLAG_TX_PENDING
    strh    r1, [r0, #NODE_OFF_FLAGS]
    ldr     r0, =g_comp_tx_pkt
    bl      _comp_tx_packet
.Lcdf_after_flush:

    /* 0xF0..0xF6 -> OTA requests (reply prefixed with req_type per ota_app.py!) */
    cmp     r7, #REQ_TYPE_OTA_BEGIN
    blo     .Lcdf_chk_ble
    cmp     r7, #REQ_TYPE_OTA_MANIFEST
    bhi     .Lcdf_chk_ble
    /* Record OTA transport source ("BLE" vs "USB") for UI status screen */
    ldr     r0, =g_ui_ota_src
    cmp     r0, #0
    beq     1f
    ldr     r1, =g_comp_reply_link; ldr r1, [r1]
    cmp     r1, #0
    beq     11f
    movs    r1, #'B'; strb r1, [r0, #0]
    movs    r1, #'L'; strb r1, [r0, #1]
    movs    r1, #'E'; strb r1, [r0, #2]
    movs    r1, #0;   strb r1, [r0, #3]
    b       1f
11: movs    r1, #'U'; strb r1, [r0, #0]
    movs    r1, #'S'; strb r1, [r0, #1]
    movs    r1, #'B'; strb r1, [r0, #2]
    movs    r1, #0;   strb r1, [r0, #3]
1:  strb    r7, [r5, #3]
    adds    r0, r5, #4
    str     r0, [sp, #0]
    movw    r0, #255
    str     r0, [sp, #4]
    ldr     r0, =g_ota_sess
    mov     r1, r7
    adds    r2, r4, #4
    subs    r3, r6, #1
    bl      mc_ota_handle_req
    push    {r0}
    cmp     r7, #REQ_TYPE_OTA_DATA
    bne     12f
    ldr     r1, =g_ota_sess
    ldr     r1, [r1, #44]           /* OS_RECEIVED_CNT */
    tst     r1, #15
    bne     13f
12: bl      hal_millis
    bl      _comp_refresh_ui
13: pop     {r0}
    cmp     r0, #0
    beq     .Lcdf_done
    adds    r0, r0, #1              /* include prepended req_type byte */
    movs    r1, #COMP_FRAME_OUT
    strb    r1, [r5, #0]
    strb    r0, [r5, #1]
    lsrs    r1, r0, #8
    strb    r1, [r5, #2]
    adds    r1, r0, #3
    mov     r0, r5
    bl      _comp_send_reply
    bl      _comp_apply_ota_if_ready
    b       .Lcdf_done

.Lcdf_chk_ble:
    /* 0xB0 = ATT GATT/NUS tunnel, 0xB1 = SMP pairing */
    cmp     r7, #0xB0
    bne     .Lcdf_chk_smp
    movw    r0, #251
    str     r0, [sp, #0]
    ldr     r0, =g_ble_host
    adds    r1, r4, #4
    subs    r2, r6, #1
    adds    r3, r5, #3
    bl      mc_ble_handle_att
    b       .Lcdf_wrap

.Lcdf_chk_smp:
    cmp     r7, #0xB1
    bne     .Lcdf_comp_core
    bl      hal_millis
    mov     r1, r0
    adds    r0, r5, #3
    str     r0, [sp, #0]
    movs    r0, #128
    str     r0, [sp, #4]
    ldr     r0, =g_ble_host
    adds    r2, r4, #4
    subs    r3, r6, #1
    bl      mc_ble_handle_smp
    b       .Lcdf_wrap

.Lcdf_comp_core:
    /* Companion protocol v14 + MCRS v3 (0x70) */
    movw    r0, #260
    str     r0, [sp, #0]
    ldr     r0, =g_node_state
    mov     r1, r4
    adds    r2, r6, #3
    mov     r3, r5
    bl      mc_companion_handle_frame
    cmp     r0, #0
    beq     .Lcdf_done
    mov     r1, r0
    mov     r0, r5
    bl      _comp_send_reply
    bl      _comp_sync_ble_cfg
    ldr     r0, =g_comp_screen_dirty
    ldrb    r0, [r0]
    cbz     r0, .Lcdf_done
    bl      hal_millis
    bl      _comp_refresh_ui
    b       .Lcdf_done

.Lcdf_wrap:
    cmp     r0, #0
    beq     .Lcdf_done
    movs    r1, #COMP_FRAME_OUT
    strb    r1, [r5, #0]
    strb    r0, [r5, #1]
    lsrs    r1, r0, #8
    strb    r1, [r5, #2]
    adds    r1, r0, #3
    mov     r0, r5
    bl      _comp_send_reply

.Lcdf_done:
    add     sp, sp, #16
    pop     {r4-r8, pc}

    .ltorg

/* ============================================================================
 * app_main — Companion Application Entrypoint
 * ============================================================================ */
    .global app_main
    .type app_main, %function
    .thumb_func
app_main:
    push    {r4-r8, lr}
    sub     sp, sp, #112            /* 24 + 112 = 136 (8B aligned); sp+0..95: id/seed; sp+96: snr; sp+100: rssi */

    /* Zero NodeState */
    ldr     r4, =g_node_state
    mov     r0, r4
    movw    r1, #NODE_STRUCT_SIZE
    movs    r2, #0
1:  strb    r2, [r0], #1; subs r1, r1, #1; bne 1b

    /* Board defaults */
    ldr     r5, =board_config
    ldrb    r0, [r5, #BCFG_BOARD_ID]
    strb    r0, [r4, #NODE_OFF_BOARD_ID]
    movs    r0, #MC_ADV_TYPE_CHAT
    strb    r0, [r4, #NODE_OFF_ROLE]
    movs    r0, #64
    strb    r0, [r4, #NODE_OFF_MAX_HOPS]
    movs    r0, #10
    strb    r0, [r4, #NODE_OFF_TX_DELAY]
    movs    r0, #0
    strh    r0, [r4, #NODE_OFF_FLAGS]
    ldr     r0, =1700000000
    str     r0, [r4, #NODE_OFF_RTC_SEC]

    /* Init 64-bit monotonic TimeSync clock (rtc_sec * 1000) */
    movw    r3, #1000
    umull   r1, r2, r0, r3
    ldr     r0, =g_unix_ms
    str     r1, [r0, #0]
    str     r2, [r0, #4]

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

    ldr     r0, =.Ls_def_name
    ldrb    r2, [r5, #BCFG_BOARD_ID]
    cmp     r2, #BOARD_T096
    it      eq
    ldreq   r0, =.Ls_t096_name
    add     r1, r4, #NODE_OFF_NAME
2:  ldrb    r2, [r0], #1; strb r2, [r1], #1; cmp r2, #0; bne 2b

    bl      hal_serial_init

    /* Configure FlashOps base from board_config[48] */
    ldr     r0, =g_comp_flash_ops
    ldr     r1, [r5, #BCFG_FLASH_ADDR]
    str     r1, [r0, #16]

    /* Clear residual meshcore-rs installer RECORD page & check Blob::OtaTrial in flash */
    ldrb    r0, [r5, #BCFG_BOARD_ID]
    ldr     r1, =0x000D9000         /* promicro/t114 RECORD */
    ldr     r6, =0x000E2000         /* promicro/t114 OtaTrial */
    cmp     r0, #BOARD_T096
    beq     .Lcbt_stock
    cmp     r0, #BOARD_MESHPOCKET
    beq     .Lcbt_stock
    cmp     r0, #BOARD_TECHO
    beq     .Lcbt_techo
    b       .Lcbt_chk_rec
.Lcbt_stock:
    ldr     r1, =0x0008F000
    ldr     r6, =0x00090000
    b       .Lcbt_chk_rec
.Lcbt_techo:
    movs    r1, #0
    ldr     r0, =g_nrf_sim_flash_ptr
    ldr     r0, [r0]
    cmp     r0, #0
    ite     ne
    ldrne   r6, =0x01008000
    moveq   r6, #0
.Lcbt_chk_rec:
    cmp     r1, #0
    beq     .Lcbt_chk_trial
    movs    r0, #0
    mov     r2, sp
    movs    r3, #4
    str     r1, [sp, #8]
    bl      _comp_fl_read
    ldr     r0, [sp, #0]
    adds    r0, r0, #1
    beq     .Lcbt_chk_trial         /* 0xFFFFFFFF -> already erased */
    movs    r0, #0
    ldr     r1, [sp, #8]
    mov     r2, #OTA_SECTOR_SIZE
    bl      _comp_fl_erase

.Lcbt_chk_trial:
    cmp     r6, #0
    beq     .Lcbt_ram_fws
    movw    r0, #256
    str     r0, [sp, #0]
    ldr     r0, =g_comp_flash_ops
    mov     r1, r6
    add     r2, r6, #0x1000
    ldr     r3, =g_plan_buf
    bl      mc_storage_load_pair_safe
    cmp     r0, #1
    blt     .Lcbt_ram_fws
    ldr     r3, =g_plan_buf
    ldrb    r1, [r3, #0]
    cmp     r1, #0xFF
    beq     .Lcbt_ram_fws
    cmp     r1, #3
    bhs     .Lcbt_rb_hit
    adds    r1, r1, #1
    strb    r1, [r3, #0]
    cmp     r0, #3
    it      lt
    movlt   r0, #3
    str     r0, [sp, #0]
    ldr     r0, =g_comp_flash_ops
    mov     r1, r6
    add     r2, r6, #0x1000
    ldr     r3, =g_plan_buf
    bl      mc_storage_save_pair_safe
    ldr     r0, =g_fw_st
    movs    r1, #1
    strb    r1, [r0, #0]
    b       .Lcbt_ram_fws
.Lcbt_rb_hit:
    ldr     r1, =g_trial_boot
    movs    r0, #2
    str     r0, [r1]
    b       .Lcbt_do_rb_crash

.Lcbt_ram_fws:
    /* Trial boot FSM (#29) + Crash log inspection */
    ldr     r0, =g_fw_st
    bl      mc_fwstate_boot_trial
    ldr     r1, =g_trial_boot
    str     r0, [r1]
    cmp     r0, #2
    bne     .Lcomp_chk_crash
.Lcbt_do_rb_crash:
    movs    r0, #0
    str     r0, [sp, #0]
    str     r0, [sp, #4]
    str     r0, [sp, #8]
    movs    r0, #0
    movs    r1, #CRASH_OTA_ROLLBACK
    ldr     r2, =app_main
    mov     r3, pc
    bl      mc_crash_record

.Lcomp_chk_crash:
    movs    r0, #0
    ldr     r1, =g_frm_out
    movs    r2, #128
    bl      mc_crash_format
    cmp     r0, #0
    beq     .Lcomp_init_ota
    mov     r1, r0
    ldr     r0, =g_frm_out
    bl      hal_serial_write

.Lcomp_init_ota:
    ldr     r0, =g_ota_sess
    ldr     r1, =g_comp_ota_vt
    mov     r2, r5
    bl      mc_ota_init
    ldr     r0, =g_ota_sess
    ldr     r1, =147456
    str     r1, [r0, #228]          /* OS_SCRATCH_CAP = 144 KB */
    ldr     r1, =g_ota_work_buf
    str     r1, [r0, #232]          /* OS_SCRATCH_BUF */

    /* Default region (#Europe + wildcard) & 32-slot ACK table */
    ldr     r0, =.Ls_reg_eu
    movs    r1, #7
    bl      mc_region_transport_code
    ldr     r1, =g_rtbl
    strh    r0, [r1, #8]
    movs    r0, #1
    str     r0, [r1, #0]

    movs    r0, #0
    bl      mc_ack_table_init

    /* 0. Read-only MCRS CompBlob + MCLG loader (0x9C000..0xD9FFF: Identity, Clock,
     *    Prefs [868.731 MHz, SF7, CR7, PKIO], Channels, and Contacts) */
    mov     r0, r4
    ldr     r1, =g_comp_flash_ops
    ldr     r2, =g_plan_buf
    ldr     r3, =g_fem_lna_en
    bl      mc_companion_load_mcrs_flash
    mov     r7, r0                  /* r7 = 1 if CompBlob::Identity loaded */

    /* Wire migrated Prefs ota_root / ota_owner policy into g_ota_sess */
    ldr     r0, =g_ota_sess
    ldr     r1, =g_comp_ota_policy
    ldrb    r2, [r0, #58]           /* OS_BOARD */
    strb    r2, [r1, #16]
    str     r1, [r0, #8]            /* OS_POLICY */

    /* Re-sync 64-bit g_unix_ms from loaded Clock checkpoint */
    ldr     r0, [r4, #NODE_OFF_RTC_SEC]
    movw    r3, #1000
    umull   r1, r2, r0, r3
    ldr     r0, =g_unix_ms
    str     r1, [r0, #0]
    str     r2, [r0, #4]

    cmp     r7, #1
    beq     .Lcomp_id_ready

    /* Fallback identity: NOR log -> LittleFS v1 _main.id -> hardware TRNG */
    ldr     r0, =g_comp_flash_ops
    mov     r1, sp
    movs    r2, #96
    bl      mc_log_read_latest
    cmp     r0, #96
    bne     .Lcomp_try_lfs
    movs    r0, #0
3:
    ldrb    r1, [sp, r0]
    add     r2, r4, #NODE_OFF_PUB_KEY
    strb    r1, [r2, r0]
    adds    r0, r0, #1; cmp r0, #32; blo 3b
    movs    r0, #0
4:
    adds    r3, r0, #32
    ldrb    r1, [sp, r3]
    strb    r1, [r4, r0]
    adds    r0, r0, #1; cmp r0, #64; blo 4b
    b       .Lcomp_id_ready

.Lcomp_try_lfs:
    ldr     r0, =LFS_UPSTREAM_ADDR
    ldr     r1, =LFS_UPSTREAM_SIZE
    add     r2, r4, #NODE_OFF_PUB_KEY
    add     r3, r4, #NODE_OFF_PRV_KEY
    bl      mc_lfs_read_upstream_key
    cmp     r0, #1
    beq     .Lcomp_persist_id

    mov     r0, sp
    movs    r1, #MC_SEED_SIZE
    bl      hal_rng_fill
    mov     r0, sp
    add     r1, r4, #NODE_OFF_PRV_KEY
    add     r2, r4, #NODE_OFF_PUB_KEY
    bl      mc_ed25519_from_seed

.Lcomp_persist_id:
    movs    r0, #0
5:  add     r2, r4, #NODE_OFF_PUB_KEY; ldrb r1, [r2, r0]; strb r1, [sp, r0]
    adds    r0, r0, #1; cmp r0, #32; blo 5b
    movs    r0, #0
6:  adds    r3, r0, #32; ldrb r1, [r4, r0]; strb r1, [sp, r3]
    adds    r0, r0, #1; cmp r0, #64; blo 6b

    ldr     r0, [r5, #BCFG_FLASH_ADDR]
    cmp     r0, #0
    beq     .Lcomp_id_ready
    /* Non-destructive guard: do not erase existing non-ASM user flash data! */
    ldr     r1, [r0, #0]
    adds    r1, r1, #1
    bne     .Lcomp_id_ready
    add     r1, r0, #8192
    add     r2, r0, #12288
    ldr     r0, =g_comp_flash_ops
    mov     r3, sp
    sub     sp, sp, #8
    movs    r6, #96
    str     r6, [sp, #0]
    bl      mc_storage_save_pair_safe
    add     sp, sp, #8

    ldr     r0, =g_comp_flash_ops
    ldr     r1, =g_log_st
    mov     r2, sp
    movs    r3, #96
    bl      mc_log_append_safe

.Lcomp_id_ready:
    /* Bring up real 2.4 GHz BLE (Nordic UART + LESC + MCRS Bonds) via SoftDevice S140!
     * (Safe no-op in QEMU sim or on boards without S140) */
    ldr     r0, =g_nrf_sim_flash_ptr
    ldr     r0, [r0]
    cmp     r0, #0
    bne     .Lcomp_ble_host_init
    ldrb    r0, [r5, #BCFG_BOARD_ID]
    cmp     r0, #BOARD_TECHO
    beq     .Lcomp_ble_host_init

    /* Load dedicated non-destructive BLE bond mirror (0x8A000 / 0x8B000) if present,
     * ensuring bonds paired while MCRS-LNT is active survive UF2 reflashes & reboots! */
    sub     sp, sp, #8
    movw    r0, #256
    str     r0, [sp, #0]
    ldr     r0, =g_comp_flash_ops
    ldr     r1, =0x0008A000
    ldr     r2, =0x0008B000
    ldr     r3, =g_plan_buf
    bl      mc_storage_load_pair_safe
    add     sp, sp, #8
    cmp     r0, #50
    blt     .Lcomp_ble_do_start
    cmp     r0, #200
    it      gt
    movgt   r0, #200
    ldr     r1, =g_comp_bonds_len
    str     r0, [r1]
    ldr     r1, =g_comp_bonds_buf
    ldr     r2, =g_plan_buf
    movs    r3, #0
0:  cmp     r3, r0
    bhs     .Lcomp_ble_do_start
    ldrb    r12, [r2, r3]
    strb    r12, [r1, r3]
    adds    r3, r3, #1
    b       0b

.Lcomp_ble_do_start:
    ldr     r1, =g_comp_ble_pin
    ldr     r1, [r1]
    cmp     r1, #0
    bne     1f
    ldrb    r0, [r5, #BCFG_BOARD_ID]
    cmp     r0, #BOARD_PROMICRO
    it      eq
    ldreq   r1, =123456
1:  sub     sp, sp, #8
    movs    r0, #0
    str     r0, [sp, #0]            /* is_ota = 0 ("MeshCore-<node_name>") */
    add     r0, r4, #NODE_OFF_NAME
    ldr     r2, =g_comp_bonds_buf
    ldr     r3, =g_comp_bonds_len
    ldr     r3, [r3]
    bl      sd_ble_start
    add     sp, sp, #8

.Lcomp_ble_host_init:
    /* Init BLE ATT/SMP tunnel host + TRNG PRNG seed */
    mov     r0, sp
    movs    r1, #8
    bl      hal_rng_fill
    ldr     r2, [sp, #0]
    ldr     r0, =1000000
    udiv    r1, r2, r0
    mls     r2, r1, r0, r2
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

    /* Read battery mV + initial CayenneLPP encoding + wake & render Companion UI */
    bl      hal_read_batt_mv
    strh    r0, [r4, #NODE_OFF_BATT_MV]
    sub     sp, sp, #8
    str     r0, [sp, #0]
    ldr     r0, =g_telem_buf
    movs    r1, #128
    movs    r2, #0
    movs    r3, #1
    bl      mc_lpp_add_volt
    add     sp, sp, #8

    bl      hal_display_init
    ldr     r0, =.Ls_disp_comp
    movs    r1, #13
    bl      hal_display_status

    /* Enable interactive OTA confirmation prompt on real display+button boards (not headless QEMU sim) */
    ldr     r0, =g_nrf_sim_flash_ptr
    ldr     r0, [r0]
    cmp     r0, #0
    bne     1f
    ldrb    r0, [r5, #BCFG_DISP_TYPE]
    cmp     r0, #0
    beq     1f
    ldrb    r0, [r5, #BCFG_BTN_PIN]
    cmp     r0, #0xFF
    beq     1f
    ldr     r0, =g_ui_ota_prompt_en
    movs    r1, #1
    str     r1, [r0]
1:

    /* Sync ScreenMode::Auto (60s timeout on OLED/TFT, always-on on E-Paper) & blit Home screen */
    ldr     r0, =g_comp_screen_dirty
    movs    r1, #1
    strb    r1, [r0]
    bl      hal_millis
    bl      _comp_refresh_ui

    /* Init SX1262 & start RX */
    add     r0, r4, #NODE_OFF_RADIO
    bl      sx1262_init
    cmp     r0, #0
    bne     .Lcomp_start_rx
    ldr     r0, =g_trial_boot
    ldr     r0, [r0]
    cmp     r0, #1
    bne     .Lcomp_start_rx
    ldr     r0, =g_fw_st
    bl      mc_fwstate_confirm
    /* Persist NO_TRIAL (0xFF) to flash Blob::OtaTrial so meshcore-rs / reboot sees confirmed! */
    ldrb    r0, [r5, #BCFG_BOARD_ID]
    ldr     r6, =0x000E2000
    cmp     r0, #BOARD_T096
    beq     1f
    cmp     r0, #BOARD_MESHPOCKET
    beq     1f
    cmp     r0, #BOARD_TECHO
    beq     2f
    b       3f
1:  ldr     r6, =0x00090000
    b       3f
2:  ldr     r0, =g_nrf_sim_flash_ptr
    ldr     r0, [r0]
    cmp     r0, #0
    beq     .Lcomp_start_rx
    ldr     r6, =0x01008000
3:  movw    r0, #256
    str     r0, [sp, #0]
    ldr     r0, =g_comp_flash_ops
    mov     r1, r6
    add     r2, r6, #0x1000
    ldr     r3, =g_plan_buf
    bl      mc_storage_load_pair_safe
    cmp     r0, #3
    bge     4f
    ldr     r3, =g_plan_buf
    movs    r1, #0
    strb    r1, [r3, #1]
    strb    r1, [r3, #2]
    movs    r0, #3
4:  ldr     r3, =g_plan_buf
    movs    r1, #0xFF
    strb    r1, [r3, #0]
    str     r0, [sp, #0]
    ldr     r0, =g_comp_flash_ops
    mov     r1, r6
    add     r2, r6, #0x1000
    bl      mc_storage_save_pair_safe

.Lcomp_start_rx:
    bl      sx1262_set_rx

    bl      hal_millis
    ldr     r1, =g_last_sec_ms
    str     r0, [r1]

/* --- Main Event Loop --- */
.Lcomp_loop:
    bl      hal_wdt_feed
    bl      hal_usbd_poll
    bl      hal_millis
    mov     r6, r0
    str     r6, [r4, #NODE_OFF_UPTIME_MS]
    mov     r0, r6
    bl      sd_ble_poll

    /* Immediate screen wakeup/redraw when BLE pairing passkey appears or clears! */
    ldr     r0, =g_ui_ble_redraw
    ldr     r1, [r0]
    cmp     r1, #0
    beq     .Lcomp_chk_bonds_save
    movs    r1, #0
    str     r1, [r0]
    mov     r0, r6
    bl      _comp_refresh_ui

.Lcomp_chk_bonds_save:
    /* Persist newly paired BLE LESC bonds to 0x8A000/0x8B000 mirror AND CompBlob::Bonds (+0x8000/+0x9000) */
    sub     sp, sp, #16
    add     r0, sp, #4
    bl      sd_ble_take_bonds_dirty
    cmp     r0, #0
    beq     2f
    str     r0, [sp, #8]            /* save byte_len */
    ldr     r1, =g_nrf_sim_flash_ptr
    ldr     r1, [r1]
    cmp     r1, #0
    bne     1f
    ldrb    r1, [r5, #BCFG_BOARD_ID]
    cmp     r1, #BOARD_TECHO
    beq     1f
    str     r0, [sp, #0]
    ldr     r0, =g_comp_flash_ops
    ldr     r1, =0x0008A000
    ldr     r2, =0x0008B000
    ldr     r3, [sp, #4]
    bl      mc_storage_save_pair_safe
1:  ldr     r1, =g_comp_mcrs_lent
    ldr     r1, [r1]
    cmp     r1, #0
    bne     2f
    ldr     r1, =g_comp_mcrs_base
    ldr     r1, [r1]
    cmp     r1, #0
    beq     2f
    ldr     r0, [sp, #8]
    str     r0, [sp, #0]
    ldr     r0, =g_comp_flash_ops
    add     r2, r1, #0x9000
    add     r1, r1, #0x8000
    ldr     r3, [sp, #4]
    bl      mc_storage_save_pair_safe
2:  add     sp, sp, #16

    /* Stream next contact frame if CMD_GET_CONTACTS iterator is active (paced to BLE TX FIFO!) */
    ldr     r0, =g_comp_reply_link
    ldr     r0, [r0]
    cmp     r0, #0
    beq     2f
    bl      sd_ble_tx_has_room
    cmp     r0, #0
    beq     .Lcomp_after_iter
2:  ldr     r0, =g_frm_out
    bl      mc_companion_poll_iter_frame
    cmp     r0, #0
    beq     .Lcomp_after_iter
    mov     r1, r0
    ldr     r0, =g_frm_out
    bl      _comp_send_reply

.Lcomp_after_iter:

    /* Poll user button -> Companion UI intent + render + ST7735/OLED blit */
    ldrb    r0, [r5, #BCFG_BTN_PIN]
    cmp     r0, #0xFF
    beq     .Lcomp_1hz
    bl      hal_gpio_read
    eor     r1, r0, #1
    ldr     r0, =g_ui_btn
    ldrb    r3, [r0, #BTN_OFF_IS_DOWN]
    push    {r1, r3}
    mov     r2, r6
    bl      mc_ui_btn_event
    pop     {r1, r3}
    cmp     r0, #0
    bne     .Lcomp_btn_act
    /* Button-down edge on a dark screen wakes it immediately (without advancing page on release) */
    cmp     r1, #0
    beq     .Lcomp_1hz
    cmp     r3, #0
    bne     .Lcomp_1hz
    ldr     r2, =g_ui_st
    ldrb    r3, [r2, #UI_OFF_MODE]
    cmp     r3, #2
    beq     .Lcomp_1hz
    cmp     r3, #1
    beq     .Lcomp_btn_wman
    ldr     r3, [r2, #UI_OFF_LIT_UNTIL]
    cmp     r6, r3
    blo     .Lcomp_1hz
    b       .Lcomp_btn_wake
.Lcomp_btn_wman:
    ldrb    r3, [r2, #UI_OFF_MANUAL_OFF]
    cmp     r3, #0
    bne     .Lcomp_btn_wake
    ldr     r3, [r2, #UI_OFF_LIT_UNTIL]
    cmp     r3, #0
    beq     .Lcomp_1hz
    cmp     r6, r3
    blo     .Lcomp_1hz
.Lcomp_btn_wake:
    movs    r3, #1
    strb    r3, [r2, #UI_OFF_WAKING]
    movs    r3, #0
    strb    r3, [r2, #UI_OFF_MANUAL_OFF]
    ldr     r3, =UI_SCREEN_TIMEOUT_MS
    adds    r3, r6, r3
    str     r3, [r2, #UI_OFF_LIT_UNTIL]
    mov     r0, r6
    bl      _comp_refresh_ui
    b       .Lcomp_1hz
.Lcomp_btn_act:
    mov     r1, r0
    ldr     r0, =g_ui_st
    movs    r2, #MC_ADV_TYPE_CHAT
    mov     r3, r6
    bl      mc_ui_handle_intent
    cmp     r0, #5                  /* Long-press on page 4 (GPS -> "Выкл GPS" / "Вкл GPS") */
    bne     0f
    ldr     r1, =g_ui_gps_valid
    ldrb    r2, [r1]
    ldr     r3, =g_comp_gps_en
    cmp     r2, #0xFF
    beq     .Lcomp_gps_on
    movs    r2, #0xFF
    strb    r2, [r1]
    movs    r2, #0
    strb    r2, [r3]
    b       2f
.Lcomp_gps_on:
    movs    r2, #0
    strb    r2, [r1]
    movs    r2, #1
    strb    r2, [r3]
    b       2f
0:  cmp     r0, #6                  /* Long-press on page 5 (OTA -> "Проверить" / "Перезагрузка") */
    bne     1f
    bl      _comp_apply_ota_if_ready
    mov     r0, r4
    ldr     r1, =g_ota_sess
    ldr     r2, =g_comp_tx_pkt
    bl      mc_companion_ota_check_trigger
    b       2f
1:  cmp     r0, #7                  /* Long-press on page 6 (Анонс) -> send Self-Advert + "Отправлено!" */
    bne     2f
    ldrh    r0, [r4, #NODE_OFF_FLAGS]
    orr     r0, r0, #0x0100
    strh    r0, [r4, #NODE_OFF_FLAGS]
    mov     r0, r4
    bl      mc_companion_note_advert
2:
    mov     r0, r6
    bl      _comp_refresh_ui

.Lcomp_1hz:
    ldr     r1, =g_last_sec_ms
    ldr     r2, [r1]
    subs    r3, r6, r2
    movw    r0, #1000
    cmp     r3, r0
    blo     .Lcomp_poll_rx
    add     r2, r2, r0
    str     r2, [r1]
    ldr     r0, [r4, #NODE_OFF_RTC_SEC]
    adds    r0, r0, #1
    str     r0, [r4, #NODE_OFF_RTC_SEC]
    ldr     r1, =g_unix_ms
    ldr     r2, [r1, #0]
    ldr     r3, [r1, #4]
    adds    r2, r2, #1000
    adc     r3, r3, #0
    str     r2, [r1, #0]
    str     r3, [r1, #4]

    /* Refresh battery CayenneLPP + coherent GPS UTC/coords */
    bl      hal_read_batt_mv
    strh    r0, [r4, #NODE_OFF_BATT_MV]
    sub     sp, sp, #8
    str     r0, [sp, #0]
    ldr     r0, =g_telem_buf
    movs    r1, #128
    movs    r2, #0
    movs    r3, #1
    bl      mc_lpp_add_volt
    add     sp, sp, #8

    ldr     r1, =g_ui_gps_valid
    ldrb    r2, [r1]
    cmp     r2, #0xFF
    beq     .Lcomp_1hz_ui
    ldr     r0, =g_gps_st
    mov     r1, r6
    bl      mc_gps_get_fresh_utc
    ldr     r1, =g_ui_gps_valid
    cmp     r0, #0
    bne     .Lcomp_gps_fresh
    movs    r2, #0
    strb    r2, [r1]
    b       .Lcomp_1hz_ui
.Lcomp_gps_fresh:
    movs    r2, #1
    strb    r2, [r1]
    str     r0, [r4, #NODE_OFF_RTC_SEC]
    mov     r0, r4
    movs    r1, #TIME_CLOCK_TRUSTED
    bl      mc_timesync_note_set
    ldr     r1, =g_gps_st
    ldr     r2, [r1, #0]; str r2, [r4, #NODE_OFF_LAT]
    ldr     r2, [r1, #4]; str r2, [r4, #NODE_OFF_LON]

.Lcomp_1hz_ui:
.Lcomp_do_ui:
    /* Render Companion UI (auto-off after 60s on OLED/TFT; unread tracked via g_ui_msg_seen) */
    mov     r0, r6
    bl      _comp_refresh_ui

.Lcomp_poll_rx:
    ldr     r0, =g_radio_buf
    movs    r1, #255
    add     r2, sp, #96
    add     r3, sp, #100
    bl      sx1262_poll_rx
    cmp     r0, #0
    ble     .Lcomp_poll_ser

    mov     r7, r0
    ldrb    r1, [sp, #100]
    rsbs    r1, r1, #0
    ldr     r0, =g_nf_st
    bl      mc_noise_floor_update

    /* Emit PUSH_CODE_LOG_RX_DATA (0x88) for every heard LoRa frame BEFORE SeenTable filter
     * so repeater echoes ("Heard N repeats") and RX Log reach the Companion app! */
    cmp     r7, #173
    bhi     .Lcomp_parse_rx
    ldr     r0, =g_frm_out
    movs    r1, #COMP_FRAME_OUT
    strb    r1, [r0, #0]
    adds    r1, r7, #3
    strb    r1, [r0, #1]
    movs    r1, #0
    strb    r1, [r0, #2]
    movs    r1, #PUSH_CODE_LOG_RX_DATA
    strb    r1, [r0, #3]
    ldrb    r1, [sp, #96]
    strb    r1, [r0, #4]
    ldrb    r1, [sp, #100]
    rsbs    r1, r1, #0
    strb    r1, [r0, #5]
    ldr     r2, =g_radio_buf
    movs    r3, #0
1:  ldrb    r1, [r2, r3]
    adds    r12, r0, #6
    strb    r1, [r12, r3]
    adds    r3, r3, #1
    cmp     r3, r7
    blo     1b
    adds    r1, r7, #6
    bl      _comp_send_push

.Lcomp_parse_rx:
    ldr     r0, =g_radio_buf
    mov     r1, r7
    ldr     r2, =g_pkt
    bl      mc_packet_parse
    cmp     r0, #0
    beq     .Lcomp_poll_ser

    ldr     r7, =g_pkt
    ldrb    r0, [sp, #96];  strb r0, [r7, #PKT_OFF_SNR]
    ldrb    r0, [sp, #100]; strb r0, [r7, #PKT_OFF_RSSI]

    /* Save incoming path_len BEFORE mc_mesh_route_rx appends our hop (when client_repeat is on!) */
    ldrb    r8, [r7, #PKT_OFF_PATH_LEN]

    mov     r0, r4
    mov     r1, r7
    bl      mc_mesh_route_rx
    cmp     r0, #ROUTE_DROP
    beq     .Lcomp_poll_ser
    mov     r5, r0                  /* save route action (ROUTE_LOCAL or ROUTE_FORWARD_*) */
    ldrb    r1, [r7, #PKT_OFF_PATH_LEN]
    lsls    r1, r1, #8
    orrs    r8, r8, r1              /* r8[7:0]=orig_path_len, r8[15:8]=fwd_path_len */
    uxtb    r0, r8
    strb    r0, [r7, #PKT_OFF_PATH_LEN]

.Lcl_rx_comp:
    /* Decrypt GRP_TXT / GRP_DATA / TXT_MSG / ADVERT / ACK / REQ / RESPONSE / PATH / TRACE */
    mov     r0, r4
    mov     r1, r7
    ldr     r2, =g_frm_out
    ldr     r3, =g_ack_pkt
    bl      mc_companion_rx_packet
    cmp     r0, #0
    bne     .Lcl_rx_push
    ldr     r1, =g_comp_ts_dirty
    ldrb    r0, [r1]
    cmp     r0, #0
    beq     .Lcl_chk_auto_ack
    movs    r0, #0
    strb    r0, [r1]
    b       .Lcl_rx_ui

.Lcl_rx_push:
    mov     r1, r0
    ldr     r0, =g_frm_out
    bl      _comp_send_push

.Lcl_rx_ui:
    mov     r0, r6
    bl      _comp_refresh_ui

.Lcl_chk_auto_ack:
    ldr     r7, =g_ack_pkt
    ldrh    r0, [r7, #PKT_OFF_PAYLOAD_LEN]
    cmp     r0, #0
    beq     .Lcl_chk_client_fwd
    movs    r0, #200                /* TXT_ACK_DELAY = 200 ms */
    bl      hal_delay_ms
    mov     r0, r7
    bl      _comp_tx_packet

.Lcl_chk_client_fwd:
    /* If client_repeat is enabled and mc_mesh_route_rx returned ROUTE_FORWARD_*, forward g_pkt! */
    cmp     r5, #ROUTE_FORWARD_FLOOD
    blo     .Lcl_rx_restore_r5
    ldr     r7, =g_pkt
    lsrs    r0, r8, #8
    strb    r0, [r7, #PKT_OFF_PATH_LEN]
    movs    r0, #50
    bl      hal_delay_ms
    mov     r0, r7
    bl      _comp_tx_packet
.Lcl_rx_restore_r5:
    ldr     r5, =board_config

.Lcomp_poll_ser:
    /* Poll incoming over-the-air BLE NUS command frames first */
    ldr     r0, =g_frm_in
    adds    r0, r0, #3
    movs    r1, #244
    bl      sd_ble_recv_frame
    cmp     r0, #0
    beq     .Lcomp_poll_usb_ser
    ldr     r1, =g_frm_in
    movs    r2, #COMP_FRAME_IN
    strb    r2, [r1, #0]
    strb    r0, [r1, #1]
    lsrs    r2, r0, #8
    strb    r2, [r1, #2]
    ldr     r1, =g_frm_need
    str     r0, [r1]
    ldr     r1, =g_comp_reply_link
    movs    r0, #1
    str     r0, [r1]
    bl      _comp_dispatch_frame
    b       .Lcomp_poll_ser

.Lcomp_poll_usb_ser:
    bl      hal_serial_read_byte
    cmp     r0, #0
    bge     .Lcomp_ser_got_byte

    /* 400 ms inter-byte timeout resets torn '<' / '$' parser state (per ota_app.py!) */
    ldr     r1, =g_frm_state
    ldr     r2, [r1]
    ldr     r7, =g_line_len
    ldr     r3, [r7]
    orrs    r2, r2, r3
    beq     .Lcomp_flags
    ldr     r2, =g_frm_last_ms
    ldr     r2, [r2]
    subs    r2, r6, r2
    cmp     r2, #400
    blo     .Lcomp_flags
    movs    r2, #0
    str     r2, [r1]
    str     r2, [r7]
    b       .Lcomp_flags

.Lcomp_ser_got_byte:
    ldr     r1, =g_frm_last_ms
    str     r6, [r1]

    ldr     r1, =g_frm_state
    ldr     r2, [r1]
    cmp     r2, #0
    bne     .Lcs_frm_byte

    ldr     r7, =g_line_len
    ldr     r3, [r7]
    cmp     r3, #0
    bne     .Lcs_nmea_byte
    cmp     r0, #COMP_FRAME_IN
    beq     .Lcs_start_bin
    cmp     r0, #'$'
    beq     .Lcs_nmea_byte
    b       .Lcomp_poll_ser

.Lcs_start_bin:
    ldr     r2, =g_frm_in
    strb    r0, [r2, #0]
    movs    r0, #1
    str     r0, [r1]
    b       .Lcomp_poll_ser

.Lcs_frm_byte:
    ldr     r7, =g_frm_in
    cmp     r2, #1
    bne     1f
    strb    r0, [r7, #1]
    ldr     r3, =g_frm_need; str r0, [r3]
    movs    r0, #2; str r0, [r1]
    b       .Lcomp_poll_ser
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
    b       .Lcomp_poll_ser
2:
    ldr     r3, =g_frm_pos
    ldr     r12, [r3]
    strb    r0, [r7, r12]
    adds    r12, r12, #1
    str     r12, [r3]
    ldr     r0, =g_frm_need; ldr r0, [r0]; adds r0, r0, #3
    cmp     r12, r0
    blo     .Lcomp_poll_ser
    movs    r0, #0; str r0, [r1]
    ldr     r1, =g_comp_reply_link
    str     r0, [r1]
    bl      _comp_dispatch_frame
    b       .Lcomp_flags
3:
    movs    r0, #0; str r0, [r1]
    b       .Lcomp_poll_ser

.Lcs_nmea_byte:
    cmp     r0, #'\r'
    beq     .Lcs_exec_line
    cmp     r0, #'\n'
    beq     .Lcs_exec_line
    cmp     r3, #126
    bhs     .Lcomp_poll_ser
    ldr     r1, =g_line_buf
    strb    r0, [r1, r3]
    adds    r3, r3, #1
    str     r3, [r7]
    b       .Lcomp_poll_ser

.Lcs_exec_line:
    cmp     r3, #0
    beq     .Lcomp_poll_ser
    movs    r0, #0
    str     r0, [r7]
    ldr     r1, =g_line_buf
    ldrb    r0, [r1, #0]
    cmp     r0, #'$'
    bne     .Lcomp_poll_ser
    ldr     r0, =g_gps_st
    mov     r2, r3
    mov     r3, r6
    bl      mc_gps_parse_nmea
    b       .Lcomp_poll_ser

.Lcomp_flags:
    /* 0. Poll Companion OTA check / Advert feedback & TimeSync auto-request timer */
    mov     r0, r4
    bl      mc_companion_ota_check_poll
    ldrh    r0, [r4, #NODE_OFF_FLAGS]
    tst     r0, #NODE_FLAG_TX_PENDING
    bne     1f
    mov     r0, r4
    ldr     r1, =g_comp_tx_pkt
    bl      mc_timesync_poll
    cbz     r0, 1f
    ldrh    r0, [r4, #NODE_OFF_FLAGS]
    orr     r0, r0, #NODE_FLAG_TX_PENDING
    strh    r0, [r4, #NODE_OFF_FLAGS]
1:  ldr     r1, =g_comp_ts_dirty
    ldrb    r0, [r1]
    ldr     r2, =g_comp_screen_dirty
    ldrb    r3, [r2]
    orrs    r0, r0, r3
    cbz     r0, 2f
    movs    r0, #0
    strb    r0, [r1]
    mov     r0, r6
    bl      _comp_refresh_ui
2:
    /* 1. Live radio retune (CMD_SET_RADIO_PARAMS / CMD_SET_RADIO_TX_POWER) */
    ldrh    r0, [r4, #NODE_OFF_FLAGS]
    tst     r0, #NODE_FLAG_RADIO_DIRTY
    beq     .Lcomp_chk_tx_pkt
    bic     r0, r0, #NODE_FLAG_RADIO_DIRTY
    strh    r0, [r4, #NODE_OFF_FLAGS]
    add     r0, r4, #NODE_OFF_RADIO
    bl      sx1262_init
    bl      sx1262_set_rx

.Lcomp_chk_tx_pkt:
    /* 2. Pending outbound message packet (CMD_SEND_CHANNEL_TXT_MSG / CMD_SEND_TXT_MSG) */
    ldrh    r0, [r4, #NODE_OFF_FLAGS]
    tst     r0, #NODE_FLAG_TX_PENDING
    beq     .Lcomp_chk_advert
    bic     r0, r0, #NODE_FLAG_TX_PENDING
    strh    r0, [r4, #NODE_OFF_FLAGS]
    ldr     r0, =g_comp_tx_pkt
    bl      _comp_tx_packet

.Lcomp_chk_advert:
    /* 3. Pending Self-Advert (CMD_SEND_SELF_ADVERT / UI button) */
    ldrh    r0, [r4, #NODE_OFF_FLAGS]
    tst     r0, #NODE_FLAG_ADVERT
    beq     .Lcomp_chk_reboot
    bic     r0, r0, #NODE_FLAG_ADVERT
    strh    r0, [r4, #NODE_OFF_FLAGS]
    mov     r0, r4
    ldr     r1, =g_pkt
    bl      mc_advert_build_packet
    sub     sp, sp, #16
    ldr     r0, =g_pkt
    mov     r1, sp
    bl      mc_packet_hash
    add     r0, r4, #NODE_OFF_SEEN
    mov     r1, sp
    bl      mc_seen_check_add
    add     sp, sp, #16
    ldr     r0, =g_pkt
    bl      _comp_tx_packet

.Lcomp_chk_reboot:
    ldrh    r0, [r4, #NODE_OFF_FLAGS]
    tst     r0, #0x0200
    beq     .Lcomp_sleep
    bl      sd_ble_stop
    bl      hal_reboot

.Lcomp_sleep:
    bl      hal_sleep_wfe
    b       .Lcomp_loop
    .size app_main, . - app_main

    .global HardFault_Handler
    .type HardFault_Handler, %function
    .thumb_func
HardFault_Handler:
    b       hal_reboot
    .size HardFault_Handler, . - HardFault_Handler

    .section .rodata
.Ls_def_name:
    .asciz "MeshCore-Comp"
.Ls_t096_name:
    .asciz "T096-ASM"
.Ls_reg_eu:
    .asciz "#Europe"
.Ls_disp_comp:
    .asciz "COMP v1.18-rs"
.Ls_banner_comp:
    .asciz "MeshCore Companion ASM Ready (BLE+OTA+MCRS)\r\n"
