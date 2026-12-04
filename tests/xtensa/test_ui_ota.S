/* ============================================================================
 * MeshCore Pure Xtensa LX7 — Dedicated Mock-Free UI + OTA Screens Test Suite
 * Runs directly in QEMU (`qemu-xtensa-static -cpu dc232b`, ZERO quou/remu/muluh!).
 * ============================================================================ */
#include "meshcore_consts.inc"

    .global _start
    .global g_ui_msg_count
    .global g_ui_msg_ring
    .global g_ui_ota_state
    .global g_ui_ota_decision
    .global g_ui_ota_done
    .global g_ui_ota_total
    .global g_ui_ota_err
    .global g_ui_ota_ver
    .global g_ui_ota_src
    .global g_ui_gps_sats
    .global g_ui_gps_valid
    .global g_ui_noise_dbm
    .global g_ui_last_rssi
    .global g_ui_air_tx_permille
    .global g_ui_air_rx_permille
    .global g_ui_duty_pct
    .global g_ui_sleep_pct
    .global g_comp_contacts
    .global g_comp_contact_cnt
    .global g_comp_ui_show_clock
    .global g_comp_tz_sec

    .text
    .align 4
    .type _puts, @function
_puts:
    entry   sp, 32
    mov     a3, a2
    movi    a4, 0
1:  add     a8, a3, a4; l8ui a8, a8, 0; beqz a8, 2f; addi a4, a4, 1; j 1b
2:  movi    a6, 1                       /* stdout */
    movi    a2, 13                      /* SYS_write */
    syscall
    retw.n

    .align 4
    .type _fail_msg, @function
_fail_msg:
    entry   sp, 32
    mov     a4, a2
    movi    a10, s_fail_pfx; call8 _puts
    mov     a10, a4;         call8 _puts
    movi    a10, s_nl;       call8 _puts
    movi    a6, 1
    movi    a2, 118                     /* SYS_exit */
    syscall

    .align 4
    .type _memzero, @function
_memzero:
    entry   sp, 32
    movi    a8, 0
1:  beqz    a3, 2f; s8i a8, a2, 0; addi a2, a2, 1; addi a3, a3, -1; j 1b
2:  retw.n

    .align 4
    .type _strcpy, @function
_strcpy:
    entry   sp, 32
1:  l8ui    a8, a3, 0; s8i a8, a2, 0; addi a2, a2, 1; addi a3, a3, 1; bnez a8, 1b
    retw.n

    .align 4
    .type _fb_pop1024, @function
_fb_pop1024:
    entry   sp, 32
    mov     a3, a2; movi a2, 0; movi a4, 1024
1:  l8ui    a5, a3, 0; addi a3, a3, 1
2:  beqz    a5, 3f; addi a6, a5, -1; and a5, a5, a6; addi a2, a2, 1; j 2b
3:  addi    a4, a4, -1; bnez a4, 1b
    retw.n

    .align 4
    .type _buf_hash, @function
_buf_hash:
    entry   sp, 32
    mov     a4, a2; movi a2, 0x811C9DC5; movi a5, 16777619
1:  beqz    a3, 2f; l8ui a6, a4, 0; addi a4, a4, 1; xor a2, a2, a6; mull a2, a2, a5; addi a3, a3, -1; j 1b
2:  retw.n

    .align 4
    .type _reset_all, @function
_reset_all:
    entry   sp, 32
    movi    a10, t_node; movi a11, NODE_STRUCT_SIZE; call8 _memzero
    movi    a10, t_ui;   movi a11, 48; call8 _memzero
    movi    a8, 0
    movi    a9, g_ui_msg_count; s32i a8, a9, 0
    movi    a10, g_ui_msg_ring; movi a11, 416; call8 _memzero
    movi    a8, 0
    movi    a9, g_ui_ota_state; s8i a8, a9, 0
    movi    a9, g_ui_ota_decision; s8i a8, a9, 0
    movi    a9, g_ui_ota_done;  s32i a8, a9, 0
    movi    a9, g_ui_ota_total; s32i a8, a9, 0
    movi    a9, g_ui_ota_err;   s32i a8, a9, 0
    movi    a10, g_ui_ota_ver; movi a11, 32; call8 _memzero
    movi    a10, g_ui_ota_src; movi a11, 24; call8 _memzero
    movi    a8, 0
    movi    a9, g_ui_gps_valid; s8i a8, a9, 0
    movi    a9, g_ui_gps_sats;  s8i a8, a9, 0
    movi    a9, g_comp_contact_cnt; s32i a8, a9, 0
    retw.n

    .align 4
    .type run_tests, @function
