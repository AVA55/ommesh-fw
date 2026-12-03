/* ============================================================================
 * MeshCore Pure ARM Thumb-2 — Protocol Core & SX1262 QEMU Verification Suite
 * Runs live under Linux EABI QEMU (qemu-arm-static) via svc #0 write/exit.
 * ============================================================================ */
    .syntax unified
    .thumb
    .include "meshcore_consts.inc"

    .bss
    .align 2
t_node:         .space NODE_STRUCT_SIZE
t_node2:        .space NODE_STRUCT_SIZE
t_pkt:          .space PKT_STRUCT_SIZE
t_pkt2:         .space PKT_STRUCT_SIZE
t_seen:         .space SEEN_STRUCT_SIZE
t_buf1:         .space 264
t_buf2:         .space 264
t_rcfg:         .space RCFG_STRUCT_SIZE
t_hash1:        .space 16
t_hash2:        .space 16
t_failures:     .word 0

    .text

/* Linux ARM EABI syscall helpers: write(1, ptr, len) & exit(code) */
    .type sys_write_str, %function
    .thumb_func
sys_write_str:
    push    {r4-r7, lr}
    mov     r1, r0                  /* buf */
    movs    r2, #0
1:
    ldrb    r3, [r1, r2]
    cbz     r3, 2f
    adds    r2, r2, #1
    b       1b
2:
    movs    r0, #1                  /* stdout */
    movs    r7, #4                  /* __NR_write */
    svc     #0
    pop     {r4-r7, pc}

    .type sys_exit, %function
    .thumb_func
sys_exit:
    movs    r7, #1                  /* __NR_exit */
    svc     #0
    b       sys_exit

/* Report test result: r0 = ok (1=PASS, 0=FAIL), r1 = test name NUL-str */
    .type report_test, %function
    .thumb_func
report_test:
    push    {r4-r5, lr}
    mov     r4, r0
    mov     r5, r1
    cbz     r4, 1f
    ldr     r0, =.Ls_pass
    bl      sys_write_str
    b       2f
1:
    ldr     r0, =t_failures
    ldr     r2, [r0]
    adds    r2, r2, #1
    str     r2, [r0]
    ldr     r0, =.Ls_fail
    bl      sys_write_str
2:
    mov     r0, r5
    bl      sys_write_str
    ldr     r0, =.Ls_nl
    bl      sys_write_str
    pop     {r4-r5, pc}

/* memeq(r0=a, r1=b, r2=len) -> 1 if equal else 0 */
    .type memeq, %function
    .thumb_func
memeq:
    movs    r3, #0
1:
    cmp     r3, r2
    bhs     2f
    ldrb    r12, [r0, r3]
    push    {r4}
    ldrb    r4, [r1, r3]
    cmp     r12, r4
    pop     {r4}
    bne     3f
    adds    r3, r3, #1
    b       1b
2:
    movs    r0, #1
    bx      lr
3:
    movs    r0, #0
    bx      lr

/* memzero(r0=ptr, r1=len) */
    .type memzero, %function
    .thumb_func
memzero:
    movs    r2, #0
1:
    cbz     r1, 2f
    strb    r2, [r0], #1
    subs    r1, r1, #1
    b       1b
2:
    bx      lr

/* ============================================================================
 * Entry point: _start
 * ============================================================================ */
    .global _start
    .type _start, %function
    .thumb_func
_start:
    /* Ensure 8-byte stack alignment */
    mov     r0, sp
    bic     r0, r0, #7
    mov     sp, r0

    bl      test_packet_flood
    bl      test_packet_transport_2b
    bl      test_packet_3b_and_invalid
    bl      test_packet_hash
    bl      test_seen_table
    bl      test_advert_codec_sign_verify
    bl      test_radio_airtime
    bl      test_mesh_routing
    bl      test_repeater_cli
    bl      test_companion_v14
    bl      test_sx1262_mock_spi
    bl      test_companion_messaging

    ldr     r0, =t_failures
    ldr     r0, [r0]
    cbnz    r0, .Lall_failed
    ldr     r0, =.Ls_summary_ok
    bl      sys_write_str
    movs    r0, #0
    bl      sys_exit
.Lall_failed:
    ldr     r0, =.Ls_summary_fail
    bl      sys_write_str
    movs    r0, #1
    bl      sys_exit


/* ----------------------------------------------------------------------------
 * Test 1: Packet parse/encode flood 1-byte hops
 * Exact vector from packet.rs: [09, 03, AA, BB, CC, 01, 02, 03, 04, 05]
 * ---------------------------------------------------------------------------- */
    .type test_packet_flood, %function
    .thumb_func
