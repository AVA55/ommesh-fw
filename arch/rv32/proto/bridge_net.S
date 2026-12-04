/* ============================================================================
 * MeshCore-RS Phase 2 — RISC-V RV32IMAC Bridge, MQTT, WebSocket, Base64URL, JWT
 * Split from arch/rv32/proto/region_room.S for modular navigation.
 * ============================================================================ */

#ifdef BOARD_XIAO_C6
#undef BOARD_XIAO_C6
#endif
.include "meshcore_consts.inc"
#include "proto_consts.inc"

/* BridgeState layout (1068 bytes):
 *   +0..1031:  SeenTable seen (1032B)
 *   +1032:     u32 secret_len
 *   +1036:     u8 secret[32]
 */
.equ BR_OFF_SEC_LEN,            1032
.equ BR_STRUCT_SIZE,            1068


.section .rodata.bridge_net, "a", @progbits
.Lbr_def_secret:    .ascii "LVSITANOS"             /* 9 bytes */
.Ljwt_hdr_b64:      .ascii "eyJhbGciOiJFZDI1NTE5IiwidHlwIjoiSldUIn0" /* b64url({"alg":"Ed25519","typ":"JWT"}), 39B */
.Ljwt_hdr_end:
.Ljwt_p1:           .ascii "{\"publicKey\":\""     /* 14B */
.Ljwt_p2:           .ascii "\",\"aud\":\""         /* 9B */
.Ljwt_p3:           .ascii "\",\"iat\":"           /* 8B */
.Ljwt_p4:           .ascii ",\"exp\":"             /* 7B */
.Lb64url_tbl:       .ascii "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_"
.Lrr_hex_tbl:       .ascii "0123456789ABCDEF"

/* ============================================================================
 * 4. ESP-NOW Bridge (LVSITANOS + Fletcher-16 + Anti-Loop SeenTable)
 * ============================================================================ */

/* u16 mc_fletcher16(const u8 *data, u32 len) -> (b << 8) | a */
.section .text.mc_fletcher16, "ax", @progbits
.balign 4
.globl mc_fletcher16
.type mc_fletcher16, @function
mc_fletcher16:
    li      t0, 0                       /* a */
    li      t1, 0                       /* b */
    li      t2, 255
.Lf16_loop:
    beqz    a1, .Lf16_done
    lbu     t3, 0(a0)
    add     t0, t0, t3
    remu    t0, t0, t2
    add     t1, t1, t0
    remu    t1, t1, t2
    addi    a0, a0, 1
    addi    a1, a1, -1
    j       .Lf16_loop
.Lf16_done:
    slli    t1, t1, 8
    or      a0, t1, t0
    ret
.size mc_fletcher16, .-mc_fletcher16

/* void mc_bridge_init(BridgeState *b, const u8 *secret, u32 secret_len) */
.section .text.mc_bridge_init, "ax", @progbits
.balign 4
.globl mc_bridge_init
.type mc_bridge_init, @function
mc_bridge_init:
    beqz    a0, .Lbi_ret
    mv      t0, a0
    li      t1, BR_STRUCT_SIZE
.Lbi_zero:
    sw      zero, 0(t0)
    addi    t0, t0, 4
    addi    t1, t1, -4
    bnez    t1, .Lbi_zero

    bnez    a1, .Lbi_custom
    la      a1, .Lbr_def_secret         /* default "LVSITANOS" */
    li      a2, 9
.Lbi_custom:
    li      t0, 32
    bleu    a2, t0, .Lbi_len_ok
    mv      a2, t0
.Lbi_len_ok:
    sw      a2, BR_OFF_SEC_LEN(a0)
    addi    t0, a0, BR_OFF_SECRET
    mv      t1, a2
.Lbi_cp:
    beqz    t1, .Lbi_ret
    lbu     t2, 0(a1)
    sb      t2, 0(t0)
    addi    a1, a1, 1
    addi    t0, t0, 1
    addi    t1, t1, -1
    j       .Lbi_cp
.Lbi_ret:
    ret
.size mc_bridge_init, .-mc_bridge_init

/* Internal XOR helper: xor(buf=a0, len=a1, secret=a2, sec_len=a3) */
.section .text.mc_bridge_xor, "ax", @progbits
.balign 4
.type mc_bridge_xor, @function
mc_bridge_xor:
    beqz    a3, .Lbx_ret
    li      t0, 0                       /* idx in secret */
