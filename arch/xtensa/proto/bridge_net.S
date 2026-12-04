/* ============================================================================
 * MeshCore-RS Phase 2 — Xtensa LX7 (ESP32-S3) Bridge, MQTT, WebSocket, JWT
 * Split from arch/xtensa/proto/region_room.S for modular navigation.
 * ============================================================================ */


#undef BOARD_HELTEC_V4
#undef BOARD_HELTEC_V3
#undef BOARD_HELTEC_PAPER
#undef BOARD_T3S3
#include "meshcore_consts.inc"

#include "proto_consts.inc"

/* BridgeState layout (1056 bytes):
 *   +0    SeenTable (1032 bytes)
 *   +1032 u32 secret_len (0 -> default "LVSITANOS")
 *   +1036 u8[20] secret
 */
.equ BR_OFF_SECLEN,             1032

/* MqttConnectOpts layout (44 bytes):
 *   +0  const u8 *client_id, +4  u32 client_id_len
 *   +8  const u8 *user,      +12 u32 user_len
 *   +16 const u8 *pass,      +20 u32 pass_len
 *   +24 const u8 *will_topic,+28 u32 will_topic_len
 *   +32 const u8 *will_pay,  +36 u32 will_pay_len
 *   +40 u16 keepalive, +42 u8 will_qos, +43 u8 will_retain
 */
.equ MQC_OFF_CID,               0
.equ MQC_OFF_CID_LEN,           4
.equ MQC_OFF_USER,              8
.equ MQC_OFF_USER_LEN,          12
.equ MQC_OFF_PASS,              16
.equ MQC_OFF_PASS_LEN,          20
.equ MQC_OFF_WTOPIC,            24
.equ MQC_OFF_WTOPIC_LEN,        28
.equ MQC_OFF_WPAY,              32
.equ MQC_OFF_WPAY_LEN,          36
.equ MQC_OFF_KEEPALIVE,         40
.equ MQC_OFF_WQOS,              42
.equ MQC_OFF_WRETAIN,           43


    .section .rodata
    .align 4
.Lstr_lvsitanos:    .ascii "LVSITANOS"
.Lstr_mqtt_proto:   .ascii "MQTT"
.Lb64url_alpha:     .ascii "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_"
.Lhex_upper:        .ascii "0123456789ABCDEF"
.Ljwt_hdr_b64:      .ascii "eyJhbGciOiJFZDI1NTE5IiwidHlwIjoiSldUIn0."
.equ JWT_HDR_B64_LEN, 40
.Ljwt_p1:           .asciz "{\"publicKey\":\""
.Ljwt_p2:           .asciz "\",\"aud\":\""
.Ljwt_p3:           .asciz "\",\"iat\":"
.Ljwt_p4:           .asciz ",\"exp\":"


    .text

/* ============================================================================
 * 4. ESP-NOW BRIDGE (bridge.rs: 0xC03E + Fletcher-16 + LVSITANOS XOR + dedup)
 * ============================================================================ */

/* ----------------------------------------------------------------------------
 * u16 mc_bridge_fletcher16(const u8 *data, u32 len)
 *   a2 = data, a3 = len -> returns (b << 8) | a (mod 255, zero div!)
 * ---------------------------------------------------------------------------- */
    .align 4
    .global mc_bridge_fletcher16
    .type mc_bridge_fletcher16, @function
mc_bridge_fletcher16:
    entry   sp, 16
    movi    a4, 0                   /* a = 0 */
    movi    a5, 0                   /* b = 0 */
    movi    a8, 255
.Lf16_loop:
    beqz    a3, .Lf16_done
    l8ui    a9, a2, 0
    add     a4, a4, a9
    bltu    a4, a8, .Lf16_a1
    sub     a4, a4, a8
    bltu    a4, a8, .Lf16_a1
    sub     a4, a4, a8
.Lf16_a1:
    add     a5, a5, a4
    bltu    a5, a8, .Lf16_b1
    sub     a5, a5, a8
.Lf16_b1:
    addi    a2, a2, 1
    addi    a3, a3, -1
    j       .Lf16_loop
.Lf16_done:
    slli    a5, a5, 8
    or      a2, a5, a4
    retw.n
    .size mc_bridge_fletcher16, .-mc_bridge_fletcher16


