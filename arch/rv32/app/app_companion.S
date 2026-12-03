/* ============================================================================
 * MeshCore Pure Assembly (RV32IMAC) — Companion Radio Application (XIAO ESP32-C6)
 * Uses: Semtech LR2021 driver + MeshCore protocol core + v14 Binary Framing
 * over USB Serial/JTAG ('<' len_lo len_hi cmd... -> '>' len_lo len_hi resp...).
 * Exports: app_main
 * ============================================================================ */

#ifdef BOARD_XIAO_C6
#undef BOARD_XIAO_C6
#endif
.include "meshcore_consts.inc"

.equ NODE_FLAG_ADVERT_PENDING,  0x0100
.equ NODE_FLAG_REBOOT_PENDING,  0x0200
.equ NODE_FLAG_RADIO_DIRTY,     0x0400
.equ NODE_FLAG_ADVERT_FLOOD,    0x0800

.equ DEFAULT_FREQ_HZ,           869618000
.equ DEFAULT_BW_HZ,             62500
.equ DEFAULT_SF,                8
.equ DEFAULT_CR,                5
.equ DEFAULT_TX_DBM,            22
.equ DEFAULT_EPOCH,             1735689600

.section .rodata.app_companion, "a", @progbits
.Lcmp_default_name: .asciz "XIAO-C6-Comp"

.section .bss.app_companion, "aw", @nobits
.align 2
.Lcmp_node:         .space NODE_STRUCT_SIZE
.Lcmp_pkt:          .space PKT_STRUCT_SIZE
.Lcmp_raw:          .space 260
.Lcmp_in_frame:     .space 260
.Lcmp_out_frame:    .space 260
.Lcmp_seed:         .space 32

.section .text.app_main, "ax", @progbits
.balign 4
.Lcmp_strcpy:
    addi    a2, a2, -1
.Lcsc_loop:
    beqz    a2, .Lcsc_term
    lbu     t0, 0(a1)
    beqz    t0, .Lcsc_term
    sb      t0, 0(a0)
    addi    a0, a0, 1
    addi    a1, a1, 1
    addi    a2, a2, -1
    j       .Lcsc_loop
.Lcsc_term:
    sb      zero, 0(a0)
    ret

/* ----------------------------------------------------------------------------
 * void app_main() — Companion v14 framing + LR2021 radio loop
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
    sw      s6, 16(sp)

    la      s0, .Lcmp_node              /* s0 = &node */
    la      s1, .Lcmp_pkt               /* s1 = &pkt */
    la      s2, .Lcmp_raw               /* s2 = raw_buf */
    li      s3, 0                       /* s3 = rx_frame_pos */
    li      s4, 0                       /* s4 = rx_frame_expected_total */
    call    hal_millis
    mv      s5, a0                      /* s5 = last_sec_ms */

    /* Derive Ed25519 identity from hardware TRNG */
    la      a0, .Lcmp_seed
    li      a1, MC_SEED_SIZE
    call    hal_rng_fill
    la      a0, .Lcmp_seed
    addi    a1, s0, NODE_OFF_PRV_KEY
    addi    a2, s0, NODE_OFF_PUB_KEY
    call    mc_ed25519_from_seed

    /* Default node name */
    addi    a0, s0, NODE_OFF_NAME
    la      a1, .Lcmp_default_name
    li      a2, 32
    call    .Lcmp_strcpy

    /* Default RadioParams */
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

    /* NodeState metadata (companion chat role, repeat disabled by default) */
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

    /* Initialize Semtech LR2021 radio */
    addi    a0, s0, NODE_OFF_RADIO
    call    lr2021_init

    /* ---- Main Event Loop ---- */
.Lcmp_loop:
    /* 1. Maintain uptime_ms and 1-second RTC tick */
    call    hal_millis
    sw      a0, NODE_OFF_UPTIME_MS(s0)
    sub     t0, a0, s5
    li      t1, 1000
    bltu    t0, t1, .Lcmp_rtc_ok
    addi    s5, s5, 1000
    lw      t0, NODE_OFF_RTC_SEC(s0)
    addi    t0, t0, 1
    sw      t0, NODE_OFF_RTC_SEC(s0)
    call    hal_read_batt_mv
    sh      a0, NODE_OFF_BATT_MV(s0)