.Lbx_loop:
    beqz    a1, .Lbx_ret
    lbu     t1, 0(a0)
    add     t2, a2, t0
    lbu     t2, 0(t2)
    xor     t1, t1, t2
    sb      t1, 0(a0)
    addi    a0, a0, 1
    addi    a1, a1, -1
    addi    t0, t0, 1
    bltu    t0, a3, .Lbx_loop
    li      t0, 0
    j       .Lbx_loop
.Lbx_ret:
    ret
.size mc_bridge_xor, .-mc_bridge_xor

/* i32 mc_bridge_wrap(BridgeState *b, const Packet *pkt, u8 *out250, u32 cap) -> len or -1 */
.section .text.mc_bridge_wrap, "ax", @progbits
.balign 4
.globl mc_bridge_wrap
.type mc_bridge_wrap, @function
mc_bridge_wrap:
    beqz    a0, .Lbw_err
    beqz    a1, .Lbw_err
    beqz    a2, .Lbw_err

    /* Stack: 0..7 = hash8, 16..271 = raw255, 288..319 = saved */
    addi    sp, sp, -320
    sw      ra, 316(sp)
    sw      s0, 312(sp)
    sw      s1, 308(sp)
    sw      s2, 304(sp)
    sw      s3, 300(sp)
    sw      s4, 296(sp)

    mv      s0, a0                      /* b */
    mv      s1, a1                      /* pkt */
    mv      s2, a2                      /* out */
    mv      s3, a3                      /* cap */

    /* Anti-loop check via SeenTable */
    mv      a0, s1
    mv      a1, sp
    call    mc_packet_hash
    addi    a0, s0, BR_OFF_SEEN
    mv      a1, sp
    call    mc_seen_check_add
    bnez    a0, .Lbw_pop_err            /* already bridged! */

    /* Encode packet to wire format */
    mv      a0, s1
    addi    a1, sp, 16
    call    mc_packet_encode
    blez    a0, .Lbw_pop_err
    mv      s4, a0                      /* n */
    addi    t0, s4, 4
    li      t1, BR_MAX_FRAME
    bgtu    t0, t1, .Lbw_pop_err
    bgtu    t0, s3, .Lbw_pop_err

    /* Magic 0xC03E BE */
    li      t0, BR_MAGIC_HI
    sb      t0, 0(s2)
    li      t0, BR_MAGIC_LO
    sb      t0, 1(s2)

    /* Fletcher-16 BE */
    addi    a0, sp, 16
    mv      a1, s4
    call    mc_fletcher16
    srli    t0, a0, 8
    sb      t0, 2(s2)
    sb      a0, 3(s2)

    /* Copy raw packet to out[4..4+n] */
    addi    t0, sp, 16
    addi    t1, s2, 4
    mv      t2, s4
.Lbw_cp:
    lbu     t3, 0(t0)
    sb      t3, 0(t1)
    addi    t0, t0, 1
    addi    t1, t1, 1
    addi    t2, t2, -1
    bnez    t2, .Lbw_cp

    /* XOR out[2..4+n] with secret */
    addi    a0, s2, 2
    addi    a1, s4, 2
    addi    a2, s0, BR_OFF_SECRET
    lw      a3, BR_OFF_SEC_LEN(s0)
    call    mc_bridge_xor

    addi    a0, s4, 4
    j       .Lbw_ret

.Lbw_pop_err:
    li      a0, -1
.Lbw_ret:
    lw      ra, 316(sp)
    lw      s0, 312(sp)
    lw      s1, 308(sp)
    lw      s2, 304(sp)
    lw      s3, 300(sp)
    lw      s4, 296(sp)
    addi    sp, sp, 320
    ret
.Lbw_err:
    li      a0, -1
    ret
.size mc_bridge_wrap, .-mc_bridge_wrap