/* Internal helper: XOR buf[0..len] in place with bridge secret ("LVSITANOS" if len==0) */
    .align 4
    .type bridge_xor_buf, @function
bridge_xor_buf:
    /* a2 = br, a3 = buf, a4 = len */
    entry   sp, 16
    movi    a8, BR_OFF_SECLEN
    add     a8, a2, a8
    l32i    a5, a8, 0               /* secret_len */
    bnez    a5, .Lbxb_custom
    movi    a6, .Lstr_lvsitanos
    movi    a5, 9
    j       .Lbxb_go
.Lbxb_custom:
    movi    a6, BR_OFF_SECRET
    add     a6, a2, a6
.Lbxb_go:
    movi    a7, 0                   /* key idx */
.Lbxb_loop:
    beqz    a4, .Lbxb_done
    l8ui    a8, a3, 0
    add     a9, a6, a7
    l8ui    a10, a9, 0
    xor     a8, a8, a10
    s8i     a8, a3, 0
    addi    a3, a3, 1
    addi    a4, a4, -1
    addi    a7, a7, 1
    bltu    a7, a5, .Lbxb_loop
    movi    a7, 0
    j       .Lbxb_loop
.Lbxb_done:
    retw.n
    .size bridge_xor_buf, .-bridge_xor_buf


/* ----------------------------------------------------------------------------
 * u32 mc_bridge_wrap(BridgeState *br, const Packet *pkt, u8 *out, u32 out_cap)
 *   a2 = br, a3 = pkt, a4 = out, a5 = out_cap
 *   Returns frame length (4 + raw_len <= 250), or 0 if duplicate/too large.
 *   Stack frame (304B): [0..7] hash8, [8..263] raw[256], [272..303] save.
 * ---------------------------------------------------------------------------- */
    .align 4
    .global mc_bridge_wrap
    .type mc_bridge_wrap, @function
mc_bridge_wrap:
    entry   sp, 304

    /* Anti-loop dedup check */
    mov     a10, a3
    mov     a11, sp                 /* hash8 */
    call8   mc_packet_hash

    mov     a10, a2                 /* &br->seen */
    mov     a11, sp
    call8   mc_seen_check_add
    bnez    a10, .Lbw_drop

    /* Encode packet into sp+8 */
    mov     a10, a3
    addi    a11, sp, 8
    call8   mc_packet_encode
    bltz    a10, .Lbw_drop
    mov     a6, a10                 /* raw_len */

    addi    a7, a6, 4               /* total frame len */
    movi    a8, BR_MAX_FRAME
    bltu    a8, a7, .Lbw_drop
    bltu    a5, a7, .Lbw_drop

    /* Compute Fletcher-16 over raw */
    addi    a10, sp, 8
    mov     a11, a6
    call8   mc_bridge_fletcher16    /* a10 = sum16 */

    /* Write magic 0xC03E BE + sum16 BE + raw */
    movi    a8, BR_MAGIC_HI
    s8i     a8, a4, 0
    movi    a8, BR_MAGIC_LO
    s8i     a8, a4, 1
    extui   a8, a10, 8, 8
    s8i     a8, a4, 2
    s8i     a10, a4, 3

    addi    a8, sp, 8
    addi    a9, a4, 4
    mov     a11, a6
.Lbw_cp:
    beqz    a11, .Lbw_xor
    l8ui    a12, a8, 0
    s8i     a12, a9, 0
    addi    a8, a8, 1
    addi    a9, a9, 1
    addi    a11, a11, -1
    j       .Lbw_cp

.Lbw_xor:
    /* XOR out[2..4+raw_len] with bridge secret */
    mov     a10, a2
    addi    a11, a4, 2
    addi    a12, a6, 2
    call8   bridge_xor_buf

    mov     a2, a7
    retw.n
.Lbw_drop:
    movi    a2, 0
    retw.n
    .size mc_bridge_wrap, .-mc_bridge_wrap


