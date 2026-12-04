/* ============================================================================
 * MeshCore Pure RISC-V (RV32IMAC) — Dedicated Mock-Free UI + OTA Test Suite
 * Runs directly in QEMU (`qemu-riscv32-static`) linking ONLY `sensors_gps_ui.S`.
 * ============================================================================ */
    .include "meshcore_consts.inc"

    .globl _start
    .globl g_ui_msg_count
    .globl g_ui_msg_ring
    .globl g_ui_ota_state
    .globl g_ui_ota_decision
    .globl g_ui_ota_done
    .globl g_ui_ota_total
    .globl g_ui_ota_err
    .globl g_ui_ota_ver
    .globl g_ui_ota_src
    .globl g_ui_gps_sats
    .globl g_ui_gps_valid
    .globl g_ui_noise_dbm
    .globl g_ui_last_rssi
    .globl g_ui_air_tx_permille
    .globl g_ui_air_rx_permille
    .globl g_ui_duty_pct
    .globl g_ui_sleep_pct
    .globl g_comp_contacts
    .globl g_comp_contact_cnt
    .globl g_comp_ui_show_clock
    .globl g_comp_tz_sec

.macro CHECK lbl
    bnez    a0, 99f
    la      a0, \lbl
    call    _fail_msg
99:
.endm

    .section .text._start, "ax", @progbits
    .balign 4

_puts:
    mv      t0, a0; li a2, 0
1:  add     t1, t0, a2; lbu t1, 0(t1); beqz t1, 2f; addi a2, a2, 1; j 1b
2:  li      a0, 1; mv a1, t0; li a7, 64; ecall; ret

_fail_msg:
    mv      s11, a0
    la      a0, s_fail_pfx; call _puts
    mv      a0, s11; call _puts
    la      a0, s_nl; call _puts
    li      a0, 1; li a7, 93; ecall

_memzero:
1:  beqz    a1, 2f; sb zero, 0(a0); addi a0, a0, 1; addi a1, a1, -1; j 1b
2:  ret

_strcpy:
1:  lbu     t0, 0(a1); sb t0, 0(a0); addi a0, a0, 1; addi a1, a1, 1; bnez t0, 1b; ret

_fb_pop1024:
    mv      t0, a0; li a0, 0; li t1, 1024
1:  lbu     t2, 0(t0); addi t0, t0, 1
2:  beqz    t2, 3f; addi t3, t2, -1; and t2, t2, t3; addi a0, a0, 1; j 2b
3:  addi    t1, t1, -1; bnez t1, 1b; ret

_buf_hash:
    mv      t0, a0; li a0, 0x811C9DC5; li t2, 16777619
1:  beqz    a1, 2f; lbu t1, 0(t0); addi t0, t0, 1; xor a0, a0, t1; mul a0, a0, t2; addi a1, a1, -1; j 1b
2:  ret

_reset_all:
    addi    sp, sp, -16; sw ra, 12(sp)
    la      a0, t_node; li a1, NODE_STRUCT_SIZE; call _memzero
    la      a0, t_ui;   li a1, 32; call _memzero
    la      t0, g_ui_msg_count; sw zero, 0(t0)
    la      a0, g_ui_msg_ring;  li a1, 416; call _memzero
    la      t0, g_ui_ota_state; sb zero, 0(t0)
    la      t0, g_ui_ota_decision; sb zero, 0(t0)
    la      t0, g_ui_ota_done;  sw zero, 0(t0)
    la      t0, g_ui_ota_total; sw zero, 0(t0)
    la      t0, g_ui_ota_err;   sw zero, 0(t0)
    la      a0, g_ui_ota_ver;   li a1, 32; call _memzero
    la      a0, g_ui_ota_src;   li a1, 24; call _memzero
    la      t0, g_ui_gps_valid; sb zero, 0(t0)
    la      t0, g_ui_gps_sats;  sb zero, 0(t0)
    la      t0, g_comp_contact_cnt; sw zero, 0(t0)
    lw      ra, 12(sp); addi sp, sp, 16; ret

_start:
    /* TEST 1: Button intents + OLED Header Rule + Companion/Repeater Role Split */
    call    _reset_all
    la      a0, t_ui; li a1, 1; li a2, 0;   call mc_ui_btn_event
    la      a0, t_ui; li a1, 0; li a2, 80;  call mc_ui_btn_event
    la      a0, t_ui; li a1, 0; li a2, 400; call mc_ui_btn_event
    li      t0, 1; seqz t0, zero; li t1, 1; sub a0, a0, t1; seqz a0, a0
    CHECK   s_t1_click

    la      s0, t_ui; la s1, t_node
    li      t0, 1; sb t0, 20(s0)            /* manual lit */
    sb      zero, 21(s0)                    /* page 0 */
    li      t0, MC_ADV_TYPE_REPEATER; sb t0, 23(s0)
    mv      a0, s0; mv a1, s1; la a2, t_fb1; call mc_ui_render
    CHECK   s_t1_rptr_on

    /* Verify y=10 full divider across x=0..127 */
    la      t0, t_fb1 + 128; li t1, 0x04; li t2, 128