run_tests:
    entry   sp, 32
    movi    a4, t_ui
    movi    a5, t_node

    /* TEST 1: Button Intents + OLED y=10 Rule + Role Split */
    call8   _reset_all
    mov     a10, a4; movi a11, 1; movi a12, 0;   call8 mc_ui_btn_event
    mov     a10, a4; movi a11, 0; movi a12, 80;  call8 mc_ui_btn_event
    mov     a10, a4; movi a11, 0; movi a12, 400; call8 mc_ui_btn_event
    movi    a8, 1; beq a10, a8, 1f; movi a10, s_t1_click; call8 _fail_msg
1:
    movi    a8, 1; s32i a8, a4, 20              /* manual */
    movi    a8, 0; s32i a8, a4, 12              /* page 0 */
    movi    a8, MC_ADV_TYPE_REPEATER; s32i a8, a4, 32
    mov     a10, a4; mov a11, a5; movi a12, 500; movi a13, t_fb1; call8 mc_ui_render
    bnez    a10, 2f; movi a10, s_t1_rptr; call8 _fail_msg
2:
    movi    a8, (t_fb1 + 128); movi a9, 0x04; movi a10, 128
3:  l8ui    a11, a8, 0; and a9, a9, a11; addi a8, a8, 1; addi a10, a10, -1; bnez a10, 3b
    movi    a8, 0x04; beq a9, a8, 4f; movi a10, s_t1_y10; call8 _fail_msg
4:
    movi    a8, MC_ADV_TYPE_CHAT; s32i a8, a4, 32
    mov     a10, a4; mov a11, a5; movi a12, 500; movi a13, t_fb2; call8 mc_ui_render
    movi    a10, t_fb1; movi a11, 128; call8 _buf_hash; mov a6, a10
    movi    a10, t_fb2; movi a11, 128; call8 _buf_hash
    bne     a10, a6, 5f; movi a10, s_t1_role; call8 _fail_msg
5:
    /* TEST 2: Mock-Free Messages (Empty vs 1 Msg vs 2 Cyrillic Msgs on 200x200 EPD) */
    call8   _reset_all
    movi    a8, 1; s32i a8, a4, 20              /* manual */
    movi    a8, 1; s32i a8, a4, 12              /* page 1 = Messages */
    movi    a8, MC_ADV_TYPE_CHAT; s8i a8, a5, NODE_OFF_ROLE
    movi    a8, 1700076600; s32i a8, a5, NODE_OFF_RTC_SEC

    mov     a10, a4; mov a11, a5; movi a12, 0; movi a13, t_fb1; call8 mc_ui_render
    bnez    a10, 6f; movi a10, s_t2_emp; call8 _fail_msg
6:  movi    a10, t_fb1; movi a11, 1024; call8 _buf_hash; mov a6, a10

    movi    a8, g_ui_msg_count; movi a9, 1; s32i a9, a8, 0
    movi    a7, g_ui_msg_ring
    movi    a8, 1700076480; s32i a8, a7, 0
    addi    a10, a7, 4;  movi a11, s_msg0_from; call8 _strcpy
    addi    a10, a7, 36; movi a11, s_msg0_text; call8 _strcpy

    mov     a10, a4; mov a11, a5; movi a12, 0; movi a13, t_fb2; call8 mc_ui_render
    movi    a10, t_fb2; movi a11, 1024; call8 _buf_hash
    bne     a10, a6, 7f; movi a10, s_t2_diff; call8 _fail_msg
