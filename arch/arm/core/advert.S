/* ============================================================================
 * MeshCore Pure ARM Thumb-2 — Advertisement AppData & Signed Packet Build/Verify
 * ============================================================================ */
    .syntax unified
    .thumb
    .include "meshcore_consts.inc"

    .text

/* ----------------------------------------------------------------------------
 * Internal helper: u32 utf8_prefix_len(const u8 *s, u32 len, u32 max_bytes)
 * Exact match to meshcore::util::valid_utf8_prefix_len.
 * ---------------------------------------------------------------------------- */
    .type _mc_utf8_prefix_len, %function
    .thumb_func
_mc_utf8_prefix_len:
    push    {r4-r7, lr}
    /* r0=s, r1=len, r2=max_bytes */
    movs    r3, #0                  /* offset */

.Lutf8_loop:
    cmp     r3, r1
    bhs     .Lutf8_done
    ldrb    r4, [r0, r3]            /* first byte */
    cbz     r4, .Lutf8_done         /* stop on NUL */

    cmp     r4, #0x80
    blo     .Lutf8_seq1
    cmp     r4, #0xC2
    blo     .Lutf8_done
    cmp     r4, #0xDF
    bls     .Lutf8_seq2
    cmp     r4, #0xEF
    bls     .Lutf8_seq3
    cmp     r4, #0xF4
    bls     .Lutf8_seq4
    b       .Lutf8_done

.Lutf8_seq1:
    movs    r5, #1
    b       .Lutf8_chk_len
.Lutf8_seq2:
    movs    r5, #2
    b       .Lutf8_chk_len
.Lutf8_seq3:
    movs    r5, #3
    b       .Lutf8_chk_len
.Lutf8_seq4:
    movs    r5, #4

.Lutf8_chk_len:
    adds    r6, r3, r5
    cmp     r6, r2
    bhi     .Lutf8_done
    cmp     r6, r1
    bhi     .Lutf8_done

    /* Verify continuation bytes: (b & 0xC0) == 0x80 */
    movs    r6, #1
.Lutf8_cont:
    cmp     r6, r5
    bhs     .Lutf8_chk_special
    adds    r7, r3, r6
    ldrb    r7, [r0, r7]
    and     r7, r7, #0xC0
    cmp     r7, #0x80
    bne     .Lutf8_done
    adds    r6, r6, #1
    b       .Lutf8_cont

.Lutf8_chk_special:
    cmp     r5, #3
    beq     .Lutf8_chk3
    cmp     r5, #4
    beq     .Lutf8_chk4
    b       .Lutf8_advance

.Lutf8_chk3:
    adds    r7, r3, #1
    ldrb    r7, [r0, r7]            /* second byte */
    cmp     r4, #0xE0
    bne     .Lutf8_chk3_ed
    cmp     r7, #0xA0
    blo     .Lutf8_done
    b       .Lutf8_advance
.Lutf8_chk3_ed:
    cmp     r4, #0xED
    bne     .Lutf8_advance
    cmp     r7, #0x9F
    bhi     .Lutf8_done
    b       .Lutf8_advance

.Lutf8_chk4:
    adds    r7, r3, #1
    ldrb    r7, [r0, r7]            /* second byte */
    cmp     r4, #0xF0
    bne     .Lutf8_chk4_f4
    cmp     r7, #0x90
    blo     .Lutf8_done
    b       .Lutf8_advance
.Lutf8_chk4_f4:
    cmp     r4, #0xF4
    bne     .Lutf8_advance
    cmp     r7, #0x8F
    bhi     .Lutf8_done

.Lutf8_advance:
    adds    r3, r3, r5
    b       .Lutf8_loop

.Lutf8_done:
    mov     r0, r3
    pop     {r4-r7, pc}
    .size _mc_utf8_prefix_len, . - _mc_utf8_prefix_len


/* ----------------------------------------------------------------------------
 * u32 mc_advert_encode_data(u8 adv_type, i32 lat_udeg, i32 lon_udeg, u32 has_loc,
 *                           const u8 *name, u32 name_len, u8 *out32)
 * Args: r0=adv_type, r1=lat_udeg, r2=lon_udeg, r3=has_loc,
 *       [sp+0]=name, [sp+4]=name_len, [sp+8]=out32
 * ---------------------------------------------------------------------------- */
    .global mc_advert_encode_data
    .type mc_advert_encode_data, %function
    .thumb_func
