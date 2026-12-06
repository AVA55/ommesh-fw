/* ============================================================================
 * MeshCore Pure Assembly — Xtensa LX7 (ESP32-S3, Windowed ABI)
 * MQTT Observer Uplink Formatters (nw.ommesh.ru / MeshCore-RS parity)
 *   - mc_mqtt_format_topic(iata, pub32, leaf, out, cap) -> u32
 *   - mc_mqtt_format_packet_json(node, raw, raw_len, rx_meta, out, cap) -> u32
 *   - mc_mqtt_format_status_json(node, model, noise_floor, online, out, cap) -> u32
 * Zero muluh/mulsh/quou/remu (dc232b + ESP32-S3 safe).
 * ============================================================================ */
#undef BOARD_HELTEC_V4
#undef BOARD_HELTEC_V3
#undef BOARD_HELTEC_PAPER
#undef BOARD_T3S3
#include "meshcore_consts.inc"

#ifndef OMMESH_BUILD_COMMIT
#define OMMESH_BUILD_COMMIT "dev"
#endif

    .section .rodata.mqtt_uplink, "a", @progbits
    .align 4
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
 * Internal buffer-cursor helpers (a2=out, a3=cap, a4=pos, ...) -> a2=new_pos
 * ============================================================================ */
    .section .text._mqu_helpers, "ax", @progbits
    .align 4
    .type _mqu_putc, @function
_mqu_putc:
    /* a2=out, a3=cap, a4=pos, a5=ch */
    entry   sp, 16
    bgeu    a4, a3, 1f
    add     a8, a2, a4
    s8i     a5, a8, 0
    addi    a4, a4, 1
1:  mov     a2, a4
    retw.n
    .size _mqu_putc, .-_mqu_putc

    .align 4
    .type _mqu_puts, @function
_mqu_puts:
    /* a2=out, a3=cap, a4=pos, a5=cstr */
    entry   sp, 16
1:  l8ui    a8, a5, 0
    beqz    a8, 2f
    bgeu    a4, a3, 2f
    add     a9, a2, a4
    s8i     a8, a9, 0
    addi    a4, a4, 1
    addi    a5, a5, 1
    j       1b
2:  mov     a2, a4
    retw.n
    .size _mqu_puts, .-_mqu_puts

    .align 4
    .literal_position
    .type _mqu_put_hex, @function
_mqu_put_hex:
    /* a2=out, a3=cap, a4=pos, a5=src, a6=len */
    entry   sp, 16
    movi    a7, .Lmqu_hex
1:  beqz    a6, 2f
    l8ui    a8, a5, 0
    srli    a9, a8, 4
    add     a9, a7, a9
    l8ui    a9, a9, 0
    bgeu    a4, a3, 2f
    add     a10, a2, a4
    s8i     a9, a10, 0
    addi    a4, a4, 1
    extui   a9, a8, 0, 4
    add     a9, a7, a9
    l8ui    a9, a9, 0
    bgeu    a4, a3, 2f
    add     a10, a2, a4
    s8i     a9, a10, 0
    addi    a4, a4, 1
    addi    a5, a5, 1
    addi    a6, a6, -1
    j       1b
2:  mov     a2, a4
    retw.n
    .size _mqu_put_hex, .-_mqu_put_hex

    .align 4
    .literal_position
    .type _mqu_put_u32, @function
_mqu_put_u32:
    /* a2=out, a3=cap, a4=pos, a5=val */
    entry   sp, 48
    movi    a6, 0
    bnez    a5, 1f
    movi    a8, '0'
    s8i     a8, sp, 0
    movi    a6, 1
    j       2f
1:  beqz    a5, 2f
    mov     a10, a5
    movi    a11, 10
    call8   xt_udiv32
    mov     a5, a10
    addi    a11, a11, '0'
    add     a8, sp, a6
    s8i     a11, a8, 0
    addi    a6, a6, 1
    j       1b