7:
    mov     a10, a4; mov a11, a5; movi a12, 0; movi a13, t_surf; movi a14, 3; call8 mc_ui_render_surface
    movi    a10, t_surf; movi a11, 5000; call8 _buf_hash; mov a6, a10

    movi    a8, g_ui_msg_count; movi a9, 2; s32i a9, a8, 0
    movi    a7, (g_ui_msg_ring + 104)
    movi    a8, 1700076570; s32i a8, a7, 0
    addi    a10, a7, 4;  movi a11, s_msg1_from; call8 _strcpy
    addi    a10, a7, 36; movi a11, s_msg1_text; call8 _strcpy

    mov     a10, a4; mov a11, a5; movi a12, 0; movi a13, t_surf; movi a14, 3; call8 mc_ui_render_surface
    movi    a10, t_surf; movi a11, 5000; call8 _buf_hash
    bne     a10, a6, 8f; movi a10, s_t2_epd2; call8 _fail_msg
8:
    /* TEST 3: Zero-Mock GPS (searching vs 3D fix on 240x135 RGB565) */
    movi    a8, 4; s32i a8, a4, 12
    mov     a10, a4; mov a11, a5; movi a12, 0; movi a13, t_surf; movi a14, 2; call8 mc_ui_render_surface
    movi    a10, t_surf; movi a11, 64800; call8 _buf_hash; mov a6, a10

    movi    a8, 54987650; s32i a8, a5, NODE_OFF_LAT
    movi    a8, 73368800; s32i a8, a5, NODE_OFF_LON
    movi    a8, g_ui_gps_valid; movi a9, 1; s8i a9, a8, 0
    movi    a8, g_ui_gps_sats;  movi a9, 9; s8i a9, a8, 0
    mov     a10, a4; mov a11, a5; movi a12, 0; movi a13, t_surf; movi a14, 2; call8 mc_ui_render_surface
    movi    a10, t_surf; movi a11, 64800; call8 _buf_hash
    bne     a10, a6, 9f; movi a10, s_t3_gps; call8 _fail_msg
9:
    /* TEST 4: OTA Confirmation Prompt (Auto-Wake from OFF + Hold=Accept + Click=Cancel) */
    call8   _reset_all
    movi    a8, 2; s32i a8, a4, 20              /* UI_MODE_OFF */
    movi    a8, MC_ADV_TYPE_CHAT; s8i a8, a5, NODE_OFF_ROLE
    mov     a10, a4; mov a11, a5; movi a12, 1000; movi a13, t_fb1; call8 mc_ui_render
    beqz    a10, 10f; movi a10, s_t4_off; call8 _fail_msg
10:
    movi    a8, g_ui_ota_state; movi a9, 1; s8i a9, a8, 0
    movi    a10, g_ui_ota_ver; movi a11, s_ota_ver; call8 _strcpy
    movi    a10, g_ui_ota_src; movi a11, s_ota_src; call8 _strcpy
    movi    a8, g_ui_ota_total; movi a9, 49152; s32i a9, a8, 0

    mov     a10, a4; mov a11, a5; movi a12, 1000; movi a13, t_fb1; call8 mc_ui_render
    bnez    a10, 11f; movi a10, s_t4_wake; call8 _fail_msg
11:
    mov     a10, a4; movi a11, 1; movi a12, 1000; call8 mc_ui_btn_event
    mov     a10, a4; movi a11, 1; movi a12, 2050; call8 mc_ui_btn_event
    movi    a8, 0x81; beq a10, a8, 12f; movi a10, s_t4_hold; call8 _fail_msg
12: movi    a8, g_ui_ota_decision; l8ui a8, a8, 0
    movi    a9, 1; beq a8, a9, 13f; movi a10, s_t4_hdec; call8 _fail_msg
13: mov     a10, a4; movi a11, 0; movi a12, 2100; call8 mc_ui_btn_event

    mov     a10, a4; movi a11, 1; movi a12, MC_ADV_TYPE_CHAT; movi a13, 3000; call8 mc_ui_on_button
    movi    a8, 0x82; beq a10, a8, 14f; movi a10, s_t4_click; call8 _fail_msg
14: movi    a8, g_ui_ota_decision; l8ui a8, a8, 0
    movi    a9, 2; beq a8, a9, 15f; movi a10, s_t4_cdec; call8 _fail_msg
