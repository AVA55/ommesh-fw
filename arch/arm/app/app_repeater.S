/* ============================================================================
 * MeshCore Pure ARM Thumb-2 — Bare-Metal nRF52840 Repeater Application
 * ============================================================================ */
    .syntax unified
    .thumb
    .include "meshcore_consts.inc"

    .equ BCFG_BOARD_ID,         0
    .equ BCFG_RADIO_FLAGS,      1
    .equ BCFG_TX_POWER,         2

    .equ ADVERT_INTERVAL_MS,    300000  /* 5 minutes */

    .bss
    .align 2
    .global g_node_state
g_node_state:   .space NODE_STRUCT_SIZE
g_pkt:          .space PKT_STRUCT_SIZE
g_radio_buf:    .space 264
g_cli_line:     .space 128
g_cli_resp:     .space 264
g_cli_len:      .word 0
g_last_sec_ms:  .word 0
g_last_adv_ms:  .word 0

    .text

/* Helper: transmit Packet *pkt (r0) over SX1262 and return to RX */
    .type _app_tx_packet, %function
    .thumb_func
_app_tx_packet:
    push    {r4-r5, lr}
    ldr     r4, =g_radio_buf
    mov     r1, r4
    bl      mc_packet_encode
    cmp     r0, #0
    ble     .Ltxp_done
    mov     r5, r0                  /* encoded len */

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
    pop     {r4-r5, pc}


/* ============================================================================
 * void app_main() — Repeater Firmware Entry & Main Loop
 * ============================================================================ */
    .global app_main
    .type app_main, %function
    .thumb_func
app_main:
    push    {r4-r7, lr}
    sub     sp, sp, #44             /* sp+0..31: TRNG seed32, sp+32: snr, sp+36: rssi */

    /* Zero NodeState */
    ldr     r4, =g_node_state
    mov     r0, r4
    movw    r1, #NODE_STRUCT_SIZE
    movs    r2, #0
1:
    strb    r2, [r0], #1
    subs    r1, r1, #1
    bne     1b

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

    /* Default RadioParams: 869.618 MHz, BW 62.5 kHz, SF8, CR5, preamble 32, sw 0x1424 */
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
2:
    ldrb    r2, [r0], #1
    strb    r2, [r1], #1
    cmp     r2, #0
    bne     2b

    ldr     r0, =.Ls_def_pass
    add     r1, r4, #NODE_OFF_ADMIN_PASS