2:  beqz    a6, 3f
    addi    a6, a6, -1
    bgeu    a4, a3, 3f
    add     a8, sp, a6
    l8ui    a9, a8, 0
    add     a10, a2, a4
    s8i     a9, a10, 0
    addi    a4, a4, 1
    j       2b
3:  mov     a2, a4
    retw.n
    .size _mqu_put_u32, .-_mqu_put_u32

    .align 4
    .type _mqu_put_i32, @function
_mqu_put_i32:
    /* a2=out, a3=cap, a4=pos, a5=val (signed) */
    entry   sp, 32
    bgez    a5, 1f
    bgeu    a4, a3, 2f
    add     a8, a2, a4
    movi    a9, '-'
    s8i     a9, a8, 0
    addi    a4, a4, 1
    neg     a5, a5
1:  mov     a10, a2
    mov     a11, a3
    mov     a12, a4
    mov     a13, a5
    call8   _mqu_put_u32
    mov     a2, a10
    retw.n
2:  mov     a2, a4
    retw.n
    .size _mqu_put_i32, .-_mqu_put_i32

    .align 4
    .type _mqu_put_u_pad, @function
_mqu_put_u_pad:
    /* a2=out, a3=cap, a4=pos, a5=val, a6=width (2, 4, or 6) */
    entry   sp, 48
    movi    a7, 0
1:  bgeu    a7, a6, 2f
    mov     a10, a5
    movi    a11, 10
    call8   xt_udiv32
    mov     a5, a10
    addi    a11, a11, '0'
    add     a8, sp, a7
    s8i     a11, a8, 0
    addi    a7, a7, 1
    j       1b
2:  beqz    a7, 3f
    addi    a7, a7, -1
    bgeu    a4, a3, 3f
    add     a8, sp, a7
    l8ui    a9, a8, 0
    add     a10, a2, a4
    s8i     a9, a10, 0
    addi    a4, a4, 1
    j       2b
3:  mov     a2, a4
    retw.n
    .size _mqu_put_u_pad, .-_mqu_put_u_pad

    .align 4
    .type _mqu_put_origin, @function
_mqu_put_origin:
    /* a2=out, a3=cap, a4=pos, a5=node */
    entry   sp, 32
    addi    a6, a5, NODE_OFF_NAME
    l8ui    a8, a6, 0
    bnez    a8, .Lmo_name
    mov     a10, a2
    mov     a11, a3
    mov     a12, a4
    addi    a13, a5, NODE_OFF_PUB_KEY
    movi    a14, MC_PUB_KEY_SIZE
    call8   _mqu_put_hex
    mov     a2, a10
    retw.n
.Lmo_name:
    movi    a7, 0
.Lmo_lp:
    bgeui   a7, 32, .Lmo_done
    add     a8, a6, a7
    l8ui    a8, a8, 0
    beqz    a8, .Lmo_done
    movi    a9, '"'
    beq     a8, a9, .Lmo_esc
    movi    a9, '\\'
    beq     a8, a9, .Lmo_esc
    movi    a9, '\n'
    beq     a8, a9, .Lmo_n
    movi    a9, '\r'
    beq     a8, a9, .Lmo_r
    movi    a9, '\t'
    beq     a8, a9, .Lmo_t
    movi    a9, 0x20
    bgeu    a8, a9, .Lmo_raw
    movi    a8, '_'
.Lmo_raw:
    bgeu    a4, a3, .Lmo_done
    add     a9, a2, a4
    s8i     a8, a9, 0
    addi    a4, a4, 1
    j       .Lmo_nx
.Lmo_n:
    movi    a8, 'n'
    j       .Lmo_esc
.Lmo_r:
    movi    a8, 'r'
    j       .Lmo_esc
.Lmo_t:
    movi    a8, 't'
.Lmo_esc:
    addi    a9, a4, 2
    bltu    a3, a9, .Lmo_done
    add     a9, a2, a4
    movi    a10, '\\'
    s8i     a10, a9, 0
    s8i     a8, a9, 1
    addi    a4, a4, 2
