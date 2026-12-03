/* ============================================================================
 * MeshCore Pure Xtensa LX7 Assembly — ESP32-S3 Repeater Application
 * Implements `app_main`: initializes NodeState & SX1262, broadcasts boot
 * advert, forwards flood/direct/trace LoRa packets, and serves text CLI.
 * Windowed ABI, dc232b + ESP32-S3 compatible.
 * ============================================================================ */

#undef BOARD_HELTEC_V4
#undef BOARD_HELTEC_V3
#undef BOARD_HELTEC_PAPER
#undef BOARD_T3S3
#include "meshcore_consts.inc"

.equ BCFG_OFF_BOARD_ID,         0
.equ BCFG_OFF_RADIO_FLAGS,      3
.equ BCFG_OFF_TX_DBM,           4
.equ BCFG_OFF_LED,              17
.equ BCFG_OFF_NAME_PTR,         28

    .section .rodata
    .align 4
.Lrep_banner:   .ascii "\r\nMeshCore-ASM Xtensa Repeater v1.18.0-asm ready\r\n"
.equ REP_BANNER_LEN, 48
.Lrep_crlf:     .ascii "\r\n"

    .bss
    .align 4
g_node:         .space NODE_STRUCT_SIZE
g_rx_pkt:       .space PKT_STRUCT_SIZE
g_tx_pkt:       .space PKT_STRUCT_SIZE
g_rf_buf:       .space 264
g_cli_line:     .space 128
g_cli_resp:     .space 256
g_seed:         .space 32
g_cli_pos:      .space 4

    .text

/* ----------------------------------------------------------------------------
 * Internal helper: send self-advert packet over SX1262
 * ---------------------------------------------------------------------------- */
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


/* ----------------------------------------------------------------------------
 * void app_main(void)
 * ---------------------------------------------------------------------------- */
    .align 4
    .global app_main
    .type app_main, @function
app_main:
    entry   sp, 48

    /* Derive Ed25519 identity from ESP32-S3 hardware TRNG */
    movi    a10, g_seed
    movi    a11, 32
    call8   hal_rng_fill

    movi    a4, g_node
    movi    a10, g_seed
    addi    a11, a4, NODE_OFF_PRV_KEY
    addi    a12, a4, NODE_OFF_PUB_KEY
    call8   mc_ed25519_from_seed

    /* Copy board name into node_name (up to 31 bytes) */
    movi    a5, g_board_cfg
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

    /* Repeater node role, max_hops=64, repeat_enabled=1 */
    movi    a8, MC_ADV_TYPE_REPEATER
    s8i     a8, a4, NODE_OFF_ROLE
    movi    a8, 64
    s8i     a8, a4, NODE_OFF_MAX_HOPS
    l8ui    a8, a5, BCFG_OFF_BOARD_ID
    s8i     a8, a4, NODE_OFF_BOARD_ID
    movi    a8, 1
    s16i    a8, a4, NODE_OFF_FLAGS

    call8   hal_read_batt_mv
    s16i    a10, a4, NODE_OFF_BATT_MV

    /* Initialize SX1262 LoRa radio */
    movi    a10, NODE_OFF_RADIO
    add     a10, a4, a10
    call8   sx1262_init

    /* Print startup banner and broadcast initial advert */
    movi    a10, .Lrep_banner
    movi    a11, REP_BANNER_LEN
    call8   hal_serial_write

    call8   rep_send_advert
    mov     a10, a4
    call8   hal_display_status

    /* === Main Repeater Loop === */
.Lrep_loop:
    call8   hal_millis
    s32i    a10, a4, NODE_OFF_UPTIME_MS

    /* 1. Poll SX1262 for incoming LoRa frame */
    movi    a10, g_rf_buf
    movi    a11, MC_MAX_TRANS_UNIT
    addi    a12, sp, 0              /* out_snr */
    addi    a13, sp, 1              /* out_rssi */
    call8   sx1262_poll_rx
    blti    a10, 1, .Lrep_poll_cli

    /* Parse received packet */
    mov     a11, a10
    movi    a10, g_rf_buf
    movi    a12, g_rx_pkt
    call8   mc_packet_parse
    beqz    a10, .Lrep_poll_cli

    movi    a6, g_rx_pkt
    l8ui    a8, sp, 0
    s8i     a8, a6, PKT_OFF_SNR
    l8ui    a8, sp, 1
    s8i     a8, a6, PKT_OFF_RSSI

    /* Route packet via MeshCore router */
    mov     a10, a4
    mov     a11, a6
    call8   mc_mesh_route_rx
    movi    a8, ROUTE_FORWARD_FLOOD
    bltu    a10, a8, .Lrep_upd_disp

    /* Forward packet after CAD clear check */
    call8   sx1262_cad
    bnez    a10, .Lrep_upd_disp

    mov     a10, a6
    movi    a11, g_rf_buf
    call8   mc_packet_encode
    bltz    a10, .Lrep_upd_disp
    mov     a7, a10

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
    call8   hal_display_status

    /* 2. Poll serial console for CLI line */
.Lrep_poll_cli:
    call8   hal_serial_read_byte
    bltz    a10, .Lrep_loop

    movi    a6, g_cli_pos
    l32i    a7, a6, 0
    movi    a8, '\r'
    beq     a10, a8, .Lrep_exec_cli
    movi    a8, '\n'
    beq     a10, a8, .Lrep_exec_cli

    /* Append byte if room < 126 */
    movi    a8, 126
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

    mov     a10, a4
    movi    a11, g_cli_line
    mov     a12, a7
    movi    a13, g_cli_resp
    movi    a14, 256
    call8   mc_repeater_cli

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
    call8   rep_send_advert
    j       .Lrep_loop

.Lrep_do_reboot:
    movi    a10, 50
    call8   hal_delay_ms
    call8   hal_reboot
    j       .Lrep_loop
    .size app_main, .-app_main