/* u32 mc_bridge_unwrap(BridgeState *b, const u8 *frame, u32 len, Packet *out) -> 1=ok, 0=drop */
.section .text.mc_bridge_unwrap, "ax", @progbits
.balign 4
.globl mc_bridge_unwrap
.type mc_bridge_unwrap, @function
mc_bridge_unwrap:
    beqz    a0, .Lbu_fail
    beqz    a1, .Lbu_fail
    beqz    a3, .Lbu_fail
    li      t0, 4
    bltu    a2, t0, .Lbu_fail
    li      t0, BR_MAX_FRAME
    bgtu    a2, t0, .Lbu_fail

    /* Verify magic 0xC03E BE */
    lbu     t0, 0(a1)
    li      t1, BR_MAGIC_HI
    bne     t0, t1, .Lbu_fail
    lbu     t0, 1(a1)
    li      t1, BR_MAGIC_LO
    bne     t0, t1, .Lbu_fail

    /* Stack: 0..7 = hash8, 16..271 = unxored frame[2..len], 288..319 = saved */
    addi    sp, sp, -320
    sw      ra, 316(sp)
    sw      s0, 312(sp)
    sw      s1, 308(sp)
    sw      s2, 304(sp)

    mv      s0, a0                      /* b */
    addi    s1, a2, -2                  /* body_len = len - 2 */
    mv      s2, a3                      /* out_pkt */

    /* Copy frame[2..len] -> sp[16..] */
    addi    t0, a1, 2
    addi    t1, sp, 16
    mv      t2, s1
.Lbu_cp:
    lbu     t3, 0(t0)
    sb      t3, 0(t1)
    addi    t0, t0, 1
    addi    t1, t1, 1
    addi    t2, t2, -1
    bnez    t2, .Lbu_cp

    /* Un-XOR with bridge secret */
    addi    a0, sp, 16
    mv      a1, s1
    addi    a2, s0, BR_OFF_SECRET
    lw      a3, BR_OFF_SEC_LEN(s0)
    call    mc_bridge_xor

    /* Verify Fletcher-16 */
    addi    a0, sp, 18
    addi    a1, s1, -2
    call    mc_fletcher16
    lbu     t0, 16(sp)
    lbu     t1, 17(sp)
    slli    t0, t0, 8
    or      t0, t0, t1
    bne     a0, t0, .Lbu_pop_fail

    /* Parse wire packet */
    addi    a0, sp, 18
    addi    a1, s1, -2
    mv      a2, s2
    call    mc_packet_parse
    beqz    a0, .Lbu_pop_fail

    /* Anti-loop check via SeenTable */
    mv      a0, s2
    mv      a1, sp
    call    mc_packet_hash
    addi    a0, s0, BR_OFF_SEEN
    mv      a1, sp
    call    mc_seen_check_add
    bnez    a0, .Lbu_pop_fail

    li      a0, 1
    j       .Lbu_ret

.Lbu_pop_fail:
    li      a0, 0
.Lbu_ret:
    lw      ra, 316(sp)
    lw      s0, 312(sp)
    lw      s1, 308(sp)
    lw      s2, 304(sp)
    addi    sp, sp, 320
    ret
.Lbu_fail:
    li      a0, 0
    ret
.size mc_bridge_unwrap, .-mc_bridge_unwrap

/* ============================================================================
 * 5. Uplink: MQTT 3.1.1, WebSocket RFC 6455 & Ed25519 JWT
 * ============================================================================ */

/* Internal helper: write MQTT remaining-length varint of a0 into buf a1 -> returns bytes written */
.section .text.mc_mqtt_varint, "ax", @progbits
.balign 4
.type mc_mqtt_varint, @function
mc_mqtt_varint:
    li      t0, 0
.Lmv_lp:
    andi    t1, a0, 0x7F
    srli    a0, a0, 7
    beqz    a0, .Lmv_last
    ori     t1, t1, 0x80
.Lmv_last:
    add     t2, a1, t0
    sb      t1, 0(t2)
    addi    t0, t0, 1
    bnez    a0, .Lmv_lp
    mv      a0, t0
    ret
.size mc_mqtt_varint, .-mc_mqtt_varint

/* u32 mc_mqtt_encode_connect(const u8 *cid, u32 cid_len, const u8 *user, u32 user_len,
 *                            const u8 *pass, u32 pass_len, u32 keepalive,
 *                            u8 *out, [sp+0]=u32 out_cap) -> encoded len (0 on err) */
