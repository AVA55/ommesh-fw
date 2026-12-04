/* ============================================================================
 * MeshCore-RS Phase 2 — ARM Cortex-M4F (Thumb-2) Bridge, MQTT, WebSocket, JWT
 * Split from arch/arm/proto/region_room.S for modular navigation.
 * ============================================================================ */

    .syntax unified
    .thumb
    .include "meshcore_consts.inc"

    /* Bridge constants */
    .equ BRIDGE_MAGIC_HI,       0xC0
    .equ BRIDGE_MAGIC_LO,       0x3E
    .equ BRIDGE_MAX_FRAME,      250

    /* JWT lifetime */
    .equ JWT_LIFETIME_SECS,     3600

    .text


/* ============================================================================
 * 4. ESP-NOW Bridge Codec (bridge.rs): MAGIC 0xC03E + Fletcher-16 + Secret XOR + Dedup
 * ============================================================================ */

/* u16 mc_fletcher16(const u8 *data, u32 len) -> (b << 8) | a */
    .global mc_fletcher16
    .type mc_fletcher16, %function
    .thumb_func
mc_fletcher16:
    push    {r4-r5, lr}
    movs    r2, #0                  /* a */
    movs    r3, #0                  /* b */
    movs    r4, #255
1:
    cbz     r1, 2f
    ldrb    r5, [r0], #1
    adds    r2, r2, r5
    cmp     r2, r4
    it      hs
    subhs   r2, r2, r4
    adds    r3, r3, r2
    cmp     r3, r4
    it      hs
    subhs   r3, r3, r4
    subs    r1, r1, #1
    b       1b
2:
    orr     r0, r2, r3, lsl #8
    pop     {r4-r5, pc}
    .size mc_fletcher16, . - mc_fletcher16

/* Local XOR helper: _br_xor(u8 *data, u32 len, const u8 *secret, u32 slen)
 * If secret == NULL, defaults to "LVSITANOS" (len 9).
 */
    .type _br_xor, %function
    .thumb_func
_br_xor:
    push    {r4-r6, lr}
    cbnz    r2, 1f
    ldr     r2, =.Ls_br_def_secret
    movs    r3, #9
1:
    cbz     r3, 3f                  /* empty secret -> no-op */
    movs    r4, #0                  /* i */
    movs    r5, #0                  /* j = i % slen */
2:
    cmp     r4, r1
    bhs     3f
    ldrb    r6, [r0, r4]
    ldrb    r12, [r2, r5]
    eor     r6, r6, r12
    strb    r6, [r0, r4]
    adds    r4, r4, #1
    adds    r5, r5, #1
    cmp     r5, r3
    it      hs
    movhs   r5, #0
    b       2b
3:
    pop     {r4-r6, pc}


/* i32 mc_bridge_wrap(SeenTable *seen_or_null, const u8 *secret, u32 secret_len,
 *                    const Packet *pkt, u8 *out250)
 * Args: r0=seen, r1=secret, r2=secret_len, r3=pkt, [sp+0]=out250
 * Returns frame length (4 + raw_len) or -1 if already seen or > 250 bytes.
 */
    .global mc_bridge_wrap
    .type mc_bridge_wrap, %function
    .thumb_func
