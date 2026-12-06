/* ============================================================================
 * MeshCore Pure Assembly — RISC-V RV32IMAC (ESP32-C6, ILP32)
 * MQTT Observer Uplink Formatters (nw.ommesh.ru / MeshCore-RS parity)
 *   - mc_mqtt_format_topic(iata, pub32, leaf, out, cap) -> u32
 *   - mc_mqtt_format_packet_json(node, raw, raw_len, rx_meta, out, cap) -> u32
 *   - mc_mqtt_format_status_json(node, model, noise_floor, online, out, cap) -> u32
 * ============================================================================ */
#include "meshcore_consts.inc"

#ifndef OMMESH_BUILD_COMMIT
#define OMMESH_BUILD_COMMIT "dev"
#endif

    .section .rodata.mqtt_uplink, "a", @progbits
    .balign 4
.Lmqu_hex:      .ascii "0123456789ABCDEF"
.Lmqu_snr_q:    .ascii "0358"
.Lmqu_pfx:      .asciz "meshcore/"
.Lmqu_def_iata: .asciz "OMS"
.Lmqu_def_mod:  .asciz "ommesh-fw"
.Lmqu_k_orig:   .asciz "{\"origin\":\""
.Lmqu_k_oid:    .asciz "\",\"origin_id\":\""
.Lmqu_k_ts:     .asciz "\",\"timestamp\":\""
.Lmqu_k_us:     .asciz ".000000"
.Lmqu_k_ptype:  .asciz "\",\"type\":\"PACKET\",\"direction\":\""
.Lmqu_k_rx:     .asciz "rx"
.Lmqu_k_tx:     .asciz "tx"
.Lmqu_k_time:   .asciz "\",\"time\":\""
.Lmqu_k_date:   .asciz "\",\"date\":\""
.Lmqu_k_len:    .asciz "\",\"len\":\""
.Lmqu_k_pt:     .asciz "\",\"packet_type\":\""
.Lmqu_k_rt:     .asciz "\",\"route\":\""
.Lmqu_k_raw:    .asciz "\",\"raw\":\""
.Lmqu_k_snr:    .asciz "\",\"SNR\":\""
.Lmqu_k_rssi:   .asciz "\",\"RSSI\":\""
.Lmqu_k_endq:   .asciz "\"}"
.Lmqu_s_on:     .asciz "{\"status\":\"online\",\"timestamp\":\""
.Lmqu_s_off:    .asciz "{\"status\":\"offline\",\"timestamp\":\""
.Lmqu_s_orig:   .asciz "\",\"origin\":\""
.Lmqu_s_mod:    .asciz "\",\"model\":\""
.Lmqu_s_fw:     .asciz "\",\"firmware_version\":\"ommesh-fw #1\",\"radio\":\""
.Lmqu_s_cli:
    .ascii "\",\"client_version\":\""
    .ascii OMMESH_BUILD_COMMIT
    .asciz "\""
.Lmqu_s_st1:    .asciz ",\"stats\":{\"battery_mv\":"
.Lmqu_s_st2:    .asciz ",\"uptime_secs\":"
.Lmqu_s_st3:    .asciz ",\"errors\":"
.Lmqu_s_st4:    .asciz ",\"queue_len\":0,\"noise_floor\":"
.Lmqu_s_st5:    .asciz ",\"tx_air_secs\":0,\"rx_air_secs\":0,\"recv_errors\":"
.Lmqu_s_end2:   .asciz "}}"

/* ============================================================================
 * Internal buffer-cursor helpers (a0=out, a1=cap, a2=pos, ...) -> a0=new_pos
 * ============================================================================ */
    .section .text._mqu_helpers, "ax", @progbits
    .balign 4
    .type _mqu_putc, @function
_mqu_putc:
    /* a0=out, a1=cap, a2=pos, a3=ch */
    bgeu    a2, a1, 1f
    add     t0, a0, a2
    sb      a3, 0(t0)
    addi    a2, a2, 1
1:  mv      a0, a2
    ret
    .size _mqu_putc, .-_mqu_putc

    .type _mqu_puts, @function