/* ----------------------------------------------------------------------------
 * u32 mc_bridge_unwrap(BridgeState *br, const u8 *frame, u32 frame_len,
 *                      Packet *out_pkt)
 *   a2 = br, a3 = frame, a4 = frame_len, a5 = out_pkt
 *   Returns 1 if valid & new (populates out_pkt), 0 on error/bad secret/dup.
 *   Stack frame (304B): [0..7] hash8, [8..263] scratch[256], [272..303] save.
 * ---------------------------------------------------------------------------- */
    .align 4
    .global mc_bridge_unwrap
    .type mc_bridge_unwrap, @function
mc_bridge_unwrap:
    entry   sp, 304

    movi    a8, 4
    bltu    a4, a8, .Lbu_drop
    movi    a8, BR_MAX_FRAME
    bltu    a8, a4, .Lbu_drop
    l8ui    a8, a3, 0
    movi    a9, BR_MAGIC_HI
    bne     a8, a9, .Lbu_drop
    l8ui    a8, a3, 1
    movi    a9, BR_MAGIC_LO
    bne     a8, a9, .Lbu_drop

    /* Copy frame[2..frame_len] into sp+8 and XOR with secret */
    addi    a6, a4, -2              /* body_len = 2 + raw_len */
    addi    a8, a3, 2
    addi    a9, sp, 8
    mov     a10, a6
.Lbu_cp:
    l8ui    a11, a8, 0
    s8i     a11, a9, 0
    addi    a8, a8, 1
    addi    a9, a9, 1
    addi    a10, a10, -1
    bnez    a10, .Lbu_cp

    mov     a10, a2
    addi    a11, sp, 8
    mov     a12, a6
    call8   bridge_xor_buf

    /* Verify Fletcher-16 checksum */
    addi    a10, sp, 10             /* raw ptr */
    addi    a11, a6, -2             /* raw_len */
    call8   mc_bridge_fletcher16    /* a10 = computed sum */

    l8ui    a8, sp, 8
    l8ui    a9, sp, 9
    slli    a8, a8, 8
    or      a8, a8, a9
    bne     a8, a10, .Lbu_drop

    /* Parse packet */
    addi    a10, sp, 10
    addi    a11, a6, -2
    mov     a12, a5
    call8   mc_packet_parse
    beqz    a10, .Lbu_drop

    /* Anti-loop dedup */
    mov     a10, a5
    mov     a11, sp                 /* hash8 */
    call8   mc_packet_hash
    mov     a10, a2
    mov     a11, sp
    call8   mc_seen_check_add
    bnez    a10, .Lbu_drop

    movi    a2, 1
    retw.n
.Lbu_drop:
    movi    a2, 0
    retw.n
    .size mc_bridge_unwrap, .-mc_bridge_unwrap


/* ============================================================================
 * 5. UPLINK: MQTT 3.1.1, WebSocket RFC 6455, Base64url & Ed25519 JWT
 * ============================================================================ */

/* Helper: encode MQTT base-128 remaining length (a2=n, a3=dst) -> returns bytes written (1..4) */
    .align 4
    .type mqtt_write_remlen, @function
mqtt_write_remlen:
    entry   sp, 16
    movi    a4, 0
.Lmwr_loop:
    extui   a8, a2, 0, 7
    srli    a2, a2, 7
    beqz    a2, .Lmwr_st
    movi    a9, 0x80
    or      a8, a8, a9
.Lmwr_st:
    add     a9, a3, a4
    s8i     a8, a9, 0
    addi    a4, a4, 1
    bnez    a2, .Lmwr_loop
    mov     a2, a4
    retw.n
    .size mqtt_write_remlen, .-mqtt_write_remlen

/* Helper: write MQTT length-prefixed string (a2=dst, a3=src, a4=len) -> returns dst + 2 + len */
    .align 4
    .type mqtt_write_str, @function
mqtt_write_str:
    entry   sp, 16
    extui   a8, a4, 8, 8
    s8i     a8, a2, 0
    s8i     a4, a2, 1
    addi    a2, a2, 2
.Lmws_cp:
    beqz    a4, .Lmws_done
    l8ui    a8, a3, 0
    s8i     a8, a2, 0
    addi    a3, a3, 1
    addi    a2, a2, 1
    addi    a4, a4, -1
    j       .Lmws_cp
.Lmws_done:
    retw.n
    .size mqtt_write_str, .-mqtt_write_str