mc_advert_encode_data:
    push    {r4-r10, lr}            /* 8 regs = 32 bytes -> stack args at sp+32, sp+36, sp+40 */
    ldr     r8, [sp, #32]           /* r8 = name */
    ldr     r9, [sp, #36]           /* r9 = name_len */
    ldr     r10, [sp, #40]          /* r10 = out32 */

    and     r4, r0, #0x0F           /* r4 = flags */
    movs    r5, #1                  /* r5 = out index i */

    cbz     r3, .Ladv_no_loc
    orr     r4, r4, #MC_ADV_LATLON_MASK

    /* Write lat_udeg (r1) LE32 */
    strb    r1, [r10, #1]
    lsrs    r0, r1, #8
    strb    r0, [r10, #2]
    lsrs    r0, r1, #16
    strb    r0, [r10, #3]
    lsrs    r0, r1, #24
    strb    r0, [r10, #4]

    /* Write lon_udeg (r2) LE32 */
    strb    r2, [r10, #5]
    lsrs    r0, r2, #8
    strb    r0, [r10, #6]
    lsrs    r0, r2, #16
    strb    r0, [r10, #7]
    lsrs    r0, r2, #24
    strb    r0, [r10, #8]

    movs    r5, #9

.Ladv_no_loc:
    cmp     r8, #0
    beq     .Ladv_finish
    cmp     r9, #0
    beq     .Ladv_finish

    /* max_bytes = MC_MAX_ADVERT_DATA_SIZE - i */
    rsb     r2, r5, #MC_MAX_ADVERT_DATA_SIZE
    mov     r0, r8
    mov     r1, r9
    bl      _mc_utf8_prefix_len     /* r0 = valid UTF-8 byte count */
    cbz     r0, .Ladv_finish

    orr     r4, r4, #MC_ADV_NAME_MASK
    mov     r6, r0                  /* n */
    add     r1, r10, r5             /* dst */
    mov     r2, r8                  /* src */
.Ladv_name_copy:
    ldrb    r3, [r2], #1
    strb    r3, [r1], #1
    subs    r6, r6, #1
    bne     .Ladv_name_copy
    add     r5, r5, r0

.Ladv_finish:
    strb    r4, [r10, #0]
    mov     r0, r5
    pop     {r4-r10, pc}
    .size mc_advert_encode_data, . - mc_advert_encode_data


/* ----------------------------------------------------------------------------
 * u32 mc_advert_build_packet(const NodeState *node, Packet *pkt)
 * Builds signed MC_PT_ADVERT (ROUTE_FLOOD) packet.
 * Payload: pub_key(32) || rtc_sec(4 LE) || sig(64) || app_data(N)
 * ---------------------------------------------------------------------------- */
    .global mc_advert_build_packet
    .type mc_advert_build_packet, %function
    .thumb_func
mc_advert_build_packet:
    push    {r4-r10, lr}            /* 32 bytes */
    /* Stack layout (120 bytes, 32+120=152 -> 152 % 8 == 0):
     * [sp + 0..11]   = outgoing args for mc_advert_encode_data / mc_ed25519_sign
     * [sp + 16..47]  = app_data (32B)
     * [sp + 48..115] = sign msg: pub(32) + rtc(4) + app_data(32) = 68B
     */
    sub     sp, sp, #120
    mov     r4, r0                  /* r4 = node */
    mov     r5, r1                  /* r5 = pkt */

    /* Init packet metadata */
    movs    r0, #0
    str     r0, [r5, #0]
    str     r0, [r5, #4]
    str     r0, [r5, #8]
    movs    r0, #((MC_PT_ADVERT << MC_PH_TYPE_SHIFT) | MC_ROUTE_FLOOD)
    strb    r0, [r5, #PKT_OFF_HEADER]
    ldrh    r0, [r4, #NODE_OFF_FLAGS]
    ubfx    r0, r0, #NODE_FLAG_HASH_MODE_SHIFT, #2
    cmp     r0, #2
    it      hi
    movhi   r0, #0
    lsls    r0, r0, #6
    strb    r0, [r5, #PKT_OFF_PATH_LEN]

    /* Compute name_len (NUL-terminated, max 31) */
    add     r6, r4, #NODE_OFF_NAME
    movs    r7, #0
.Lab_strlen:
    cmp     r7, #31
    bhs     .Lab_strlen_done
    ldrb    r0, [r6, r7]
    cbz     r0, .Lab_strlen_done
    adds    r7, r7, #1
    b       .Lab_strlen
.Lab_strlen_done:

    /* has_loc = (lat != 0 || lon != 0) */
    ldr     r1, [r4, #NODE_OFF_LAT]
    ldr     r2, [r4, #NODE_OFF_LON]
    orrs    r0, r1, r2
    ite     ne
    movne   r3, #1
    moveq   r3, #0

    /* Call mc_advert_encode_data(role, lat, lon, has_loc, name, name_len, &app_data) */
    .weak mc_timeserve_is_serving
    ldrb    r0, [r4, #NODE_OFF_ROLE]
    str     r6, [sp, #0]            /* name */
    str     r7, [sp, #4]            /* name_len */
    add     r8, sp, #16
    str     r8, [sp, #8]            /* out32 */
    bl      mc_advert_encode_data
    mov     r9, r0                  /* r9 = app_len */

    /* If repeater is serving network time, splice FEAT1_TIME_SERVER (0x4000) into app_data */
    ldrb    r0, [r4, #NODE_OFF_ROLE]
    cmp     r0, #MC_ADV_TYPE_REPEATER
    bne     .Lab_no_tsrv
    ldr     r12, =mc_timeserve_is_serving
    cmp     r12, #0
    beq     .Lab_no_tsrv
    blx     r12
    cbz     r0, .Lab_no_tsrv
    ldrb    r0, [r8, #0]            /* flags */
    movs    r1, #1                  /* ins = 1 or 9 */
    tst     r0, #MC_ADV_LATLON_MASK
    it      ne
    movne   r1, #9
    subs    r2, r9, r1              /* tail_len = app_len - ins */
    rsb     r3, r1, #30             /* max_tail = 32 - (ins + 2) */
    cmp     r2, r3
    bls     1f
    mov     r2, r3
2:  cbz     r2, 1f
    adds    r6, r1, r2
    ldrb    r7, [r8, r6]
    and     r7, r7, #0xC0
    cmp     r7, #0x80
    bne     1f
    subs    r2, r2, #1
    b       2b
1:  /* Shift tail right by 2 bytes backwards */
    mov     r3, r2
3:  cbz     r3, 4f
    subs    r3, r3, #1
    adds    r6, r1, r3
    ldrb    r7, [r8, r6]
    adds    r6, r6, #2
    strb    r7, [r8, r6]
    b       3b
4:  movs    r6, #0x00
    strb    r6, [r8, r1]
    adds    r6, r1, #1
    movs    r7, #0x40               /* FEAT1_TIME_SERVER = 0x4000 LE */
    strb    r7, [r8, r6]
    orr     r0, r0, #MC_ADV_FEAT1_MASK
    cbnz    r2, 5f
    bic     r0, r0, #MC_ADV_NAME_MASK
5:  strb    r0, [r8, #0]
    adds    r9, r1, r2
    adds    r9, r9, #2
.Lab_no_tsrv:

    /* Build sign msg at sp+48: pub_key(32) || rtc_sec(4 LE) || app_data(app_len)
     * Also copy pub_key & rtc_sec into pkt->payload[0..35] */
    add     r0, sp, #48             /* msg dst */
    add     r1, r5, #PKT_OFF_PAYLOAD /* pkt payload dst */
    add     r2, r4, #NODE_OFF_PUB_KEY
    movs    r3, #MC_PUB_KEY_SIZE
.Lab_cpy_pub:
    ldrb    r6, [r2], #1
    strb    r6, [r0], #1
    strb    r6, [r1], #1
    subs    r3, r3, #1
    bne     .Lab_cpy_pub

    /* rtc_sec (4 bytes LE) */
    ldr     r6, [r4, #NODE_OFF_RTC_SEC]
    movs    r3, #4
.Lab_cpy_rtc:
    strb    r6, [r0], #1
    strb    r6, [r1], #1
    lsrs    r6, r6, #8
    subs    r3, r3, #1
    bne     .Lab_cpy_rtc

    /* app_data -> msg[36..] and pkt->payload[100..] */
    add     r1, r5, #(PKT_OFF_PAYLOAD + 100)
    add     r2, sp, #16             /* app_data */
    mov     r3, r9
    cbz     r3, .Lab_sign
.Lab_cpy_app:
    ldrb    r6, [r2], #1
    strb    r6, [r0], #1
    strb    r6, [r1], #1
    subs    r3, r3, #1
    bne     .Lab_cpy_app

.Lab_sign:
    /* mc_ed25519_sign(prv64, pub32, msg, 36 + app_len, &pkt->payload[36]) */
    add     r0, r4, #NODE_OFF_PRV_KEY
    add     r1, r4, #NODE_OFF_PUB_KEY
    add     r2, sp, #48
    add     r3, r9, #36
    add     r6, r5, #(PKT_OFF_PAYLOAD + 36)
    str     r6, [sp, #0]            /* 5th arg: sig64 */
    bl      mc_ed25519_sign

    /* payload_len = 100 + app_len */
    add     r0, r9, #100
    strh    r0, [r5, #PKT_OFF_PAYLOAD_LEN]

    movs    r0, #1
    add     sp, sp, #120
    pop     {r4-r10, pc}
    .size mc_advert_build_packet, . - mc_advert_build_packet


/* ----------------------------------------------------------------------------
 * u32 mc_advert_verify_packet(const Packet *pkt)
 * Returns 1 if valid MC_PT_ADVERT signature, 0 otherwise.
 * ---------------------------------------------------------------------------- */
    .global mc_advert_verify_packet
    .type mc_advert_verify_packet, %function
    .thumb_func
mc_advert_verify_packet:
    push    {r4-r7, lr}             /* 20 bytes */
    sub     sp, sp, #76             /* 20+76=96 -> 8-byte aligned; msg[68] at sp+0 */
    mov     r4, r0                  /* r4 = pkt */

    /* Check payload type == MC_PT_ADVERT */
    ldrb    r0, [r4, #PKT_OFF_HEADER]
    lsrs    r0, r0, #MC_PH_TYPE_SHIFT
    ands    r0, r0, #MC_PH_TYPE_MASK
    cmp     r0, #MC_PT_ADVERT
    bne     .Lav_fail

    /* Check 100 <= payload_len <= 132 (Phase 2 #58: reject unsigned tail > MC_MAX_ADVERT_DATA_SIZE) */
    ldrh    r5, [r4, #PKT_OFF_PAYLOAD_LEN]
    cmp     r5, #100
    blo     .Lav_fail
    cmp     r5, #(100 + MC_MAX_ADVERT_DATA_SIZE)
    bhi     .Lav_fail

    sub     r6, r5, #100            /* r6 = app_len */

    /* Copy pub_key(32) + timestamp(4) to msg[0..35] */
    mov     r0, sp
    add     r1, r4, #PKT_OFF_PAYLOAD
    movs    r2, #36
.Lav_cpy_hdr:
    ldrb    r3, [r1], #1
    strb    r3, [r0], #1
    subs    r2, r2, #1
    bne     .Lav_cpy_hdr

    /* Copy app_data to msg[36..36+app_len-1] */
    add     r1, r4, #(PKT_OFF_PAYLOAD + 100)
    mov     r2, r6
    cbz     r2, .Lav_verify
.Lav_cpy_app:
    ldrb    r3, [r1], #1
    strb    r3, [r0], #1
    subs    r2, r2, #1
    bne     .Lav_cpy_app

.Lav_verify:
    /* mc_ed25519_verify(pub32, msg, 36 + app_len, sig64) */
    add     r0, r4, #PKT_OFF_PAYLOAD            /* pub32 */
    mov     r1, sp                              /* msg */
    add     r2, r6, #36                         /* msg_len */
    add     r3, r4, #(PKT_OFF_PAYLOAD + 36)     /* sig64 */
    bl      mc_ed25519_verify
    b       .Lav_ret

.Lav_fail:
    movs    r0, #0
.Lav_ret:
    add     sp, sp, #76
    pop     {r4-r7, pc}
    .size mc_advert_verify_packet, . - mc_advert_verify_packet