_mqu_puts:
    /* a0=out, a1=cap, a2=pos, a3=cstr */
1:  lbu     t0, 0(a3)
    beqz    t0, 2f
    bgeu    a2, a1, 2f
    add     t1, a0, a2
    sb      t0, 0(t1)
    addi    a2, a2, 1
    addi    a3, a3, 1
    j       1b
2:  mv      a0, a2
    ret
    .size _mqu_puts, .-_mqu_puts

    .type _mqu_put_hex, @function
_mqu_put_hex:
    /* a0=out, a1=cap, a2=pos, a3=src, a4=len */
    la      t3, .Lmqu_hex
1:  beqz    a4, 2f
    lbu     t0, 0(a3)
    srli    t1, t0, 4
    add     t1, t3, t1
    lbu     t1, 0(t1)
    bgeu    a2, a1, 2f
    add     t2, a0, a2
    sb      t1, 0(t2)
    addi    a2, a2, 1
    andi    t1, t0, 0x0F
    add     t1, t3, t1
    lbu     t1, 0(t1)
    bgeu    a2, a1, 2f
    add     t2, a0, a2
    sb      t1, 0(t2)
    addi    a2, a2, 1
    addi    a3, a3, 1
    addi    a4, a4, -1
    j       1b
2:  mv      a0, a2
    ret
    .size _mqu_put_hex, .-_mqu_put_hex

    .type _mqu_put_u32, @function
_mqu_put_u32:
    /* a0=out, a1=cap, a2=pos, a3=val */
    addi    sp, sp, -16
    li      t0, 0
    li      t1, 10
    bnez    a3, 1f
    li      t2, '0'
    sb      t2, 0(sp)
    li      t0, 1
    j       2f
1:  beqz    a3, 2f
    remu    t2, a3, t1
    divu    a3, a3, t1
    addi    t2, t2, '0'
    add     t3, sp, t0
    sb      t2, 0(t3)
    addi    t0, t0, 1
    j       1b
2:  beqz    t0, 3f
    addi    t0, t0, -1
    bgeu    a2, a1, 3f
    add     t3, sp, t0
    lbu     t2, 0(t3)
    add     t4, a0, a2
    sb      t2, 0(t4)
    addi    a2, a2, 1
    j       2b
3:  mv      a0, a2
    addi    sp, sp, 16
    ret
    .size _mqu_put_u32, .-_mqu_put_u32

    .type _mqu_put_i32, @function
_mqu_put_i32:
    /* a0=out, a1=cap, a2=pos, a3=val (signed) */
    bgez    a3, _mqu_put_u32
    bgeu    a2, a1, 1f
    add     t0, a0, a2
    li      t1, '-'
    sb      t1, 0(t0)
    addi    a2, a2, 1
    neg     a3, a3
    j       _mqu_put_u32
1:  mv      a0, a2
    ret
    .size _mqu_put_i32, .-_mqu_put_i32

    .type _mqu_put_u_pad, @function
_mqu_put_u_pad:
    /* a0=out, a1=cap, a2=pos, a3=val, a4=width */
    addi    sp, sp, -16
    li      t0, 0
    li      t1, 10
1:  bgeu    t0, a4, 2f
    remu    t2, a3, t1
    divu    a3, a3, t1
    addi    t2, t2, '0'
    add     t3, sp, t0
    sb      t2, 0(t3)
    addi    t0, t0, 1
    j       1b
2:  beqz    t0, 3f
    addi    t0, t0, -1
    bgeu    a2, a1, 3f
    add     t3, sp, t0
    lbu     t2, 0(t3)
    add     t4, a0, a2
    sb      t2, 0(t4)
    addi    a2, a2, 1
    j       2b
3:  mv      a0, a2
    addi    sp, sp, 16
    ret
    .size _mqu_put_u_pad, .-_mqu_put_u_pad

    .type _mqu_put_origin, @function