.Lcmp_rtc_ok:

    /* 2. Poll LR2021 radio RX */
    mv      a0, s2
    li      a1, MC_MAX_TRANS_UNIT
    addi    a2, sp, 0                   /* &snr */
    addi    a3, sp, 1                   /* &rssi */
    call    lr2021_poll_rx
    blez    a0, .Lcmp_serial_poll

    mv      a1, a0
    mv      a0, s2
    mv      a2, s1
    call    mc_packet_parse
    beqz    a0, .Lcmp_serial_poll

    lbu     t0, 0(sp)
    sb      t0, PKT_OFF_SNR(s1)
    lbu     t0, 1(sp)
    sb      t0, PKT_OFF_RSSI(s1)

    mv      a0, s0
    mv      a1, s1
    call    mc_mesh_route_rx
    mv      s6, a0

    /* If received a verified ADVERT, push PUSH_CODE_ADVERT (0x80 + pub_key[32]) */
    lbu     t0, PKT_OFF_HEADER(s1)
    srli    t0, t0, MC_PH_TYPE_SHIFT
    andi    t0, t0, MC_PH_TYPE_MASK
    li      t1, MC_PT_ADVERT
    bne     t0, t1, .Lcmp_chk_fwd
    beqz    s6, .Lcmp_serial_poll       /* dropped */

    la      t2, .Lcmp_out_frame
    li      t0, COMP_FRAME_OUT
    sb      t0, 0(t2)
    li      t0, 33                      /* 1 + 32 bytes */
    sb      t0, 1(t2)
    sb      zero, 2(t2)
    li      t0, PUSH_CODE_ADVERT
    sb      t0, 3(t2)
    addi    t3, s1, PKT_OFF_PAYLOAD
    addi    t4, t2, 4
    li      t5, MC_PUB_KEY_SIZE
.Lcmp_push_adv:
    lbu     t0, 0(t3)
    sb      t0, 0(t4)
    addi    t3, t3, 1
    addi    t4, t4, 1
    addi    t5, t5, -1
    bnez    t5, .Lcmp_push_adv
    mv      a0, t2
    li      a1, 36
    call    hal_serial_write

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

    /* 3. Poll USB Serial/JTAG v14 binary frame parser ('<' len_lo len_hi payload) */
.Lcmp_serial_poll:
    call    hal_serial_read_byte
    bltz    a0, .Lcmp_flags_check

    la      t0, .Lcmp_in_frame
    bnez    s3, .Lcmp_rx_body
    /* Waiting for '<' (0x3C) frame start */
    li      t1, COMP_FRAME_IN
    bne     a0, t1, .Lcmp_serial_poll
    sb      a0, 0(t0)
    li      s3, 1
    li      s4, 3
    j       .Lcmp_serial_poll

.Lcmp_rx_body:
    li      t1, 259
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
    addi    s4, t2, 3
    li      t1, 259
    bgtu    s4, t1, .Lcmp_rx_reset
    j       .Lcmp_serial_poll

.Lcmp_chk_complete:
    bltu    s3, s4, .Lcmp_serial_poll

    /* Complete v14 frame received: dispatch! */
    mv      a0, s0
    la      a1, .Lcmp_in_frame
    mv      a2, s3
    la      a3, .Lcmp_out_frame
    li      a4, 260
    call    mc_companion_handle_frame
    li      s3, 0
    li      s4, 0
    beqz    a0, .Lcmp_flags_check
    mv      a1, a0
    la      a0, .Lcmp_out_frame
    call    hal_serial_write
    j       .Lcmp_flags_check

.Lcmp_rx_reset:
    li      s3, 0
    li      s4, 0

    /* 4. Handle pending flags from companion commands */
.Lcmp_flags_check:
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
    lhu     s6, NODE_OFF_FLAGS(s0)
    andi    t0, s6, NODE_FLAG_REBOOT_PENDING
    beqz    t0, .Lcmp_loop
    li      a0, 50
    call    hal_delay_ms
    call    hal_reboot
    j       .Lcmp_loop
.size app_main, .-app_main