.section .text.mc_mqtt_encode_connect, "ax", @progbits
.balign 4
.globl mc_mqtt_encode_connect
.type mc_mqtt_encode_connect, @function
mc_mqtt_encode_connect:
    lw      t6, 0(sp)                   /* 9th arg: out_cap */
    beqz    a7, .Lmec_zero

    addi    sp, sp, -48
    sw      ra, 44(sp)
    sw      s0, 40(sp)
    sw      s1, 36(sp)
    sw      s2, 32(sp)
    sw      s3, 28(sp)
    sw      s4, 24(sp)
    sw      s5, 20(sp)
    sw      s6, 16(sp)

    /* Compute remaining length:
     *   10 (proto name+lvl+flags+ka) + (2 + cid_len) +
     *   (user_len ? 2 + user_len : 0) + (pass_len ? 2 + pass_len : 0) */
    addi    s0, a1, 12                  /* 10 + 2 + cid_len */
    li      s1, 0x02                    /* flags: clean session */
    beqz    a3, .Lmec_no_u
    ori     s1, s1, 0x80                /* username flag */
    addi    s0, s0, 2
    add     s0, s0, a3
.Lmec_no_u:
    beqz    a5, .Lmec_no_p
    ori     s1, s1, 0x40                /* password flag */
    addi    s0, s0, 2
    add     s0, s0, a5
.Lmec_no_p:

    /* Check total length <= out_cap (varint <= 4B; compute exact) */
    addi    t0, s0, 5
    bgtu    t0, t6, .Lmec_pop_zero

    mv      s2, a0                      /* cid */
    mv      s3, a1                      /* cid_len */
    mv      s4, a2                      /* user */
    mv      s5, a3                      /* user_len */
    mv      s6, a7                      /* out base */

    /* Fixed header */
    li      t0, 0x10                    /* CONNECT */
    sb      t0, 0(s6)
    mv      a0, s0
    addi    a1, s6, 1
    call    mc_mqtt_varint
    addi    t0, a0, 1
    add     t0, s6, t0                  /* write cursor t0 */

    /* Variable header: [0x00, 0x04, 'M','Q','T','T', 0x04, flags, ka_hi, ka_lo] */
    sb      zero, 0(t0)
    li      t1, 4
    sb      t1, 1(t0)
    li      t1, 'M'
    sb      t1, 2(t0)
    li      t1, 'Q'
    sb      t1, 3(t0)
    li      t1, 'T'
    sb      t1, 4(t0)
    sb      t1, 5(t0)
    li      t1, 4                       /* MQTT 3.1.1 */
    sb      t1, 6(t0)
    sb      s1, 7(t0)                   /* flags */
    srli    t1, a6, 8
    sb      t1, 8(t0)                   /* keepalive hi */
    sb      a6, 9(t0)                   /* keepalive lo */
    addi    t0, t0, 10

    /* Client ID string */
    srli    t1, s3, 8
    sb      t1, 0(t0)
    sb      s3, 1(t0)
    addi    t0, t0, 2
    mv      t1, s2
    mv      t2, s3
.Lmec_cp_cid:
    beqz    t2, .Lmec_u_str
    lbu     t3, 0(t1)
    sb      t3, 0(t0)
    addi    t1, t1, 1
    addi    t0, t0, 1
    addi    t2, t2, -1
    j       .Lmec_cp_cid

.Lmec_u_str:
    beqz    s5, .Lmec_p_str
    srli    t1, s5, 8
    sb      t1, 0(t0)
    sb      s5, 1(t0)
    addi    t0, t0, 2
    mv      t1, s4
    mv      t2, s5
.Lmec_cp_u:
    lbu     t3, 0(t1)
    sb      t3, 0(t0)
    addi    t1, t1, 1
    addi    t0, t0, 1
    addi    t2, t2, -1
    bnez    t2, .Lmec_cp_u

.Lmec_p_str:
    beqz    a5, .Lmec_done
    srli    t1, a5, 8
    sb      t1, 0(t0)
    sb      a5, 1(t0)
    addi    t0, t0, 2
    mv      t1, a4
    mv      t2, a5
.Lmec_cp_p:
    lbu     t3, 0(t1)
    sb      t3, 0(t0)
    addi    t1, t1, 1
    addi    t0, t0, 1
    addi    t2, t2, -1
    bnez    t2, .Lmec_cp_p

.Lmec_done:
    sub     a0, t0, s6
    j       .Lmec_ret