_mqu_put_origin:
    /* a0=out, a1=cap, a2=pos, a3=node */
    addi    t0, a3, NODE_OFF_NAME
    lbu     t1, 0(t0)
    bnez    t1, .Lmo_name
    addi    a3, a3, NODE_OFF_PUB_KEY
    li      a4, MC_PUB_KEY_SIZE
    j       _mqu_put_hex
.Lmo_name:
    li      t2, 0
    li      t4, 32
.Lmo_lp:
    bgeu    t2, t4, .Lmo_done
    add     t3, t0, t2
    lbu     t1, 0(t3)
    beqz    t1, .Lmo_done
    li      t5, '"'
    beq     t1, t5, .Lmo_esc
    li      t5, '\\'
    beq     t1, t5, .Lmo_esc
    li      t5, '\n'
    beq     t1, t5, .Lmo_n
    li      t5, '\r'
    beq     t1, t5, .Lmo_r
    li      t5, '\t'
    beq     t1, t5, .Lmo_t
    li      t5, 0x20
    bgeu    t1, t5, .Lmo_raw
    li      t1, '_'
.Lmo_raw:
    bgeu    a2, a1, .Lmo_done
    add     t5, a0, a2
    sb      t1, 0(t5)
    addi    a2, a2, 1
    j       .Lmo_nx
.Lmo_n:
    li      t1, 'n'
    j       .Lmo_esc
.Lmo_r:
    li      t1, 'r'
    j       .Lmo_esc
.Lmo_t:
    li      t1, 't'
.Lmo_esc:
    addi    t5, a2, 2
    bltu    a1, t5, .Lmo_done
    add     t5, a0, a2
    li      t6, '\\'
    sb      t6, 0(t5)
    sb      t1, 1(t5)
    addi    a2, a2, 2
.Lmo_nx:
    addi    t2, t2, 1
    j       .Lmo_lp
.Lmo_done:
    mv      a0, a2
    ret
    .size _mqu_put_origin, .-_mqu_put_origin

/* Hinnant epoch -> (Y, M, D, h, m, s) into a1[0..5] */
    .type _mqu_epoch_to_ymdhms, @function
_mqu_epoch_to_ymdhms:
    /* a0=epoch, a1=out6 */
    li      t0, 86400
    divu    t1, a0, t0                      /* days */
    remu    t2, a0, t0                      /* rem */
    li      t0, 3600
    divu    t3, t2, t0                      /* hour */
    remu    t2, t2, t0
    sw      t3, 12(a1)
    li      t0, 60
    divu    t3, t2, t0                      /* min */
    remu    t2, t2, t0                      /* sec */
    sw      t3, 16(a1)
    sw      t2, 20(a1)

    li      t0, 719468
    add     t0, t1, t0                      /* z */
    li      t1, 146097
    divu    t2, t0, t1                      /* era */
    remu    t3, t0, t1                      /* doe */
    li      t4, 1460
    divu    t4, t3, t4
    li      t5, 36524
    divu    t5, t3, t5
    li      t6, 146096
    divu    t6, t3, t6
    sub     t0, t3, t4
    add     t0, t0, t5
    sub     t0, t0, t6
    li      t1, 365
    divu    t0, t0, t1                      /* yoe */
    li      t1, 400
    mul     t2, t2, t1
    add     t2, t0, t2                      /* y */

    li      t1, 365
    mul     t4, t0, t1
    srli    t5, t0, 2
    li      t1, 100
    divu    t6, t0, t1
    add     t4, t4, t5
    sub     t4, t4, t6
    sub     t3, t3, t4                      /* doy */

    slli    t4, t3, 2
    add     t4, t4, t3
    addi    t4, t4, 2
    li      t1, 153
    divu    t4, t4, t1                      /* mp */

    mul     t5, t4, t1
    addi    t5, t5, 2
    li      t1, 5
    divu    t5, t5, t1
    sub     t5, t3, t5
    addi    t5, t5, 1                       /* day */
    sw      t5, 8(a1)

    li      t1, 10
    bltu    t4, t1, 1f
    addi    t4, t4, -9
    addi    t2, t2, 1
    j       2f