/* ----------------------------------------------------------------------------
 * u32 mc_mqtt_encode_connect(const MqttConnectOpts *opts, u8 *out, u32 out_cap)
 *   a2 = opts, a3 = out, a4 = out_cap -> returns encoded bytes or 0 on overflow.
 * ---------------------------------------------------------------------------- */
    .align 4
    .global mc_mqtt_encode_connect
    .type mc_mqtt_encode_connect, @function
mc_mqtt_encode_connect:
    entry   sp, 48

    /* Compute body_len = 10 + (2+cid) + (2+user) + (2+pass) + optional will */
    movi    a5, 10                  /* "MQTT"(6) + level(1) + flags(1) + keepalive(2) */
    l32i    a8, a2, MQC_OFF_CID_LEN
    addi    a5, a5, 2
    add     a5, a5, a8
    l32i    a8, a2, MQC_OFF_USER_LEN
    addi    a5, a5, 2
    add     a5, a5, a8
    l32i    a8, a2, MQC_OFF_PASS_LEN
    addi    a5, a5, 2
    add     a5, a5, a8

    movi    a6, 0xC2                /* CleanSession(0x02) | User(0x80) | Pass(0x40) */
    l32i    a8, a2, MQC_OFF_WTOPIC
    beqz    a8, .Lmc_no_will
    l32i    a9, a2, MQC_OFF_WTOPIC_LEN
    addi    a5, a5, 2
    add     a5, a5, a9
    l32i    a9, a2, MQC_OFF_WPAY_LEN
    addi    a5, a5, 2
    add     a5, a5, a9
    /* Will flags: 0x04 | ((qos & 3) << 3) | (retain ? 0x20 : 0) */
    movi    a9, 0x04
    or      a6, a6, a9
    l8ui    a9, a2, MQC_OFF_WQOS
    extui   a9, a9, 0, 2
    slli    a9, a9, 3
    or      a6, a6, a9
    l8ui    a9, a2, MQC_OFF_WRETAIN
    beqz    a9, .Lmc_no_will
    movi    a9, 0x20
    or      a6, a6, a9
.Lmc_no_will:
    /* Encode remaining length into sp[0..3] to know exact header size */
    mov     a10, a5
    mov     a11, sp
    call8   mqtt_write_remlen       /* a10 = rlen_bytes (1..4) */
    mov     a7, a10

    /* Check total = 1 + rlen_bytes + body_len <= out_cap */
    addi    a8, a7, 1
    add     a8, a8, a5
    bltu    a4, a8, .Lmqc_err
    s32i    a8, sp, 8               /* save total_len */

    /* Write fixed header: 0x10 + rlen bytes */
    movi    a8, 0x10
    s8i     a8, a3, 0
    addi    a9, a3, 1
    movi    a10, 0
.Lmqc_cprl:
    add     a11, sp, a10
    l8ui    a12, a11, 0
    s8i     a12, a9, 0
    addi    a9, a9, 1
    addi    a10, a10, 1
    bltu    a10, a7, .Lmqc_cprl

    /* Write variable header: "MQTT", proto=4, flags=a6, keepalive BE */
    mov     a10, a9
    movi    a11, .Lstr_mqtt_proto
    movi    a12, 4
    call8   mqtt_write_str
    mov     a9, a10                 /* ptr after "MQTT" */

    movi    a8, 4
    s8i     a8, a9, 0               /* protocol level 3.1.1 */
    s8i     a6, a9, 1               /* connect flags */
    l16ui   a8, a2, MQC_OFF_KEEPALIVE
    extui   a10, a8, 8, 8
    s8i     a10, a9, 2
    s8i     a8, a9, 3
    addi    a9, a9, 4

    /* Payload: client_id, [will_topic, will_payload], user, pass */
    mov     a10, a9
    l32i    a11, a2, MQC_OFF_CID
    l32i    a12, a2, MQC_OFF_CID_LEN
    call8   mqtt_write_str
    mov     a9, a10

    l32i    a8, a2, MQC_OFF_WTOPIC
    beqz    a8, .Lmqc_user
    mov     a10, a9
    mov     a11, a8
    l32i    a12, a2, MQC_OFF_WTOPIC_LEN
    call8   mqtt_write_str
    mov     a11, a10
    l32i    a12, a2, MQC_OFF_WPAY_LEN
    l32i    a8, a2, MQC_OFF_WPAY
    mov     a10, a11
    mov     a11, a8
    call8   mqtt_write_str
    mov     a9, a10

