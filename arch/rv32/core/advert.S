/* ============================================================================
 * MeshCore Pure Assembly (RV32IMAC) — Advertisement Encoding, Signing & Verify
 * Implements:
 *   mc_advert_encode_data(u8 adv_type, i32 lat_udeg, i32 lon_udeg,
 *                         u32 has_loc, const u8 *name, u32 name_len,
 *                         u8 *out32) -> u32 len
 *   mc_advert_build_packet(const NodeState *node, Packet *pkt) -> u32 (1=ok)
 *   mc_advert_verify_packet(const Packet *pkt) -> u32 (1=valid, 0=invalid)
 * ============================================================================ */

.include "meshcore_consts.inc"

/* ----------------------------------------------------------------------------
 * Internal helper: u32 utf8_prefix_len(const u8 *text, u32 len, u32 max_bytes)
 *   Matches meshcore::util::valid_utf8_prefix_len exactly.
 *   a0 = text, a1 = len, a2 = max_bytes -> returns valid prefix length in a0.
 * ---------------------------------------------------------------------------- */
.section .text.mc_utf8_prefix_len, "ax", @progbits
.balign 4
.type mc_utf8_prefix_len, @function
mc_utf8_prefix_len:
    li      t0, 0                       /* offset = 0 */
.Lutf8_loop:
    bgeu    t0, a1, .Lutf8_done
    add     t1, a0, t0
    lbu     t2, 0(t1)                   /* first = text[offset] */
    beqz    t2, .Lutf8_done             /* stop on NUL */

    /* Classify lead byte */
    li      t3, 0x80
    bltu    t2, t3, .Lutf8_seq1         /* 0x00..0x7F -> 1 byte */
    li      t3, 0xC2
    bltu    t2, t3, .Lutf8_done         /* invalid lead */
    li      t3, 0xE0
    bltu    t2, t3, .Lutf8_seq2         /* 0xC2..0xDF -> 2 bytes */
    li      t3, 0xF0
    bltu    t2, t3, .Lutf8_seq3         /* 0xE0..0xEF -> 3 bytes */
    li      t3, 0xF5
    bltu    t2, t3, .Lutf8_seq4         /* 0xF0..0xF4 -> 4 bytes */
    j       .Lutf8_done

.Lutf8_seq1:
    addi    t4, t0, 1
    bgtu    t4, a2, .Lutf8_done
    mv      t0, t4
    j       .Lutf8_loop

.Lutf8_seq2:
    addi    t4, t0, 2
    bgtu    t4, a2, .Lutf8_done
    bgtu    t4, a1, .Lutf8_done
    lbu     t5, 1(t1)
    andi    t6, t5, 0xC0
    li      t3, 0x80
    bne     t6, t3, .Lutf8_done
    mv      t0, t4
    j       .Lutf8_loop

.Lutf8_seq3:
    addi    t4, t0, 3
    bgtu    t4, a2, .Lutf8_done
    bgtu    t4, a1, .Lutf8_done
    lbu     t5, 1(t1)                   /* second */
    andi    t6, t5, 0xC0
    li      t3, 0x80
    bne     t6, t3, .Lutf8_done
    lbu     t6, 2(t1)
    andi    t6, t6, 0xC0
    bne     t6, t3, .Lutf8_done
    /* Reject overlong E0 < A0 and surrogate ED > 9F */
    li      t3, 0xE0
    bne     t2, t3, .Lutf8_seq3_ed
    li      t3, 0xA0
    bltu    t5, t3, .Lutf8_done
.Lutf8_seq3_ed:
    li      t3, 0xED
    bne     t2, t3, .Lutf8_seq3_ok
    li      t3, 0xA0
    bgeu    t5, t3, .Lutf8_done
.Lutf8_seq3_ok:
    mv      t0, t4
    j       .Lutf8_loop

.Lutf8_seq4:
    addi    t4, t0, 4
    bgtu    t4, a2, .Lutf8_done
    bgtu    t4, a1, .Lutf8_done
    lbu     t5, 1(t1)                   /* second */
    li      t3, 0x80
    andi    t6, t5, 0xC0
    bne     t6, t3, .Lutf8_done
    lbu     t6, 2(t1)
    andi    t6, t6, 0xC0
    bne     t6, t3, .Lutf8_done
    lbu     t6, 3(t1)
    andi    t6, t6, 0xC0
    bne     t6, t3, .Lutf8_done
    /* Reject overlong F0 < 90 and > U+10FFFF F4 > 8F */
    li      t3, 0xF0
    bne     t2, t3, .Lutf8_seq4_f4
    li      t3, 0x90
    bltu    t5, t3, .Lutf8_done
