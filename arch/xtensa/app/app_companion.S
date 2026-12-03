/* ============================================================================
 * MeshCore Pure Xtensa LX7 Assembly — ESP32-S3 Companion Radio Application
 * Implements `app_main`: initializes NodeState & SX1262, receives LoRa frames
 * (pushing adverts to host), and serves MeshCore v14 binary protocol frames
 * ('<' len_lo len_hi cmd... -> '>' len_lo len_hi resp...).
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

    .bss
    .align 4
g_node:         .space NODE_STRUCT_SIZE
g_rx_pkt:       .space PKT_STRUCT_SIZE
g_tx_pkt:       .space PKT_STRUCT_SIZE
g_rf_buf:       .space 264
g_in_frame:     .space 264
g_out_frame:    .space 264
g_seed:         .space 32
g_rx_state:     .space 4        /* 0=wait '<', 1=len_lo, 2=len_hi, 3=body */
g_rx_expect:    .space 4        /* expected body length */
g_rx_idx:       .space 4        /* bytes stored in g_in_frame */

    .text

/* ----------------------------------------------------------------------------
 * Internal helper: broadcast self-advert over SX1262
 * ---------------------------------------------------------------------------- */
    .align 4
    .type comp_send_advert, @function
comp_send_advert:
    entry   sp, 32
    movi    a10, g_node
    movi    a11, g_tx_pkt
    call8   mc_advert_build_packet
    beqz    a10, .Lcsa_done
    movi    a10, g_tx_pkt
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


/* ----------------------------------------------------------------------------
 * void app_main(void)
 * ---------------------------------------------------------------------------- */
    .align 4
    .global app_main
    .type app_main, @function
app_main:
    entry   sp, 48

    /* Derive Ed25519 keypair from hardware TRNG */
    movi    a10, g_seed
    movi    a11, 32
    call8   hal_rng_fill

    movi    a4, g_node
    movi    a10, g_seed
    addi    a11, a4, NODE_OFF_PRV_KEY
    addi    a12, a4, NODE_OFF_PUB_KEY
    call8   mc_ed25519_from_seed

    /* Copy board name into node_name */
    movi    a5, g_board_cfg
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
    movi    a8, 64
    s8i     a8, a4, NODE_OFF_MAX_HOPS
    l8ui    a8, a5, BCFG_OFF_BOARD_ID
    s8i     a8, a4, NODE_OFF_BOARD_ID
    movi    a8, 0
    s16i    a8, a4, NODE_OFF_FLAGS

    call8   hal_read_batt_mv
    s16i    a10, a4, NODE_OFF_BATT_MV

    /* Init SX1262 and display */
    movi    a10, NODE_OFF_RADIO
    add     a10, a4, a10
    call8   sx1262_init

    mov     a10, a4
    call8   hal_display_status

    /* === Main Companion Loop === */
.Lcomp_loop:
    call8   hal_millis
    s32i    a10, a4, NODE_OFF_UPTIME_MS

    /* 1. Poll SX1262 for received LoRa packets */
    movi    a10, g_rf_buf
    movi    a11, MC_MAX_TRANS_UNIT
    addi    a12, sp, 0
    addi    a13, sp, 1
    call8   sx1262_poll_rx
    blti    a10, 1, .Lcomp_poll_host

    mov     a11, a10
    movi    a10, g_rf_buf
    movi    a12, g_rx_pkt
    call8   mc_packet_parse
    beqz    a10, .Lcomp_poll_host

    movi    a6, g_rx_pkt
    l8ui    a8, sp, 0
    s8i     a8, a6, PKT_OFF_SNR
    l8ui    a8, sp, 1
    s8i     a8, a6, PKT_OFF_RSSI

    mov     a10, a4
    mov     a11, a6
    call8   mc_mesh_route_rx
    beqz    a10, .Lcomp_poll_host

    /* If received packet is an ADVERT, send PUSH_CODE_ADVERT (0x80) + 32B pubkey to host */
    l8ui    a8, a6, PKT_OFF_HEADER
    extui   a8, a8, MC_PH_TYPE_SHIFT, 4
    movi    a9, MC_PT_ADVERT
    bne     a8, a9, .Lcomp_disp_upd

    movi    a7, g_out_frame
    movi    a8, COMP_FRAME_OUT
    s8i     a8, a7, 0
    movi    a8, 33                  /* len = 1 + 32 */
    s8i     a8, a7, 1
    movi    a8, 0
    s8i     a8, a7, 2
    movi    a8, PUSH_CODE_ADVERT
    s8i     a8, a7, 3
    addi    a8, a6, PKT_OFF_PAYLOAD
    addi    a9, a7, 4
    movi    a10, MC_PUB_KEY_SIZE