.Lmqc_user:
    mov     a10, a9
    l32i    a11, a2, MQC_OFF_USER
    l32i    a12, a2, MQC_OFF_USER_LEN
    call8   mqtt_write_str
    mov     a11, a10
    l32i    a8, a2, MQC_OFF_PASS
    l32i    a12, a2, MQC_OFF_PASS_LEN
    mov     a10, a11
    mov     a11, a8
    call8   mqtt_write_str

    l32i    a2, sp, 8               /* total_len */
    retw.n
.Lmqc_err:
    movi    a2, 0
    retw.n
    .size mc_mqtt_encode_connect, .-mc_mqtt_encode_connect


/* ----------------------------------------------------------------------------
 * u32 mc_mqtt_encode_publish(const u8 *topic, u32 topic_len,
 *                            const u8 *payload, u32 payload_len,
 *                            u32 flags_and_id, u8 *out)
 *   a2=topic, a3=topic_len, a4=payload, a5=payload_len,
 *   a6=(retain<<18)|(qos<<16)|packet_id, a7=out
 *   Returns total encoded bytes.
 * ---------------------------------------------------------------------------- */
    .align 4
    .global mc_mqtt_encode_publish
    .type mc_mqtt_encode_publish, @function
mc_mqtt_encode_publish:
    entry   sp, 48

    extui   a8, a6, 16, 2           /* qos (0..2) */
    extui   a9, a6, 18, 1           /* retain (0..1) */
    slli    a10, a8, 1
    or      a10, a10, a9
    movi    a11, 0x30
    or      a10, a10, a11           /* fixed header byte */
    s8i     a10, a7, 0

    /* body_len = 2 + topic_len + (qos>0 ? 2 : 0) + payload_len */
    addi    a10, a3, 2
    beqz    a8, .Lmqp_no_idlen
    addi    a10, a10, 2
.Lmqp_no_idlen:
    add     a10, a10, a5
    s32i    a10, sp, 0              /* save body_len */

    /* Write remaining length at out+1 */
    addi    a11, a7, 1
    call8   mqtt_write_remlen       /* a10 = rlen_bytes */
    addi    a9, a7, 1
    add     a9, a9, a10             /* ptr after header */

    /* Write topic */
    mov     a10, a9
    mov     a11, a2
    mov     a12, a3
    call8   mqtt_write_str
    mov     a9, a10

    /* Write packet_id BE if qos > 0 */
    extui   a8, a6, 16, 2
    beqz    a8, .Lmqp_pay
    extui   a10, a6, 8, 8
    s8i     a10, a9, 0
    s8i     a6, a9, 1
    addi    a9, a9, 2

.Lmqp_pay:
    mov     a10, a4
    mov     a11, a5
.Lmqp_cp:
    beqz    a11, .Lmqp_done
    l8ui    a12, a10, 0
    s8i     a12, a9, 0
    addi    a10, a10, 1
    addi    a9, a9, 1
    addi    a11, a11, -1
    j       .Lmqp_cp

.Lmqp_done:
    sub     a2, a9, a7
    retw.n
    .size mc_mqtt_encode_publish, .-mc_mqtt_encode_publish


/* ----------------------------------------------------------------------------
 * u32 mc_ws_frame_encode(u8 opcode, const u8 *payload, u32 payload_len,
 *                        const u8 *mask4, u8 *out, u32 out_cap)
 *   a2=opcode, a3=payload, a4=payload_len, a5=mask4, a6=out, a7=out_cap
 *   Encodes RFC 6455 FIN=1 masked client frame. Returns total bytes or 0.
 * ---------------------------------------------------------------------------- */
    .align 4
    .global mc_ws_frame_encode
    .type mc_ws_frame_encode, @function
mc_ws_frame_encode:
    entry   sp, 16

    /* Compute header size: 2 + ext + 4(mask) */
    movi    a8, 126
    bltu    a4, a8, .Lws_h2
    movi    a8, 65536
    bltu    a4, a8, .Lws_h4
    movi    a9, 14                  /* 2 + 8 + 4 */
    j       .Lws_chk
