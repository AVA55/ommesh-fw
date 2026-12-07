/* ============================================================================
 * MeshCore Pure Xtensa LX7 Assembly — Advertisement Encoding, Building & Verify
 * Windowed ABI, dc232b + ESP32-S3 compatible.
 * ============================================================================ */

#undef BOARD_HELTEC_V4
#undef BOARD_HELTEC_V3
#undef BOARD_HELTEC_PAPER
#undef BOARD_T3S3
#include "meshcore_consts.inc"

    .text

/* ----------------------------------------------------------------------------
 * u32 mc_advert_encode_data(u8 adv_type, i32 lat_udeg, i32 lon_udeg,
 *                           u32 has_loc, const u8 *name, u32 name_len,
 *                           u8 *out32)
 *   a2 = adv_type, a3 = lat_udeg, a4 = lon_udeg, a5 = has_loc,
 *   a6 = name, a7 = name_len, [sp + 16] = out32 (7th argument!)
 *   Returns encoded length (1..32).
 * ---------------------------------------------------------------------------- */
    .align 4
    .global mc_advert_encode_data
    .type mc_advert_encode_data, @function
mc_advert_encode_data:
    entry   sp, 16

    l32i    a8, sp, 16              /* a8 = out32 (7th arg from caller stack) */
    extui   a9, a2, 0, 4            /* flags = adv_type & 0x0F */
    movi    a10, 1                  /* i = 1 */

    beqz    a5, .Ladv_no_loc
    /* flags |= MC_ADV_LATLON_MASK (0x10) */
    movi    a11, MC_ADV_LATLON_MASK
    or      a9, a9, a11

    /* Write lat_udeg LE byte-by-byte at out32 + 1 */
    s8i     a3, a8, 1
    extui   a11, a3, 8, 8
    s8i     a11, a8, 2
    extui   a11, a3, 16, 8
    s8i     a11, a8, 3
    extui   a11, a3, 24, 8
    s8i     a11, a8, 4

    /* Write lon_udeg LE byte-by-byte at out32 + 5 */
    s8i     a4, a8, 5
    extui   a11, a4, 8, 8
    s8i     a11, a8, 6
    extui   a11, a4, 16, 8
    s8i     a11, a8, 7
    extui   a11, a4, 24, 8
    s8i     a11, a8, 8

    movi    a10, 9                  /* i = 9 */

.Ladv_no_loc:
    beqz    a6, .Ladv_finish
    beqz    a7, .Ladv_finish

    /* rem = MC_MAX_ADVERT_DATA_SIZE (32) - i */
    movi    a11, MC_MAX_ADVERT_DATA_SIZE
    sub     a11, a11, a10
    beqz    a11, .Ladv_finish

    /* UTF-8 safe prefix truncation */
    mov     a12, a7                 /* n = name_len */
    bgeu    a11, a12, .Ladv_copy_name
    mov     a12, a11                /* n = rem; back up while name[n] is 10xxxxxx */

.Ladv_utf8_loop:
    beqz    a12, .Ladv_finish
    add     a13, a6, a12
    l8ui    a14, a13, 0
    movi    a15, 0xC0
    and     a14, a14, a15
    movi    a15, 0x80
    bne     a14, a15, .Ladv_copy_name
    addi    a12, a12, -1
    j       .Ladv_utf8_loop

.Ladv_copy_name:
    beqz    a12, .Ladv_finish
    movi    a11, MC_ADV_NAME_MASK
    or      a9, a9, a11

    add     a13, a8, a10            /* dst = out32 + i */
    mov     a14, a6                 /* src = name */
    add     a10, a10, a12           /* i += n */
.Ladv_cp_loop:
    l8ui    a15, a14, 0
    s8i     a15, a13, 0
    addi    a14, a14, 1
    addi    a13, a13, 1
    addi    a12, a12, -1
    bnez    a12, .Ladv_cp_loop

.Ladv_finish:
    s8i     a9, a8, 0               /* out32[0] = flags */
    mov     a2, a10                 /* return i */
    retw.n
    .size mc_advert_encode_data, .-mc_advert_encode_data


/* ----------------------------------------------------------------------------
 * u32 mc_advert_build_packet(const NodeState *node, Packet *pkt)
 *   a2 = node, a3 = pkt
 *   Builds signed MC_PT_ADVERT (ROUTE_FLOOD):
 *     payload = pub_key(32) || rtc_sec(4 LE) || sig(64) || app_data(N)
 *     sig = Ed25519_sign(prv64, pub32, pub_key || rtc_sec || app_data)
 *   Stack frame (160 bytes):
 *     [0..15]   outgoing arg area (7th arg to mc_advert_encode_data at [sp+0])
 *     [16..47]  app_data[32]
 *     [48..119] msg[72] (32 + 4 + 32 = 68 bytes)
 *     [128..159] window save area (32B)
 *   Returns 1 on success, 0 on error.
 * ---------------------------------------------------------------------------- */
    .align 4
    .global mc_advert_build_packet
    .type mc_advert_build_packet, @function