15: movi    a8, g_ui_ota_state; l8ui a8, a8, 0
    beqz    a8, 16f; movi a10, s_t4_dis; call8 _fail_msg
16:
    /* TEST 5: OTA Live Progress (0% < 50% < 100%) + Error Dismiss */
    movi    a8, g_ui_ota_state; movi a9, 2; s8i a9, a8, 0
    movi    a8, g_ui_ota_done;  movi a9, 0; s32i a9, a8, 0
    mov     a10, a4; mov a11, a5; movi a12, 4000; movi a13, t_fb1; call8 mc_ui_render
    movi    a10, t_fb1; call8 _fb_pop1024; mov a6, a10

    movi    a8, g_ui_ota_done; movi a9, 24576; s32i a9, a8, 0
    mov     a10, a4; mov a11, a5; movi a12, 4100; movi a13, t_fb1; call8 mc_ui_render
    movi    a10, t_fb1; call8 _fb_pop1024; mov a7, a10
    bltu    a6, a7, 17f; movi a10, s_t5_50; call8 _fail_msg
17:
    movi    a8, g_ui_ota_done; movi a9, 49152; s32i a9, a8, 0
    mov     a10, a4; mov a11, a5; movi a12, 4200; movi a13, t_fb1; call8 mc_ui_render
    movi    a10, t_fb1; call8 _fb_pop1024
    bltu    a7, a10, 18f; movi a10, s_t5_100; call8 _fail_msg
18:
    movi    a8, g_ui_ota_state; movi a9, 5; s8i a9, a8, 0
    mov     a10, a4; movi a11, 1; movi a12, MC_ADV_TYPE_CHAT; movi a13, 4300; call8 mc_ui_on_button
    movi    a8, g_ui_ota_state; l8ui a8, a8, 0
    beqz    a8, 19f; movi a10, s_t5_err; call8 _fail_msg
19:
    /* TEST 6: All 5 Surfaces (0..4) + Band Streaming Parity */
    movi    a8, g_ui_ota_state; movi a9, 1; s8i a9, a8, 0
    movi    a6, 0
20: movi    a8, 5; bgeu a6, a8, 21f
    mov     a10, a4; mov a11, a5; movi a12, 5000; movi a13, t_surf; mov a14, a6; call8 mc_ui_render_surface
    bnez    a10, 22f; movi a10, s_t6_surf; call8 _fail_msg
22: addi    a6, a6, 1; j 20b
21:
    mov     a10, a4; mov a11, a5; movi a12, 5000; movi a13, t_fb1; call8 mc_ui_render
    mov     a10, a4; mov a11, a5; movi a12, 5000; movi a13, t_surf; movi a14, 1; call8 mc_ui_render_surface
    movi    a10, t_surf; movi a11, 25600; call8 _buf_hash; mov a6, a10

    movi    a10, 1; movi a11, 0;  movi a12, 40; movi a13, t_surf;          call8 mc_ui_render_last_band
    movi    a10, 1; movi a11, 40; movi a12, 40; movi a13, (t_surf + 12800); call8 mc_ui_render_last_band
    movi    a10, t_surf; movi a11, 25600; call8 _buf_hash
    beq     a10, a6, 23f; movi a10, s_t6_band; call8 _fail_msg
23:
    /* TEST 7: Companion Home Unread Badge (g_ui_msg_count vs g_ui_msg_seen) */
    call8   _reset_all
    movi    a8, g_ui_msg_seen; movi a9, 0; s32i a9, a8, 0
    movi    a8, 1; s32i a8, a4, 20              /* MANUAL */
    s32i    a8, a4, 32                          /* Companion */
    movi    a8, 5; s8i a8, a4, 37               /* phantom reaction unread=5 */
    mov     a10, a4; mov a11, a5; movi a12, 6000; movi a13, t_fb1; call8 mc_ui_render
    l8ui    a8, a4, 37; beqz a8, 24f; movi a10, s_t7_ph; call8 _fail_msg