mc_bridge_wrap:
    push    {r4-r9, lr}             /* 28 bytes -> out250 at [sp, #28] */
    sub     sp, sp, #268            /* sp+0..7: hash8, sp+8..263: raw255; 28+268=296 (8B aligned) */
    mov     r4, r0                  /* seen */
    mov     r5, r1                  /* secret */
    mov     r6, r2                  /* secret_len */
    mov     r7, r3                  /* pkt */
    ldr     r8, [sp, #296]          /* out250 (28 + 268) */

    /* Optional anti-loop dedup via SeenTable */
    cbz     r4, .Lbw_encode
    mov     r0, r7
    mov     r1, sp
    bl      mc_packet_hash
    mov     r0, r4
    mov     r1, sp
    bl      mc_seen_check_add
    cbnz    r0, .Lbw_err

.Lbw_encode:
    mov     r0, r7
    add     r1, sp, #8
    bl      mc_packet_encode
    cmp     r0, #0
    blt     .Lbw_err
    mov     r9, r0                  /* raw_len */
    adds    r0, r9, #4
    cmp     r0, #BRIDGE_MAX_FRAME
    bhi     .Lbw_err

    /* Fletcher-16 over raw[0..raw_len-1] */
    add     r0, sp, #8
    mov     r1, r9
    bl      mc_fletcher16

    /* Write MAGIC (0xC0, 0x3E) + Fletcher-16 BE + raw */
    movs    r1, #BRIDGE_MAGIC_HI; strb r1, [r8, #0]
    movs    r1, #BRIDGE_MAGIC_LO; strb r1, [r8, #1]
    lsrs    r1, r0, #8;           strb r1, [r8, #2]
    strb    r0, [r8, #3]

    add     r1, sp, #8
    adds    r2, r8, #4
    movs    r3, #0
1:
    cmp     r3, r9
    bhs     2f
    ldrb    r0, [r1, r3]
    strb    r0, [r2, r3]
    adds    r3, r3, #1
    b       1b
2:
    /* XOR out[2 .. 4+raw_len-1] with secret */
    adds    r0, r8, #2
    adds    r1, r9, #2
    mov     r2, r5
    mov     r3, r6
    bl      _br_xor

    adds    r0, r9, #4
    add     sp, sp, #268
    pop     {r4-r9, pc}

.Lbw_err:
    mov     r0, #-1
    add     sp, sp, #268
    pop     {r4-r9, pc}
    .size mc_bridge_wrap, . - mc_bridge_wrap


/* u32 mc_bridge_unwrap(SeenTable *seen_or_null, const u8 *secret, u32 secret_len,
 *                      const u8 *frame, u32 frame_len, Packet *out_pkt)
 * Args: r0=seen, r1=secret, r2=secret_len, r3=frame, [sp+0]=frame_len, [sp+4]=out_pkt
 * Returns 1 if valid & fresh, 0 otherwise.
 */
    .global mc_bridge_unwrap
    .type mc_bridge_unwrap, %function
    .thumb_func
mc_bridge_unwrap:
    push    {r4-r10, lr}            /* 32 bytes -> frame_len at +32, out_pkt at +36 */
    sub     sp, sp, #264            /* sp+0..7: hash8, sp+8..263: scratch; 32+264=296 (8B aligned) */
    mov     r4, r0                  /* seen */
    mov     r5, r1                  /* secret */
    mov     r6, r2                  /* secret_len */
    mov     r7, r3                  /* frame */
    ldr     r8, [sp, #296]          /* frame_len */
    ldr     r9, [sp, #300]          /* out_pkt */

    cmp     r8, #4
    blo     .Lbu_fail
    cmp     r8, #BRIDGE_MAX_FRAME
    bhi     .Lbu_fail
    ldrb    r0, [r7, #0]
    cmp     r0, #BRIDGE_MAGIC_HI
    bne     .Lbu_fail
    ldrb    r0, [r7, #1]
    cmp     r0, #BRIDGE_MAGIC_LO
    bne     .Lbu_fail

    /* Copy frame[2..frame_len-1] to sp+8 and XOR with secret */
    subs    r10, r8, #2             /* payload+sum len */
    add     r0, sp, #8
    adds    r1, r7, #2
    movs    r2, #0
1:
    cmp     r2, r10
    bhs     2f
    ldrb    r3, [r1, r2]
    strb    r3, [r0, r2]
    adds    r2, r2, #1
    b       1b
2:
    add     r0, sp, #8
    mov     r1, r10
    mov     r2, r5
    mov     r3, r6
    bl      _br_xor

    /* Verify Fletcher-16 BE */
    add     r0, sp, #10             /* raw bytes */
    subs    r1, r8, #4              /* raw len */
    bl      mc_fletcher16
    ldrb    r1, [sp, #8]
    ldrb    r2, [sp, #9]
    orr     r1, r2, r1, lsl #8
    cmp     r0, r1
    bne     .Lbu_fail

    /* Parse wire packet */
    add     r0, sp, #10
    subs    r1, r8, #4
    mov     r2, r9
    bl      mc_packet_parse
    cmp     r0, #1
    bne     .Lbu_fail

    /* Optional anti-loop dedup */
    cbz     r4, .Lbu_ok
    mov     r0, r9
    mov     r1, sp
    bl      mc_packet_hash
    mov     r0, r4
    mov     r1, sp
    bl      mc_seen_check_add
    cbnz    r0, .Lbu_fail

.Lbu_ok:
    movs    r0, #1
    add     sp, sp, #264
    pop     {r4-r10, pc}
.Lbu_fail:
    movs    r0, #0
    add     sp, sp, #264
    pop     {r4-r10, pc}
    .size mc_bridge_unwrap, . - mc_bridge_unwrap


/* ============================================================================
 * 5. Uplink: MQTT 3.1.1, WebSocket RFC 6455, Base64url + Ed25519 JWT (uplink.rs)
 * ============================================================================ */

/* Local helper: strlen(r0) -> r0 */
    .type _up_strlen, %function
    .thumb_func
_up_strlen:
    movs    r1, #0
1:
    ldrb    r2, [r0, r1]
    cbz     r2, 2f
    adds    r1, r1, #1
    b       1b
2:
    mov     r0, r1
    bx      lr

/* Local helper: encode MQTT remaining length r0 into dst r1 -> r0 = bytes written (1..4) */
    .type _mqtt_put_remlen, %function
    .thumb_func
_mqtt_put_remlen:
    movs    r2, #0
1:
    and     r3, r0, #0x7F
    lsrs    r0, r0, #7
    cbz     r0, 2f
    orr     r3, r3, #0x80
2:
    strb    r3, [r1, r2]
    adds    r2, r2, #1
    cmp     r0, #0
    bne     1b
    mov     r0, r2
    bx      lr

/* Local helper: write MQTT UTF-8 string (BE16 len + bytes): r0=dst, r1=src, r2=len -> r0=new_dst */
    .type _mqtt_put_str, %function
    .thumb_func
_mqtt_put_str:
    lsrs    r3, r2, #8
    strb    r3, [r0], #1
    strb    r2, [r0], #1
    cbz     r2, 2f
1:
    ldrb    r3, [r1], #1
    strb    r3, [r0], #1
    subs    r2, r2, #1
    bne     1b
2:
    bx      lr


/* u32 mc_mqtt_encode_connect(const u8 *client_id, const u8 *user, const u8 *pass,
 *                            u16 keepalive, u8 *out, u32 out_cap)
 * Args: r0=client_id, r1=user, r2=pass, r3=keepalive, [sp+0]=out, [sp+4]=out_cap
 * Returns total encoded length, or 0 if buffer too small.
 */
    .global mc_mqtt_encode_connect
    .type mc_mqtt_encode_connect, %function
    .thumb_func
mc_mqtt_encode_connect:
    push    {r4-r11, lr}            /* 36 bytes */
    sub     sp, sp, #12             /* sp+0: pass_len, sp+4: total_len; 36+12=48 (8B aligned) */
    /* Incoming stack args are now at sp+48 (out) and sp+52 (out_cap) */
    mov     r4, r0                  /* client_id */
    mov     r5, r1                  /* user */
    mov     r6, r2                  /* pass */
    mov     r7, r3                  /* keepalive */
    ldr     r8, [sp, #48]           /* out */
    ldr     r9, [sp, #52]           /* out_cap */

    mov     r0, r4; bl _up_strlen; mov r10, r0 /* cid_len */
    mov     r0, r5; bl _up_strlen; mov r11, r0 /* user_len */
    mov     r0, r6; bl _up_strlen
    str     r0, [sp, #0]            /* save pass_len */

    /* body_len = 10 + (2+cid_len) + (2+user_len) + (2+pass_len) */
    add     r1, r10, r11
    add     r1, r1, r0
    adds    r1, r1, #16             /* r1 = body_len */

    /* Compute remlen size (1..4) */
    movs    r2, #1
    cmp     r1, #128;   it hs; movhs r2, #2
    cmp     r1, #16384; it hs; movhs r2, #3
    adds    r3, r1, r2
    adds    r3, r3, #1              /* total_len */
    cmp     r3, r9
    bhi     .Lmc_too_small
    str     r3, [sp, #4]            /* save total_len */

    /* Fixed header: 0x10 + remlen */
    movs    r0, #0x10
    strb    r0, [r8, #0]
    mov     r0, r1                  /* body_len */
    adds    r1, r8, #1
    bl      _mqtt_put_remlen        /* r0 = remlen_sz */
    adds    r0, r8, #1
    add     r0, r0, r2              /* dst = out + 1 + remlen_sz (r2 preserved? No, reload!) */
    /* Recompute safely: out + 1 + remlen_sz where r0 was remlen_sz before overwrite! */
    b       .Lmc_recompute_dst
.Lmc_too_small:
    movs    r0, #0
    add     sp, sp, #12
    pop     {r4-r11, pc}

.Lmc_recompute_dst:
    /* Easier: compute dst = out + total_len - body_len */
    ldr     r0, [sp, #0]            /* pass_len */
    add     r1, r10, r11
    add     r1, r1, r0
    adds    r1, r1, #16             /* body_len */
    ldr     r2, [sp, #4]            /* total_len */
    sub     r2, r2, r1              /* hdr_len */
    add     r0, r8, r2              /* r0 = dst ptr */

    /* Variable header: [0x00, 0x04, 'M','Q','T','T', 0x04, 0xC2, ka_hi, ka_lo] */
    movs    r1, #0x00; strb r1, [r0], #1
    movs    r1, #0x04; strb r1, [r0], #1
    movs    r1, #'M';  strb r1, [r0], #1
    movs    r1, #'Q';  strb r1, [r0], #1
    movs    r1, #'T';  strb r1, [r0], #1
    movs    r1, #'T';  strb r1, [r0], #1
    movs    r1, #0x04; strb r1, [r0], #1 /* MQTT 3.1.1 */
    movs    r1, #0xC2; strb r1, [r0], #1 /* CleanSession | Username | Password */
    lsrs    r1, r7, #8; strb r1, [r0], #1
    strb    r7, [r0], #1

    /* Payload strings: client_id, user, pass */
    mov     r1, r4; mov r2, r10; bl _mqtt_put_str
    mov     r1, r5; mov r2, r11; bl _mqtt_put_str
    mov     r1, r6; ldr r2, [sp, #0]; bl _mqtt_put_str

    ldr     r0, [sp, #4]            /* total_len */
    add     sp, sp, #12
    pop     {r4-r11, pc}
    .size mc_mqtt_encode_connect, . - mc_mqtt_encode_connect


/* u32 mc_mqtt_encode_publish(const u8 *topic, const u8 *payload, u32 pay_len,
 *                            u32 qos_retain_id, u8 *out, u32 out_cap)
 * Args: r0=topic(NUL), r1=payload, r2=pay_len,
 *       r3 = (qos & 3) | ((retain & 1) << 2) | (pkt_id << 16),
 *       [sp+0]=out, [sp+4]=out_cap
 * Exact match to uplink.rs::mqtt::publish.
 */
    .global mc_mqtt_encode_publish
    .type mc_mqtt_encode_publish, %function
    .thumb_func
mc_mqtt_encode_publish:
    push    {r4-r11, lr}            /* 36 bytes */
    sub     sp, sp, #12             /* 48 bytes -> [sp+48]=out, [sp+52]=out_cap */
    mov     r4, r0                  /* topic */
    mov     r5, r1                  /* payload */
    mov     r6, r2                  /* pay_len */
    mov     r7, r3                  /* packed qos_retain_id */
    ldr     r8, [sp, #48]           /* out */
    ldr     r9, [sp, #52]           /* out_cap */

    mov     r0, r4
    bl      _up_strlen
    mov     r10, r0                 /* topic_len */

    and     r11, r7, #3             /* qos */
    /* body_len = 2 + topic_len + (qos>0 ? 2 : 0) + pay_len */
    adds    r1, r10, #2
    cmp     r11, #0
    it      ne
    addne   r1, r1, #2
    add     r1, r1, r6              /* r1 = body_len */

    /* remlen size */
    movs    r2, #1
    cmp     r1, #128;   it hs; movhs r2, #2
    cmp     r1, #16384; it hs; movhs r2, #3
    adds    r3, r1, r2
    adds    r3, r3, #1              /* total_len */
    cmp     r3, r9
    bhi     .Lmp_err
    str     r3, [sp, #0]            /* save total_len */

    /* Fixed header byte: 0x30 | (qos << 1) | retain */
    lsls    r0, r11, #1
    orr     r0, r0, #0x30
    tst     r7, #4                  /* retain bit */
    it      ne
    orrne   r0, r0, #1
    strb    r0, [r8, #0]

    /* Encode remaining length */
    mov     r0, r1                  /* body_len */
    adds    r1, r8, #1
    bl      _mqtt_put_remlen        /* r0 = remlen_sz */
    adds    r0, r0, #1
    add     r0, r8, r0              /* dst ptr */

    /* Topic string */
    mov     r1, r4
    mov     r2, r10
    bl      _mqtt_put_str

    /* Optional Packet Identifier (BE16) if qos > 0 */
    cmp     r11, #0
    beq     .Lmp_pay
    lsrs    r1, r7, #24             /* pkt_id hi */
    strb    r1, [r0], #1
    lsrs    r1, r7, #16             /* pkt_id lo */
    strb    r1, [r0], #1

.Lmp_pay:
    mov     r1, r5
    mov     r2, r6
    cbz     r2, .Lmp_done
1:
    ldrb    r3, [r1], #1
    strb    r3, [r0], #1
    subs    r2, r2, #1
    bne     1b

.Lmp_done:
    ldr     r0, [sp, #0]
    add     sp, sp, #12
    pop     {r4-r11, pc}

.Lmp_err:
    movs    r0, #0
    add     sp, sp, #12
    pop     {r4-r11, pc}
    .size mc_mqtt_encode_publish, . - mc_mqtt_encode_publish


/* u32 mc_ws_frame_encode(u8 opcode, const u8 *payload, u32 pay_len,
 *                        const u8 *mask4, u8 *out, u32 out_cap)
 * Args: r0=opcode, r1=payload, r2=pay_len, r3=mask4, [sp+0]=out, [sp+4]=out_cap
 * RFC 6455 masked client frame (FIN=1, MASK=1). Exact match to uplink.rs::ws::frame.
 */
    .global mc_ws_frame_encode
    .type mc_ws_frame_encode, %function
    .thumb_func
mc_ws_frame_encode:
    push    {r4-r9, lr}             /* 28 bytes -> [sp+28]=out, [sp+32]=out_cap */
    mov     r4, r0                  /* opcode */
    mov     r5, r1                  /* payload */
    mov     r6, r2                  /* pay_len */
    mov     r7, r3                  /* mask4 */
    ldr     r8, [sp, #28]           /* out */
    ldr     r9, [sp, #32]           /* out_cap */

    /* Compute header size: 6 (<126), 8 (126..65535), 14 (>=65536) */
    movs    r0, #6
    cmp     r6, #126
    blo     1f
    movw    r1, #0xFFFF
    cmp     r6, r1
    bls     2f
    movs    r0, #14
    b       1f
2:
    movs    r0, #8
1:
    adds    r1, r0, r6              /* total_len */
    cmp     r1, r9
    bhi     .Lws_err

    /* Byte 0: 0x80 | (opcode & 0x0F) */
    and     r2, r4, #0x0F
    orr     r2, r2, #0x80
    strb    r2, [r8, #0]
    adds    r3, r8, #1              /* cursor */

    /* Length field with MASK bit (0x80) */
    cmp     r6, #126
    bhs     .Lws_len16
    orr     r2, r6, #0x80
    strb    r2, [r3], #1
    b       .Lws_mask
.Lws_len16:
    movw    r2, #0xFFFF
    cmp     r6, r2
    bhi     .Lws_len64
    movs    r2, #(0x80 | 126)
    strb    r2, [r3], #1
    lsrs    r2, r6, #8; strb r2, [r3], #1
    strb    r6, [r3], #1
    b       .Lws_mask
.Lws_len64:
    movs    r2, #(0x80 | 127)
    strb    r2, [r3], #1
    movs    r2, #0
    strb    r2, [r3], #1; strb r2, [r3], #1; strb r2, [r3], #1; strb r2, [r3], #1
    lsrs    r2, r6, #24; strb r2, [r3], #1
    lsrs    r2, r6, #16; strb r2, [r3], #1
    lsrs    r2, r6, #8;  strb r2, [r3], #1
    strb    r6, [r3], #1

.Lws_mask:
    /* Write 4-byte mask */
    ldrb    r2, [r7, #0]; strb r2, [r3], #1
    ldrb    r2, [r7, #1]; strb r2, [r3], #1
    ldrb    r2, [r7, #2]; strb r2, [r3], #1
    ldrb    r2, [r7, #3]; strb r2, [r3], #1

    /* Masked payload: payload[i] ^ mask4[i & 3] */
    movs    r0, #0
.Lws_pay:
    cmp     r0, r6
    bhs     .Lws_done
    ldrb    r2, [r5, r0]
    and     r4, r0, #3
    ldrb    r4, [r7, r4]
    eor     r2, r2, r4
    strb    r2, [r3], #1
    adds    r0, r0, #1
    b       .Lws_pay

.Lws_done:
    mov     r0, r1                  /* total_len */
    pop     {r4-r9, pc}
.Lws_err:
    movs    r0, #0
    pop     {r4-r9, pc}
    .size mc_ws_frame_encode, . - mc_ws_frame_encode


/* Local helper: base64url encode (no '=' padding): r0=src, r1=len, r2=dst -> r0=out_len */
    .type _b64url_encode, %function
    .thumb_func
_b64url_encode:
    push    {r4-r8, lr}
    mov     r4, r0                  /* src */
    mov     r5, r1                  /* remaining */
    mov     r6, r2                  /* dst */
    mov     r7, r2                  /* dst_start */
    ldr     r8, =.Ls_b64url_tbl

.Lb64_loop:
    cmp     r5, #0
    beq     .Lb64_done
    ldrb    r0, [r4], #1            /* b0 */
    movs    r1, #0                  /* b1 */
    movs    r2, #0                  /* b2 */
    cmp     r5, #1
    beq     .Lb64_1
    ldrb    r1, [r4], #1
    cmp     r5, #2
    beq     .Lb64_2
    ldrb    r2, [r4], #1
    subs    r5, r5, #3

    /* 3 bytes -> 4 chars */
    lsrs    r3, r0, #2
    ldrb    r3, [r8, r3]; strb r3, [r6], #1
    and     r3, r0, #3
    orr     r3, r1, r3, lsl #8
    lsrs    r3, r3, #4
    and     r3, r3, #63
    ldrb    r3, [r8, r3]; strb r3, [r6], #1
    and     r3, r1, #15
    lsls    r3, r3, #2
    orr     r3, r3, r2, lsr #6
    ldrb    r3, [r8, r3]; strb r3, [r6], #1
    and     r3, r2, #63
    ldrb    r3, [r8, r3]; strb r3, [r6], #1
    b       .Lb64_loop

.Lb64_2:
    /* 2 bytes -> 3 chars */
    lsrs    r3, r0, #2
    ldrb    r3, [r8, r3]; strb r3, [r6], #1
    and     r3, r0, #3
    orr     r3, r1, r3, lsl #8
    lsrs    r3, r3, #4
    and     r3, r3, #63
    ldrb    r3, [r8, r3]; strb r3, [r6], #1
    and     r3, r1, #15
    lsls    r3, r3, #2
    ldrb    r3, [r8, r3]; strb r3, [r6], #1
    b       .Lb64_done

.Lb64_1:
    /* 1 byte -> 2 chars */
    lsrs    r3, r0, #2
    ldrb    r3, [r8, r3]; strb r3, [r6], #1
    and     r3, r0, #3
    lsls    r3, r3, #4
    ldrb    r3, [r8, r3]; strb r3, [r6], #1

.Lb64_done:
    subs    r0, r6, r7
    pop     {r4-r8, pc}

/* Local helper: append uppercase hex bytes (r0=dst, r1=src, r2=len) -> r0=new_dst */
    .type _jwt_put_hex, %function
    .thumb_func
_jwt_put_hex:
    push    {r4-r5, lr}
    ldr     r4, =.Ls_jwt_hex
1:
    cbz     r2, 2f
    ldrb    r3, [r1], #1
    lsrs    r5, r3, #4
    ldrb    r5, [r4, r5]; strb r5, [r0], #1
    and     r5, r3, #15
    ldrb    r5, [r4, r5]; strb r5, [r0], #1
    subs    r2, r2, #1
    b       1b
2:
    pop     {r4-r5, pc}

/* Local helper: append NUL-term string (r0=dst, r1=src) -> r0=new_dst */
    .type _jwt_put_str, %function
    .thumb_func
_jwt_put_str:
1:
    ldrb    r2, [r1], #1
    cbz     r2, 2f
    strb    r2, [r0], #1
    b       1b
2:
    bx      lr

/* Local helper: append unsigned decimal u32 (r0=dst, r1=val) -> r0=new_dst */
    .type _jwt_put_u32, %function
    .thumb_func
_jwt_put_u32:
    push    {r4-r6, lr}
    sub     sp, sp, #16
    mov     r4, sp
    movs    r5, #0
    movs    r6, #10
    cbnz    r1, 1f
    movs    r2, #'0'
    strb    r2, [r0], #1
    b       3f
1:
    udiv    r2, r1, r6
    mls     r3, r2, r6, r1
    adds    r3, r3, #'0'
    strb    r3, [r4, r5]
    adds    r5, r5, #1
    mov     r1, r2
    cmp     r1, #0
    bne     1b
2:
    subs    r5, r5, #1
    ldrb    r2, [r4, r5]
    strb    r2, [r0], #1
    cmp     r5, #0
    bne     2b
3:
    add     sp, sp, #16
    pop     {r4-r6, pc}


/* ----------------------------------------------------------------------------
 * u32 mc_jwt_build_ed25519(const u8 *prv64, const u8 *pub32, const u8 *aud_str,
 *                          u32 iat_sec, u8 *out, u32 out_cap)
 * Args: r0=prv64, r1=pub32, r2=aud_str, r3=iat_sec, [sp+0]=out, [sp+4]=out_cap
 * Exact match to uplink.rs::jwt:
 *   b64url({"alg":"Ed25519","typ":"JWT"}) . b64url(payload_json) . UPPER_HEX(ed25519_sig)
 * Returns total JWT length (or 0 on overflow).
 * ---------------------------------------------------------------------------- */
    .global mc_jwt_build_ed25519
    .type mc_jwt_build_ed25519, %function
    .thumb_func
mc_jwt_build_ed25519:
    push    {r4-r11, lr}            /* 36 bytes */
    /* Stack layout (332 bytes -> 36+332=368, 8B aligned):
     *   [sp + 0..7]     arg5 slot for mc_ed25519_sign
     *   [sp + 8..71]    sig64 (64B)
     *   [sp + 72..327]  payload_json (256B)
     */
    sub     sp, sp, #332
    /* Incoming args at sp+368 (out) and sp+372 (out_cap) */
    mov     r4, r0                  /* prv64 */
    mov     r5, r1                  /* pub32 */
    mov     r6, r2                  /* aud_str */
    mov     r7, r3                  /* iat_sec */
    ldr     r8, [sp, #368]          /* out */
    ldr     r9, [sp, #372]          /* out_cap */

    /* 1. Build payload JSON into sp+72 */
    add     r0, sp, #72
    ldr     r1, =.Ls_jwt_p1         /* {"publicKey":" */
    bl      _jwt_put_str
    mov     r1, r5
    movs    r2, #MC_PUB_KEY_SIZE
    bl      _jwt_put_hex
    ldr     r1, =.Ls_jwt_p2         /* ","aud":" */
    bl      _jwt_put_str
    mov     r1, r6
    bl      _jwt_put_str
    ldr     r1, =.Ls_jwt_p3         /* ","iat": */
    bl      _jwt_put_str
    mov     r1, r7
    bl      _jwt_put_u32
    ldr     r1, =.Ls_jwt_p4         /* ,"exp": */
    bl      _jwt_put_str
    ldr     r1, =JWT_LIFETIME_SECS
    add     r1, r7, r1
    bl      _jwt_put_u32
    movs    r1, #'}'
    strb    r1, [r0], #1

    add     r1, sp, #72
    subs    r10, r0, r1             /* r10 = json_len */

    /* Check out_cap >= 40 + ((json_len + 2)/3)*4 + 129 */
    adds    r0, r10, #2
    movs    r1, #3
    udiv    r0, r0, r1
    lsls    r0, r0, #2
    adds    r0, r0, #169            /* 40 + 129 */
    cmp     r0, r9
    bhi     .Ljwt_err

    /* 2. Copy fixed 39-byte b64url header + '.' into out[0..39] */
    mov     r0, r8
    ldr     r1, =.Ls_jwt_hdr_b64
    bl      _jwt_put_str
    movs    r1, #'.'
    strb    r1, [r0], #1            /* out + 40 */

    /* 3. Base64url-encode JSON payload into out + 40 */
    mov     r2, r0                  /* dst = out + 40 */
    add     r0, sp, #72             /* src = payload_json */
    mov     r1, r10                 /* len */
    bl      _b64url_encode          /* r0 = b64_len */
    adds    r11, r0, #40            /* r11 = signed_len = 40 + b64_len */

    /* 4. Sign out[0..signed_len-1] via real mc_ed25519_sign */
    add     r0, sp, #8              /* sig64 */
    str     r0, [sp, #0]            /* 5th arg */
    mov     r0, r4                  /* prv64 */
    mov     r1, r5                  /* pub32 */
    mov     r2, r8                  /* msg = out */
    mov     r3, r11                 /* msg_len = signed_len */
    bl      mc_ed25519_sign

    /* 5. Append '.' + 128 uppercase hex chars of sig64 */
    add     r0, r8, r11
    movs    r1, #'.'
    strb    r1, [r0], #1
    add     r1, sp, #8
    movs    r2, #MC_SIGNATURE_SIZE
    bl      _jwt_put_hex

    subs    r0, r0, r8              /* total JWT length */
    cmp     r0, r9
    bhs     1f
    movs    r1, #0
    strb    r1, [r8, r0]            /* NUL terminate if room */
1:
    add     sp, sp, #332
    pop     {r4-r11, pc}

.Ljwt_err:
    movs    r0, #0
    add     sp, sp, #332
    pop     {r4-r11, pc}
    .size mc_jwt_build_ed25519, . - mc_jwt_build_ed25519


    .section .rodata
.Ls_br_def_secret:  .ascii "LVSITANOS"
.Ls_b64url_tbl:     .ascii "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_"
.Ls_jwt_hex:        .ascii "0123456789ABCDEF"
.Ls_jwt_hdr_b64:    .asciz "eyJhbGciOiJFZDI1NTE5IiwidHlwIjoiSldUIn0"
.Ls_jwt_p1:         .asciz "{\"publicKey\":\""
.Ls_jwt_p2:         .asciz "\",\"aud\":\""
.Ls_jwt_p3:         .asciz "\",\"iat\":"
.Ls_jwt_p4:         .asciz ",\"exp\":"