mc_advert_build_packet:
    entry   sp, 160

    /* a2 = node, a3 = pkt */
    /* Compute name_len = strlen(node + NODE_OFF_NAME) capped at 31 */
    addi    a8, a2, NODE_OFF_NAME
    movi    a9, 0
    movi    a10, 31
.Lab_strlen:
    beq     a9, a10, .Lab_strlen_done
    add     a11, a8, a9
    l8ui    a12, a11, 0
    beqz    a12, .Lab_strlen_done
    addi    a9, a9, 1
    j       .Lab_strlen
.Lab_strlen_done:
    /* a9 = name_len */

    /* Determine has_loc = (lat != 0 || lon != 0) */
    l32i    a11, a2, NODE_OFF_LAT
    l32i    a12, a2, NODE_OFF_LON
    or      a13, a11, a12
    movi    a14, 0
    beqz    a13, .Lab_call_enc
    movi    a14, 1

.Lab_call_enc:
    /* Pass 7th arg out32 = sp + 16 at [sp + 0] */
    addi    a8, sp, 16
    s32i    a8, sp, 0

    l8ui    a10, a2, NODE_OFF_ROLE  /* arg1: adv_type */
    /* a11 = lat, a12 = lon already loaded! */
    mov     a13, a14                /* arg4: has_loc */
    addi    a14, a2, NODE_OFF_NAME  /* arg5: name */
    mov     a15, a9                 /* arg6: name_len */
    call8   mc_advert_encode_data
    mov     a4, a10                 /* a4 = app_len (preserved across call8) */

    /* If repeater is serving network time, splice FEAT1_TIME_SERVER (0x4000) into sp+16 */
    .weak mc_timeserve_is_serving
    l8ui    a8, a2, NODE_OFF_ROLE
    bnei    a8, MC_ADV_TYPE_REPEATER, .Lab_no_tsrv
    movi    a8, mc_timeserve_is_serving
    beqz    a8, .Lab_no_tsrv
    callx8  a8
    beqz    a10, .Lab_no_tsrv
    addi    a5, sp, 16              /* app_data ptr */
    l8ui    a8, a5, 0               /* flags */
    movi    a9, 1                   /* ins */
    bbci    a8, 4, 1f               /* MC_ADV_LATLON_MASK = bit 4 */
    movi    a9, 9
1:  sub     a10, a4, a9             /* tail_len */
    movi    a11, 30
    sub     a11, a11, a9            /* max_tail */
    bgeu    a11, a10, 2f
    mov     a10, a11
3:  beqz    a10, 2f
    add     a12, a9, a10
    add     a12, a5, a12
    l8ui    a12, a12, 0
    movi    a13, 0xC0; and a12, a12, a13
    movi    a13, 0x80; bne a12, a13, 2f
    addi    a10, a10, -1
    j       3b
2:  mov     a11, a10
4:  beqz    a11, 5f
    addi    a11, a11, -1
    add     a12, a9, a11
    add     a12, a5, a12
    l8ui    a13, a12, 0
    s8i     a13, a12, 2
    j       4b
5:  add     a12, a5, a9
    movi    a13, 0x00; s8i a13, a12, 0
    movi    a13, 0x40; s8i a13, a12, 1
    movi    a13, MC_ADV_FEAT1_MASK; or a8, a8, a13
    bnez    a10, 6f
    movi    a13, 0x7F; and a8, a8, a13
6:  s8i     a8, a5, 0
    add     a4, a9, a10
    addi    a4, a4, 2
.Lab_no_tsrv:

    /* Zero Packet header/meta fields (encode node path_hash_mode in upper 2 bits of path_len) */
    movi    a8, (MC_PT_ADVERT << MC_PH_TYPE_SHIFT) | MC_ROUTE_FLOOD
    s8i     a8, a3, PKT_OFF_HEADER
    l16ui   a8, a2, NODE_OFF_FLAGS
    extui   a8, a8, NODE_FLAG_HASH_MODE_SHIFT, 2
    movi    a9, 2
    bgeu    a9, a8, 7f
    movi    a8, 0
7:  slli    a8, a8, 6
    s8i     a8, a3, PKT_OFF_PATH_LEN
    movi    a8, 0
    s8i     a8, a3, PKT_OFF_SNR
    s8i     a8, a3, PKT_OFF_RSSI
    s16i    a8, a3, PKT_OFF_TC0
    s16i    a8, a3, PKT_OFF_TC1

    /* Copy pub_key (32B) to msg[0..31] (sp+48) AND pkt->payload[0..31] */
    addi    a8, a2, NODE_OFF_PUB_KEY
    addi    a9, sp, 48
    addi    a10, a3, PKT_OFF_PAYLOAD
    movi    a11, MC_PUB_KEY_SIZE