.Lmec_pop_zero:
    li      a0, 0
.Lmec_ret:
    lw      ra, 44(sp)
    lw      s0, 40(sp)
    lw      s1, 36(sp)
    lw      s2, 32(sp)
    lw      s3, 28(sp)
    lw      s4, 24(sp)
    lw      s5, 20(sp)
    lw      s6, 16(sp)
    addi    sp, sp, 48
    ret
.Lmec_zero:
    li      a0, 0
    ret
.size mc_mqtt_encode_connect, .-mc_mqtt_encode_connect

/* u32 mc_mqtt_encode_publish(const u8 *topic, u32 topic_len, const u8 *pay, u32 pay_len,
 *                            u32 qos_retain_id, u8 *out, u32 out_cap) -> encoded len
 *   qos_retain_id: bit0=retain, bits1..2=qos (0..1), bits16..31=packet_id */
.section .text.mc_mqtt_encode_publish, "ax", @progbits
.balign 4
.globl mc_mqtt_encode_publish
.type mc_mqtt_encode_publish, @function
mc_mqtt_encode_publish:
    beqz    a0, .Lmep_zero
    beqz    a5, .Lmep_zero

    addi    sp, sp, -32
    sw      ra, 28(sp)
    sw      s0, 24(sp)
    sw      s1, 20(sp)
    sw      s2, 16(sp)

    mv      s0, a0                      /* topic */
    mv      s1, a1                      /* topic_len */
    mv      s2, a5                      /* out */

    srli    t1, a4, 1
    andi    t1, t1, 3                   /* qos */
    andi    t2, a4, 1                   /* retain */

    /* rem_len = 2 + topic_len + (qos>0 ? 2 : 0) + pay_len */
    addi    t0, s1, 2
    add     t0, t0, a3
    beqz    t1, .Lmep_no_id_len
    addi    t0, t0, 2
.Lmep_no_id_len:
    addi    t3, t0, 5
    bgtu    t3, a6, .Lmep_pop_zero

    /* Fixed header byte: 0x30 | (qos << 1) | retain */
    slli    t3, t1, 1
    or      t3, t3, t2
    ori     t3, t3, 0x30
    sb      t3, 0(s2)

    mv      a0, t0
    addi    a1, s2, 1
    call    mc_mqtt_varint
    addi    t0, a0, 1
    add     t0, s2, t0                  /* cursor */

    /* Topic BE16 + bytes */
    srli    t3, s1, 8
    sb      t3, 0(t0)
    sb      s1, 1(t0)
    addi    t0, t0, 2
    mv      t3, s0
    mv      t4, s1
.Lmep_cp_t:
    beqz    t4, .Lmep_chk_id
    lbu     t5, 0(t3)
    sb      t5, 0(t0)
    addi    t3, t3, 1
    addi    t0, t0, 1
    addi    t4, t4, -1
    j       .Lmep_cp_t

.Lmep_chk_id:
    srli    t1, a4, 1
    andi    t1, t1, 3
    beqz    t1, .Lmep_cp_pay_pre
    srli    t3, a4, 24                  /* id hi */
    sb      t3, 0(t0)
    srli    t3, a4, 16                  /* id lo */
    sb      t3, 1(t0)
    addi    t0, t0, 2

.Lmep_cp_pay_pre:
    beqz    a3, .Lmep_done
    mv      t3, a2
    mv      t4, a3
.Lmep_cp_p:
    lbu     t5, 0(t3)
    sb      t5, 0(t0)
    addi    t3, t3, 1
    addi    t0, t0, 1
    addi    t4, t4, -1
    bnez    t4, .Lmep_cp_p

.Lmep_done:
    sub     a0, t0, s2
    j       .Lmep_ret
.Lmep_pop_zero:
    li      a0, 0
.Lmep_ret:
    lw      ra, 28(sp)
    lw      s0, 24(sp)
    lw      s1, 20(sp)
    lw      s2, 16(sp)
    addi    sp, sp, 32
    ret
.Lmep_zero:
    li      a0, 0
    ret
.size mc_mqtt_encode_publish, .-mc_mqtt_encode_publish

/* u32 mc_ws_frame_encode(u8 opcode, const u8 *pay, u32 pay_len,
 *                        const u8 *mask4, u8 *out, u32 out_cap) -> encoded len */
