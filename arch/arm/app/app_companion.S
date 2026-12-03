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
    .equ BCFG_BTN_PIN,          20
    .equ BCFG_FLASH_ADDR,       48
    .equ BCFG_FLASH_SIZE,       52

    .equ SD_APP_VECTORS,        0x00026000
    .equ LFS_UPSTREAM_ADDR,     0x000ED000
    .equ LFS_UPSTREAM_SIZE,     0x00007000
    .equ FLASH_LOG_BYTES,       16384
    .equ BLE_OFF_PRNG_STATE,    76
    .equ UI_INTENT_NEXT,        1
    .equ UI_OFF_UNREAD,         3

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

    .type _comp_fl_read, %function
    .thumb_func
_comp_fl_read:
    /* (ctx=r0, addr=r1, out=r2, len=r3) -> 0=ok, 1=err */
    push    {r4, lr}
    cmp     r1, #0
    beq     1f
    mov     r0, r1
    mov     r1, r2
    mov     r2, r3
    bl      hal_flash_read
    movs    r0, #0
    pop     {r4, pc}
1:
    movs    r0, #1
    pop     {r4, pc}

    .type _comp_fl_write, %function
    .thumb_func
_comp_fl_write:
    push    {r4, lr}
    cmp     r1, #0
    beq     1f
    mov     r0, r1
    mov     r1, r2
    mov     r2, r3
    bl      hal_flash_write
    movs    r0, #0
    pop     {r4, pc}
1:
    movs    r0, #1
    pop     {r4, pc}

    .type _comp_fl_erase, %function
    .thumb_func
_comp_fl_erase:
    /* (ctx=r0, addr=r1, len=r2) -> 0=ok, 1=err */
    push    {r4-r5, lr}
    cmp     r1, #0
    beq     2f
    mov     r4, r1
    mov     r5, r2
1:
    cmp     r5, #0
    ble     3f
    mov     r0, r4
    bl      hal_flash_erase_page
    add     r4, r4, #OTA_SECTOR_SIZE
    subs    r5, r5, #OTA_SECTOR_SIZE
    b       1b
3:
    movs    r0, #0
    pop     {r4-r5, pc}
2:
    movs    r0, #1
    pop     {r4-r5, pc}

    .type _comp_ota_cap, %function
    .thumb_func