.Lmo_nx:
    addi    a7, a7, 1
    j       .Lmo_lp
.Lmo_done:
    mov     a2, a4
    retw.n
    .size _mqu_put_origin, .-_mqu_put_origin

/* ============================================================================
 * Hinnant epoch -> (Y, M, D, h, m, s) into a3[0..5] (6 u32 words)
 * ============================================================================ */
    .align 4
    .literal_position
    .type _mqu_epoch_to_ymdhms, @function
_mqu_epoch_to_ymdhms:
    /* a2=epoch, a3=out6 */
    entry   sp, 48
    /* days = epoch / 86400; rem = epoch % 86400 */
    mov     a10, a2
    movi    a11, 86400
    call8   xt_udiv32
    mov     a4, a10                         /* a4 = days */
    /* hour = rem / 3600; rem2 = rem % 3600 */
    mov     a10, a11
    movi    a11, 3600
    call8   xt_udiv32
    s32i    a10, a3, 12                     /* [3] = hour */
    /* min = rem2 / 60; sec = rem2 % 60 */
    mov     a10, a11
    movi    a11, 60
    call8   xt_udiv32
    s32i    a10, a3, 16                     /* [4] = min */
    s32i    a11, a3, 20                     /* [5] = sec */

    /* z = days + 719468; era = z / 146097; doe = z % 146097 */
    movi    a8, 719468
    add     a10, a4, a8
    movi    a11, 146097
    call8   xt_udiv32
    mov     a5, a10                         /* a5 = era */
    mov     a6, a11                         /* a6 = doe */

    /* yoe = (doe - doe/1460 + doe/36524 - doe/146096) / 365 */
    mov     a10, a6
    movi    a11, 1460
    call8   xt_udiv32
    sub     a7, a6, a10                     /* a7 = doe - doe/1460 */

    mov     a10, a6
    movi    a11, 36524
    call8   xt_udiv32
    add     a7, a7, a10

    mov     a10, a6
    movi    a11, 146096
    call8   xt_udiv32
    sub     a10, a7, a10
    movi    a11, 365
    call8   xt_udiv32
    mov     a4, a10                         /* a4 = yoe */

    /* y = yoe + era * 400 */
    movi    a8, 400
    mull    a8, a5, a8
    add     a5, a4, a8                      /* a5 = y */

    /* doy = doe - (365*yoe + yoe/4 - yoe/100) */
    movi    a8, 365
    mull    a7, a4, a8
    srli    a8, a4, 2
    add     a7, a7, a8
    mov     a10, a4
    movi    a11, 100
    call8   xt_udiv32
    sub     a7, a7, a10
    sub     a6, a6, a7                      /* a6 = doy */

    /* mp = (5*doy + 2) / 153 */
    slli    a8, a6, 2
    add     a8, a8, a6
    addi    a10, a8, 2
    movi    a11, 153
    call8   xt_udiv32
    mov     a4, a10                         /* a4 = mp */

    /* d = doy - (153*mp + 2) / 5 + 1 */
    movi    a8, 153
    mull    a10, a4, a8
    addi    a10, a10, 2
    movi    a11, 5
    call8   xt_udiv32
    sub     a8, a6, a10
    addi    a8, a8, 1
    s32i    a8, a3, 8                       /* [2] = day */

    /* m = mp + (mp < 10 ? 3 : -9); if (m <= 2) y++ */
    movi    a8, 10
    bltu    a4, a8, 1f
    addi    a9, a4, -9
    addi    a5, a5, 1
    j       2f
1:  addi    a9, a4, 3
2:  s32i    a5, a3, 0                       /* [0] = year */
    s32i    a9, a3, 4                       /* [1] = month */
    retw.n
    .size _mqu_epoch_to_ymdhms, .-_mqu_epoch_to_ymdhms

/* Write ISO timestamp "YYYY-MM-DDTHH:MM:SS.000000" from ymdhms[6] */
    .align 4
    .literal_position
    .type _mqu_put_iso, @function