1:  addi    t4, t4, 3
2:  sw      t2, 0(a1)                       /* year */
    sw      t4, 4(a1)                       /* month */
    ret
    .size _mqu_epoch_to_ymdhms, .-_mqu_epoch_to_ymdhms

    .type _mqu_put_iso, @function
_mqu_put_iso:
    /* a0=out, a1=cap, a2=pos, a3=ymdhms */
    addi    sp, sp, -32
    sw      ra, 28(sp)
    sw      s0, 24(sp)
    sw      s1, 20(sp)
    sw      s2, 16(sp)
    mv      s0, a0
    mv      s1, a1
    mv      s2, a3
    lw      a3, 0(s2);  li a4, 4; call _mqu_put_u_pad; mv a2, a0
    mv      a0, s0; mv a1, s1; li a3, '-'; call _mqu_putc; mv a2, a0
    mv      a0, s0; mv a1, s1; lw a3, 4(s2);  li a4, 2; call _mqu_put_u_pad; mv a2, a0
    mv      a0, s0; mv a1, s1; li a3, '-'; call _mqu_putc; mv a2, a0
    mv      a0, s0; mv a1, s1; lw a3, 8(s2);  li a4, 2; call _mqu_put_u_pad; mv a2, a0
    mv      a0, s0; mv a1, s1; li a3, 'T'; call _mqu_putc; mv a2, a0
    mv      a0, s0; mv a1, s1; lw a3, 12(s2); li a4, 2; call _mqu_put_u_pad; mv a2, a0
    mv      a0, s0; mv a1, s1; li a3, ':'; call _mqu_putc; mv a2, a0
    mv      a0, s0; mv a1, s1; lw a3, 16(s2); li a4, 2; call _mqu_put_u_pad; mv a2, a0
    mv      a0, s0; mv a1, s1; li a3, ':'; call _mqu_putc; mv a2, a0
    mv      a0, s0; mv a1, s1; lw a3, 20(s2); li a4, 2; call _mqu_put_u_pad; mv a2, a0
    mv      a0, s0; mv a1, s1; la a3, .Lmqu_k_us; call _mqu_puts
    lw      s2, 16(sp)
    lw      s1, 20(sp)
    lw      s0, 24(sp)
    lw      ra, 28(sp)
    addi    sp, sp, 32
    ret
    .size _mqu_put_iso, .-_mqu_put_iso

/* ============================================================================
 * u32 mc_mqtt_format_topic(const u8 *iata, const u8 *pub32, const u8 *leaf,
 *                          u8 *out, u32 cap)
 * ============================================================================ */
    .section .text.mc_mqtt_format_topic, "ax", @progbits
    .balign 4
    .globl mc_mqtt_format_topic
    .type mc_mqtt_format_topic, @function
mc_mqtt_format_topic:
    /* a0=iata, a1=pub32, a2=leaf, a3=out, a4=cap */
    addi    sp, sp, -32
    sw      ra, 28(sp)
    sw      s0, 24(sp)
    sw      s1, 20(sp)
    sw      s2, 16(sp)
    sw      s3, 12(sp)
    sw      s4, 8(sp)
    mv      s0, a0                          /* iata */
    mv      s1, a1                          /* pub32 */
    mv      s2, a2                          /* leaf */
    mv      s3, a3                          /* out */
    mv      s4, a4                          /* cap */

    mv      a0, s3; mv a1, s4; li a2, 0; la a3, .Lmqu_pfx; call _mqu_puts
    mv      a2, a0

    beqz    s0, .Lmft_def
    lbu     t0, 0(s0)
    beqz    t0, .Lmft_def
    li      t1, 0
    li      t6, 7
.Lmft_lp:
    bgeu    t1, t6, .Lmft_sl1
    add     t2, s0, t1
    lbu     t0, 0(t2)
    beqz    t0, .Lmft_sl1
    li      t3, 'a'
    bltu    t0, t3, .Lmft_chk
    li      t3, 'z'
    bltu    t3, t0, .Lmft_chk
    addi    t0, t0, -32