.section .text.mc_ws_frame_encode, "ax", @progbits
.balign 4
.globl mc_ws_frame_encode
.type mc_ws_frame_encode, @function
mc_ws_frame_encode:
    beqz    a3, .Lws_zero
    beqz    a4, .Lws_zero

    /* Header len: 6 if pay_len < 126 else 8 (up to 65535) */
    li      t0, 126
    bltu    a2, t0, .Lws_short_hdr
    li      t1, 65535
    bgtu    a2, t1, .Lws_zero
    addi    t2, a2, 8
    bgtu    t2, a5, .Lws_zero
    andi    t3, a0, 0x0F
    ori     t3, t3, 0x80                /* FIN=1 */
    sb      t3, 0(a4)
    li      t3, (0x80 | 126)            /* MASK=1, len=126 */
    sb      t3, 1(a4)
    srli    t3, a2, 8
    sb      t3, 2(a4)
    sb      a2, 3(a4)
    addi    t4, a4, 4
    j       .Lws_mask

.Lws_short_hdr:
    addi    t2, a2, 6
    bgtu    t2, a5, .Lws_zero
    andi    t3, a0, 0x0F
    ori     t3, t3, 0x80
    sb      t3, 0(a4)
    ori     t3, a2, 0x80                /* MASK=1 | len */
    sb      t3, 1(a4)
    addi    t4, a4, 2

.Lws_mask:
    /* Write 4-byte mask */
    lbu     t0, 0(a3)
    sb      t0, 0(t4)
    lbu     t0, 1(a3)
    sb      t0, 1(t4)
    lbu     t0, 2(a3)
    sb      t0, 2(t4)
    lbu     t0, 3(a3)
    sb      t0, 3(t4)
    addi    t4, t4, 4

    /* Masked payload */
    li      t0, 0
.Lws_cp:
    bgeu    t0, a2, .Lws_done
    add     t1, a1, t0
    lbu     t1, 0(t1)
    andi    t3, t0, 3
    add     t3, a3, t3
    lbu     t3, 0(t3)
    xor     t1, t1, t3
    add     t5, t4, t0
    sb      t1, 0(t5)
    addi    t0, t0, 1
    j       .Lws_cp

.Lws_done:
    mv      a0, t2
    ret
.Lws_zero:
    li      a0, 0
    ret
.size mc_ws_frame_encode, .-mc_ws_frame_encode

/* Internal helper: base64url (no padding) a0=in, a1=in_len, a2=out -> returns out_len */
.section .text.mc_base64url, "ax", @progbits
.balign 4
.type mc_base64url, @function
mc_base64url:
    la      t6, .Lb64url_tbl
    mv      t0, a2                      /* out cursor */
.Lb64_loop:
    beqz    a1, .Lb64_done
    lbu     t1, 0(a0)
    slli    t1, t1, 16
    li      t2, 1                       /* chunk len = 1..3 */
    li      t3, 1
    beq     a1, t3, .Lb64_emit
    lbu     t4, 1(a0)
    slli    t4, t4, 8
    or      t1, t1, t4
    li      t2, 2
    li      t3, 2
    beq     a1, t3, .Lb64_emit
    lbu     t4, 2(a0)
    or      t1, t1, t4
    li      t2, 3

.Lb64_emit:
    /* Emit (t2 + 1) base64url chars */
    srli    t3, t1, 18
    andi    t3, t3, 63
    add     t3, t6, t3
    lbu     t3, 0(t3)
    sb      t3, 0(t0)
    srli    t3, t1, 12
    andi    t3, t3, 63
    add     t3, t6, t3
    lbu     t3, 0(t3)
    sb      t3, 1(t0)
    addi    t0, t0, 2

    li      t4, 2
    bltu    t2, t4, .Lb64_adv
    srli    t3, t1, 6
    andi    t3, t3, 63
    add     t3, t6, t3
    lbu     t3, 0(t3)
    sb      t3, 0(t0)
    addi    t0, t0, 1

    li      t4, 3
    bltu    t2, t4, .Lb64_adv
    andi    t3, t1, 63
    add     t3, t6, t3
    lbu     t3, 0(t3)
    sb      t3, 0(t0)
    addi    t0, t0, 1