.Lcomp_push_cp:
    l8ui    a11, a8, 0
    s8i     a11, a9, 0
    addi    a8, a8, 1
    addi    a9, a9, 1
    addi    a10, a10, -1
    bnez    a10, .Lcomp_push_cp

    mov     a10, a7
    movi    a11, 36
    call8   hal_serial_write

.Lcomp_disp_upd:
    mov     a10, a4
    call8   hal_display_status

    /* 2. Poll host serial for MeshCore v14 binary frames ('<' len_lo len_hi body...) */
.Lcomp_poll_host:
    call8   hal_serial_read_byte
    bltz    a10, .Lcomp_loop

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
    s32i    a8, a6, 0               /* state = 1 (len_lo) */
    j       .Lcomp_loop

.Lcf_st1:
    movi    a9, g_in_frame
    s8i     a10, a9, 1
    movi    a9, g_rx_expect
    s32i    a10, a9, 0
    movi    a8, 2
    s32i    a8, a6, 0               /* state = 2 (len_hi) */
    j       .Lcomp_loop

.Lcf_st2:
    movi    a9, g_in_frame
    s8i     a10, a9, 2
    movi    a9, g_rx_expect
    l32i    a8, a9, 0
    slli    a10, a10, 8
    or      a8, a8, a10
    beqz    a8, .Lcf_reset
    movi    a10, 256
    bltu    a10, a8, .Lcf_reset
    s32i    a8, a9, 0
    movi    a9, g_rx_idx
    movi    a8, 3
    s32i    a8, a9, 0
    movi    a8, 3
    s32i    a8, a6, 0               /* state = 3 (body) */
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

    /* Complete frame received! Reset parser and dispatch */
    movi    a10, 0
    s32i    a10, a6, 0

    /* Refresh battery before handling frame */
    call8   hal_read_batt_mv
    s16i    a10, a4, NODE_OFF_BATT_MV

    mov     a10, a4
    movi    a11, g_in_frame
    mov     a12, a9
    movi    a13, g_out_frame
    movi    a14, 260
    call8   mc_companion_handle_frame
    beqz    a10, .Lcomp_loop

    mov     a11, a10
    movi    a10, g_out_frame
    call8   hal_serial_write

    /* Post-command hardware effects */
    movi    a8, g_in_frame
    l8ui    a8, a8, 3               /* cmd code */
    movi    a9, CMD_SEND_SELF_ADVERT
    beq     a8, a9, .Lcomp_do_adv
    movi    a9, CMD_SET_RADIO_PARAMS
    beq     a8, a9, .Lcomp_reinit_rf
    movi    a9, CMD_SET_RADIO_TX_POWER
    beq     a8, a9, .Lcomp_reinit_rf
    movi    a9, CMD_REBOOT
    beq     a8, a9, .Lcomp_do_reb
    j       .Lcomp_loop

.Lcomp_do_adv:
    call8   comp_send_advert
    j       .Lcomp_loop

.Lcomp_reinit_rf:
    movi    a10, NODE_OFF_RADIO
    add     a10, a4, a10
    call8   sx1262_init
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