.Lmft_chk:
    li      t3, 'A'
    bltu    t0, t3, 1f
    li      t3, 'Z'
    bgeu    t3, t0, .Lmft_emit
1:  li      t3, '0'
    bltu    t0, t3, 2f
    li      t3, '9'
    bgeu    t3, t0, .Lmft_emit
2:  li      t3, '_'
    beq     t0, t3, .Lmft_emit
    li      t3, '-'
    beq     t0, t3, .Lmft_emit
    li      t0, '_'
.Lmft_emit:
    bgeu    a2, s4, .Lmft_sl1
    add     t2, s3, a2
    sb      t0, 0(t2)
    addi    a2, a2, 1
    addi    t1, t1, 1
    j       .Lmft_lp
.Lmft_def:
    mv      a0, s3; mv a1, s4; la a3, .Lmqu_def_iata; call _mqu_puts
    mv      a2, a0
.Lmft_sl1:
    mv      a0, s3; mv a1, s4; li a3, '/'; call _mqu_putc; mv a2, a0
    mv      a0, s3; mv a1, s4; mv a3, s1; li a4, MC_PUB_KEY_SIZE; call _mqu_put_hex; mv a2, a0
    mv      a0, s3; mv a1, s4; li a3, '/'; call _mqu_putc; mv a2, a0
    mv      a0, s3; mv a1, s4; mv a3, s2; call _mqu_puts
    bgeu    a0, s4, 3f
    add     t0, s3, a0
    sb      zero, 0(t0)
3:  lw      s4, 8(sp)
    lw      s3, 12(sp)
    lw      s2, 16(sp)
    lw      s1, 20(sp)
    lw      s0, 24(sp)
    lw      ra, 28(sp)
    addi    sp, sp, 32
    ret
    .size mc_mqtt_format_topic, .-mc_mqtt_format_topic

/* ============================================================================
 * u32 mc_mqtt_format_packet_json(const NodeState *node, const u8 *raw,
 *                                u32 raw_len, u32 rx_meta, u8 *out, u32 cap)
 * ============================================================================ */
    .section .text.mc_mqtt_format_packet_json, "ax", @progbits
    .balign 4
    .globl mc_mqtt_format_packet_json
    .type mc_mqtt_format_packet_json, @function
mc_mqtt_format_packet_json:
    /* a0=node, a1=raw, a2=raw_len, a3=rx_meta, a4=out, a5=cap; sp+0..23=ymdhms[6] */
    addi    sp, sp, -64
    sw      ra, 60(sp)
    sw      s0, 56(sp)
    sw      s1, 52(sp)
    sw      s2, 48(sp)
    sw      s3, 44(sp)
    sw      s4, 40(sp)
    sw      s5, 36(sp)
    sw      s6, 32(sp)
    mv      s0, a0                          /* node */
    mv      s1, a1                          /* raw */
    mv      s2, a2                          /* raw_len */
    mv      s3, a3                          /* rx_meta */
    mv      s4, a4                          /* out */
    mv      s5, a5                          /* cap */

    lw      a0, NODE_OFF_RTC_SEC(s0)
    mv      a1, sp
    call    _mqu_epoch_to_ymdhms

    mv      a0, s4; mv a1, s5; li a2, 0; la a3, .Lmqu_k_orig; call _mqu_puts; mv a2, a0
    mv      a0, s4; mv a1, s5; mv a3, s0; call _mqu_put_origin; mv a2, a0
    mv      a0, s4; mv a1, s5; la a3, .Lmqu_k_oid; call _mqu_puts; mv a2, a0
    mv      a0, s4; mv a1, s5; addi a3, s0, NODE_OFF_PUB_KEY; li a4, MC_PUB_KEY_SIZE; call _mqu_put_hex; mv a2, a0
    mv      a0, s4; mv a1, s5; la a3, .Lmqu_k_ts; call _mqu_puts; mv a2, a0
    mv      a0, s4; mv a1, s5; mv a3, sp; call _mqu_put_iso; mv a2, a0
    mv      a0, s4; mv a1, s5; la a3, .Lmqu_k_ptype; call _mqu_puts; mv a2, a0
    srli    t0, s3, 16
    andi    t0, t0, 1
    la      a3, .Lmqu_k_rx
    beqz    t0, 1f
    la      a3, .Lmqu_k_tx