.Lab_cp_pub:
    l8ui    a12, a8, 0
    s8i     a12, a9, 0
    s8i     a12, a10, 0
    addi    a8, a8, 1
    addi    a9, a9, 1
    addi    a10, a10, 1
    addi    a11, a11, -1
    bnez    a11, .Lab_cp_pub

    /* Write rtc_sec (4B LE) to msg[32..35] AND pkt->payload[32..35] */
    l32i    a12, a2, NODE_OFF_RTC_SEC
    s8i     a12, a9, 0
    s8i     a12, a10, 0
    extui   a13, a12, 8, 8
    s8i     a13, a9, 1
    s8i     a13, a10, 1
    extui   a13, a12, 16, 8
    s8i     a13, a9, 2
    s8i     a13, a10, 2
    extui   a13, a12, 24, 8
    s8i     a13, a9, 3
    s8i     a13, a10, 3

    /* Copy app_data (a4 bytes) to msg[36..] (sp+84) AND pkt->payload[100..] */
    addi    a8, sp, 16              /* app_data */
    addi    a9, sp, 84              /* msg + 36 */
    movi    a10, PKT_OFF_PAYLOAD + 100
    add     a10, a3, a10
    mov     a11, a4
    beqz    a11, .Lab_sign
.Lab_cp_app:
    l8ui    a12, a8, 0
    s8i     a12, a9, 0
    s8i     a12, a10, 0
    addi    a8, a8, 1
    addi    a9, a9, 1
    addi    a10, a10, 1
    addi    a11, a11, -1
    bnez    a11, .Lab_cp_app

.Lab_sign:
    /* mc_ed25519_sign(prv64, pub32, msg, 36 + app_len, pkt->payload + 36) */
    addi    a10, a2, NODE_OFF_PRV_KEY
    addi    a11, a2, NODE_OFF_PUB_KEY
    addi    a12, sp, 48             /* msg */
    addi    a13, a4, 36             /* msg_len */
    addi    a14, a3, PKT_OFF_PAYLOAD + 36
    call8   mc_ed25519_sign

    /* Set payload_len = 100 + app_len */
    addi    a8, a4, 100
    s16i    a8, a3, PKT_OFF_PAYLOAD_LEN

    movi    a2, 1
    retw.n
    .size mc_advert_build_packet, .-mc_advert_build_packet


/* ----------------------------------------------------------------------------
 * u32 mc_advert_verify_packet(const Packet *pkt)
 *   a2 = pkt
 *   Verifies payload_type == MC_PT_ADVERT, 100 <= payload_len <= 132,
 *   and Ed25519 signature over pub_key(32) || ts(4) || app_data(len-100).
 *   Stack frame (112 bytes): [0..71] msg[72], [80..111] save area (32B).
 *   Returns 1 if valid, 0 otherwise.
 * ---------------------------------------------------------------------------- */
    .align 4
    .global mc_advert_verify_packet
    .type mc_advert_verify_packet, @function
mc_advert_verify_packet:
    entry   sp, 112

    /* Check payload type == MC_PT_ADVERT (4) */
    l8ui    a8, a2, PKT_OFF_HEADER
    extui   a8, a8, MC_PH_TYPE_SHIFT, 4
    movi    a9, MC_PT_ADVERT
    bne     a8, a9, .Lav_fail

    /* FIX #58: Check 100 <= payload_len <= 132 (reject unsigned tail > 32B) */
    beqz    a2, .Lav_fail
    l16ui   a8, a2, PKT_OFF_PAYLOAD_LEN
    movi    a9, MC_PUB_KEY_SIZE + 4 + MC_SIGNATURE_SIZE
    bltu    a8, a9, .Lav_fail
    movi    a9, MC_PUB_KEY_SIZE + 4 + MC_SIGNATURE_SIZE + MC_MAX_ADVERT_DATA_SIZE
    bltu    a9, a8, .Lav_fail

    addi    a4, a8, -100            /* app_len */

    /* Copy pub_key(32) + timestamp(4) = 36 bytes from pkt->payload to sp[0..35] */
    addi    a8, a2, PKT_OFF_PAYLOAD
    mov     a9, sp
    movi    a10, 36
.Lav_cp_hdr:
    l8ui    a11, a8, 0
    s8i     a11, a9, 0
    addi    a8, a8, 1
    addi    a9, a9, 1
    addi    a10, a10, -1
    bnez    a10, .Lav_cp_hdr

    /* Copy app_data (a4 bytes) from pkt->payload + 100 to sp + 36 */
    beqz    a4, .Lav_verify
    movi    a8, PKT_OFF_PAYLOAD + 100
    add     a8, a2, a8
    mov     a10, a4
.Lav_cp_app:
    l8ui    a11, a8, 0
    s8i     a11, a9, 0
    addi    a8, a8, 1
    addi    a9, a9, 1
    addi    a10, a10, -1
    bnez    a10, .Lav_cp_app

.Lav_verify:
    /* mc_ed25519_verify(pub32, msg, 36 + app_len, sig64) */
    addi    a10, a2, PKT_OFF_PAYLOAD
    mov     a11, sp
    addi    a12, a4, 36
    addi    a13, a2, PKT_OFF_PAYLOAD + 36
    call8   mc_ed25519_verify

    mov     a2, a10
    retw.n

.Lav_fail:
    movi    a2, 0
    retw.n
    .size mc_advert_verify_packet, .-mc_advert_verify_packet