1:  lbu     t3, 0(t0); and t1, t1, t3; addi t0, t0, 1; addi t2, t2, -1; bnez t2, 1b
    addi    a0, t1, -4; seqz a0, a0
    CHECK   s_t1_y10

    /* Companion header differs from Repeater header in first 128 bytes */
    li      t0, MC_ADV_TYPE_CHAT; sb t0, 23(s0)
    mv      a0, s0; mv a1, s1; la a2, t_fb2; call mc_ui_render
    la      a0, t_fb1; li a1, 128; call _buf_hash; mv s2, a0
    la      a0, t_fb2; li a1, 128; call _buf_hash
    sub     a0, a0, s2; snez a0, a0
    CHECK   s_t1_role_hdr

    /* TEST 2: Mock-Free Messages (Empty vs 1 Msg vs 2 Msgs on 200x200 EPD) */
    call    _reset_all
    la      s0, t_ui; la s1, t_node
    li      t0, 1; sb t0, 20(s0)            /* manual */
    li      t0, 1; sb t0, 21(s0)            /* page 1 = Messages */
    li      t0, MC_ADV_TYPE_CHAT; sb t0, NODE_OFF_ROLE(s1)
    li      t0, 1700076600; sw t0, NODE_OFF_RTC_SEC(s1)

    mv      a0, s0; mv a1, s1; la a2, t_fb1; call mc_ui_render
    CHECK   s_t2_emp_ret
    la      a0, t_fb1; li a1, 1024; call _buf_hash; mv s2, a0

    la      t0, g_ui_msg_count; li t1, 1; sw t1, 0(t0)
    la      s3, g_ui_msg_ring
    li      t0, 1700076480; sw t0, 0(s3)
    addi    a0, s3, 4;  la a1, s_msg0_from; call _strcpy
    addi    a0, s3, 36; la a1, s_msg0_text; call _strcpy

    mv      a0, s0; mv a1, s1; la a2, t_fb2; call mc_ui_render
    la      a0, t_fb2; li a1, 1024; call _buf_hash
    sub     a0, a0, s2; snez a0, a0
    CHECK   s_t2_diff_emp

    mv      a0, s0; mv a1, s1; li a2, 0; la a3, t_surf; li a4, 3; call mc_ui_render_surface
    la      a0, t_surf; li a1, 5000; call _buf_hash; mv s2, a0

    la      t0, g_ui_msg_count; li t1, 2; sw t1, 0(t0)
    la      s3, g_ui_msg_ring + 104
    li      t0, 1700076570; sw t0, 0(s3)
    addi    a0, s3, 4;  la a1, s_msg1_from; call _strcpy
    addi    a0, s3, 36; la a1, s_msg1_text; call _strcpy

    mv      a0, s0; mv a1, s1; li a2, 0; la a3, t_surf; li a4, 3; call mc_ui_render_surface
    la      a0, t_surf; li a1, 5000; call _buf_hash
    sub     a0, a0, s2; snez a0, a0
    CHECK   s_t2_epd2_diff

    /* TEST 3: Zero-Mock GPS (searching vs 3D fix on 240x135 RGB565) */
    li      t0, 4; sb t0, 21(s0)
    mv      a0, s0; mv a1, s1; li a2, 0; la a3, t_surf; li a4, 2; call mc_ui_render_surface
    la      a0, t_surf; li a1, 64800; call _buf_hash; mv s2, a0

    li      t0, 54987650; sw t0, NODE_OFF_LAT(s1)
    li      t0, 73368800; sw t0, NODE_OFF_LON(s1)
    la      t0, g_ui_gps_valid; li t1, 1; sb t1, 0(t0)
    la      t0, g_ui_gps_sats;  li t1, 9; sb t1, 0(t0)
    mv      a0, s0; mv a1, s1; li a2, 0; la a3, t_surf; li a4, 2; call mc_ui_render_surface
    la      a0, t_surf; li a1, 64800; call _buf_hash
    sub     a0, a0, s2; snez a0, a0
    CHECK   s_t3_gps

    /* TEST 4: OTA Request Prompt Modal (Auto-Wake from OFF + Hold=Accept + Click=Cancel) */
    call    _reset_all
    la      s0, t_ui; la s1, t_node
    li      t0, 2; sb t0, 20(s0)            /* UI_MODE_OFF */
    li      t0, MC_ADV_TYPE_CHAT; sb t0, NODE_OFF_ROLE(s1)
    mv      a0, s0; mv a1, s1; la a2, t_fb1; call mc_ui_render
    seqz    a0, a0
    CHECK   s_t4_off

    la      t0, g_ui_ota_state; li t1, 1; sb t1, 0(t0)
    la      a0, g_ui_ota_ver; la a1, s_ota_ver; call _strcpy
    la      a0, g_ui_ota_src; la a1, s_ota_src; call _strcpy
    la      t0, g_ui_ota_total; li t1, 49152; sw t1, 0(t0)

    mv      a0, s0; mv a1, s1; la a2, t_fb1; call mc_ui_render
    CHECK   s_t4_wake

    /* Test GPIO hold via mc_ui_btn_event -> g_ui_ota_decision == 1 */
    mv      a0, s0; li a1, 1; li a2, 1000; call mc_ui_btn_event
    mv      a0, s0; li a1, 1; li a2, 2050; call mc_ui_btn_event
    addi    a0, a0, -0x81; seqz a0, a0
    CHECK   s_t4_hold_ret
    la      t0, g_ui_ota_decision; lbu t0, 0(t0); addi a0, t0, -1; seqz a0, a0
    CHECK   s_t4_hold_dec
    mv      a0, s0; li a1, 0; li a2, 2100; call mc_ui_btn_event

    /* Test mc_ui_on_button Click (1) -> g_ui_ota_decision == 2 & dismiss */
    mv      a0, s0; li a1, 1; li a2, MC_ADV_TYPE_CHAT; li a3, 3000; call mc_ui_on_button
    addi    a0, a0, -0x82; seqz a0, a0
    CHECK   s_t4_click_ret
    la      t0, g_ui_ota_decision; lbu t0, 0(t0); addi a0, t0, -2; seqz a0, a0
    CHECK   s_t4_click_dec
    la      t0, g_ui_ota_state; lbu a0, 0(t0); seqz a0, a0
    CHECK   s_t4_dismiss

    /* TEST 5: OTA Live Progress (0% < 50% < 100%) + Error Dismiss */
    la      t0, g_ui_ota_state; li t1, 2; sb t1, 0(t0)
    la      t0, g_ui_ota_done;  sw zero, 0(t0)
    mv      a0, s0; mv a1, s1; la a2, t_fb1; call mc_ui_render
    la      a0, t_fb1; call _fb_pop1024; mv s2, a0

    la      t0, g_ui_ota_done; li t1, 24576; sw t1, 0(t0)
    mv      a0, s0; mv a1, s1; la a2, t_fb1; call mc_ui_render
    la      a0, t_fb1; call _fb_pop1024; mv s3, a0
    sltu    a0, s2, s3
    CHECK   s_t5_50

    la      t0, g_ui_ota_done; li t1, 49152; sw t1, 0(t0)
    mv      a0, s0; mv a1, s1; la a2, t_fb1; call mc_ui_render
    la      a0, t_fb1; call _fb_pop1024
    sltu    a0, s3, a0
    CHECK   s_t5_100

    la      t0, g_ui_ota_state; li t1, 5; sb t1, 0(t0)
    mv      a0, s0; li a1, 1; li a2, MC_ADV_TYPE_CHAT; li a3, 4000; call mc_ui_on_button
    la      t0, g_ui_ota_state; lbu a0, 0(t0); seqz a0, a0
    CHECK   s_t5_err

    /* TEST 6: All 5 Surfaces (0..4) + Band Streaming Parity */
    la      t0, g_ui_ota_state; li t1, 1; sb t1, 0(t0)
    li      s2, 0