1:  mv      a0, s4; mv a1, s5; call _mqu_puts; mv a2, a0
    mv      a0, s4; mv a1, s5; la a3, .Lmqu_k_time; call _mqu_puts; mv a2, a0
    mv      a0, s4; mv a1, s5; lw a3, 12(sp); li a4, 2; call _mqu_put_u_pad; mv a2, a0
    mv      a0, s4; mv a1, s5; li a3, ':'; call _mqu_putc; mv a2, a0
    mv      a0, s4; mv a1, s5; lw a3, 16(sp); li a4, 2; call _mqu_put_u_pad; mv a2, a0
    mv      a0, s4; mv a1, s5; li a3, ':'; call _mqu_putc; mv a2, a0
    mv      a0, s4; mv a1, s5; lw a3, 20(sp); li a4, 2; call _mqu_put_u_pad; mv a2, a0
    mv      a0, s4; mv a1, s5; la a3, .Lmqu_k_date; call _mqu_puts; mv a2, a0
    mv      a0, s4; mv a1, s5; lw a3, 8(sp);  li a4, 2; call _mqu_put_u_pad; mv a2, a0
    mv      a0, s4; mv a1, s5; li a3, '/'; call _mqu_putc; mv a2, a0
    mv      a0, s4; mv a1, s5; lw a3, 4(sp);  li a4, 2; call _mqu_put_u_pad; mv a2, a0
    mv      a0, s4; mv a1, s5; li a3, '/'; call _mqu_putc; mv a2, a0
    mv      a0, s4; mv a1, s5; lw a3, 0(sp);  li a4, 4; call _mqu_put_u_pad; mv a2, a0
    mv      a0, s4; mv a1, s5; la a3, .Lmqu_k_len; call _mqu_puts; mv a2, a0
    mv      a0, s4; mv a1, s5; mv a3, s2; call _mqu_put_u32; mv a2, a0
    mv      a0, s4; mv a1, s5; la a3, .Lmqu_k_pt; call _mqu_puts; mv a2, a0
    li      a3, 0
    beqz    s2, 2f
    lbu     a3, 0(s1)
    srli    a3, a3, MC_PH_TYPE_SHIFT
    andi    a3, a3, 0x0F
2:  mv      a0, s4; mv a1, s5; call _mqu_put_u32; mv a2, a0
    mv      a0, s4; mv a1, s5; la a3, .Lmqu_k_rt; call _mqu_puts; mv a2, a0
    li      a3, 'F'
    beqz    s2, 3f
    lbu     t0, 0(s1)
    andi    t0, t0, 3
    li      t1, 2
    bltu    t0, t1, 3f
    li      a3, 'D'
3:  mv      a0, s4; mv a1, s5; call _mqu_putc; mv a2, a0
    mv      a0, s4; mv a1, s5; la a3, .Lmqu_k_raw; call _mqu_puts; mv a2, a0
    mv      a0, s4; mv a1, s5; mv a3, s1; mv a4, s2; call _mqu_put_hex; mv a2, a0
    mv      a0, s4; mv a1, s5; la a3, .Lmqu_k_snr; call _mqu_puts; mv a2, a0
    slli    s6, s3, 24
    srai    s6, s6, 24                      /* signed snr_x4 */
    bgez    s6, 4f
    mv      a0, s4; mv a1, s5; li a3, '-'; call _mqu_putc; mv a2, a0
    neg     s6, s6