_mqu_put_iso:
    /* a2=out, a3=cap, a4=pos, a5=ymdhms */
    entry   sp, 32
    mov     a10, a2; mov a11, a3; mov a12, a4; l32i a13, a5, 0; movi a14, 4; call8 _mqu_put_u_pad; mov a4, a10
    mov     a10, a2; mov a11, a3; mov a12, a4; movi a13, '-'; call8 _mqu_putc; mov a4, a10
    mov     a10, a2; mov a11, a3; mov a12, a4; l32i a13, a5, 4; movi a14, 2; call8 _mqu_put_u_pad; mov a4, a10
    mov     a10, a2; mov a11, a3; mov a12, a4; movi a13, '-'; call8 _mqu_putc; mov a4, a10
    mov     a10, a2; mov a11, a3; mov a12, a4; l32i a13, a5, 8; movi a14, 2; call8 _mqu_put_u_pad; mov a4, a10
    mov     a10, a2; mov a11, a3; mov a12, a4; movi a13, 'T'; call8 _mqu_putc; mov a4, a10
    mov     a10, a2; mov a11, a3; mov a12, a4; l32i a13, a5, 12; movi a14, 2; call8 _mqu_put_u_pad; mov a4, a10
    mov     a10, a2; mov a11, a3; mov a12, a4; movi a13, ':'; call8 _mqu_putc; mov a4, a10
    mov     a10, a2; mov a11, a3; mov a12, a4; l32i a13, a5, 16; movi a14, 2; call8 _mqu_put_u_pad; mov a4, a10
    mov     a10, a2; mov a11, a3; mov a12, a4; movi a13, ':'; call8 _mqu_putc; mov a4, a10
    mov     a10, a2; mov a11, a3; mov a12, a4; l32i a13, a5, 20; movi a14, 2; call8 _mqu_put_u_pad; mov a4, a10
    mov     a10, a2; mov a11, a3; mov a12, a4; movi a13, .Lmqu_k_us; call8 _mqu_puts
    mov     a2, a10
    retw.n
    .size _mqu_put_iso, .-_mqu_put_iso

/* ============================================================================
 * u32 mc_mqtt_format_topic(const u8 *iata, const u8 *pub32, const u8 *leaf,
 *                          u8 *out, u32 cap)
 * ============================================================================ */
    .section .text.mc_mqtt_format_topic, "ax", @progbits
    .align 4
    .literal_position
    .globl mc_mqtt_format_topic
    .type mc_mqtt_format_topic, @function
mc_mqtt_format_topic:
    /* a2=iata, a3=pub32, a4=leaf, a5=out, a6=cap */
    entry   sp, 32
    mov     a10, a5
    mov     a11, a6
    movi    a12, 0
    movi    a13, .Lmqu_pfx
    call8   _mqu_puts
    mov     a7, a10                         /* pos */

    /* Sanitize IATA (up to 7 chars; fallback "OMS" if NULL/empty) */
    beqz    a2, .Lmft_def
    l8ui    a8, a2, 0
    beqz    a8, .Lmft_def
    movi    a9, 0
.Lmft_lp:
    bgeui   a9, 7, .Lmft_sl1
    add     a10, a2, a9
    l8ui    a8, a10, 0
    beqz    a8, .Lmft_sl1
    /* Lowercase a..z -> A..Z */
    movi    a11, 'a'
    bltu    a8, a11, .Lmft_chk
    movi    a11, 'z'
    bltu    a11, a8, .Lmft_chk
    addi    a8, a8, -32
.Lmft_chk:
    /* Allow A..Z, 0..9, '_', '-' */
    movi    a11, 'A'
    bltu    a8, a11, 1f
    movi    a11, 'Z'
    bgeu    a11, a8, .Lmft_emit
1:  movi    a11, '0'
    bltu    a8, a11, 2f
    movi    a11, '9'
    bgeu    a11, a8, .Lmft_emit