_comp_ota_cap:
    ldr     r0, [r0, #BCFG_FLASH_SIZE]
    cmp     r0, #FLASH_LOG_BYTES
    bls     1f
    subs    r0, r0, #FLASH_LOG_BYTES
    bx      lr
1:
    movs    r0, #0
    bx      lr

    .type _comp_ota_erase, %function
    .thumb_func
_comp_ota_erase:
    push    {r4-r6, lr}
    ldr     r4, [r0, #BCFG_FLASH_ADDR]
    ldr     r5, [r0, #BCFG_FLASH_SIZE]
    cmp     r5, #FLASH_LOG_BYTES
    bls     9f
    subs    r5, r5, #FLASH_LOG_BYTES
    add     r6, r1, r2
    cmp     r6, r5
    bhi     9f
    add     r4, r4, #FLASH_LOG_BYTES
    add     r4, r4, r1
    mov     r5, r2
1:
    cmp     r5, #0
    ble     2f
    mov     r0, r4
    bl      hal_flash_erase_page
    add     r4, r4, #OTA_SECTOR_SIZE
    subs    r5, r5, #OTA_SECTOR_SIZE
    b       1b
2:
    movs    r0, #1
    pop     {r4-r6, pc}
9:
    movs    r0, #0
    pop     {r4-r6, pc}

    .type _comp_ota_write, %function
    .thumb_func
_comp_ota_write:
    push    {r4-r6, lr}
    ldr     r4, [r0, #BCFG_FLASH_ADDR]
    ldr     r5, [r0, #BCFG_FLASH_SIZE]
    cmp     r5, #FLASH_LOG_BYTES
    bls     9f
    subs    r5, r5, #FLASH_LOG_BYTES
    add     r6, r1, r3
    cmp     r6, r5
    bhi     9f
    add     r4, r4, #FLASH_LOG_BYTES
    add     r0, r4, r1
    mov     r1, r2
    mov     r2, r3
    bl      hal_flash_write
    movs    r0, #1
    pop     {r4-r6, pc}
9:
    movs    r0, #0
    pop     {r4-r6, pc}

    .type _comp_ota_read, %function
    .thumb_func
_comp_ota_read:
    push    {r4-r6, lr}
    ldr     r4, [r0, #BCFG_FLASH_ADDR]
    ldr     r5, [r0, #BCFG_FLASH_SIZE]
    cmp     r5, #FLASH_LOG_BYTES
    bls     9f
    subs    r5, r5, #FLASH_LOG_BYTES
    add     r6, r1, r3
    cmp     r6, r5
    bhi     9f
    add     r4, r4, #FLASH_LOG_BYTES
    add     r0, r4, r1
    mov     r1, r2
    mov     r2, r3
    bl      hal_flash_read
    movs    r0, #1
    pop     {r4-r6, pc}
9:
    movs    r0, #0
    pop     {r4-r6, pc}

    .type _comp_ota_activate, %function
    .thumb_func
_comp_ota_activate:
    push    {r4-r6, lr}
    sub     sp, sp, #16
    mov     r4, r0
    mov     r5, r1
    ldr     r6, [r4, #BCFG_FLASH_ADDR]
    add     r6, r6, #FLASH_LOG_BYTES

    mov     r0, #OTA_SECTOR_SIZE
    str     r0, [sp, #0]
    ldr     r0, =g_plan_buf
    str     r0, [sp, #4]
    movw    r0, #4160
    str     r0, [sp, #8]
    ldr     r0, =SD_APP_VECTORS
    mov     r1, r5
    mov     r2, r6
    mov     r3, r5
    bl      mc_inplace_build_plan

    mov     r0, #OTA_SECTOR_SIZE
    str     r0, [sp, #0]
    ldr     r0, =g_plan_buf
    str     r0, [sp, #4]
    movw    r0, #4160
    str     r0, [sp, #8]
    ldr     r0, =SD_APP_VECTORS
    mov     r1, r5
    mov     r2, r6
    mov     r3, r5
    bl      mc_inplace_reverse_plan

    ldr     r0, =g_fw_st
    movs    r1, #1
    strb    r1, [r0, #0]
    bl      mc_fwstate_boot_trial

    movs    r0, #OTA_ERR_OK
    add     sp, sp, #16
    pop     {r4-r6, pc}

    .type _comp_ota_run_cap, %function
    .thumb_func
_comp_ota_run_cap:
    ldr     r0, =65536
    bx      lr

    .type _comp_ota_run_read, %function
    .thumb_func
_comp_ota_run_read:
    push    {r4, lr}
    ldr     r4, =SD_APP_VECTORS
    add     r0, r4, r1
    mov     r1, r2
    mov     r2, r3
    bl      hal_flash_read
    movs    r0, #1
    pop     {r4, pc}

    .type _comp_ota_fmt, %function
    .thumb_func
_comp_ota_fmt:
    movs    r0, #0
    bx      lr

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

    /* Shared duty-cycle check before TX */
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
    cmp     r0, #0
    bne     .Lctx_done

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

    /* 0xF0..0xF6 -> OTA requests */
    cmp     r7, #REQ_TYPE_OTA_BEGIN
    blo     .Lcdf_chk_ble
    cmp     r7, #REQ_TYPE_OTA_MANIFEST
    bhi     .Lcdf_chk_ble
    adds    r0, r5, #3
    str     r0, [sp, #0]
    movw    r0, #256
    str     r0, [sp, #4]
    ldr     r0, =g_ota_sess
    mov     r1, r7
    adds    r2, r4, #4
    subs    r3, r6, #1
    bl      mc_ota_handle_req
    b       .Lcdf_wrap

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
    bl      hal_serial_write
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
    bl      hal_serial_write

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

    /* Trial boot FSM (#29) + Crash log inspection */
    ldr     r0, =g_fw_st
    bl      mc_fwstate_boot_trial
    ldr     r1, =g_trial_boot
    str     r0, [r1]
    cmp     r0, #2
    bne     .Lcomp_chk_crash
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
    /* Init BLE ATT/SMP host + TRNG PRNG seed (bare-metal: no SoftDevice MWU trap) */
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

    /* Set UI_MODE_MANUAL (always lit) and blit initial Companion Home screen */
    ldr     r0, =g_ui_st
    movs    r1, #1
    strb    r1, [r0, #0]
    bl      hal_millis
    mov     r2, r0
    ldr     r0, =g_ui_st
    mov     r1, r4
    ldr     r3, =g_ui_fb
    bl      mc_ui_render
    ldr     r0, =g_ui_fb
    bl      hal_display_blit_1bit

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

.Lcomp_start_rx:
    bl      sx1262_set_rx

    bl      hal_millis
    ldr     r1, =g_last_sec_ms
    str     r0, [r1]

/* --- Main Event Loop --- */
.Lcomp_loop:
    bl      hal_wdt_feed
    bl      hal_usbd_poll

    /* Stream next contact frame if CMD_GET_CONTACTS iterator is active */
    ldr     r0, =g_frm_out
    bl      mc_companion_poll_iter_frame
    cmp     r0, #0
    beq     .Lcomp_after_iter
    mov     r1, r0
    ldr     r0, =g_frm_out
    bl      hal_serial_write

.Lcomp_after_iter:
    bl      hal_millis
    mov     r6, r0
    str     r6, [r4, #NODE_OFF_UPTIME_MS]

    /* Poll user button -> Companion UI intent + render + ST7735/OLED blit */
    ldrb    r0, [r5, #BCFG_BTN_PIN]
    cmp     r0, #0xFF
    beq     .Lcomp_1hz
    bl      hal_gpio_read
    eor     r1, r0, #1
    ldr     r0, =g_ui_btn
    mov     r2, r6
    bl      mc_ui_btn_event
    cmp     r0, #0
    beq     .Lcomp_1hz
    mov     r1, r0
    ldr     r0, =g_ui_st
    movs    r2, #MC_ADV_TYPE_CHAT
    mov     r3, r6
    bl      mc_ui_handle_intent
    cmp     r0, #6                  /* Long-press on page 5 (АДВЕРТ) -> send Self-Advert! */
    bne     1f
    ldrh    r0, [r4, #NODE_OFF_FLAGS]
    orr     r0, r0, #0x0100
    strh    r0, [r4, #NODE_OFF_FLAGS]
1:
    ldr     r0, =g_ui_st
    mov     r1, r4
    mov     r2, r6
    ldr     r3, =g_ui_fb
    bl      mc_ui_render
    ldr     r0, =g_ui_fb
    bl      hal_display_blit_1bit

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

    ldr     r0, =g_gps_st
    mov     r1, r6
    bl      mc_gps_get_fresh_utc
    cmp     r0, #0
    beq     .Lcomp_1hz_ui
    str     r0, [r4, #NODE_OFF_RTC_SEC]
    ldr     r1, =g_gps_st
    ldr     r2, [r1, #0]; str r2, [r4, #NODE_OFF_LAT]
    ldr     r2, [r1, #4]; str r2, [r4, #NODE_OFF_LON]

.Lcomp_1hz_ui:
.Lcomp_do_ui:
    /* Sync unread message badge on UI with RX queue count */
    ldr     r0, =g_msgq_count
    ldr     r0, [r0]
    cmp     r0, #255
    it      hi
    movhi   r0, #255
    ldr     r1, =g_ui_st
    strb    r0, [r1, #UI_OFF_UNREAD]

    ldr     r0, =g_ui_st
    mov     r1, r4
    mov     r2, r6
    ldr     r3, =g_ui_fb
    bl      mc_ui_render
    cmp     r0, #0
    beq     .Lcomp_poll_rx
    ldr     r0, =g_ui_fb
    bl      hal_display_blit_1bit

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

    ldr     r0, =g_radio_buf
    mov     r1, r7
    ldr     r2, =g_pkt
    bl      mc_packet_parse
    cmp     r0, #0
    beq     .Lcomp_poll_ser

    ldr     r7, =g_pkt
    ldrb    r0, [sp, #96];  strb r0, [r7, #PKT_OFF_SNR]
    ldrb    r0, [sp, #100]; strb r0, [r7, #PKT_OFF_RSSI]

    mov     r0, r4
    mov     r1, r7
    bl      mc_mesh_route_rx
    cmp     r0, #ROUTE_LOCAL
    bne     .Lcomp_poll_ser

    /* Handle TimeSync ANON_REQ beacons if present */
    ldrb    r0, [r7, #PKT_OFF_HEADER]
    lsrs    r0, r0, #MC_PH_TYPE_SHIFT
    ands    r0, r0, #MC_PH_TYPE_MASK
    cmp     r0, #MC_PT_ANON_REQ
    bne     .Lcl_rx_comp
    ldrh    r1, [r7, #PKT_OFF_PAYLOAD_LEN]
    cmp     r1, #TIME_TOKEN_LEN
    blo     .Lcl_rx_comp
    sub     sp, sp, #8
    movs    r0, #0
    str     r0, [sp, #0]
    ldr     r0, =g_unix_ms
    add     r1, r7, #PKT_OFF_PAYLOAD
    add     r2, r4, #NODE_OFF_PUB_KEY
    movs    r3, #0
    bl      mc_timesync_apply
    add     sp, sp, #8

.Lcl_rx_comp:
    /* Decrypt GRP_TXT / TXT_MSG / ADVERT / ACK, push async frame, and auto-ACK DMs */
    mov     r0, r4
    mov     r1, r7
    ldr     r2, =g_frm_out
    ldr     r3, =g_ack_pkt
    bl      mc_companion_rx_packet
    cmp     r0, #0
    beq     .Lcl_chk_auto_ack

    mov     r1, r0
    ldr     r0, =g_frm_out
    bl      hal_serial_write

    /* Refresh unread count & ST7735 screen immediately on new RX event */
    ldr     r0, =g_msgq_count
    ldr     r0, [r0]
    cmp     r0, #255; it hi; movhi r0, #255
    ldr     r1, =g_ui_st
    strb    r0, [r1, #UI_OFF_UNREAD]
    ldr     r0, =g_ui_st
    mov     r1, r4
    mov     r2, r6
    ldr     r3, =g_ui_fb
    bl      mc_ui_render
    cmp     r0, #0
    beq     .Lcl_chk_auto_ack
    ldr     r0, =g_ui_fb
    bl      hal_display_blit_1bit

.Lcl_chk_auto_ack:
    ldr     r7, =g_ack_pkt
    ldrh    r0, [r7, #PKT_OFF_PAYLOAD_LEN]
    cbz     r0, .Lcomp_poll_ser
    movs    r0, #200                /* TXT_ACK_DELAY = 200 ms */
    bl      hal_delay_ms
    mov     r0, r7
    bl      _comp_tx_packet

.Lcomp_poll_ser:
    bl      hal_serial_read_byte
    cmp     r0, #0
    blt     .Lcomp_flags

    ldr     r1, =g_frm_state
    ldr     r2, [r1]
    cmp     r2, #0
    bne     .Lcs_frm_byte

    ldr     r7, =g_line_len
    ldr     r3, [r7]
    cmp     r3, #0
    bne     .Lcs_nmea_byte
    cmp     r0, #COMP_FRAME_IN
    bne     .Lcs_nmea_byte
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
    bl      _comp_dispatch_frame
    ldr     r0, =g_msgq_count
    ldr     r0, [r0]
    cmp     r0, #255; it hi; movhi r0, #255
    ldr     r1, =g_ui_st
    strb    r0, [r1, #UI_OFF_UNREAD]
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
    bl      hal_reboot

.Lcomp_sleep:
    bl      hal_sleep_wfe
    b       .Lcomp_loop
    .size app_main, . - app_main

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