3:
    ldrb    r2, [r0], #1
    strb    r2, [r1], #1
    cmp     r2, #0
    bne     3b

    /* Generate Ed25519 identity from hardware TRNG */
    mov     r0, sp
    movs    r1, #MC_SEED_SIZE
    bl      hal_rng_fill
    mov     r0, sp
    add     r1, r4, #NODE_OFF_PRV_KEY
    add     r2, r4, #NODE_OFF_PUB_KEY
    bl      mc_ed25519_from_seed

    /* Read initial battery mV */
    bl      hal_read_batt_mv
    strh    r0, [r4, #NODE_OFF_BATT_MV]

    /* Init serial console & display */
    bl      hal_serial_init
    bl      hal_display_init
    ldr     r0, =.Ls_disp_rptr
    movs    r1, #13
    bl      hal_display_status

    ldr     r0, =.Ls_banner_rptr
    movs    r1, #35
    bl      hal_serial_write

    /* Init SX1262 radio and start continuous RX */
    add     r0, r4, #NODE_OFF_RADIO
    bl      sx1262_init
    bl      sx1262_set_rx

    /* Initial boot advert */
    mov     r0, r4
    ldr     r1, =g_pkt
    bl      mc_advert_build_packet
    ldr     r0, =g_pkt
    bl      _app_tx_packet

    bl      hal_millis
    ldr     r1, =g_last_sec_ms; str r0, [r1]
    ldr     r1, =g_last_adv_ms; str r0, [r1]

/* --- Main Event Loop --- */
.Lrptr_loop:
    bl      hal_wdt_feed

    /* Update uptime_ms & 1 Hz rtc_sec */
    bl      hal_millis
    mov     r6, r0
    str     r6, [r4, #NODE_OFF_UPTIME_MS]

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

.Lrptr_chk_adv:
    /* Periodic or CLI-requested self-advert */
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
    mov     r0, r4
    ldr     r1, =g_pkt
    bl      mc_advert_build_packet
    ldr     r0, =g_pkt
    bl      _app_tx_packet

.Lrptr_poll_rx:
    /* Poll SX1262 for incoming LoRa frame */
    ldr     r0, =g_radio_buf
    movs    r1, #255
    add     r2, sp, #32             /* out_snr */
    add     r3, sp, #36             /* out_rssi */
    bl      sx1262_poll_rx
    cmp     r0, #0
    ble     .Lrptr_poll_cli

    /* Parse and route packet */
    mov     r1, r0                  /* raw_len */
    ldr     r0, =g_radio_buf
    ldr     r2, =g_pkt
    bl      mc_packet_parse
    cmp     r0, #0
    beq     .Lrptr_poll_cli

    ldr     r5, =g_pkt
    ldrb    r0, [sp, #32]; strb r0, [r5, #PKT_OFF_SNR]
    ldrb    r0, [sp, #36]; strb r0, [r5, #PKT_OFF_RSSI]

    mov     r0, r4
    mov     r1, r5
    bl      mc_mesh_route_rx
    /* Forward if ROUTE_FORWARD_FLOOD(2), DIRECT(3), or TRACE(4) */
    cmp     r0, #ROUTE_FORWARD_FLOOD
    blo     .Lrptr_poll_cli

    /* Compute airtime-scaled polite delay before forwarding */
    add     r0, r4, #NODE_OFF_RADIO
    ldrh    r1, [r5, #PKT_OFF_PAYLOAD_LEN]
    adds    r1, r1, #8
    bl      mc_radio_airtime_ms
    lsrs    r0, r0, #2              /* ~25% airtime jitter */
    bl      hal_delay_ms

    mov     r0, r5
    bl      _app_tx_packet

.Lrptr_poll_cli:
    /* Poll serial CLI byte */
    bl      hal_serial_read_byte
    cmp     r0, #0
    blt     .Lrptr_sleep

    ldr     r5, =g_cli_len
    ldr     r6, [r5]
    cmp     r0, #'\r'
    beq     .Lrptr_exec_cli
    cmp     r0, #'\n'
    beq     .Lrptr_exec_cli
    cmp     r6, #126
    bhs     .Lrptr_poll_cli
    ldr     r1, =g_cli_line
    strb    r0, [r1, r6]
    adds    r6, r6, #1
    str     r6, [r5]
    b       .Lrptr_poll_cli

.Lrptr_exec_cli:
    cmp     r6, #0
    beq     .Lrptr_sleep
    movs    r0, #0
    str     r0, [r5]                /* reset line len */

    /* Call mc_repeater_cli(node, g_cli_line, r6, g_cli_resp, 260) */
    movw    r0, #260
    str     r0, [sp, #0]            /* 5th arg: cap */
    mov     r0, r4
    ldr     r1, =g_cli_line
    mov     r2, r6
    ldr     r3, =g_cli_resp
    bl      mc_repeater_cli
    cmp     r0, #0
    beq     .Lrptr_chk_reboot
    mov     r1, r0
    ldr     r0, =g_cli_resp
    bl      hal_serial_write
    ldr     r0, =.Ls_crlf
    movs    r1, #2
    bl      hal_serial_write

.Lrptr_chk_reboot:
    ldrh    r0, [r4, #NODE_OFF_FLAGS]
    tst     r0, #0x0200
    beq     .Lrptr_sleep
    movs    r0, #50
    bl      hal_delay_ms
    bl      hal_reboot

.Lrptr_sleep:
    /* Clear FPU sticky flags (nRF52840 Errata 87) before WFE */
    vmrs    r0, fpscr
    bic     r0, r0, #0x9F
    vmsr    fpscr, r0
    dsb
    wfe
    b       .Lrptr_loop
    .size app_main, . - app_main

    .section .rodata
.Ls_def_name:    .asciz "MeshCore-ASM"
.Ls_def_pass:    .asciz "password"
.Ls_disp_rptr:   .asciz "MeshCore Rptr"
.Ls_banner_rptr: .ascii "MeshCore ASM Repeater v1.18.0-asm\r\n"
.Ls_crlf:        .ascii "\r\n"