2:  movi    a11, '_'
    beq     a8, a11, .Lmft_emit
    movi    a11, '-'
    beq     a8, a11, .Lmft_emit
    movi    a8, '_'
.Lmft_emit:
    bgeu    a7, a6, .Lmft_sl1
    add     a10, a5, a7
    s8i     a8, a10, 0
    addi    a7, a7, 1
    addi    a9, a9, 1
    j       .Lmft_lp
.Lmft_def:
    mov     a10, a5; mov a11, a6; mov a12, a7; movi a13, .Lmqu_def_iata; call8 _mqu_puts
    mov     a7, a10
.Lmft_sl1:
    mov     a10, a5; mov a11, a6; mov a12, a7; movi a13, '/'; call8 _mqu_putc
    mov     a7, a10
    mov     a10, a5; mov a11, a6; mov a12, a7; mov a13, a3; movi a14, MC_PUB_KEY_SIZE; call8 _mqu_put_hex
    mov     a7, a10
    mov     a10, a5; mov a11, a6; mov a12, a7; movi a13, '/'; call8 _mqu_putc
    mov     a7, a10
    mov     a10, a5; mov a11, a6; mov a12, a7; mov a13, a4; call8 _mqu_puts
    mov     a7, a10
    bgeu    a7, a6, 3f
    add     a8, a5, a7
    movi    a9, 0
    s8i     a9, a8, 0
3:  mov     a2, a7
    retw.n
    .size mc_mqtt_format_topic, .-mc_mqtt_format_topic

/* ============================================================================
 * u32 mc_mqtt_format_packet_json(const NodeState *node, const u8 *raw,
 *                                u32 raw_len, u32 rx_meta, u8 *out, u32 cap)
 *   rx_meta = (is_tx << 16) | ((u8)rssi_abs << 8) | (u8)snr_x4
 * ============================================================================ */
    .section .text.mc_mqtt_format_packet_json, "ax", @progbits
    .align 4
    .literal_position
    .globl mc_mqtt_format_packet_json
    .type mc_mqtt_format_packet_json, @function
mc_mqtt_format_packet_json:
    /* a2=node, a3=raw, a4=raw_len, a5=rx_meta, a6=out, a7=cap; sp+0..23=ymdhms[6], sp+24=pos */
    entry   sp, 64
    l32i    a10, a2, NODE_OFF_RTC_SEC
    mov     a11, sp
    call8   _mqu_epoch_to_ymdhms

    mov     a10, a6; mov a11, a7; movi a12, 0; movi a13, .Lmqu_k_orig; call8 _mqu_puts
    mov     a12, a10; mov a10, a6; mov a11, a7; mov a13, a2; call8 _mqu_put_origin
    mov     a12, a10; mov a10, a6; mov a11, a7; movi a13, .Lmqu_k_oid; call8 _mqu_puts
    mov     a12, a10; mov a10, a6; mov a11, a7; addi a13, a2, NODE_OFF_PUB_KEY; movi a14, MC_PUB_KEY_SIZE; call8 _mqu_put_hex
    mov     a12, a10; mov a10, a6; mov a11, a7; movi a13, .Lmqu_k_ts; call8 _mqu_puts
    mov     a12, a10; mov a10, a6; mov a11, a7; mov a13, sp; call8 _mqu_put_iso
    mov     a12, a10; mov a10, a6; mov a11, a7; movi a13, .Lmqu_k_ptype; call8 _mqu_puts
    mov     a12, a10
    /* direction: "tx" if (rx_meta >> 16) & 1 else "rx" */
    extui   a8, a5, 16, 1
    movi    a13, .Lmqu_k_rx
    beqz    a8, 1f
    movi    a13, .Lmqu_k_tx
