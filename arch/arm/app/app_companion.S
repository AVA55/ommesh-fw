/* ============================================================================
 * MeshCore Pure ARM Thumb-2 — Bare-Metal nRF52840 Companion Application (v14)
 * ============================================================================ */
    .syntax unified
    .thumb
    .include "meshcore_consts.inc"

    .equ BCFG_BOARD_ID,         0
    .equ BCFG_RADIO_FLAGS,      1
    .equ BCFG_TX_POWER,         2

    .bss
    .align 2
    .global g_node_state
g_node_state:   .space NODE_STRUCT_SIZE
g_pkt:          .space PKT_STRUCT_SIZE
g_radio_buf:    .space 264
g_frm_in:       .space 264
g_frm_out:      .space 264
g_frm_state:    .word 0             /* 0=wait '<', 1=len_lo, 2=len_hi, 3=body */
g_frm_need:     .word 0
g_frm_pos:      .word 0
g_last_sec_ms:  .word 0

    .text

/* Helper: transmit Packet *pkt (r0) over SX1262 and return to RX */
    .type _comp_tx_packet, %function
    .thumb_func
_comp_tx_packet:
    push    {r4-r5, lr}
    ldr     r4, =g_radio_buf
    mov     r1, r4
    bl      mc_packet_encode
    cmp     r0, #0
    ble     1f
    mov     r5, r0
    movs    r0, #1
    bl      hal_led_set
    ldr     r0, =g_radio_buf
    mov     r1, r5
    bl      sx1262_tx
    cmp     r0, #0
    bne     2f
    ldr     r1, =g_node_state
    ldr     r2, [r1, #NODE_OFF_TX_COUNT]
    adds    r2, r2, #1
    str     r2, [r1, #NODE_OFF_TX_COUNT]
2:
    bl      sx1262_set_rx
    movs    r0, #0
    bl      hal_led_set
1:
    pop     {r4-r5, pc}


/* ============================================================================
 * void app_main() — Companion Firmware Entry & Main Loop
 * ============================================================================ */
    .global app_main
    .type app_main, %function
    .thumb_func
app_main:
    push    {r4-r7, lr}
    sub     sp, sp, #44             /* sp+0..31: seed32 / arg5, sp+32: snr, sp+36: rssi */

    /* Zero NodeState */
    ldr     r4, =g_node_state
    mov     r0, r4
    movw    r1, #NODE_STRUCT_SIZE
    movs    r2, #0
1:
    strb    r2, [r0], #1
    subs    r1, r1, #1
    bne     1b

    /* Populate companion defaults from board_config */
    ldr     r5, =board_config
    ldrb    r0, [r5, #BCFG_BOARD_ID]
    strb    r0, [r4, #NODE_OFF_BOARD_ID]
    movs    r0, #MC_ADV_TYPE_CHAT
    strb    r0, [r4, #NODE_OFF_ROLE]
    movs    r0, #64
    strb    r0, [r4, #NODE_OFF_MAX_HOPS]
    movs    r0, #10
    strb    r0, [r4, #NODE_OFF_TX_DELAY]
    movs    r0, #0                  /* repeat_enabled = 0 for companion */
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

    ldr     r0, =.Ls_comp_name
    add     r1, r4, #NODE_OFF_NAME
2:
    ldrb    r2, [r0], #1
    strb    r2, [r1], #1
    cmp     r2, #0
    bne     2b

    /* Optional SoftDevice S140 BLE hook (safe no-op if absent/T-Echo) */
    bl      sd_ble_init_hook

    /* Generate Ed25519 identity from hardware TRNG */
    mov     r0, sp
    movs    r1, #MC_SEED_SIZE
    bl      hal_rng_fill
    mov     r0, sp
    add     r1, r4, #NODE_OFF_PRV_KEY
    add     r2, r4, #NODE_OFF_PUB_KEY
    bl      mc_ed25519_from_seed

    /* Read battery mV */
    bl      hal_read_batt_mv
    strh    r0, [r4, #NODE_OFF_BATT_MV]

    /* Init serial & display */
    bl      hal_serial_init
    bl      hal_display_init
    ldr     r0, =.Ls_disp_comp
    movs    r1, #13
    bl      hal_display_status

    /* Init SX1262 radio & enter continuous RX */
    add     r0, r4, #NODE_OFF_RADIO
    bl      sx1262_init
    bl      sx1262_set_rx

    bl      hal_millis
    ldr     r1, =g_last_sec_ms
    str     r0, [r1]

/* --- Companion Main Loop --- */
.Lcomp_loop:
    bl      hal_wdt_feed

    /* 1 Hz clock & battery refresh */
    bl      hal_millis
    mov     r6, r0
    str     r6, [r4, #NODE_OFF_UPTIME_MS]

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

.Lcomp_poll_rx:
    /* Poll SX1262 for incoming packet */
    ldr     r0, =g_radio_buf
    movs    r1, #255
    add     r2, sp, #32
    add     r3, sp, #36
    bl      sx1262_poll_rx
    cmp     r0, #0
    ble     .Lcomp_poll_ser

    mov     r1, r0
    ldr     r0, =g_radio_buf
    ldr     r2, =g_pkt
    bl      mc_packet_parse
    cmp     r0, #0
    beq     .Lcomp_poll_ser

    ldr     r5, =g_pkt
    ldrb    r0, [sp, #32]; strb r0, [r5, #PKT_OFF_SNR]
    ldrb    r0, [sp, #36]; strb r0, [r5, #PKT_OFF_RSSI]
    mov     r0, r4
    mov     r1, r5
    bl      mc_mesh_route_rx
    cmp     r0, #ROUTE_FORWARD_FLOOD
    blo     .Lcomp_poll_ser
    mov     r0, r5
    bl      _comp_tx_packet

.Lcomp_poll_ser:
    /* Incremental MeshCore v14 binary frame parser ('<' + len_lo + len_hi + body) */
    bl      hal_serial_read_byte
    cmp     r0, #0
    blt     .Lcomp_flags

    ldr     r5, =g_frm_state
    ldr     r6, [r5]
    ldr     r7, =g_frm_in

    cmp     r6, #0
    beq     .Lfs_hdr
    cmp     r6, #1
    beq     .Lfs_lo
    cmp     r6, #2
    beq     .Lfs_hi
    b       .Lfs_body

.Lfs_hdr:
    cmp     r0, #COMP_FRAME_IN
    bne     .Lcomp_poll_ser
    strb    r0, [r7, #0]
    movs    r1, #1
    str     r1, [r5]
    b       .Lcomp_poll_ser

.Lfs_lo:
    strb    r0, [r7, #1]
    ldr     r1, =g_frm_need
    str     r0, [r1]
    movs    r1, #2
    str     r1, [r5]
    b       .Lcomp_poll_ser

.Lfs_hi:
    strb    r0, [r7, #2]
    ldr     r1, =g_frm_need
    ldr     r2, [r1]
    orr     r2, r2, r0, lsl #8
    cmp     r2, #0
    beq     .Lfs_reset
    cmp     r2, #256
    bhi     .Lfs_reset
    str     r2, [r1]
    ldr     r1, =g_frm_pos
    movs    r2, #3
    str     r2, [r1]
    movs    r1, #3
    str     r1, [r5]
    b       .Lcomp_poll_ser

.Lfs_body:
    ldr     r1, =g_frm_pos
    ldr     r2, [r1]
    strb    r0, [r7, r2]
    adds    r2, r2, #1
    str     r2, [r1]

    ldr     r1, =g_frm_need
    ldr     r3, [r1]
    adds    r3, r3, #3
    cmp     r2, r3
    blo     .Lcomp_poll_ser

    /* Full frame collected -> dispatch mc_companion_handle_frame */
    movs    r0, #0
    str     r0, [r5]                /* reset state */

    movw    r0, #260
    str     r0, [sp, #0]            /* out_cap */
    mov     r0, r4
    mov     r1, r7                  /* in_frame */
    mov     r2, r3                  /* in_len */
    ldr     r3, =g_frm_out
    bl      mc_companion_handle_frame
    cmp     r0, #0
    beq     .Lcomp_flags
    mov     r1, r0
    ldr     r0, =g_frm_out
    bl      hal_serial_write
    b       .Lcomp_flags

.Lfs_reset:
    movs    r0, #0
    str     r0, [r5]
    b       .Lcomp_poll_ser

.Lcomp_flags:
    /* Handle pending self-advert (bit 8) or reboot (bit 9) */
    ldrh    r0, [r4, #NODE_OFF_FLAGS]
    tst     r0, #0x0100
    beq     .Lcomp_chk_rbt
    bic     r0, r0, #0x0100
    strh    r0, [r4, #NODE_OFF_FLAGS]
    mov     r0, r4
    ldr     r1, =g_pkt
    bl      mc_advert_build_packet
    ldr     r0, =g_pkt
    bl      _comp_tx_packet

.Lcomp_chk_rbt:
    ldrh    r0, [r4, #NODE_OFF_FLAGS]
    tst     r0, #0x0200
    beq     .Lcomp_sleep
    movs    r0, #50
    bl      hal_delay_ms
    bl      hal_reboot

.Lcomp_sleep:
    vmrs    r0, fpscr
    bic     r0, r0, #0x9F
    vmsr    fpscr, r0
    dsb
    wfe
    b       .Lcomp_loop
    .size app_main, . - app_main

    .section .rodata
.Ls_comp_name:  .asciz "MeshCore-Comp"
.Ls_disp_comp:  .asciz "MeshCore Comp"