.Lws_h2:
    movi    a9, 6                   /* 2 + 0 + 4 */
    j       .Lws_chk
.Lws_h4:
    movi    a9, 8                   /* 2 + 2 + 4 */
.Lws_chk:
    add     a10, a9, a4             /* total_len */
    bltu    a7, a10, .Lws_err

    /* Byte 0: FIN(0x80) | (opcode & 0x0F) */
    extui   a8, a2, 0, 4
    movi    a9, 0x80
    or      a8, a8, a9
    s8i     a8, a6, 0

    addi    a11, a6, 2              /* write cursor */
    movi    a8, 126
    bgeu    a4, a8, .Lws_ext16
    movi    a9, 0x80
    or      a8, a4, a9              /* MASK=1 | len */
    s8i     a8, a6, 1
    j       .Lws_mask
.Lws_ext16:
    movi    a8, 65536
    bgeu    a4, a8, .Lws_ext64
    movi    a8, 0xFE                /* MASK=1 | 126 */
    s8i     a8, a6, 1
    extui   a8, a4, 8, 8
    s8i     a8, a6, 2
    s8i     a4, a6, 3
    addi    a11, a6, 4
    j       .Lws_mask
.Lws_ext64:
    movi    a8, 0xFF                /* MASK=1 | 127 */
    s8i     a8, a6, 1
    movi    a8, 0
    s8i     a8, a6, 2
    s8i     a8, a6, 3
    s8i     a8, a6, 4
    s8i     a8, a6, 5
    extui   a8, a4, 24, 8; s8i a8, a6, 6
    extui   a8, a4, 16, 8; s8i a8, a6, 7
    extui   a8, a4, 8, 8;  s8i a8, a6, 8
    s8i     a4, a6, 9
    addi    a11, a6, 10

.Lws_mask:
    /* Write 4-byte mask */
    l8ui    a8, a5, 0; s8i a8, a11, 0
    l8ui    a8, a5, 1; s8i a8, a11, 1
    l8ui    a8, a5, 2; s8i a8, a11, 2
    l8ui    a8, a5, 3; s8i a8, a11, 3
    addi    a11, a11, 4

    /* Write masked payload */
    movi    a12, 0
.Lws_cp:
    bgeu    a12, a4, .Lws_done
    add     a13, a3, a12
    l8ui    a14, a13, 0
    extui   a15, a12, 0, 2
    add     a15, a5, a15
    l8ui    a8, a15, 0
    xor     a14, a14, a8
    s8i     a14, a11, 0
    addi    a11, a11, 1
    addi    a12, a12, 1
    j       .Lws_cp

.Lws_done:
    mov     a2, a10
    retw.n
.Lws_err:
    movi    a2, 0
    retw.n
    .size mc_ws_frame_encode, .-mc_ws_frame_encode


/* ----------------------------------------------------------------------------
 * u32 mc_base64url_encode(const u8 *in, u32 in_len, u8 *out, u32 out_cap)
 *   a2=in, a3=in_len, a4=out, a5=out_cap -> returns encoded bytes (no '=' pad).
 * ---------------------------------------------------------------------------- */
    .align 4
    .global mc_base64url_encode
    .type mc_base64url_encode, @function
mc_base64url_encode:
    entry   sp, 16
    movi    a6, .Lb64url_alpha
    movi    a7, 0                   /* out_pos */
.Lb64_loop:
    beqz    a3, .Lb64_done
    l8ui    a8, a2, 0
    slli    a9, a8, 16              /* n = b0 << 16 */
    movi    a10, 2                  /* emit_chars = 2 for 1 byte */
    movi    a11, 1
    beq     a3, a11, .Lb64_emit
    l8ui    a8, a2, 1
    slli    a8, a8, 8
    or      a9, a9, a8
    movi    a10, 3                  /* emit_chars = 3 for 2 bytes */
    movi    a11, 2
    beq     a3, a11, .Lb64_emit
    l8ui    a8, a2, 2
    or      a9, a9, a8
    movi    a10, 4                  /* emit_chars = 4 for 3 bytes */

.Lb64_emit:
    /* Emit a10 chars from shifts 18, 12, 6, 0 */
    movi    a11, 18
    mov     a12, a10