24:
    movi    a8, g_ui_msg_count; movi a9, 2; s32i a9, a8, 0
    movi    a8, 0; s8i a8, a4, 37               /* BLE drained msgq */
    mov     a10, a4; mov a11, a5; movi a12, 6100; movi a13, t_fb1; call8 mc_ui_render
    l8ui    a8, a4, 37; movi a9, 2; beq a8, a9, 25f; movi a10, s_t7_ble; call8 _fail_msg
25:
    movi    a8, 1; s32i a8, a4, 12              /* view page 1 */
    mov     a10, a4; mov a11, a5; movi a12, 6200; movi a13, t_fb1; call8 mc_ui_render
    movi    a8, 0; s32i a8, a4, 12              /* back to page 0 */
    mov     a10, a4; mov a11, a5; movi a12, 6300; movi a13, t_fb1; call8 mc_ui_render
    l8ui    a8, a4, 37; beqz a8, 26f; movi a10, s_t7_seen; call8 _fail_msg
26:
    movi    a10, s_pass_all; call8 _puts
    retw.n

    .align 4
    .type _start, @function
_start:
    movi    a8, -16
    and     sp, sp, a8
    addi    sp, sp, -32
    call8   run_tests
    movi    a6, 0
    movi    a2, 118                     /* SYS_exit */
    syscall

    .section .rodata
    .align 4
s_fail_pfx:     .asciz "[FAIL] "
s_nl:           .asciz "\n"
s_pass_all:     .asciz "[PASS] Xtensa test_ui_ota: all 7 UI+OTA suites passed!\n"
s_t1_click:     .asciz "t1_click"
s_t1_rptr:      .asciz "t1_rptr"
s_t1_y10:       .asciz "t1_y10"
s_t1_role:      .asciz "t1_role"
s_t2_emp:       .asciz "t2_emp"
s_t2_diff:      .asciz "t2_diff"
s_t2_epd2:      .asciz "t2_epd2"
s_t3_gps:       .asciz "t3_gps"
s_t4_off:       .asciz "t4_off"
s_t4_wake:      .asciz "t4_wake"
s_t4_hold:      .asciz "t4_hold"
s_t4_hdec:      .asciz "t4_hdec"
s_t4_click:     .asciz "t4_click"
s_t4_cdec:      .asciz "t4_cdec"
s_t4_dis:       .asciz "t4_dis"
s_t5_50:        .asciz "t5_50"
s_t5_100:       .asciz "t5_100"
s_t5_err:       .asciz "t5_err"
s_t6_surf:      .asciz "t6_surf"
s_t6_band:      .asciz "t6_band"
s_t7_ph:        .asciz "t7_ph"
s_t7_ble:       .asciz "t7_ble"
s_t7_seen:      .asciz "t7_seen"

s_msg0_from:    .asciz "#Public"
s_msg0_text:    .asciz "Привет! Проверка реального экрана сообщений без моков."
s_msg1_from:    .asciz "Антон"
s_msg1_text:    .asciz "Принято громко и чётко!"
s_ota_ver:      .asciz "v1.19.0"
s_ota_src:      .asciz "BLE"

    .bss
    .align 4
t_node:             .space NODE_STRUCT_SIZE
t_ui:               .space 48
t_fb1:              .space 1024
t_fb2:              .space 1024
t_surf:             .space 65536

g_ui_msg_count:     .word 0
g_ui_msg_ring:      .space 416
g_ui_ota_state:     .byte 0
g_ui_ota_decision:  .byte 0
g_ui_gps_valid:     .byte 0
g_ui_gps_sats:      .byte 0
    .align 4
g_ui_ota_done:      .word 0
g_ui_ota_total:     .word 0
g_ui_ota_err:       .word 0
g_ui_ota_ver:       .space 32
g_ui_ota_src:       .space 24
g_ui_noise_dbm:     .short 0
g_ui_last_rssi:     .short 0
g_ui_air_tx_permille: .short 0
g_ui_air_rx_permille: .short 0
g_ui_duty_pct:      .byte 0
g_ui_sleep_pct:     .byte 0
    .align 4
g_comp_ui_show_clock: .byte 0
    .align 4
g_comp_tz_sec:      .word 0
g_comp_contact_cnt: .word 0
g_comp_contacts:    .space (4 * 152)