1:  mov     a10, a6; mov a11, a7; call8 _mqu_puts
    /* time "HH:MM:SS" */
    mov     a12, a10; mov a10, a6; mov a11, a7; movi a13, .Lmqu_k_time; call8 _mqu_puts
    mov     a12, a10; mov a10, a6; mov a11, a7; l32i a13, sp, 12; movi a14, 2; call8 _mqu_put_u_pad
    mov     a12, a10; mov a10, a6; mov a11, a7; movi a13, ':'; call8 _mqu_putc
    mov     a12, a10; mov a10, a6; mov a11, a7; l32i a13, sp, 16; movi a14, 2; call8 _mqu_put_u_pad
    mov     a12, a10; mov a10, a6; mov a11, a7; movi a13, ':'; call8 _mqu_putc
    mov     a12, a10; mov a10, a6; mov a11, a7; l32i a13, sp, 20; movi a14, 2; call8 _mqu_put_u_pad
    /* date "DD/MM/YYYY" */
    mov     a12, a10; mov a10, a6; mov a11, a7; movi a13, .Lmqu_k_date; call8 _mqu_puts
    mov     a12, a10; mov a10, a6; mov a11, a7; l32i a13, sp, 8; movi a14, 2; call8 _mqu_put_u_pad
    mov     a12, a10; mov a10, a6; mov a11, a7; movi a13, '/'; call8 _mqu_putc
    mov     a12, a10; mov a10, a6; mov a11, a7; l32i a13, sp, 4; movi a14, 2; call8 _mqu_put_u_pad
    mov     a12, a10; mov a10, a6; mov a11, a7; movi a13, '/'; call8 _mqu_putc
    mov     a12, a10; mov a10, a6; mov a11, a7; l32i a13, sp, 0; movi a14, 4; call8 _mqu_put_u_pad
    /* len, packet_type, route */
    mov     a12, a10; mov a10, a6; mov a11, a7; movi a13, .Lmqu_k_len; call8 _mqu_puts
    mov     a12, a10; mov a10, a6; mov a11, a7; mov a13, a4; call8 _mqu_put_u32
    mov     a12, a10; mov a10, a6; mov a11, a7; movi a13, .Lmqu_k_pt; call8 _mqu_puts
    mov     a12, a10
    movi    a13, 0
    beqz    a4, 2f
    l8ui    a13, a3, 0
    extui   a13, a13, MC_PH_TYPE_SHIFT, 4
2:  mov     a10, a6; mov a11, a7; call8 _mqu_put_u32
    mov     a12, a10; mov a10, a6; mov a11, a7; movi a13, .Lmqu_k_rt; call8 _mqu_puts
    mov     a12, a10
    movi    a13, 'F'
    beqz    a4, 3f
    l8ui    a8, a3, 0
    extui   a8, a8, 0, 2
    bltui   a8, 2, 3f
    movi    a13, 'D'
3:  mov     a10, a6; mov a11, a7; call8 _mqu_putc
    /* raw hex */
    mov     a12, a10; mov a10, a6; mov a11, a7; movi a13, .Lmqu_k_raw; call8 _mqu_puts
    mov     a12, a10; mov a10, a6; mov a11, a7; mov a13, a3; mov a14, a4; call8 _mqu_put_hex
    /* SNR from signed i8 snr_x4 */
    mov     a12, a10; mov a10, a6; mov a11, a7; movi a13, .Lmqu_k_snr; call8 _mqu_puts
    s32i    a10, sp, 24
    slli    a8, a5, 24
    srai    a8, a8, 24                      /* signed snr_x4 */
    bgez    a8, 4f
    neg     a8, a8
    s32i    a8, sp, 28
    mov     a10, a6; mov a11, a7; l32i a12, sp, 24; movi a13, '-'; call8 _mqu_putc
    s32i    a10, sp, 24
    l32i    a8, sp, 28