.Lb64_ch:
    bgeu    a7, a5, .Lb64_done
    ssr     a11
    srl     a13, a9
    extui   a13, a13, 0, 6
    add     a13, a6, a13
    l8ui    a14, a13, 0
    add     a15, a4, a7
    s8i     a14, a15, 0
    addi    a7, a7, 1
    addi    a11, a11, -6
    addi    a12, a12, -1
    bnez    a12, .Lb64_ch

    movi    a11, 3
    bltu    a3, a11, .Lb64_done
    addi    a2, a2, 3
    addi    a3, a3, -3
    j       .Lb64_loop

.Lb64_done:
    mov     a2, a7
    retw.n
    .size mc_base64url_encode, .-mc_base64url_encode


/* Internal helpers for JWT JSON formatting */
    .align 4
    .type jwt_put_cstr, @function
jwt_put_cstr:
    /* a2=buf, a3=cap, a4=pos, a5=cstr -> new pos */
    entry   sp, 16
.Ljpc_loop:
    l8ui    a8, a5, 0
    beqz    a8, .Ljpc_done
    bgeu    a4, a3, .Ljpc_done
    add     a9, a2, a4
    s8i     a8, a9, 0
    addi    a4, a4, 1
    addi    a5, a5, 1
    j       .Ljpc_loop
.Ljpc_done:
    mov     a2, a4
    retw.n
    .size jwt_put_cstr, .-jwt_put_cstr

    .align 4
    .type jwt_put_hex_upper, @function
jwt_put_hex_upper:
    /* a2=buf, a3=cap, a4=pos, a5=src, a6=len -> new pos */
    entry   sp, 16
    movi    a7, .Lhex_upper
.Ljph_loop:
    beqz    a6, .Ljph_done
    l8ui    a8, a5, 0
    extui   a9, a8, 4, 4
    add     a9, a7, a9
    l8ui    a10, a9, 0
    bgeu    a4, a3, .Ljph_done
    add     a11, a2, a4
    s8i     a10, a11, 0
    addi    a4, a4, 1
    extui   a9, a8, 0, 4
    add     a9, a7, a9
    l8ui    a10, a9, 0
    bgeu    a4, a3, .Ljph_done
    add     a11, a2, a4
    s8i     a10, a11, 0
    addi    a4, a4, 1
    addi    a5, a5, 1
    addi    a6, a6, -1
    j       .Ljph_loop
.Ljph_done:
    mov     a2, a4
    retw.n
    .size jwt_put_hex_upper, .-jwt_put_hex_upper

    .align 4
    .type jwt_put_u32, @function
jwt_put_u32:
    /* a2=buf, a3=cap, a4=pos, a5=val -> new pos */
    entry   sp, 48
    movi    a6, 0
    bnez    a5, .Ljpu_loop
    movi    a8, '0'
    s8i     a8, sp, 0
    movi    a6, 1
    j       .Ljpu_emit
.Ljpu_loop:
    beqz    a5, .Ljpu_emit
    mov     a10, a5
    movi    a11, 10
    call8   xt_udiv32
    mov     a5, a10
    addi    a11, a11, '0'
    add     a8, sp, a6
    s8i     a11, a8, 0
    addi    a6, a6, 1
    j       .Ljpu_loop
.Ljpu_emit:
    beqz    a6, .Ljpu_done
    addi    a6, a6, -1
    bgeu    a4, a3, .Ljpu_done
    add     a8, sp, a6
    l8ui    a9, a8, 0
    add     a10, a2, a4
    s8i     a9, a10, 0
    addi    a4, a4, 1
    j       .Ljpu_emit
.Ljpu_done:
    mov     a2, a4
    retw.n
    .size jwt_put_u32, .-jwt_put_u32


/* ----------------------------------------------------------------------------
 * u32 mc_jwt_build_ed25519(const u8 *prv64, const u8 *pub32, const u8 *aud_cstr,
 *                          u32 iat_sec, u8 *out, u32 out_cap)
 *   a2=prv64, a3=pub32, a4=aud_cstr, a5=iat_sec, a6=out, a7=out_cap
 *   Builds MeshCoreTel/LetsMesh Ed25519 JWT:
 *     b64url({"alg":"Ed25519","typ":"JWT"}).b64url(payload).HEX128(sig)
 *   Returns total length written to out, or 0 if out_cap too small.
 *   Stack frame (320B): [0..223] json_buf, [224..287] sig64, [288..319] save.
 * ---------------------------------------------------------------------------- */
    .align 4
    .global mc_jwt_build_ed25519
    .type mc_jwt_build_ed25519, @function