2:  li      t0, 5; bgeu s2, t0, 3f
    mv      a0, s0; mv a1, s1; li a2, 5000; la a3, t_surf; mv a4, s2; call mc_ui_render_surface
    CHECK   s_t6_surf
    addi    s2, s2, 1; j 2b
3:
    mv      a0, s0; mv a1, s1; la a2, t_fb1; call mc_ui_render
    mv      a0, s0; mv a1, s1; lw a2, 24(s0); la a3, t_surf; li a4, 1; call mc_ui_render_surface
    la      a0, t_surf; li a1, 25600; call _buf_hash; mv s2, a0

    li      a0, 1; li a1, 0;  li a2, 40; la a3, t_surf;         call mc_ui_render_last_band
    li      a0, 1; li a1, 40; li a2, 40; la a3, t_surf + 12800; call mc_ui_render_last_band
    la      a0, t_surf; li a1, 25600; call _buf_hash
    sub     a0, a0, s2; seqz a0, a0
    CHECK   s_t6_band

    /* TEST 7: Companion Home Unread Badge (g_ui_msg_count vs g_ui_msg_seen) */
    call    _reset_all
    la      t0, g_ui_msg_seen; sw zero, 0(t0)
    li      t0, 1; sb t0, 20(s0)            /* MANUAL */
    li      t0, 1; sb t0, 23(s0)            /* Companion */
    li      t0, 5; sb t0, 29(s0)            /* phantom reaction unread=5 */
    mv      a0, s0; mv a1, s1; la a2, t_fb1; call mc_ui_render
    lbu     a0, 29(s0); seqz a0, a0
    CHECK   s_t7_ph

    la      t0, g_ui_msg_count; li t1, 2; sw t1, 0(t0)
    sb      zero, 29(s0)                    /* BLE drained msgq */
    mv      a0, s0; mv a1, s1; la a2, t_fb1; call mc_ui_render
    lbu     t0, 29(s0); addi a0, t0, -2; seqz a0, a0
    CHECK   s_t7_ble

    li      t0, 1; sb t0, 21(s0)            /* view page 1 */
    mv      a0, s0; mv a1, s1; la a2, t_fb1; call mc_ui_render
    sb      zero, 21(s0)                    /* back to page 0 */
    mv      a0, s0; mv a1, s1; la a2, t_fb1; call mc_ui_render
    lbu     a0, 29(s0); seqz a0, a0
    CHECK   s_t7_seen

    la      a0, s_pass_all; call _puts
    li      a0, 0; li a7, 93; ecall

    .section .rodata