test_packet_flood:
    push    {r4-r5, lr}
    ldr     r0, =.Lv_pkt_flood
    movs    r1, #10
    ldr     r2, =t_pkt
    bl      mc_packet_parse
    cmp     r0, #1
    bne     .Lt1_fail

    ldr     r4, =t_pkt
    ldrb    r0, [r4, #PKT_OFF_HEADER]
    cmp     r0, #0x09
    bne     .Lt1_fail
    ldrb    r0, [r4, #PKT_OFF_PATH_LEN]
    cmp     r0, #0x03
    bne     .Lt1_fail
    ldrh    r0, [r4, #PKT_OFF_PAYLOAD_LEN]
    cmp     r0, #5
    bne     .Lt1_fail

    /* Re-encode and compare wire bytes */
    mov     r0, r4
    ldr     r1, =t_buf1
    bl      mc_packet_encode
    cmp     r0, #10
    bne     .Lt1_fail

    ldr     r0, =t_buf1
    ldr     r1, =.Lv_pkt_flood
    movs    r2, #10
    bl      memeq
    cmp     r0, #1
    bne     .Lt1_fail

    movs    r0, #1
    b       .Lt1_done
.Lt1_fail:
    movs    r0, #0
.Lt1_done:
    ldr     r1, =.Ln_t1
    bl      report_test
    pop     {r4-r5, pc}


/* ----------------------------------------------------------------------------
 * Test 2: Transport codes + 2-byte hop hash
 * Exact vector from packet.rs: [10, 34, 12, CD, AB, 41, 07, 08, 09]
 * ---------------------------------------------------------------------------- */
    .type test_packet_transport_2b, %function
    .thumb_func
test_packet_transport_2b:
    push    {r4, lr}
    ldr     r0, =.Lv_pkt_tc
    movs    r1, #9
    ldr     r2, =t_pkt
    bl      mc_packet_parse
    cmp     r0, #1
    bne     .Lt2_fail

    ldr     r4, =t_pkt
    ldrh    r0, [r4, #PKT_OFF_TC0]
    movw    r1, #0x1234
    cmp     r0, r1
    bne     .Lt2_fail
    ldrh    r0, [r4, #PKT_OFF_TC1]
    movw    r1, #0xABCD
    cmp     r0, r1
    bne     .Lt2_fail
    ldrb    r0, [r4, #PKT_OFF_PATH_LEN]
    cmp     r0, #0x41
    bne     .Lt2_fail
    ldrh    r0, [r4, #PKT_OFF_PAYLOAD_LEN]
    cmp     r0, #1
    bne     .Lt2_fail
    ldrb    r0, [r4, #PKT_OFF_PAYLOAD]
    cmp     r0, #9
    bne     .Lt2_fail

    mov     r0, r4
    ldr     r1, =t_buf1
    bl      mc_packet_encode
    cmp     r0, #9
    bne     .Lt2_fail
    ldr     r0, =t_buf1
    ldr     r1, =.Lv_pkt_tc
    movs    r2, #9
    bl      memeq
    cmp     r0, #1
    bne     .Lt2_fail

    movs    r0, #1
    b       .Lt2_done
.Lt2_fail:
    movs    r0, #0
.Lt2_done:
    ldr     r1, =.Ln_t2
    bl      report_test
    pop     {r4, pc}


/* ----------------------------------------------------------------------------
 * Test 3: 3-byte hop hash + invalid packet rejection
 * ---------------------------------------------------------------------------- */
    .type test_packet_3b_and_invalid, %function
    .thumb_func
test_packet_3b_and_invalid:
    push    {r4, lr}
    /* Valid 3-byte hop hash: header=0x09, path_len=0x82 (3B * 2 hops = 6B), payload=[0x55] */
    ldr     r0, =.Lv_pkt_3b
    movs    r1, #9
    ldr     r2, =t_pkt
    bl      mc_packet_parse
    cmp     r0, #1
    bne     .Lt3_fail
    ldr     r0, =t_pkt
    ldr     r1, =t_buf1
    bl      mc_packet_encode
    cmp     r0, #9
    bne     .Lt3_fail

    /* Invalid: empty */
    ldr     r0, =.Lv_pkt_3b
    movs    r1, #0
    ldr     r2, =t_pkt
    bl      mc_packet_parse
    cmp     r0, #0
    bne     .Lt3_fail

    /* Invalid: bad version (0x49 -> ver=1) */
    ldr     r0, =.Lv_bad_ver
    movs    r1, #3
    ldr     r2, =t_pkt
    bl      mc_packet_parse
    cmp     r0, #0
    bne     .Lt3_fail

    /* Invalid: reserved 4-byte hop hash (path_len=0xC0) */
    ldr     r0, =.Lv_bad_hash4
    movs    r1, #3
    ldr     r2, =t_pkt
    bl      mc_packet_parse
    cmp     r0, #0
    bne     .Lt3_fail

    /* Invalid: truncated path (path_len=5, only 2 path bytes) */
    ldr     r0, =.Lv_bad_trunc
    movs    r1, #4
    ldr     r2, =t_pkt
    bl      mc_packet_parse
    cmp     r0, #0
    bne     .Lt3_fail

    /* Invalid: truncated transport codes */
    ldr     r0, =.Lv_bad_tc
    movs    r1, #3
    ldr     r2, =t_pkt
    bl      mc_packet_parse
    cmp     r0, #0
    bne     .Lt3_fail

    movs    r0, #1
    b       .Lt3_done
.Lt3_fail:
    movs    r0, #0
.Lt3_done:
    ldr     r1, =.Ln_t3
    bl      report_test
    pop     {r4, pc}


/* ----------------------------------------------------------------------------
 * Test 4: Packet hash (normal ignores path_len, TRACE includes path_len)
 * ---------------------------------------------------------------------------- */
    .type test_packet_hash, %function
    .thumb_func
test_packet_hash:
    push    {r4-r5, lr}
    ldr     r4, =t_pkt
    mov     r0, r4
    movs    r1, #PKT_STRUCT_SIZE
    bl      memzero

    /* Normal TXT_MSG: path_len=0 vs path_len=2 -> SAME hash */
    movs    r0, #((MC_PT_TXT_MSG << 2) | MC_ROUTE_FLOOD)
    strb    r0, [r4, #PKT_OFF_HEADER]
    movs    r0, #3
    strh    r0, [r4, #PKT_OFF_PAYLOAD_LEN]
    movs    r0, #1; strb r0, [r4, #(PKT_OFF_PAYLOAD + 0)]
    movs    r0, #2; strb r0, [r4, #(PKT_OFF_PAYLOAD + 1)]
    movs    r0, #3; strb r0, [r4, #(PKT_OFF_PAYLOAD + 2)]

    mov     r0, r4
    ldr     r1, =t_hash1
    bl      mc_packet_hash

    movs    r0, #2
    strb    r0, [r4, #PKT_OFF_PATH_LEN]
    mov     r0, r4
    ldr     r1, =t_hash2
    bl      mc_packet_hash

    ldr     r0, =t_hash1
    ldr     r1, =t_hash2
    movs    r2, #8
    bl      memeq
    cmp     r0, #1
    bne     .Lt4_fail

    /* TRACE: path_len=0 vs path_len=2 -> DIFFERENT hash */
    movs    r0, #((MC_PT_TRACE << 2) | MC_ROUTE_DIRECT)
    strb    r0, [r4, #PKT_OFF_HEADER]
    movs    r0, #0
    strb    r0, [r4, #PKT_OFF_PATH_LEN]
    mov     r0, r4
    ldr     r1, =t_hash1
    bl      mc_packet_hash

    movs    r0, #2
    strb    r0, [r4, #PKT_OFF_PATH_LEN]
    mov     r0, r4
    ldr     r1, =t_hash2
    bl      mc_packet_hash

    ldr     r0, =t_hash1
    ldr     r1, =t_hash2
    movs    r2, #8
    bl      memeq
    cbnz    r0, .Lt4_fail

    movs    r0, #1
    b       .Lt4_done
.Lt4_fail:
    movs    r0, #0
.Lt4_done:
    ldr     r1, =.Ln_t4
    bl      report_test
    pop     {r4-r5, pc}


/* ----------------------------------------------------------------------------
 * Test 5: SeenTable ring buffer dedup & wraparound eviction
 * ---------------------------------------------------------------------------- */
    .type test_seen_table, %function
    .thumb_func
test_seen_table:
    push    {r4-r5, lr}
    ldr     r0, =t_seen
    movw    r1, #SEEN_STRUCT_SIZE
    bl      memzero

    /* Insert hash 0 -> returns 0 (new); re-insert -> returns 1 (seen) */
    ldr     r4, =t_hash1
    movs    r0, #0
    str     r0, [r4, #0]
    str     r0, [r4, #4]
    ldr     r0, =t_seen
    mov     r1, r4
    bl      mc_seen_check_add
    cbnz    r0, .Lt5_fail

    ldr     r0, =t_seen
    mov     r1, r4
    bl      mc_seen_check_add
    cmp     r0, #1
    bne     .Lt5_fail

    /* Insert 128 more distinct hashes (1..128) to evict hash 0 */
    movs    r5, #1
.Lt5_fill:
    str     r5, [r4, #0]
    ldr     r0, =t_seen
    mov     r1, r4
    bl      mc_seen_check_add
    cbnz    r0, .Lt5_fail
    adds    r5, r5, #1
    cmp     r5, #129
    blo     .Lt5_fill

    /* Hash 128 should still be seen (1), hash 0 should be evicted (0) */
    movs    r0, #128
    str     r0, [r4, #0]
    ldr     r0, =t_seen
    mov     r1, r4
    bl      mc_seen_check_add
    cmp     r0, #1
    bne     .Lt5_fail

    movs    r0, #0
    str     r0, [r4, #0]
    ldr     r0, =t_seen
    mov     r1, r4
    bl      mc_seen_check_add
    cbnz    r0, .Lt5_fail

    movs    r0, #1
    b       .Lt5_done
.Lt5_fail:
    movs    r0, #0
.Lt5_done:
    ldr     r1, =.Ln_t5
    bl      report_test
    pop     {r4-r5, pc}


/* ----------------------------------------------------------------------------
 * Test 6: AdvertData encode + UTF-8 truncation + Advert build & verify
 * ---------------------------------------------------------------------------- */
    .type test_advert_codec_sign_verify, %function
    .thumb_func
test_advert_codec_sign_verify:
    push    {r4-r5, lr}
    sub     sp, sp, #16

    /* Encode AdvertData(REPEATER, 55750000, 37617500, has_loc=1, "Asm Rptr", 8, t_buf1) */
    ldr     r0, =.Ls_adv_name
    str     r0, [sp, #0]
    movs    r0, #8
    str     r0, [sp, #4]
    ldr     r0, =t_buf1
    str     r0, [sp, #8]
    movs    r0, #MC_ADV_TYPE_REPEATER
    ldr     r1, =55750000
    ldr     r2, =37617500
    movs    r3, #1
    bl      mc_advert_encode_data
    cmp     r0, #17                 /* 1 + 8 + 8 = 17 */
    bne     .Lt6_fail

    ldr     r4, =t_buf1
    ldrb    r0, [r4, #0]
    cmp     r0, #(MC_ADV_TYPE_REPEATER | MC_ADV_LATLON_MASK | MC_ADV_NAME_MASK)
    bne     .Lt6_fail
    add     r0, r4, #9
    ldr     r1, =.Ls_adv_name
    movs    r2, #8
    bl      memeq
    cmp     r0, #1
    bne     .Lt6_fail

    /* Build signed advert packet from t_node and verify */
    ldr     r0, =t_node
    movw    r1, #NODE_STRUCT_SIZE
    bl      memzero
    ldr     r4, =t_node
    ldr     r0, =.Lv_seed_a
    add     r1, r4, #NODE_OFF_PRV_KEY
    add     r2, r4, #NODE_OFF_PUB_KEY
    bl      mc_ed25519_from_seed
    movs    r0, #MC_ADV_TYPE_REPEATER
    strb    r0, [r4, #NODE_OFF_ROLE]
    ldr     r0, =1700000000
    str     r0, [r4, #NODE_OFF_RTC_SEC]
    /* Set name = "Asm Rptr" */
    ldr     r1, =.Ls_adv_name
    add     r2, r4, #NODE_OFF_NAME
    movs    r3, #9
1:
    ldrb    r0, [r1], #1
    strb    r0, [r2], #1
    subs    r3, r3, #1
    bne     1b

    mov     r0, r4
    ldr     r1, =t_pkt
    bl      mc_advert_build_packet
    cmp     r0, #1
    bne     .Lt6_fail

    ldr     r0, =t_pkt
    bl      mc_advert_verify_packet
    cmp     r0, #1
    bne     .Lt6_fail

    /* Tamper with payload byte -> verify must return 0 */
    ldr     r5, =t_pkt
    ldrb    r0, [r5, #(PKT_OFF_PAYLOAD + 100)]
    eor     r0, r0, #0xFF
    strb    r0, [r5, #(PKT_OFF_PAYLOAD + 100)]
    mov     r0, r5
    bl      mc_advert_verify_packet
    cbnz    r0, .Lt6_fail

    movs    r0, #1
    b       .Lt6_done
.Lt6_fail:
    movs    r0, #0
.Lt6_done:
    add     sp, sp, #16
    ldr     r1, =.Ln_t6
    bl      report_test
    pop     {r4-r5, pc}


/* ----------------------------------------------------------------------------
 * Test 7: Radio airtime math (SF8/BW62.5/CR5/10B == 242 ms; SF12/BW125/255B > 8000)
 * ---------------------------------------------------------------------------- */
    .type test_radio_airtime, %function
    .thumb_func
test_radio_airtime:
    push    {r4, lr}
    ldr     r4, =t_rcfg
    ldr     r0, =869618000; str  r0, [r4, #RCFG_OFF_FREQ_HZ]
    ldr     r0, =62500;     str  r0, [r4, #RCFG_OFF_BW_HZ]
    movs    r0, #8;         strb r0, [r4, #RCFG_OFF_SF]
    movs    r0, #5;         strb r0, [r4, #RCFG_OFF_CR]
    movs    r0, #32;        strh r0, [r4, #RCFG_OFF_PREAMBLE]

    mov     r0, r4
    movs    r1, #10
    bl      mc_radio_airtime_ms
    cmp     r0, #242
    bne     .Lt7_fail

    /* SF12 / BW 125 kHz / CR 5 / preamble 16 / 255B -> 9281 ms (> 8000) */
    ldr     r0, =125000;    str  r0, [r4, #RCFG_OFF_BW_HZ]
    movs    r0, #12;        strb r0, [r4, #RCFG_OFF_SF]
    movs    r0, #5;         strb r0, [r4, #RCFG_OFF_CR]
    movs    r0, #16;        strh r0, [r4, #RCFG_OFF_PREAMBLE]
    mov     r0, r4
    movs    r1, #255
    bl      mc_radio_airtime_ms
    movw    r1, #9281
    cmp     r0, r1
    bne     .Lt7_fail

    movs    r0, #1
    b       .Lt7_done
.Lt7_fail:
    movs    r0, #0
.Lt7_done:
    ldr     r1, =.Ln_t7
    bl      report_test
    pop     {r4, pc}


/* ----------------------------------------------------------------------------
 * Test 8: Mesh routing (flood, dedup, loop, direct, trace, advert neighbor)
 * ---------------------------------------------------------------------------- */
    .type test_mesh_routing, %function
    .thumb_func
test_mesh_routing:
    push    {r4-r6, lr}
    /* Setup repeater node t_node with pub_key[0] = 0xAA (from seed_a) */
    ldr     r0, =t_node
    movw    r1, #NODE_STRUCT_SIZE
    bl      memzero
    ldr     r4, =t_node
    ldr     r0, =.Lv_seed_a
    add     r1, r4, #NODE_OFF_PRV_KEY
    add     r2, r4, #NODE_OFF_PUB_KEY
    bl      mc_ed25519_from_seed
    movs    r0, #1                  /* repeat_enabled */
    strh    r0, [r4, #NODE_OFF_FLAGS]
    movs    r0, #64
    strb    r0, [r4, #NODE_OFF_MAX_HOPS]
    ldrb    r6, [r4, #NODE_OFF_PUB_KEY] /* r6 = our 1-byte hop hash */

    /* 8a: Fresh FLOOD packet -> ROUTE_FORWARD_FLOOD, appends our hash */
    ldr     r5, =t_pkt
    mov     r0, r5
    movs    r1, #PKT_STRUCT_SIZE
    bl      memzero
    movs    r0, #((MC_PT_TXT_MSG << 2) | MC_ROUTE_FLOOD)
    strb    r0, [r5, #PKT_OFF_HEADER]
    movs    r0, #1                  /* 1 existing hop */
    strb    r0, [r5, #PKT_OFF_PATH_LEN]
    eor     r0, r6, #0x55           /* different hop hash */
    strb    r0, [r5, #PKT_OFF_PATH]
    movs    r0, #4
    strh    r0, [r5, #PKT_OFF_PAYLOAD_LEN]
    movs    r0, #0x42
    strb    r0, [r5, #PKT_OFF_PAYLOAD]

    mov     r0, r4
    mov     r1, r5
    bl      mc_mesh_route_rx
    cmp     r0, #ROUTE_FORWARD_FLOOD
    bne     .Lt8_fail
    ldrb    r0, [r5, #PKT_OFF_PATH_LEN]
    cmp     r0, #2
    bne     .Lt8_fail
    ldrb    r0, [r5, #(PKT_OFF_PATH + 1)]
    cmp     r0, r6
    bne     .Lt8_fail

    /* 8b: Same packet again -> ROUTE_DROP (dedup) */
    mov     r0, r4
    mov     r1, r5
    bl      mc_mesh_route_rx
    cmp     r0, #ROUTE_DROP
    bne     .Lt8_fail
    ldr     r0, [r4, #NODE_OFF_DUP_COUNT]
    cmp     r0, #1
    bne     .Lt8_fail

    /* 8c: Loop flood packet (fresh payload, our hash already in path) -> ROUTE_DROP */
    movs    r0, #0x99
    strb    r0, [r5, #PKT_OFF_PAYLOAD]
    mov     r0, r4
    mov     r1, r5
    bl      mc_mesh_route_rx
    cmp     r0, #ROUTE_DROP
    bne     .Lt8_fail

    /* 8d: DIRECT packet with first hop == our hash -> strips hop, ROUTE_FORWARD_DIRECT */
    mov     r0, r5
    movs    r1, #PKT_STRUCT_SIZE
    bl      memzero
    movs    r0, #((MC_PT_TXT_MSG << 2) | MC_ROUTE_DIRECT)
    strb    r0, [r5, #PKT_OFF_HEADER]
    movs    r0, #2
    strb    r0, [r5, #PKT_OFF_PATH_LEN]
    strb    r6, [r5, #(PKT_OFF_PATH + 0)] /* first hop = us */
    movs    r0, #0x77
    strb    r0, [r5, #(PKT_OFF_PATH + 1)] /* second hop = 0x77 */
    movs    r0, #3
    strh    r0, [r5, #PKT_OFF_PAYLOAD_LEN]
    movs    r0, #0x33
    strb    r0, [r5, #PKT_OFF_PAYLOAD]

    mov     r0, r4
    mov     r1, r5
    bl      mc_mesh_route_rx
    cmp     r0, #ROUTE_FORWARD_DIRECT
    bne     .Lt8_fail
    ldrb    r0, [r5, #PKT_OFF_PATH_LEN]
    cmp     r0, #1
    bne     .Lt8_fail
    ldrb    r0, [r5, #PKT_OFF_PATH]
    cmp     r0, #0x77
    bne     .Lt8_fail

    /* 8e: TRACE packet matching our hop -> appends SNR, increments path_len, ROUTE_FORWARD_TRACE */
    mov     r0, r5
    movs    r1, #PKT_STRUCT_SIZE
    bl      memzero
    movs    r0, #((MC_PT_TRACE << 2) | MC_ROUTE_DIRECT)
    strb    r0, [r5, #PKT_OFF_HEADER]
    movs    r0, #0
    strb    r0, [r5, #PKT_OFF_PATH_LEN]
    movs    r0, #28                 /* SNR = +7.0 dB (28/4) */
    strb    r0, [r5, #PKT_OFF_SNR]
    movs    r0, #11                 /* 9 header + 2 hop hashes */
    strh    r0, [r5, #PKT_OFF_PAYLOAD_LEN]
    movs    r0, #0                  /* flags: path_sz = 0 (1B hashes) */
    strb    r0, [r5, #(PKT_OFF_PAYLOAD + 8)]
    strb    r6, [r5, #(PKT_OFF_PAYLOAD + 9)]  /* hop 0 = us */
    movs    r0, #0xBB
    strb    r0, [r5, #(PKT_OFF_PAYLOAD + 10)] /* hop 1 */

    mov     r0, r4
    mov     r1, r5
    bl      mc_mesh_route_rx
    cmp     r0, #ROUTE_FORWARD_TRACE
    bne     .Lt8_fail
    ldrb    r0, [r5, #PKT_OFF_PATH_LEN]
    cmp     r0, #1
    bne     .Lt8_fail
    ldrb    r0, [r5, #PKT_OFF_PATH]
    cmp     r0, #28
    bne     .Lt8_fail

    /* 8f: Valid ADVERT from peer node t_node2 -> updates neighbor table & forwards flood */
    ldr     r0, =t_node2
    movw    r1, #NODE_STRUCT_SIZE
    bl      memzero
    ldr     r5, =t_node2
    ldr     r0, =.Lv_seed_b
    add     r1, r5, #NODE_OFF_PRV_KEY
    add     r2, r5, #NODE_OFF_PUB_KEY
    bl      mc_ed25519_from_seed
    movs    r0, #MC_ADV_TYPE_CHAT
    strb    r0, [r5, #NODE_OFF_ROLE]
    mov     r0, r5
    ldr     r1, =t_pkt2
    bl      mc_advert_build_packet

    mov     r0, r4
    ldr     r1, =t_pkt2
    bl      mc_mesh_route_rx
    cmp     r0, #ROUTE_FORWARD_FLOOD
    bne     .Lt8_fail
    ldr     r0, [r4, #NODE_OFF_NEIGHBOR_COUNT]
    cmp     r0, #1
    bne     .Lt8_fail

    movs    r0, #1
    b       .Lt8_done
.Lt8_fail:
    movs    r0, #0
.Lt8_done:
    ldr     r1, =.Ln_t8
    bl      report_test
    pop     {r4-r6, pc}


/* ----------------------------------------------------------------------------
 * Test 9: Repeater CLI (ver, get name, set name, stats, clock, set tx)
 * ---------------------------------------------------------------------------- */
    .type test_repeater_cli, %function
    .thumb_func
test_repeater_cli:
    push    {r4, lr}
    sub     sp, sp, #8
    ldr     r4, =t_node
    ldr     r0, =1700001234
    str     r0, [r4, #NODE_OFF_RTC_SEC]
    ldr     r0, =869618000; str  r0, [r4, #(NODE_OFF_RADIO + RCFG_OFF_FREQ_HZ)]
    ldr     r0, =62500;     str  r0, [r4, #(NODE_OFF_RADIO + RCFG_OFF_BW_HZ)]
    movs    r0, #8;         strb r0, [r4, #(NODE_OFF_RADIO + RCFG_OFF_SF)]
    movs    r0, #5;         strb r0, [r4, #(NODE_OFF_RADIO + RCFG_OFF_CR)]

    /* "ver" -> "v1.18.0-asm" (11 bytes) */
    movs    r0, #255; str r0, [sp, #0]
    mov     r0, r4
    ldr     r1, =.Lc_ver
    movs    r2, #3
    ldr     r3, =t_buf1
    bl      mc_repeater_cli
    cmp     r0, #11
    bne     .Lt9_fail
    ldr     r0, =t_buf1
    ldr     r1, =.Le_ver
    movs    r2, #11
    bl      memeq
    cmp     r0, #1
    bne     .Lt9_fail

    /* "set name NodeA" -> "OK" */
    movs    r0, #255; str r0, [sp, #0]
    mov     r0, r4
    ldr     r1, =.Lc_setname
    movs    r2, #14
    ldr     r3, =t_buf1
    bl      mc_repeater_cli
    cmp     r0, #2
    bne     .Lt9_fail

    /* "get name" -> "> NodeA" (7 bytes) */
    movs    r0, #255; str r0, [sp, #0]
    mov     r0, r4
    ldr     r1, =.Lc_getname
    movs    r2, #8
    ldr     r3, =t_buf1
    bl      mc_repeater_cli
    cmp     r0, #7
    bne     .Lt9_fail
    ldr     r0, =t_buf1
    ldr     r1, =.Le_getname
    movs    r2, #7
    bl      memeq
    cmp     r0, #1
    bne     .Lt9_fail

    /* "clock" -> "1700001234" (10 bytes) */
    movs    r0, #255; str r0, [sp, #0]
    mov     r0, r4
    ldr     r1, =.Lc_clock
    movs    r2, #5
    ldr     r3, =t_buf1
    bl      mc_repeater_cli
    cmp     r0, #10
    bne     .Lt9_fail
    ldr     r0, =t_buf1
    ldr     r1, =.Le_clock
    movs    r2, #10
    bl      memeq
    cmp     r0, #1
    bne     .Lt9_fail

    /* "stats" -> starts with "rx=" and len > 10 */
    movs    r0, #255; str r0, [sp, #0]
    mov     r0, r4
    ldr     r1, =.Lc_stats
    movs    r2, #5
    ldr     r3, =t_buf1
    bl      mc_repeater_cli
    cmp     r0, #15
    blo     .Lt9_fail
    ldr     r0, =t_buf1
    ldr     r1, =.Le_stats_pfx
    movs    r2, #3
    bl      memeq
    cmp     r0, #1
    bne     .Lt9_fail

    /* "set tx 15" -> "OK", tx_power == 15 */
    movs    r0, #255; str r0, [sp, #0]
    mov     r0, r4
    ldr     r1, =.Lc_settx
    movs    r2, #9
    ldr     r3, =t_buf1
    bl      mc_repeater_cli
    cmp     r0, #2
    bne     .Lt9_fail
    ldrsb   r0, [r4, #(NODE_OFF_RADIO + RCFG_OFF_TX_POWER)]
    cmp     r0, #15
    bne     .Lt9_fail

    movs    r0, #1
    b       .Lt9_done
.Lt9_fail:
    movs    r0, #0
.Lt9_done:
    add     sp, sp, #8
    ldr     r1, =.Ln_t9
    bl      report_test
    pop     {r4, pc}


/* ----------------------------------------------------------------------------
 * Test 10: Companion v14 binary frames
 * ---------------------------------------------------------------------------- */
    .type test_companion_v14, %function
    .thumb_func
test_companion_v14:
    push    {r4-r5, lr}
    sub     sp, sp, #8
    ldr     r4, =t_node
    ldr     r5, =t_buf2

    /* 10a: CMD_DEVICE_QUERY -> '>' + len + RESP_CODE_DEVICE_INFO(13), ver=14 */
    movs    r0, #255; str r0, [sp, #0]
    mov     r0, r4
    ldr     r1, =.Lf_dev_query
    movs    r2, #5
    mov     r3, r5
    bl      mc_companion_handle_frame
    cmp     r0, #85                 /* 3 + 82 */
    bne     .Lt10_fail
    ldrb    r0, [r5, #0]
    cmp     r0, #COMP_FRAME_OUT
    bne     .Lt10_fail
    ldrb    r0, [r5, #3]
    cmp     r0, #RESP_CODE_DEVICE_INFO
    bne     .Lt10_fail
    ldrb    r0, [r5, #4]
    cmp     r0, #14
    bne     .Lt10_fail

    /* 10b: CMD_APP_START -> RESP_CODE_SELF_INFO(5) + pubkey + radio + name */
    movs    r0, #255; str r0, [sp, #0]
    mov     r0, r4
    ldr     r1, =.Lf_app_start
    movs    r2, #11
    mov     r3, r5
    bl      mc_companion_handle_frame
    cmp     r0, #61                 /* 3 + 58 + name_len */
    blo     .Lt10_fail
    ldrb    r0, [r5, #3]
    cmp     r0, #RESP_CODE_SELF_INFO
    bne     .Lt10_fail

    /* 10c: CMD_GET_DEVICE_TIME -> RESP_CODE_CURR_TIME(9) + 1700001234 */
    movs    r0, #255; str r0, [sp, #0]
    mov     r0, r4
    ldr     r1, =.Lf_get_time
    movs    r2, #4
    mov     r3, r5
    bl      mc_companion_handle_frame
    cmp     r0, #8                  /* 3 + 5 */
    bne     .Lt10_fail
    ldrb    r0, [r5, #3]
    cmp     r0, #RESP_CODE_CURR_TIME
    bne     .Lt10_fail

    /* 10d: CMD_SET_ADVERT_NAME "Comp1" -> RESP_CODE_OK(0) + updates node_name */
    movs    r0, #255; str r0, [sp, #0]
    mov     r0, r4
    ldr     r1, =.Lf_set_name
    movs    r2, #9
    mov     r3, r5
    bl      mc_companion_handle_frame
    cmp     r0, #4
    bne     .Lt10_fail
    ldrb    r0, [r5, #3]
    cmp     r0, #RESP_CODE_OK
    bne     .Lt10_fail
    add     r0, r4, #NODE_OFF_NAME
    ldr     r1, =.Le_comp_name
    movs    r2, #6                  /* "Comp1\0" */
    bl      memeq
    cmp     r0, #1
    bne     .Lt10_fail

    movs    r0, #1
    b       .Lt10_done
.Lt10_fail:
    movs    r0, #0
.Lt10_done:
    add     sp, sp, #8
    ldr     r1, =.Ln_t10
    bl      report_test
    pop     {r4-r5, pc}


/* ----------------------------------------------------------------------------
 * Test 11: SX1262 Mock-SPI init, set_rx, tx, poll_rx, cad sequence verification
 * ---------------------------------------------------------------------------- */
    .type test_sx1262_mock_spi, %function
    .thumb_func
test_sx1262_mock_spi:
    push    {r4-r5, lr}
    sub     sp, sp, #8

    bl      mock_hal_reset_state

    /* Configure RadioParams: 869.618 MHz, BW 62.5 kHz, SF8, CR5, TX 22 dBm,
     * flags = 0x0F (rx_boost | use_tcxo | rx_patch | has_fem), preamble 32, sw 0x1424 */
    ldr     r4, =t_rcfg
    ldr     r0, =869618000; str  r0, [r4, #RCFG_OFF_FREQ_HZ]
    ldr     r0, =62500;     str  r0, [r4, #RCFG_OFF_BW_HZ]
    movs    r0, #8;         strb r0, [r4, #RCFG_OFF_SF]
    movs    r0, #5;         strb r0, [r4, #RCFG_OFF_CR]
    movs    r0, #22;        strb r0, [r4, #RCFG_OFF_TX_POWER]
    movs    r0, #0x0F;      strb r0, [r4, #RCFG_OFF_FLAGS]
    movs    r0, #32;        strh r0, [r4, #RCFG_OFF_PREAMBLE]
    movs    r0, #0x14;      strb r0, [r4, #RCFG_OFF_SW_HI]
    movs    r0, #0x24;      strb r0, [r4, #RCFG_OFF_SW_LO]

    mov     r0, r4
    bl      sx1262_init
    cmp     r0, #0
    bne     .Lt11_fail_init

    /* Verify reset toggled, RF freq == 0x3659C353, img_cal == [0xD7, 0xDB],
     * OCP == 56, RX gain == 0x96, Heltec RX patch bit 0 == 1 */
    ldr     r0, =mock_reset_count; ldr r0, [r0]
    cmp     r0, #2
    bne     .Lt11_fail_init
    ldr     r0, =mock_rf_freq; ldr r0, [r0]
    ldr     r1, =0x3659E353
    cmp     r0, r1
    bne     .Lt11_fail_freq
    ldr     r0, =mock_img_cal
    ldrb    r1, [r0, #0]; cmp r1, #0xD7; bne .Lt11_fail_init
    ldrb    r1, [r0, #1]; cmp r1, #0xDB; bne .Lt11_fail_init
    ldr     r0, =mock_reg_ocp; ldr r0, [r0]
    cmp     r0, #56
    bne     .Lt11_fail_init
    ldr     r0, =mock_reg_rxgain; ldr r0, [r0]
    cmp     r0, #0x96
    bne     .Lt11_fail_init
    ldr     r0, =mock_reg_patch; ldr r0, [r0]
    tst     r0, #1
    beq     .Lt11_fail_init

    /* Test sx1262_set_rx -> FEM mode == 1 */
    bl      sx1262_set_rx
    cmp     r0, #0
    bne     .Lt11_fail_rx
    ldr     r0, =mock_last_fem; ldr r0, [r0]
    cmp     r0, #1
    bne     .Lt11_fail_rx

    /* Test sx1262_tx: arm TX_DONE IRQ, transmit 5 bytes, verify mock_tx_buf */
    ldr     r0, =mock_next_irq
    movs    r1, #SX1262_IRQ_TX_DONE
    str     r1, [r0]
    ldr     r0, =.Lv_tx_sample
    movs    r1, #5
    bl      sx1262_tx
    cmp     r0, #0
    bne     .Lt11_fail_tx
    ldr     r0, =mock_tx_len; ldr r0, [r0]
    cmp     r0, #5
    bne     .Lt11_fail_tx
    ldr     r0, =mock_tx_buf
    ldr     r1, =.Lv_tx_sample
    movs    r2, #5
    bl      memeq
    cmp     r0, #1
    bne     .Lt11_fail_tx

    /* Test sx1262_poll_rx: arm RX_DONE + 5-byte payload + RSSI=-80dBm(160) + SNR=+6dB(24) */
    ldr     r0, =mock_next_irq
    movs    r1, #SX1262_IRQ_RX_DONE
    str     r1, [r0]
    ldr     r0, =mock_rx_len;   movs r1, #5;   str r1, [r0]
    ldr     r0, =mock_pkt_rssi; movs r1, #160; str r1, [r0]
    ldr     r0, =mock_pkt_snr;  movs r1, #24;  str r1, [r0]
    ldr     r0, =mock_rx_buf
    ldr     r1, =.Lv_tx_sample
    movs    r2, #5
1:
    ldrb    r3, [r1], #1
    strb    r3, [r0], #1
    subs    r2, r2, #1
    bne     1b

    ldr     r0, =t_buf1
    movs    r1, #64
    add     r2, sp, #0              /* out_snr */
    add     r3, sp, #4              /* out_rssi */
    bl      sx1262_poll_rx
    cmp     r0, #5
    bne     .Lt11_fail_poll
    ldrsb   r0, [sp, #0]
    cmp     r0, #24
    bne     .Lt11_fail_poll
    ldrb    r0, [sp, #4]
    cmp     r0, #80
    bne     .Lt11_fail_poll
    ldr     r0, =t_buf1
    ldr     r1, =.Lv_tx_sample
    movs    r2, #5
    bl      memeq
    cmp     r0, #1
    bne     .Lt11_fail_poll

    /* Test sx1262_cad clear (0) and busy (1) */
    ldr     r0, =mock_next_irq
    movs    r1, #SX1262_IRQ_CAD_DONE
    str     r1, [r0]
    bl      sx1262_cad
    cmp     r0, #0
    bne     .Lt11_fail_cad

    ldr     r0, =mock_next_irq
    movw    r1, #(SX1262_IRQ_CAD_DONE | SX1262_IRQ_CAD_DETECTED)
    str     r1, [r0]
    bl      sx1262_cad
    cmp     r0, #1
    bne     .Lt11_fail_cad

    movs    r0, #1
    ldr     r1, =.Ln_t11
    b       .Lt11_done
.Lt11_fail_init: ldr r1, =.Ln_t11_init; b .Lt11_fail
.Lt11_fail_freq: ldr r1, =.Ln_t11_freq; b .Lt11_fail
.Lt11_fail_rx:   ldr r1, =.Ln_t11_rx;   b .Lt11_fail
.Lt11_fail_tx:   ldr r1, =.Ln_t11_tx;   b .Lt11_fail
.Lt11_fail_poll: ldr r1, =.Ln_t11_poll; b .Lt11_fail
.Lt11_fail_cad:  ldr r1, =.Ln_t11_cad
.Lt11_fail:
    movs    r0, #0
.Lt11_done:
    add     sp, sp, #8
    bl      report_test
    pop     {r4-r5, pc}
    .ltorg

/* ----------------------------------------------------------------------------
 * Test 12: Companion Group (#test) + Direct (X25519) TX/RX & Auto-ACK Round-Trip
 * ---------------------------------------------------------------------------- */
    .type test_companion_messaging, %function
    .thumb_func
test_companion_messaging:
    push    {r4-r7, lr}
    sub     sp, sp, #12             /* 8B aligned (20 + 12 = 32) */
    ldr     r4, =t_node
    ldr     r5, =t_node2

    /* Initialize Node A ("Comp1") and Node B ("Peer2") with real Ed25519 keypairs */
    mov     r0, r4; movw r1, #NODE_STRUCT_SIZE; bl memzero
    mov     r0, r5; movw r1, #NODE_STRUCT_SIZE; bl memzero
    ldr     r0, =.Lv_seed_a
    add     r1, r4, #NODE_OFF_PRV_KEY
    add     r2, r4, #NODE_OFF_PUB_KEY
    bl      mc_ed25519_from_seed
    ldr     r0, =.Lv_seed_b
    add     r1, r5, #NODE_OFF_PRV_KEY
    add     r2, r5, #NODE_OFF_PUB_KEY
    bl      mc_ed25519_from_seed
    movs    r0, #'P'; strb r0, [r4, #(NODE_OFF_NAME + 0)]
    movs    r0, #'K'; strb r0, [r4, #(NODE_OFF_NAME + 1)]
    movs    r0, #'I'; strb r0, [r4, #(NODE_OFF_NAME + 2)]
    movs    r0, #'O'; strb r0, [r4, #(NODE_OFF_NAME + 3)]
    ldr     r0, =1796300500
    str     r0, [r4, #NODE_OFF_RTC_SEC]
    str     r0, [r5, #NODE_OFF_RTC_SEC]

    /* 1. CMD_DEVICE_QUERY (sets app_ver = 3) + CMD_SET_CHANNEL(1, "#test", key16) */
    movs    r0, #255; str r0, [sp, #0]
    mov     r0, r4; ldr r1, =.Lf_dev_query; movs r2, #5; ldr r3, =t_buf2
    bl      mc_companion_handle_frame

    movs    r0, #255; str r0, [sp, #0]
    mov     r0, r4; ldr r1, =.Lf_set_ch1; movs r2, #53; ldr r3, =t_buf2
    bl      mc_companion_handle_frame
    cmp     r0, #4
    bne     .Lt12_fail
    ldr     r6, =t_buf2
    ldrb    r0, [r6, #3]
    cmp     r0, #RESP_CODE_OK
    bne     .Lt12_fail

    /* 2. CMD_GET_CHANNEL(1) -> RESP_CODE_CHANNEL_INFO(18), idx=1, "#test" */
    movs    r0, #255; str r0, [sp, #0]
    mov     r0, r4; ldr r1, =.Lf_get_ch1; movs r2, #5; mov r3, r6
    bl      mc_companion_handle_frame
    cmp     r0, #53                 /* 3 + 50 */
    bne     .Lt12_fail
    ldrb    r0, [r6, #3]; cmp r0, #RESP_CODE_CHANNEL_INFO; bne .Lt12_fail
    ldrb    r0, [r6, #4]; cmp r0, #1; bne .Lt12_fail

    /* 3. CMD_SEND_CHANNEL_TXT_MSG on ch[1] ("#test"): "Privet!" */
    movs    r0, #255; str r0, [sp, #0]
    mov     r0, r4; ldr r1, =.Lf_send_ch1; movs r2, #17; mov r3, r6
    bl      mc_companion_handle_frame
    cmp     r0, #4
    bne     .Lt12_fail
    ldrh    r0, [r4, #NODE_OFF_FLAGS]
    tst     r0, #NODE_FLAG_TX_PENDING
    beq     .Lt12_fail

    /* Encode g_comp_tx_pkt -> raw LoRa bytes -> parse into t_pkt -> receive on Node B! */
    ldr     r0, =g_comp_tx_pkt
    ldr     r1, =t_buf1
    bl      mc_packet_encode
    cmp     r0, #20
    ble     .Lt12_fail
    mov     r1, r0
    ldr     r0, =t_buf1
    ldr     r2, =t_pkt
    bl      mc_packet_parse
    cmp     r0, #1
    bne     .Lt12_fail
    /* Verify channel hash byte == 0xFC (SHA256(10..1f)[0]) */
    ldr     r0, =t_pkt
    ldrb    r0, [r0, #PKT_OFF_PAYLOAD]
    cmp     r0, #0xFC
    bne     .Lt12_fail

    mov     r0, r5
    ldr     r1, =t_pkt
    mov     r2, r6
    ldr     r3, =t_pkt2
    bl      mc_companion_rx_packet
    cmp     r0, #4                  /* '>' + [1,0] + [PUSH_CODE_MSG_WAITING=0x83] */
    bne     .Lt12_fail
    ldrb    r0, [r6, #3]
    cmp     r0, #PUSH_CODE_MSG_WAITING
    bne     .Lt12_fail

    /* 4. CMD_SYNC_NEXT_MESSAGE -> V3 channel msg (17) + "PKIO: Privet!" */
    movs    r0, #255; str r0, [sp, #0]
    mov     r0, r5; ldr r1, =.Lf_sync_msg; movs r2, #4; mov r3, r6
    bl      mc_companion_handle_frame
    cmp     r0, #27                 /* 3 + 11(V3 hdr) + 13("PKIO: Privet!") */
    bne     .Lt12_fail
    ldrb    r0, [r6, #3]; cmp r0, #RESP_CODE_CHANNEL_MSG_V3; bne .Lt12_fail
    ldrb    r0, [r6, #7]; cmp r0, #1; bne .Lt12_fail        /* chan_idx = 1 */
    adds    r0, r6, #14
    ldr     r1, =.Le_ch1_text
    movs    r2, #13
    bl      memeq
    cmp     r0, #1
    bne     .Lt12_fail

    /* 5. Direct Message: register Node B in Node A's neighbors & vice versa, send DM + verify auto-ACK! */
    movs    r0, #1
    str     r0, [r4, #NODE_OFF_NEIGHBOR_COUNT]
    str     r0, [r5, #NODE_OFF_NEIGHBOR_COUNT]
    movs    r2, #0
1:  add     r0, r5, #NODE_OFF_PUB_KEY; ldrb r1, [r0, r2]; add r0, r4, #NODE_OFF_NEIGHBORS; strb r1, [r0, r2]
    add     r0, r4, #NODE_OFF_PUB_KEY; ldrb r1, [r0, r2]; add r0, r5, #NODE_OFF_NEIGHBORS; strb r1, [r0, r2]
    adds    r2, r2, #1; cmp r2, #32; blo 1b

    /* Build CMD_SEND_TXT_MSG frame dynamically in t_buf1 with Node B's 6-byte pubkey prefix */
    ldr     r7, =t_buf1
    movs    r0, #'<'; strb r0, [r7, #0]
    movs    r0, #16;  strb r0, [r7, #1]
    movs    r0, #0;   strb r0, [r7, #2]
    movs    r0, #CMD_SEND_TXT_MSG; strb r0, [r7, #3]
    movs    r0, #0;   strb r0, [r7, #4]     /* TXT_TYPE_PLAIN */
    movs    r0, #0;   strb r0, [r7, #5]     /* attempt = 0 */
    movs    r0, #1;   strb r0, [r7, #6]     /* ts = 1 */
    movs    r0, #0;   strb r0, [r7, #7]; strb r0, [r7, #8]; strb r0, [r7, #9]
    movs    r2, #0
2:  add     r0, r5, #NODE_OFF_PUB_KEY; ldrb r1, [r0, r2]; adds r3, r2, #10; strb r1, [r7, r3]
    adds    r2, r2, #1; cmp r2, #6; blo 2b
    movs    r0, #'Y'; strb r0, [r7, #16]
    movs    r0, #'o'; strb r0, [r7, #17]
    movs    r0, #'!'; strb r0, [r7, #18]

    movs    r0, #0; bl mc_ack_table_init
    movs    r0, #255; str r0, [sp, #0]
    mov     r0, r4; mov r1, r7; movs r2, #19; mov r3, r6
    bl      mc_companion_handle_frame
    cmp     r0, #13                 /* 3 + [RESP_CODE_SENT=6, 0, ack4, timeout4] */
    bne     .Lt12_fail
    ldrb    r0, [r6, #3]; cmp r0, #RESP_CODE_SENT; bne .Lt12_fail

    /* Deliver g_comp_tx_pkt to Node B -> decrypts DM + produces auto-ACK in t_pkt2! */
    mov     r0, r5
    ldr     r1, =g_comp_tx_pkt
    mov     r2, r6
    ldr     r3, =t_pkt2
    bl      mc_companion_rx_packet
    cmp     r0, #4
    bne     .Lt12_fail
    ldr     r0, =t_pkt2
    ldrh    r0, [r0, #PKT_OFF_PAYLOAD_LEN]
    cmp     r0, #4
    bne     .Lt12_fail

    /* Deliver auto-ACK t_pkt2 back to Node A -> emits PUSH_CODE_SEND_CONFIRMED (0x82)! */
    mov     r0, r4
    ldr     r1, =t_pkt2
    mov     r2, r6
    movs    r3, #0
    bl      mc_companion_rx_packet
    cmp     r0, #12
    bne     .Lt12_fail
    ldrb    r0, [r6, #3]
    cmp     r0, #PUSH_CODE_SEND_CONFIRMED
    bne     .Lt12_fail

    movs    r0, #1
    b       .Lt12_done
.Lt12_fail:
    movs    r0, #0
.Lt12_done:
    add     sp, sp, #12
    ldr     r1, =.Ln_t12
    bl      report_test
    pop     {r4-r7, pc}
    .ltorg


    .section .rodata
.Ls_pass:           .asciz "[PASS] "
.Ls_fail:           .asciz "[FAIL] "
.Ls_nl:             .asciz "\n"
.Ls_summary_ok:     .asciz "ALL ARM PROTOCOL & SX1262 TESTS PASSED!\n"
.Ls_summary_fail:   .asciz "SOME TESTS FAILED!\n"

.Ln_t1:  .asciz "packet_parse_encode_flood"
.Ln_t2:  .asciz "packet_transport_codes_2b_hop"
.Ln_t3:  .asciz "packet_3b_hop_and_reject_invalid"
.Ln_t4:  .asciz "packet_hash_normal_and_trace"
.Ln_t5:  .asciz "seen_table_dedup_ring"
.Ln_t6:  .asciz "advert_encode_build_verify"
.Ln_t7:  .asciz "radio_airtime_math"
.Ln_t8:  .asciz "mesh_routing_flood_direct_trace_advert"
.Ln_t9:  .asciz "repeater_cli"
.Ln_t10: .asciz "companion_v14_frames"
.Ln_t11: .asciz "sx1262_mock_spi_init_tx_rx_cad"
.Ln_t11_init: .asciz "sx1262_init"
.Ln_t11_freq: .asciz "sx1262_freq"
.Ln_t11_rx:   .asciz "sx1262_set_rx"
.Ln_t11_tx:   .asciz "sx1262_tx"
.Ln_t11_poll: .asciz "sx1262_poll_rx"
.Ln_t11_cad:  .asciz "sx1262_cad"
.Ln_t12:      .asciz "companion_grp_and_dm_tx_rx_ack"

.Lv_pkt_flood:  .byte 0x09, 0x03, 0xAA, 0xBB, 0xCC, 1, 2, 3, 4, 5
.Lv_pkt_tc:     .byte 0x10, 0x34, 0x12, 0xCD, 0xAB, 0x41, 7, 8, 9
.Lv_pkt_3b:     .byte 0x09, 0x82, 0x11, 0x22, 0x33, 0x44, 0x55, 0x66, 0x55
.Lv_bad_ver:    .byte 0x49, 0x00, 0x01
.Lv_bad_hash4:  .byte 0x09, 0xC0, 0x01
.Lv_bad_trunc:  .byte 0x09, 0x05, 0x01, 0x02
.Lv_bad_tc:     .byte 0x00, 0x01, 0x02

.Ls_adv_name:   .asciz "Asm Rptr"
.Lv_seed_a:
    .byte 0x11,0x22,0x33,0x44,0x55,0x66,0x77,0x88,0x99,0xAA,0xBB,0xCC,0xDD,0xEE,0xFF,0x01
    .byte 0x10,0x20,0x30,0x40,0x50,0x60,0x70,0x80,0x90,0xA0,0xB0,0xC0,0xD0,0xE0,0xF0,0x02
.Lv_seed_b:
    .byte 0xAA,0xBB,0xCC,0xDD,0xEE,0xFF,0x00,0x11,0x22,0x33,0x44,0x55,0x66,0x77,0x88,0x99
    .byte 0x01,0x02,0x03,0x04,0x05,0x06,0x07,0x08,0x09,0x0A,0x0B,0x0C,0x0D,0x0E,0x0F,0x10

.Lc_ver:        .ascii "ver"
.Le_ver:        .ascii "v1.18.0-asm"
.Lc_setname:    .ascii "set name NodeA"
.Lc_getname:    .ascii "get name"
.Le_getname:    .ascii "> NodeA"
.Lc_clock:      .ascii "clock"
.Le_clock:      .ascii "1700001234"
.Lc_stats:      .ascii "stats"
.Le_stats_pfx:  .ascii "rx="
.Lc_settx:      .ascii "set tx 15"

.Lf_dev_query:  .byte '<', 2, 0, CMD_DEVICE_QUERY, 3
.Lf_app_start:  .byte '<', 8, 0, CMD_APP_START, 3, 0, 0, 0, 0, 0, 0
.Lf_get_time:   .byte '<', 1, 0, CMD_GET_DEVICE_TIME
.Lf_set_name:   .byte '<', 6, 0, CMD_SET_ADVERT_NAME, 'C', 'o', 'm', 'p', '1'
.Le_comp_name:  .asciz "Comp1"
.Lf_set_ch1:
    .byte '<', 50, 0, CMD_SET_CHANNEL, 1
    .ascii "#test"
    .space 27, 0
    .byte 0x10,0x11,0x12,0x13,0x14,0x15,0x16,0x17,0x18,0x19,0x1a,0x1b,0x1c,0x1d,0x1e,0x1f
.Lf_get_ch1:    .byte '<', 2, 0, CMD_GET_CHANNEL, 1
.Lf_send_ch1:   .byte '<', 14, 0, CMD_SEND_CHANNEL_TXT_MSG, 0, 1, 0x10, 0x20, 0x30, 0x40, 'P','r','i','v','e','t','!'
.Lf_sync_msg:   .byte '<', 1, 0, CMD_SYNC_NEXT_MESSAGE
.Le_ch1_text:   .ascii "PKIO: Privet!"

.Lv_tx_sample:  .byte 0x09, 0x00, 0xDE, 0xAD, 0xBE