4:  mv      a0, s4; mv a1, s5; srli a3, s6, 2; call _mqu_put_u32; mv a2, a0
    mv      a0, s4; mv a1, s5; li a3, '.'; call _mqu_putc; mv a2, a0
    andi    t0, s6, 3
    la      t1, .Lmqu_snr_q
    add     t1, t1, t0
    lbu     a3, 0(t1)
    mv      a0, s4; mv a1, s5; call _mqu_putc; mv a2, a0
    mv      a0, s4; mv a1, s5; la a3, .Lmqu_k_rssi; call _mqu_puts; mv a2, a0
    srli    t0, s3, 8
    andi    t0, t0, 0xFF
    neg     a3, t0
    mv      a0, s4; mv a1, s5; call _mqu_put_i32; mv a2, a0
    mv      a0, s4; mv a1, s5; la a3, .Lmqu_k_endq; call _mqu_puts
    bgeu    a0, s5, 5f
    add     t0, s4, a0
    sb      zero, 0(t0)
5:  lw      s6, 32(sp)
    lw      s5, 36(sp)
    lw      s4, 40(sp)
    lw      s3, 44(sp)
    lw      s2, 48(sp)
    lw      s1, 52(sp)
    lw      s0, 56(sp)
    lw      ra, 60(sp)
    addi    sp, sp, 64
    ret
    .size mc_mqtt_format_packet_json, .-mc_mqtt_format_packet_json

/* ============================================================================
 * u32 mc_mqtt_format_status_json(const NodeState *node, const u8 *model_cstr,
 *                                i32 noise_floor, u32 online, u8 *out, u32 cap)
 * ============================================================================ */
    .section .text.mc_mqtt_format_status_json, "ax", @progbits
    .balign 4
    .globl mc_mqtt_format_status_json
    .type mc_mqtt_format_status_json, @function
mc_mqtt_format_status_json:
    /* a0=node, a1=model, a2=nf, a3=online, a4=out, a5=cap; sp+0..23=ymdhms[6] */
    addi    sp, sp, -64
    sw      ra, 60(sp)
    sw      s0, 56(sp)
    sw      s1, 52(sp)
    sw      s2, 48(sp)
    sw      s3, 44(sp)
    sw      s4, 40(sp)
    sw      s5, 36(sp)
    sw      s6, 32(sp)
    mv      s0, a0                          /* node */
    mv      s1, a1                          /* model */
    mv      s2, a2                          /* nf */
    mv      s3, a3                          /* online */
    mv      s4, a4                          /* out */
    mv      s5, a5                          /* cap */

    lw      a0, NODE_OFF_RTC_SEC(s0)
    mv      a1, sp
    call    _mqu_epoch_to_ymdhms

    la      a3, .Lmqu_s_off
    beqz    s3, 1f
    la      a3, .Lmqu_s_on
1:  mv      a0, s4; mv a1, s5; li a2, 0; call _mqu_puts; mv a2, a0
    mv      a0, s4; mv a1, s5; mv a3, sp; call _mqu_put_iso; mv a2, a0
    mv      a0, s4; mv a1, s5; la a3, .Lmqu_s_orig; call _mqu_puts; mv a2, a0
    mv      a0, s4; mv a1, s5; mv a3, s0; call _mqu_put_origin; mv a2, a0
    mv      a0, s4; mv a1, s5; la a3, .Lmqu_k_oid; call _mqu_puts; mv a2, a0
    mv      a0, s4; mv a1, s5; addi a3, s0, NODE_OFF_PUB_KEY; li a4, MC_PUB_KEY_SIZE; call _mqu_put_hex; mv a2, a0
    mv      a0, s4; mv a1, s5; la a3, .Lmqu_s_mod; call _mqu_puts; mv a2, a0
    la      a3, .Lmqu_def_mod
    beqz    s1, 2f
    lbu     t0, 0(s1)
    beqz    t0, 2f
    mv      a3, s1