s_fail_pfx:     .asciz "[FAIL] "
s_nl:           .asciz "\n"
s_pass_all:     .asciz "[PASS] RV32 test_ui_ota: all 7 UI+OTA suites passed!\n"
s_t1_click:     .asciz "t1_click"
s_t1_rptr_on:   .asciz "t1_rptr_on"
s_t1_y10:       .asciz "t1_y10"
s_t1_role_hdr:  .asciz "t1_role_hdr"
s_t2_emp_ret:   .asciz "t2_emp_ret"
s_t2_diff_emp:  .asciz "t2_diff_emp"
s_t2_epd2_diff: .asciz "t2_epd2_diff"
s_t3_gps:       .asciz "t3_gps"
s_t4_off:       .asciz "t4_off"
s_t4_wake:      .asciz "t4_wake"
s_t4_hold_ret:  .asciz "t4_hold_ret"
s_t4_hold_dec:  .asciz "t4_hold_dec"
s_t4_click_ret: .asciz "t4_click_ret"
s_t4_click_dec: .asciz "t4_click_dec"
s_t4_dismiss:   .asciz "t4_dismiss"
s_t5_50:        .asciz "t5_50"
s_t5_100:       .asciz "t5_100"
s_t5_err:       .asciz "t5_err"
s_t7_ph:        .asciz "t7_ph"
s_t7_ble:       .asciz "t7_ble"
s_t7_seen:      .asciz "t7_seen"
s_t6_surf:      .asciz "t6_surf"
s_t6_band:      .asciz "t6_band"

s_msg0_from:    .asciz "#Public"
s_msg0_text:    .asciz "Привет! Проверка реального экрана сообщений без моков."
s_msg1_from:    .asciz "Антон"
s_msg1_text:    .asciz "Принято громко и чётко!"
s_ota_ver:      .asciz "v1.19.0"
s_ota_src:      .asciz "BLE"

    .bss
    .balign 8
t_node:             .space NODE_STRUCT_SIZE
t_ui:               .space 32
t_fb1:              .space 1024
t_fb2:              .space 1024
t_surf:             .space 65536

g_ui_msg_count:     .word 0
g_ui_msg_ring:      .space 416
g_ui_ota_state:     .byte 0
g_ui_ota_decision:  .byte 0
g_ui_gps_valid:     .byte 0
g_ui_gps_sats:      .byte 0
    .balign 4
g_ui_ota_done:      .word 0
g_ui_ota_total:     .word 0
g_ui_ota_err:       .word 0
g_ui_ota_ver:       .space 32
g_ui_ota_src:       .space 24
g_ui_noise_dbm:     .half 0
g_ui_last_rssi:     .half 0
g_ui_air_tx_permille: .half 0
g_ui_air_rx_permille: .half 0
g_ui_duty_pct:      .byte 0
g_ui_sleep_pct:     .byte 0
    .balign 4
g_comp_ui_show_clock: .byte 0
    .balign 4
g_comp_tz_sec:      .word 0
g_comp_contact_cnt: .word 0
g_comp_contacts:    .space (4 * 152)