.Lutf8_seq4_f4:
    li      t3, 0xF4
    bne     t2, t3, .Lutf8_seq4_ok
    li      t3, 0x90
    bgeu    t5, t3, .Lutf8_done
.Lutf8_seq4_ok:
    mv      t0, t4
    j       .Lutf8_loop

.Lutf8_done:
    mv      a0, t0
    ret
.size mc_utf8_prefix_len, .-mc_utf8_prefix_len

/* ----------------------------------------------------------------------------
 * u32 mc_advert_encode_data(u8 adv_type, i32 lat_udeg, i32 lon_udeg,
 *                           u32 has_loc, const u8 *name, u32 name_len,
 *                           u8 *out32)
 *   a0 = adv_type, a1 = lat_udeg, a2 = lon_udeg, a3 = has_loc,
 *   a4 = name, a5 = name_len, a6 = out32
 *   Returns encoded length (1..32).
 * ---------------------------------------------------------------------------- */
.section .text.mc_advert_encode_data, "ax", @progbits
.balign 4
.globl mc_advert_encode_data
.type mc_advert_encode_data, @function
mc_advert_encode_data:
    addi    sp, sp, -32
    sw      ra, 0(sp)
    sw      s0, 4(sp)
    sw      s1, 8(sp)
    sw      s2, 12(sp)
    sw      s3, 16(sp)

    andi    s0, a0, 0x0F                /* s0 = flags */
    mv      s1, a6                      /* s1 = out32 */
    li      s2, 1                       /* s2 = i = 1 */
    mv      s3, a4                      /* s3 = name */

    beqz    a3, .Ladv_no_loc
    ori     s0, s0, MC_ADV_LATLON_MASK
    /* Store lat_udeg LE at out32[1..4] */
    sb      a1, 1(s1)
    srli    t0, a1, 8
    sb      t0, 2(s1)
    srli    t0, a1, 16
    sb      t0, 3(s1)
    srli    t0, a1, 24
    sb      t0, 4(s1)
    /* Store lon_udeg LE at out32[5..8] */
    sb      a2, 5(s1)
    srli    t0, a2, 8
    sb      t0, 6(s1)
    srli    t0, a2, 16
    sb      t0, 7(s1)
    srli    t0, a2, 24
    sb      t0, 8(s1)
    li      s2, 9

.Ladv_no_loc:
    beqz    s3, .Ladv_finish
    beqz    a5, .Ladv_finish

    /* UTF-8 safe prefix length up to (32 - i) */
    mv      a0, s3
    mv      a1, a5
    li      t0, MC_MAX_ADVERT_DATA_SIZE
    sub     a2, t0, s2
    call    mc_utf8_prefix_len          /* a0 = n */
    beqz    a0, .Ladv_finish

    ori     s0, s0, MC_ADV_NAME_MASK
    mv      t0, s3
    add     t1, s1, s2
    mv      t2, a0
.Ladv_copy_name:
    lbu     t3, 0(t0)
    sb      t3, 0(t1)
    addi    t0, t0, 1
    addi    t1, t1, 1
    addi    t2, t2, -1
    bnez    t2, .Ladv_copy_name
    add     s2, s2, a0

.Ladv_finish:
    sb      s0, 0(s1)
    mv      a0, s2

    lw      ra, 0(sp)
    lw      s0, 4(sp)
    lw      s1, 8(sp)
    lw      s2, 12(sp)
    lw      s3, 16(sp)
    addi    sp, sp, 32
    ret
.size mc_advert_encode_data, .-mc_advert_encode_data

/* ----------------------------------------------------------------------------
 * u32 mc_advert_build_packet(const NodeState *node, Packet *pkt)
 *   a0 = node, a1 = pkt
 *   Builds signed MC_PT_ADVERT (ROUTE_FLOOD):
 *     payload = pub_key(32) || rtc_sec(4 LE) || sig(64) || app_data(N)
 *     sig = Ed25519_sign(pub_key || rtc_sec || app_data)
 *   Returns 1 on success, 0 on error.
 * ---------------------------------------------------------------------------- */
.section .text.mc_advert_build_packet, "ax", @progbits
.balign 4
.globl mc_advert_build_packet
.type mc_advert_build_packet, @function
mc_advert_build_packet:
    beqz    a0, .Lbld_err
    beqz    a1, .Lbld_err

    /* Stack layout (128 bytes, 16-byte aligned):
     *   0..67:   sign_msg (32 pub + 4 ts + 32 app_data = 68 bytes)
     *   96..115: saved ra, s0, s1, s2, s3
     */
    addi    sp, sp, -128
    sw      ra, 96(sp)
    sw      s0, 100(sp)
    sw      s1, 104(sp)
    sw      s2, 108(sp)
    sw      s3, 112(sp)

    mv      s0, a0                      /* s0 = node */
    mv      s1, a1                      /* s1 = pkt */

    /* Zero first 12 bytes of Packet header metadata */
    sw      zero, 0(s1)
    sw      zero, 4(s1)
    sw      zero, 8(s1)

    /* header = (MC_PT_ADVERT << 2) | MC_ROUTE_FLOOD = 0x11; path_len = (hash_mode << 6) */
    li      t0, ((MC_PT_ADVERT << MC_PH_TYPE_SHIFT) | MC_ROUTE_FLOOD)
    sb      t0, PKT_OFF_HEADER(s1)
    lhu     t0, NODE_OFF_FLAGS(s0)
    srli    t0, t0, NODE_FLAG_HASH_MODE_SHIFT
    andi    t0, t0, 3
    li      t1, 2
    bleu    t0, t1, 1f
    li      t0, 0