.Lb64_adv:
    add     a0, a0, t2
    sub     a1, a1, t2
    j       .Lb64_loop

.Lb64_done:
    sub     a0, t0, a2
    ret
.size mc_base64url, .-mc_base64url

/* u32 mc_jwt_build_ed25519(const u8 *prv64, const u8 *pub32, const u8 *aud, u32 aud_len,
 *                          u32 iat, u8 *out, u32 out_cap) -> jwt_len
 *   Builds exact LetsMesh/ommesh Ed25519 JWT (uplink.rs):
 *     b64url({"alg":"Ed25519","typ":"JWT"}) + "." +
 *     b64url({"publicKey":"<64HEX>","aud":"<aud>","iat":<iat>,"exp":<iat+3600>}) + "." +
 *     <128 UPPER HEX of Ed25519 signature> */
.section .text.mc_jwt_build_ed25519, "ax", @progbits
.balign 4
.globl mc_jwt_build_ed25519
.type mc_jwt_build_ed25519, @function
mc_jwt_build_ed25519:
    beqz    a0, .Ljwt_zero
    beqz    a1, .Ljwt_zero
    beqz    a5, .Ljwt_zero
    li      t0, 64
    bgtu    a3, t0, .Ljwt_zero          /* cap aud_len <= 64 */
    li      t0, 420
    bltu    a6, t0, .Ljwt_zero          /* require >= 420B out_cap */

    /* Stack (320B):
     *   0..223:   payload JSON buffer (max ~190B)
     *   224..287: sig64 (64B)
     *   288..319: saved ra, s0..s6
     */
    addi    sp, sp, -320
    sw      ra, 316(sp)
    sw      s0, 312(sp)
    sw      s1, 308(sp)
    sw      s2, 304(sp)
    sw      s3, 300(sp)
    sw      s4, 296(sp)
    sw      s5, 292(sp)
    sw      s6, 288(sp)

    mv      s0, a0                      /* prv64 */
    mv      s1, a1                      /* pub32 */
    mv      s2, a2                      /* aud */
    mv      s3, a3                      /* aud_len */
    mv      s4, a4                      /* iat */
    mv      s5, a5                      /* out */

    /* 1. Build payload JSON into sp[0..] */
    mv      t0, sp                      /* json cursor */
    la      t1, .Ljwt_p1
    li      t2, 14
.Ljwt_cp1:
    lbu     t3, 0(t1)
    sb      t3, 0(t0)
    addi    t1, t1, 1
    addi    t0, t0, 1
    addi    t2, t2, -1
    bnez    t2, .Ljwt_cp1

    /* 64 uppercase hex chars of pub32 */
    la      t6, .Lrr_hex_tbl
    mv      t1, s1
    li      t2, MC_PUB_KEY_SIZE
.Ljwt_phex:
    lbu     t3, 0(t1)
    srli    t4, t3, 4
    add     t4, t6, t4
    lbu     t4, 0(t4)
    sb      t4, 0(t0)
    andi    t4, t3, 0x0F
    add     t4, t6, t4
    lbu     t4, 0(t4)
    sb      t4, 1(t0)
    addi    t1, t1, 1
    addi    t0, t0, 2
    addi    t2, t2, -1
    bnez    t2, .Ljwt_phex

    la      t1, .Ljwt_p2
    li      t2, 9
.Ljwt_cp2:
    lbu     t3, 0(t1)
    sb      t3, 0(t0)
    addi    t1, t1, 1
    addi    t0, t0, 1
    addi    t2, t2, -1
    bnez    t2, .Ljwt_cp2

    /* Copy aud */
    mv      t1, s2
    mv      t2, s3
.Ljwt_cpaud:
    beqz    t2, .Ljwt_p3_go
    lbu     t3, 0(t1)
    sb      t3, 0(t0)
    addi    t1, t1, 1
    addi    t0, t0, 1
    addi    t2, t2, -1
    j       .Ljwt_cpaud

.Ljwt_p3_go:
    la      t1, .Ljwt_p3
    li      t2, 8
.Ljwt_cp3:
    lbu     t3, 0(t1)
    sb      t3, 0(t0)
    addi    t1, t1, 1
    addi    t0, t0, 1
    addi    t2, t2, -1
    bnez    t2, .Ljwt_cp3

    /* Decimal iat */
    mv      a0, s4
    mv      a1, t0
    call    .Ljwt_write_u32
    mv      t0, a0

    la      t1, .Ljwt_p4
    li      t2, 7