4:  s32i    a8, sp, 28
    mov     a10, a6; mov a11, a7; l32i a12, sp, 24; srli a13, a8, 2; call8 _mqu_put_u32
    mov     a12, a10; mov a10, a6; mov a11, a7; movi a13, '.'; call8 _mqu_putc
    l32i    a8, sp, 28
    extui   a8, a8, 0, 2
    movi    a9, .Lmqu_snr_q
    add     a9, a9, a8
    l8ui    a13, a9, 0
    mov     a12, a10; mov a10, a6; mov a11, a7; call8 _mqu_putc
    /* RSSI from u8 rssi_abs -> -rssi_abs (or "0") */
    mov     a12, a10; mov a10, a6; mov a11, a7; movi a13, .Lmqu_k_rssi; call8 _mqu_puts
    extui   a8, a5, 8, 8                    /* rssi_abs */
    neg     a13, a8                         /* -rssi_abs (0 -> 0) */
    mov     a12, a10; mov a10, a6; mov a11, a7; call8 _mqu_put_i32
    mov     a12, a10; mov a10, a6; mov a11, a7; movi a13, .Lmqu_k_endq; call8 _mqu_puts
    bgeu    a10, a7, 5f
    add     a8, a6, a10
    movi    a9, 0
    s8i     a9, a8, 0
5:  mov     a2, a10
    retw.n
    .size mc_mqtt_format_packet_json, .-mc_mqtt_format_packet_json

/* ============================================================================
 * u32 mc_mqtt_format_status_json(const NodeState *node, const u8 *model_cstr,
 *                                i32 noise_floor, u32 online, u8 *out, u32 cap)
 * ============================================================================ */
    .section .text.mc_mqtt_format_status_json, "ax", @progbits
    .align 4
    .literal_position
    .globl mc_mqtt_format_status_json
    .type mc_mqtt_format_status_json, @function
mc_mqtt_format_status_json:
    /* a2=node, a3=model, a4=noise_floor, a5=online, a6=out, a7=cap; sp+0..23=ymdhms[6], sp+24=pos */
    entry   sp, 64
    l32i    a10, a2, NODE_OFF_RTC_SEC
    mov     a11, sp
    call8   _mqu_epoch_to_ymdhms

    movi    a13, .Lmqu_s_off
    beqz    a5, 1f
    movi    a13, .Lmqu_s_on
1:  mov     a10, a6; mov a11, a7; movi a12, 0; call8 _mqu_puts
    mov     a12, a10; mov a10, a6; mov a11, a7; mov a13, sp; call8 _mqu_put_iso
    mov     a12, a10; mov a10, a6; mov a11, a7; movi a13, .Lmqu_s_orig; call8 _mqu_puts
    mov     a12, a10; mov a10, a6; mov a11, a7; mov a13, a2; call8 _mqu_put_origin
    mov     a12, a10; mov a10, a6; mov a11, a7; movi a13, .Lmqu_k_oid; call8 _mqu_puts
    mov     a12, a10; mov a10, a6; mov a11, a7; addi a13, a2, NODE_OFF_PUB_KEY; movi a14, MC_PUB_KEY_SIZE; call8 _mqu_put_hex
    mov     a12, a10; mov a10, a6; mov a11, a7; movi a13, .Lmqu_s_mod; call8 _mqu_puts
    mov     a12, a10
    movi    a13, .Lmqu_def_mod
    beqz    a3, 2f
    l8ui    a8, a3, 0
    beqz    a8, 2f
    mov     a13, a3