1:  slli    t0, t0, 6
    sb      t0, PKT_OFF_PATH_LEN(s1)

    /* Measure NUL-terminated node_name length (max 31) */
    addi    t0, s0, NODE_OFF_NAME
    li      a5, 0
    li      t1, 31
.Lbld_strlen:
    bgeu    a5, t1, .Lbld_strlen_done
    add     t2, t0, a5
    lbu     t3, 0(t2)
    beqz    t3, .Lbld_strlen_done
    addi    a5, a5, 1
    j       .Lbld_strlen
.Lbld_strlen_done:

    /* Encode app_data directly into sign_msg[36..67] */
    .weak mc_timeserve_is_serving
    lbu     a0, NODE_OFF_ROLE(s0)
    lw      a1, NODE_OFF_LAT(s0)
    lw      a2, NODE_OFF_LON(s0)
    or      t0, a1, a2
    snez    a3, t0                      /* has_loc = (lat != 0 || lon != 0) */
    addi    a4, s0, NODE_OFF_NAME
    addi    a6, sp, 36                  /* out32 = &sign_msg[36] */
    call    mc_advert_encode_data
    mv      s2, a0                      /* s2 = app_len (1..32) */

    /* If repeater is serving network time, splice FEAT1_TIME_SERVER (0x4000) into sign_msg[36..] */
    lbu     t0, NODE_OFF_ROLE(s0)
    li      t1, MC_ADV_TYPE_REPEATER
    bne     t0, t1, .Lbld_no_tsrv
    la      t0, mc_timeserve_is_serving
    beqz    t0, .Lbld_no_tsrv
    jalr    ra, t0, 0
    beqz    a0, .Lbld_no_tsrv
    addi    t5, sp, 36
    lbu     t0, 0(t5)                   /* flags */
    li      t1, 1
    andi    t2, t0, MC_ADV_LATLON_MASK
    beqz    t2, 1f
    li      t1, 9
1:  sub     t2, s2, t1                  /* tail_len */
    li      t3, 30
    sub     t3, t3, t1                  /* max_tail = 32 - (ins + 2) */
    bleu    t2, t3, 2f
    mv      t2, t3
3:  beqz    t2, 2f
    add     t4, t1, t2
    add     t4, t5, t4
    lbu     t4, 0(t4)
    andi    t4, t4, 0xC0
    li      t6, 0x80
    bne     t4, t6, 2f
    addi    t2, t2, -1
    j       3b
2:  mv      t3, t2
4:  beqz    t3, 5f
    addi    t3, t3, -1
    add     t4, t1, t3
    add     t6, t5, t4
    lbu     a0, 0(t6)
    sb      a0, 2(t6)
    j       4b
5:  add     t6, t5, t1
    sb      zero, 0(t6)
    li      a0, 0x40
    sb      a0, 1(t6)
    ori     t0, t0, MC_ADV_FEAT1_MASK
    bnez    t2, 6f
    andi    t0, t0, ~MC_ADV_NAME_MASK
6:  sb      t0, 0(t5)
    add     s2, t1, t2
    addi    s2, s2, 2
.Lbld_no_tsrv:

    /* Copy pub_key(32) into sign_msg[0..31] and pkt->payload[0..31] */
    addi    t0, s0, NODE_OFF_PUB_KEY
    mv      t1, sp
    addi    t2, s1, PKT_OFF_PAYLOAD
    li      t3, MC_PUB_KEY_SIZE