.Ljwt_cp4:
    lbu     t3, 0(t1)
    sb      t3, 0(t0)
    addi    t1, t1, 1
    addi    t0, t0, 1
    addi    t2, t2, -1
    bnez    t2, .Ljwt_cp4

    /* Decimal exp = iat + 3600 */
    li      t1, 3600
    add     a0, s4, t1
    mv      a1, t0
    call    .Ljwt_write_u32
    mv      t0, a0
    li      t1, '}'
    sb      t1, 0(t0)
    addi    t0, t0, 1
    sub     s6, t0, sp                  /* s6 = payload_json_len */

    /* 2. Write b64url(header) + "." + b64url(payload) into out (s5) */
    la      t1, .Ljwt_hdr_b64
    mv      t0, s5
    li      t2, (.Ljwt_hdr_end - .Ljwt_hdr_b64) /* 39 */
.Ljwt_cph:
    lbu     t3, 0(t1)
    sb      t3, 0(t0)
    addi    t1, t1, 1
    addi    t0, t0, 1
    addi    t2, t2, -1
    bnez    t2, .Ljwt_cph
    li      t3, '.'
    sb      t3, 0(t0)
    addi    t0, t0, 1

    mv      a0, sp
    mv      a1, s6
    mv      a2, t0
    call    mc_base64url
    addi    s6, a0, 40                  /* signed_len = 39 + 1 + b64_payload_len */

    /* 3. Ed25519 sign out[0..signed_len] -> sp[224..287] */
    mv      a0, s0                      /* prv64 */
    mv      a1, s1                      /* pub32 */
    mv      a2, s5                      /* msg */
    mv      a3, s6                      /* msg_len */
    addi    a4, sp, 224                 /* sig64 */
    call    mc_ed25519_sign

    /* 4. Append "." + 128 uppercase hex chars of sig64 */
    add     t0, s5, s6
    li      t1, '.'
    sb      t1, 0(t0)
    addi    t0, t0, 1
    la      t6, .Lrr_hex_tbl
    addi    t1, sp, 224
    li      t2, MC_SIGNATURE_SIZE       /* 64 */
.Ljwt_shex:
    lbu     t3, 0(t1)
    srli    t4, t3, 4
    add     t4, t6, t4
    lbu     t4, 0(t4)
    sb      t4, 0(t0)
    andi    t4, t3, 0x0F
    add     t4, t6, t4
    lbu     t4, 0(t4)
    sb      t4, 1(t0)
    addi    t1, t1, 1
    addi    t0, t0, 2
    addi    t2, t2, -1
    bnez    t2, .Ljwt_shex

    sub     a0, t0, s5                  /* total JWT length */
    lw      ra, 316(sp)
    lw      s0, 312(sp)
    lw      s1, 308(sp)
    lw      s2, 304(sp)
    lw      s3, 300(sp)
    lw      s4, 296(sp)
    lw      s5, 292(sp)
    lw      s6, 288(sp)
    addi    sp, sp, 320
    ret
.Ljwt_zero:
    li      a0, 0
    ret

/* Local helper: write decimal u32 a0 to buf a1 -> returns updated ptr in a0 */
.Ljwt_write_u32:
    addi    sp, sp, -16
    li      t1, 0
    li      t2, 10
    bnez    a0, .Ljwu_div
    li      t3, '0'
    sb      t3, 0(a1)
    addi    a0, a1, 1
    addi    sp, sp, 16
    ret
.Ljwu_div:
    beqz    a0, .Ljwu_emit
    remu    t3, a0, t2
    divu    a0, a0, t2
    addi    t3, t3, '0'
    add     t4, sp, t1
    sb      t3, 0(t4)
    addi    t1, t1, 1
    j       .Ljwu_div
.Ljwu_emit:
    addi    t1, t1, -1
    add     t4, sp, t1
    lbu     t3, 0(t4)
    sb      t3, 0(a1)
    addi    a1, a1, 1
    bnez    t1, .Ljwu_emit
    mv      a0, a1
    addi    sp, sp, 16
    ret
.size mc_jwt_build_ed25519, .-mc_jwt_build_ed25519