2:  mov     a10, a6; mov a11, a7; call8 _mqu_puts
    mov     a12, a10; mov a10, a6; mov a11, a7; movi a13, .Lmqu_s_fw; call8 _mqu_puts
    s32i    a10, sp, 24

    /* radio: "freq_mhz.6,bw_khz.1,sf,cr" */
    l32i    a10, a2, NODE_OFF_RADIO + RCFG_OFF_FREQ_HZ
    movi    a11, 1000000
    call8   xt_udiv32
    s32i    a11, sp, 28                     /* freq_hz % 1e6 */
    mov     a13, a10
    mov     a10, a6; mov a11, a7; l32i a12, sp, 24; call8 _mqu_put_u32
    mov     a12, a10; mov a10, a6; mov a11, a7; movi a13, '.'; call8 _mqu_putc
    mov     a12, a10; mov a10, a6; mov a11, a7; l32i a13, sp, 28; movi a14, 6; call8 _mqu_put_u_pad
    mov     a12, a10; mov a10, a6; mov a11, a7; movi a13, ','; call8 _mqu_putc
    s32i    a10, sp, 24

    l32i    a10, a2, NODE_OFF_RADIO + RCFG_OFF_BW_HZ
    movi    a11, 1000
    call8   xt_udiv32
    s32i    a11, sp, 28                     /* bw_hz % 1000 */
    mov     a13, a10
    mov     a10, a6; mov a11, a7; l32i a12, sp, 24; call8 _mqu_put_u32
    mov     a12, a10; mov a10, a6; mov a11, a7; movi a13, '.'; call8 _mqu_putc
    s32i    a10, sp, 24
    l32i    a10, sp, 28
    movi    a11, 100
    call8   xt_udiv32
    mov     a13, a10
    mov     a10, a6; mov a11, a7; l32i a12, sp, 24; call8 _mqu_put_u32
    mov     a12, a10; mov a10, a6; mov a11, a7; movi a13, ','; call8 _mqu_putc
    mov     a12, a10; mov a10, a6; mov a11, a7; l8ui a13, a2, NODE_OFF_RADIO + RCFG_OFF_SF; call8 _mqu_put_u32
    mov     a12, a10; mov a10, a6; mov a11, a7; movi a13, ','; call8 _mqu_putc
    mov     a12, a10; mov a10, a6; mov a11, a7; l8ui a13, a2, NODE_OFF_RADIO + RCFG_OFF_CR; call8 _mqu_put_u32
    mov     a12, a10; mov a10, a6; mov a11, a7; movi a13, .Lmqu_s_cli; call8 _mqu_puts

    beqz    a5, .Lmfs_close1
    /* Online stats block */
    mov     a12, a10; mov a10, a6; mov a11, a7; movi a13, .Lmqu_s_st1; call8 _mqu_puts
    mov     a12, a10; mov a10, a6; mov a11, a7; l16ui a13, a2, NODE_OFF_BATT_MV; call8 _mqu_put_u32
    mov     a12, a10; mov a10, a6; mov a11, a7; movi a13, .Lmqu_s_st2; call8 _mqu_puts
    s32i    a10, sp, 24
    l32i    a10, a2, NODE_OFF_UPTIME_MS
    movi    a11, 1000
    call8   xt_udiv32
    mov     a13, a10
    mov     a10, a6; mov a11, a7; l32i a12, sp, 24; call8 _mqu_put_u32
    mov     a12, a10; mov a10, a6; mov a11, a7; movi a13, .Lmqu_s_st3; call8 _mqu_puts
    mov     a12, a10; mov a10, a6; mov a11, a7; l32i a13, a2, NODE_OFF_ERR_COUNT; call8 _mqu_put_u32
    mov     a12, a10; mov a10, a6; mov a11, a7; movi a13, .Lmqu_s_st4; call8 _mqu_puts
    mov     a12, a10; mov a10, a6; mov a11, a7; mov a13, a4; call8 _mqu_put_i32
    mov     a12, a10; mov a10, a6; mov a11, a7; movi a13, .Lmqu_s_st5; call8 _mqu_puts
    mov     a12, a10; mov a10, a6; mov a11, a7; l32i a13, a2, NODE_OFF_ERR_COUNT; call8 _mqu_put_u32
    mov     a12, a10; mov a10, a6; mov a11, a7; movi a13, .Lmqu_s_end2; call8 _mqu_puts
    j       .Lmfs_done

.Lmfs_close1:
    mov     a12, a10; mov a10, a6; mov a11, a7; movi a13, '}'; call8 _mqu_putc
.Lmfs_done:
    bgeu    a10, a7, 3f
    add     a8, a6, a10
    movi    a9, 0
    s8i     a9, a8, 0
3:  mov     a2, a10
    retw.n
    .size mc_mqtt_format_status_json, .-mc_mqtt_format_status_json