.Lbld_copy_pub:
    lbu     t4, 0(t0)
    sb      t4, 0(t1)
    sb      t4, 0(t2)
    addi    t0, t0, 1
    addi    t1, t1, 1
    addi    t2, t2, 1
    addi    t3, t3, -1
    bnez    t3, .Lbld_copy_pub

    /* Store rtc_sec (4B LE) at sign_msg[32..35] and pkt->payload[32..35] */
    lw      t0, NODE_OFF_RTC_SEC(s0)
    sb      t0, 32(sp)
    sb      t0, (PKT_OFF_PAYLOAD + 32)(s1)
    srli    t1, t0, 8
    sb      t1, 33(sp)
    sb      t1, (PKT_OFF_PAYLOAD + 33)(s1)
    srli    t1, t0, 16
    sb      t1, 34(sp)
    sb      t1, (PKT_OFF_PAYLOAD + 34)(s1)
    srli    t1, t0, 24
    sb      t1, 35(sp)
    sb      t1, (PKT_OFF_PAYLOAD + 35)(s1)

    /* Copy app_data from sign_msg[36..36+app_len] into pkt->payload[100..] */
    addi    t0, sp, 36
    addi    t1, s1, (PKT_OFF_PAYLOAD + 100)
    mv      t2, s2
.Lbld_copy_app:
    lbu     t3, 0(t0)
    sb      t3, 0(t1)
    addi    t0, t0, 1
    addi    t1, t1, 1
    addi    t2, t2, -1
    bnez    t2, .Lbld_copy_app

    /* Sign sign_msg[0..36+app_len] -> pkt->payload[36..99] */
    addi    a0, s0, NODE_OFF_PRV_KEY
    addi    a1, s0, NODE_OFF_PUB_KEY
    mv      a2, sp
    addi    a3, s2, 36
    addi    a4, s1, (PKT_OFF_PAYLOAD + 36)
    call    mc_ed25519_sign

    /* Set pkt->payload_len = 100 + app_len */
    addi    t0, s2, 100
    sh      t0, PKT_OFF_PAYLOAD_LEN(s1)

    li      a0, 1
    lw      ra, 96(sp)
    lw      s0, 100(sp)
    lw      s1, 104(sp)
    lw      s2, 108(sp)
    lw      s3, 112(sp)
    addi    sp, sp, 128
    ret

.Lbld_err:
    li      a0, 0
    ret
.size mc_advert_build_packet, .-mc_advert_build_packet

/* ----------------------------------------------------------------------------
 * u32 mc_advert_verify_packet(const Packet *pkt)
 *   a0 = pkt
 *   Checks payload_len in [100, 132] and verifies Ed25519 signature over
 *   pub_key(32) || timestamp(4) || app_data(payload_len - 100).
 *   Returns 1 if valid, 0 if invalid.
 * ---------------------------------------------------------------------------- */
.section .text.mc_advert_verify_packet, "ax", @progbits
.balign 4
.globl mc_advert_verify_packet
.type mc_advert_verify_packet, @function
mc_advert_verify_packet:
    beqz    a0, .Lver_fail
    /* FIX #58 (0.9.0-dev.28): strictly reject ADVERT packets with an unsigned
     * tail exceeding MC_MAX_ADVERT_DATA_SIZE (32 B) — closes flood-dedup bypass. */
    lhu     t0, PKT_OFF_PAYLOAD_LEN(a0)
    li      t1, 100
    bltu    t0, t1, .Lver_fail
    li      t1, (100 + MC_MAX_ADVERT_DATA_SIZE)
    bgtu    t0, t1, .Lver_fail

    addi    sp, sp, -96
    sw      ra, 80(sp)
    sw      s0, 84(sp)

    mv      s0, a0                      /* s0 = pkt */
    addi    t2, t0, -100                /* t2 = app_len (0..32) */

    /* Build msg = payload[0..35] || payload[100..100+app_len] on stack[0..] */
    addi    t0, s0, PKT_OFF_PAYLOAD
    mv      t1, sp
    li      t3, 36
.Lver_copy_hdr:
    lbu     t4, 0(t0)
    sb      t4, 0(t1)
    addi    t0, t0, 1
    addi    t1, t1, 1
    addi    t3, t3, -1
    bnez    t3, .Lver_copy_hdr

    beqz    t2, .Lver_do_verify
    addi    t0, s0, (PKT_OFF_PAYLOAD + 100)
    addi    t1, sp, 36
    mv      t3, t2
.Lver_copy_app:
    lbu     t4, 0(t0)
    sb      t4, 0(t1)
    addi    t0, t0, 1
    addi    t1, t1, 1
    addi    t3, t3, -1
    bnez    t3, .Lver_copy_app

.Lver_do_verify:
    /* mc_ed25519_verify(pub32, msg, 36 + app_len, sig64) */
    addi    a0, s0, PKT_OFF_PAYLOAD
    mv      a1, sp
    addi    a2, t2, 36
    addi    a3, s0, (PKT_OFF_PAYLOAD + 36)
    call    mc_ed25519_verify

    lw      ra, 80(sp)
    lw      s0, 84(sp)
    addi    sp, sp, 96
    ret

.Lver_fail:
    li      a0, 0
    ret
.size mc_advert_verify_packet, .-mc_advert_verify_packet
