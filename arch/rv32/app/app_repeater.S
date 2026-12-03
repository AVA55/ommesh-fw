/* ============================================================================
 * MeshCore Pure Assembly (RV32IMAC) — Repeater Role Application (XIAO ESP32-C6)
 * Uses: Semtech LR2021 driver + MeshCore protocol core + USB Serial/JTAG CLI.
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
.equ NODE_FLAG_ADVERT_FLOOD,    0x0800

.equ DEFAULT_FREQ_HZ,           869618000
.equ DEFAULT_BW_HZ,             62500
.equ DEFAULT_SF,                8
.equ DEFAULT_CR,                5
.equ DEFAULT_TX_DBM,            22
.equ DEFAULT_EPOCH,             1735689600 /* 2025-01-01 00:00:00 UTC */

.section .rodata.app_repeater, "a", @progbits
.Lrep_banner:       .ascii "\r\nMeshCore ASM Repeater v1.18.0-asm (XIAO ESP32-C6 + LR2021)\r\n"
.Lrep_banner_end:
.Lrep_default_name: .asciz "XIAO-C6-Rptr"
.Lrep_admin_pass:   .asciz "password"
.Lrep_crlf:         .ascii "\r\n"

.section .bss.app_repeater, "aw", @nobits
.align 2
.Lrep_node:         .space NODE_STRUCT_SIZE
.Lrep_pkt:          .space PKT_STRUCT_SIZE
.Lrep_raw:          .space 260
.Lrep_cli_in:       .space 128
.Lrep_cli_out:      .space 256
.Lrep_seed:         .space 32

/* ----------------------------------------------------------------------------
 * Helper: copy NUL-terminated string from a1 to a0 (max a2 bytes incl NUL)
 * ---------------------------------------------------------------------------- */
.section .text.app_main, "ax", @progbits
.balign 4
.Lrep_strcpy:
    addi    a2, a2, -1
.Lsc_loop:
    beqz    a2, .Lsc_term
    lbu     t0, 0(a1)
    beqz    t0, .Lsc_term
    sb      t0, 0(a0)
    addi    a0, a0, 1
    addi    a1, a1, 1
    addi    a2, a2, -1
    j       .Lsc_loop
.Lsc_term:
    sb      zero, 0(a0)
    ret

/* ----------------------------------------------------------------------------
 * void app_main() — Repeater main event loop (never returns)
 * ---------------------------------------------------------------------------- */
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

    la      s0, .Lrep_node              /* s0 = &node */
    la      s1, .Lrep_pkt               /* s1 = &pkt */
    la      s2, .Lrep_raw               /* s2 = raw_buf */
    li      s3, 0                       /* s3 = cli_in_len */
    call    hal_millis
    mv      s4, a0                      /* s4 = last_sec_ms */

    /* Generate Ed25519 identity from hardware TRNG */
    la      a0, .Lrep_seed
    li      a1, MC_SEED_SIZE
    call    hal_rng_fill
    la      a0, .Lrep_seed
    addi    a1, s0, NODE_OFF_PRV_KEY
    addi    a2, s0, NODE_OFF_PUB_KEY
    call    mc_ed25519_from_seed

    /* Initialize default name & admin password */
    addi    a0, s0, NODE_OFF_NAME
    la      a1, .Lrep_default_name
    li      a2, 32
    call    .Lrep_strcpy

    addi    a0, s0, NODE_OFF_ADMIN_PASS
    la      a1, .Lrep_admin_pass
    li      a2, 16
    call    .Lrep_strcpy

    /* Initialize RadioParams */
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

    /* Initialize NodeState metadata */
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

    /* Print startup banner */
    la      a0, .Lrep_banner
    li      a1, (.Lrep_banner_end - .Lrep_banner)
    call    hal_serial_write

    /* Bring up Semtech LR2021 radio */
    addi    a0, s0, NODE_OFF_RADIO
    call    lr2021_init

    /* ---- Main Event Loop ---- */
.Lrep_loop:
    /* 1. Maintain uptime_ms and 1-second RTC tick */
    call    hal_millis
    sw      a0, NODE_OFF_UPTIME_MS(s0)
    sub     t0, a0, s4
    li      t1, 1000
    bltu    t0, t1, .Lrep_rtc_ok
    addi    s4, s4, 1000
    lw      t0, NODE_OFF_RTC_SEC(s0)
    addi    t0, t0, 1
    sw      t0, NODE_OFF_RTC_SEC(s0)
    call    hal_read_batt_mv
    sh      a0, NODE_OFF_BATT_MV(s0)
.Lrep_rtc_ok:

    /* 2. Poll LR2021 radio RX */
    mv      a0, s2                      /* raw_buf */
    li      a1, MC_MAX_TRANS_UNIT
    addi    a2, sp, 0                   /* &snr */
    addi    a3, sp, 1                   /* &rssi */
    call    lr2021_poll_rx
    blez    a0, .Lrep_serial_poll

    /* Parse received packet */
    mv      a1, a0                      /* raw_len */
    mv      a0, s2                      /* raw_buf */
    mv      a2, s1                      /* &pkt */
    call    mc_packet_parse
    beqz    a0, .Lrep_serial_poll

    lbu     t0, 0(sp)
    sb      t0, PKT_OFF_SNR(s1)
    lbu     t0, 1(sp)
    sb      t0, PKT_OFF_RSSI(s1)

    /* Route received packet */
    mv      a0, s0
    mv      a1, s1
    call    mc_mesh_route_rx
    li      t0, ROUTE_FORWARD_FLOOD
    bltu    a0, t0, .Lrep_serial_poll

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

    /* 3. Poll USB Serial/JTAG CLI input */
.Lrep_serial_poll:
    call    hal_serial_read_byte
    bltz    a0, .Lrep_flags_check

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
    mv      a0, s0
    la      a1, .Lrep_cli_in
    mv      a2, s3
    la      a3, .Lrep_cli_out
    li      a4, 256
    call    mc_repeater_cli
    li      s3, 0
    beqz    a0, .Lrep_flags_check
    mv      a1, a0
    la      a0, .Lrep_cli_out
    call    hal_serial_write
    la      a0, .Lrep_crlf
    li      a1, 2
    call    hal_serial_write

    /* 4. Handle pending action flags from CLI */
.Lrep_flags_check:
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
    lhu     s5, NODE_OFF_FLAGS(s0)
    andi    t0, s5, NODE_FLAG_REBOOT_PENDING
    beqz    t0, .Lrep_loop
    li      a0, 50
    call    hal_delay_ms
    call    hal_reboot
    j       .Lrep_loop
.size app_main, .-app_main