mc_jwt_build_ed25519:
    entry   sp, 320

    /* Build JSON payload in sp[0..223] */
    mov     a10, sp
    movi    a11, 224
    movi    a12, 0
    movi    a13, .Ljwt_p1
    call8   jwt_put_cstr
    mov     a12, a10

    mov     a10, sp
    movi    a11, 224
    mov     a13, a3                 /* pub32 */
    movi    a14, MC_PUB_KEY_SIZE
    call8   jwt_put_hex_upper
    mov     a12, a10

    mov     a10, sp
    movi    a11, 224
    movi    a13, .Ljwt_p2
    call8   jwt_put_cstr
    mov     a12, a10

    mov     a10, sp
    movi    a11, 224
    mov     a13, a4                 /* aud */
    call8   jwt_put_cstr
    mov     a12, a10

    mov     a10, sp
    movi    a11, 224
    movi    a13, .Ljwt_p3
    call8   jwt_put_cstr
    mov     a12, a10

    mov     a10, sp
    movi    a11, 224
    mov     a13, a5                 /* iat */
    call8   jwt_put_u32
    mov     a12, a10

    mov     a10, sp
    movi    a11, 224
    movi    a13, .Ljwt_p4
    call8   jwt_put_cstr
    mov     a12, a10

    mov     a10, sp
    movi    a11, 224
    movi    a8, 3600
    add     a13, a5, a8             /* exp = iat + 3600 */
    call8   jwt_put_u32
    /* Append '}' */
    movi    a8, 224
    bgeu    a10, a8, .Ljwt_err
    add     a9, sp, a10
    movi    a11, '}'
    s8i     a11, a9, 0
    addi    a4, a10, 1              /* a4 = json_len (reusing a4) */

    /* Need at least JWT_HDR_B64_LEN (40) + b64(json) + 1 + 128 in out_cap */
    movi    a8, JWT_HDR_B64_LEN + 130
    bltu    a7, a8, .Ljwt_err

    /* Copy pre-encoded header + '.' (40 bytes) to out[0..39] */
    movi    a8, .Ljwt_hdr_b64
    mov     a9, a6
    movi    a10, JWT_HDR_B64_LEN
.Ljwt_cph:
    l8ui    a11, a8, 0
    s8i     a11, a9, 0
    addi    a8, a8, 1
    addi    a9, a9, 1
    addi    a10, a10, -1
    bnez    a10, .Ljwt_cph

    /* Base64url-encode JSON payload to out + 40 */
    mov     a10, sp
    mov     a11, a4
    addi    a12, a6, JWT_HDR_B64_LEN
    addi    a13, a7, -(JWT_HDR_B64_LEN + 129)
    call8   mc_base64url_encode
    addi    a5, a10, JWT_HDR_B64_LEN    /* a5 = signed_len */

    /* Check space for '.' + 128 hex chars */
    addi    a8, a5, 129
    bltu    a7, a8, .Ljwt_err

    /* Sign out[0..signed_len] with Ed25519 -> sig64 at sp+224 */
    mov     a10, a2                 /* prv64 */
    mov     a11, a3                 /* pub32 */
    mov     a12, a6                 /* msg = out */
    mov     a13, a5                 /* msg_len = signed_len */
    movi    a14, 224
    add     a14, sp, a14            /* sig64 */
    call8   mc_ed25519_sign

    /* Append '.' and 128 uppercase hex chars of sig64 */
    add     a8, a6, a5
    movi    a9, '.'
    s8i     a9, a8, 0
    addi    a12, a5, 1

    mov     a10, a6
    mov     a11, a7
    movi    a13, 224
    add     a13, sp, a13
    movi    a14, MC_SIGNATURE_SIZE
    call8   jwt_put_hex_upper
    mov     a2, a10
    retw.n

.Ljwt_err:
    movi    a2, 0
    retw.n
    .size mc_jwt_build_ed25519, .-mc_jwt_build_ed25519