2:  mv      a0, s4; mv a1, s5; call _mqu_puts; mv a2, a0
    mv      a0, s4; mv a1, s5; la a3, .Lmqu_s_fw; call _mqu_puts; mv a2, a0

    /* radio: freq_mhz.6,bw_khz.1,sf,cr */
    lw      t0, (NODE_OFF_RADIO + RCFG_OFF_FREQ_HZ)(s0)
    li      t1, 1000000
    divu    a3, t0, t1
    remu    s6, t0, t1
    mv      a0, s4; mv a1, s5; call _mqu_put_u32; mv a2, a0
    mv      a0, s4; mv a1, s5; li a3, '.'; call _mqu_putc; mv a2, a0
    mv      a0, s4; mv a1, s5; mv a3, s6; li a4, 6; call _mqu_put_u_pad; mv a2, a0
    mv      a0, s4; mv a1, s5; li a3, ','; call _mqu_putc; mv a2, a0

    lw      t0, (NODE_OFF_RADIO + RCFG_OFF_BW_HZ)(s0)
    li      t1, 1000
    divu    a3, t0, t1
    remu    s6, t0, t1
    mv      a0, s4; mv a1, s5; call _mqu_put_u32; mv a2, a0
    mv      a0, s4; mv a1, s5; li a3, '.'; call _mqu_putc; mv a2, a0
    li      t1, 100
    divu    a3, s6, t1
    mv      a0, s4; mv a1, s5; call _mqu_put_u32; mv a2, a0
    mv      a0, s4; mv a1, s5; li a3, ','; call _mqu_putc; mv a2, a0
    lbu     a3, (NODE_OFF_RADIO + RCFG_OFF_SF)(s0)
    mv      a0, s4; mv a1, s5; call _mqu_put_u32; mv a2, a0
    mv      a0, s4; mv a1, s5; li a3, ','; call _mqu_putc; mv a2, a0
    lbu     a3, (NODE_OFF_RADIO + RCFG_OFF_CR)(s0)
    mv      a0, s4; mv a1, s5; call _mqu_put_u32; mv a2, a0
    mv      a0, s4; mv a1, s5; la a3, .Lmqu_s_cli; call _mqu_puts; mv a2, a0

    beqz    s3, .Lmfs_close1
    mv      a0, s4; mv a1, s5; la a3, .Lmqu_s_st1; call _mqu_puts; mv a2, a0
    lhu     a3, NODE_OFF_BATT_MV(s0)
    mv      a0, s4; mv a1, s5; call _mqu_put_u32; mv a2, a0
    mv      a0, s4; mv a1, s5; la a3, .Lmqu_s_st2; call _mqu_puts; mv a2, a0
    lw      t0, NODE_OFF_UPTIME_MS(s0)
    li      t1, 1000
    divu    a3, t0, t1
    mv      a0, s4; mv a1, s5; call _mqu_put_u32; mv a2, a0
    mv      a0, s4; mv a1, s5; la a3, .Lmqu_s_st3; call _mqu_puts; mv a2, a0
    lw      a3, NODE_OFF_ERR_COUNT(s0)
    mv      a0, s4; mv a1, s5; call _mqu_put_u32; mv a2, a0
    mv      a0, s4; mv a1, s5; la a3, .Lmqu_s_st4; call _mqu_puts; mv a2, a0
    mv      a0, s4; mv a1, s5; mv a3, s2; call _mqu_put_i32; mv a2, a0
    mv      a0, s4; mv a1, s5; la a3, .Lmqu_s_st5; call _mqu_puts; mv a2, a0
    lw      a3, NODE_OFF_ERR_COUNT(s0)
    mv      a0, s4; mv a1, s5; call _mqu_put_u32; mv a2, a0
    mv      a0, s4; mv a1, s5; la a3, .Lmqu_s_end2; call _mqu_puts
    j       .Lmfs_done
.Lmfs_close1:
    mv      a0, s4; mv a1, s5; li a3, '}'; call _mqu_putc
.Lmfs_done:
    bgeu    a0, s5, 3f
    add     t0, s4, a0
    sb      zero, 0(t0)
3:  lw      s6, 32(sp)
    lw      s5, 36(sp)
    lw      s4, 40(sp)
    lw      s3, 44(sp)
    lw      s2, 48(sp)
    lw      s1, 52(sp)
    lw      s0, 56(sp)
    lw      ra, 60(sp)
    addi    sp, sp, 64
    ret
    .size mc_mqtt_format_status_json, .-mc_mqtt_format_status_json
