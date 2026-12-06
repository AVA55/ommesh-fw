/* ============================================================================
 * MeshCore Pure Assembly — ARMv7E-M Thumb-2 (AAPCS)
 * MQTT Observer Uplink Formatters (nw.ommesh.ru / MeshCore-RS parity)
 *   - mc_mqtt_format_topic(iata, pub32, leaf, out, cap) -> u32
 *   - mc_mqtt_format_packet_json(node, raw, raw_len, rx_meta, out, cap) -> u32
 *   - mc_mqtt_format_status_json(node, model, noise_floor, online, out, cap) -> u32
 * ============================================================================ */
    .syntax unified
    .thumb
    .cpu cortex-m4

#include "meshcore_consts.inc"

#ifndef OMMESH_BUILD_COMMIT
#define OMMESH_BUILD_COMMIT "dev"
#endif

    .section .rodata.mqtt_uplink, "a", %progbits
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
 * Internal buffer-cursor helpers (r0=out, r1=cap, r2=pos, r3=arg) -> r0=pos
 * ============================================================================ */
    .section .text._mqu_helpers, "ax", %progbits
    .balign 4
    .thumb_func
    .type _mqu_putc, %function
_mqu_putc:
    cmp     r2, r1
    bhs     1f
    strb    r3, [r0, r2]
    adds    r2, r2, #1
1:  mov     r0, r2
    bx      lr
    .size _mqu_putc, .-_mqu_putc

    .thumb_func
    .type _mqu_puts, %function
_mqu_puts:
    push    {r4, lr}
1:  ldrb    r4, [r3], #1
    cbz     r4, 2f
    cmp     r2, r1
    bhs     2f
    strb    r4, [r0, r2]
    adds    r2, r2, #1
    b       1b
2:  mov     r0, r2
    pop     {r4, pc}
    .size _mqu_puts, .-_mqu_puts

    .thumb_func
    .type _mqu_put_hex, %function
_mqu_put_hex:
    /* r0=out, r1=cap, r2=pos, r3=src, [sp,#0]=len */
    push    {r4-r7, lr}
    ldr     r4, [sp, #20]                   /* len */
    ldr     r5, =.Lmqu_hex
1:  cbz     r4, 2f
    ldrb    r6, [r3], #1
    lsrs    r7, r6, #4
    ldrb    r7, [r5, r7]
    cmp     r2, r1
    bhs     2f
    strb    r7, [r0, r2]
    adds    r2, r2, #1
    and     r7, r6, #0x0F
    ldrb    r7, [r5, r7]
    cmp     r2, r1
    bhs     2f
    strb    r7, [r0, r2]
    adds    r2, r2, #1
    subs    r4, r4, #1
    b       1b
2:  mov     r0, r2
    pop     {r4-r7, pc}
    .size _mqu_put_hex, .-_mqu_put_hex

    .thumb_func
    .type _mqu_put_u32, %function
_mqu_put_u32:
    /* r0=out, r1=cap, r2=pos, r3=val */
    push    {r4-r7, lr}
    sub     sp, sp, #16
    movs    r4, #0
    movs    r5, #10
    cmp     r3, #0
    bne     1f
    movs    r6, #'0'
    strb    r6, [sp, #0]
    movs    r4, #1
    b       2f
1:  cbz     r3, 2f
    udiv    r6, r3, r5
    mls     r7, r6, r5, r3
    adds    r7, r7, #'0'
    strb    r7, [sp, r4]
    adds    r4, r4, #1
    mov     r3, r6
    b       1b
2:  cbz     r4, 3f
    subs    r4, r4, #1
    cmp     r2, r1
    bhs     3f
    ldrb    r6, [sp, r4]
    strb    r6, [r0, r2]
    adds    r2, r2, #1
    b       2b
3:  mov     r0, r2
    add     sp, sp, #16
    pop     {r4-r7, pc}
    .size _mqu_put_u32, .-_mqu_put_u32

    .thumb_func
    .type _mqu_put_i32, %function
_mqu_put_i32:
    cmp     r3, #0
    bge     _mqu_put_u32
    cmp     r2, r1
    bhs     1f
    movs    r12, #'-'
    strb    r12, [r0, r2]
    adds    r2, r2, #1
    rsbs    r3, r3, #0
    b       _mqu_put_u32
1:  mov     r0, r2
    bx      lr
    .size _mqu_put_i32, .-_mqu_put_i32

    .thumb_func
    .type _mqu_put_u_pad, %function
_mqu_put_u_pad:
    /* r0=out, r1=cap, r2=pos, r3=val, [sp,#0]=width */
    push    {r4-r7, lr}
    ldr     r12, [sp, #20]                  /* width */
    sub     sp, sp, #16
    movs    r4, #0
    movs    r5, #10
1:  cmp     r4, r12
    bhs     2f
    udiv    r6, r3, r5
    mls     r7, r6, r5, r3
    adds    r7, r7, #'0'
    strb    r7, [sp, r4]
    adds    r4, r4, #1
    mov     r3, r6
    b       1b
2:  cbz     r4, 3f
    subs    r4, r4, #1
    cmp     r2, r1
    bhs     3f
    ldrb    r6, [sp, r4]
    strb    r6, [r0, r2]
    adds    r2, r2, #1
    b       2b
3:  mov     r0, r2
    add     sp, sp, #16
    pop     {r4-r7, pc}
    .size _mqu_put_u_pad, .-_mqu_put_u_pad

    .thumb_func
    .type _mqu_put_origin, %function
_mqu_put_origin:
    /* r0=out, r1=cap, r2=pos, r3=node */
    push    {r4-r6, lr}
    add     r4, r3, #NODE_OFF_NAME
    ldrb    r5, [r4]
    cbnz    r5, .Lmo_name
    sub     sp, sp, #8
    movs    r5, #MC_PUB_KEY_SIZE
    str     r5, [sp, #0]
    add     r3, r3, #NODE_OFF_PUB_KEY
    bl      _mqu_put_hex
    add     sp, sp, #8
    pop     {r4-r6, pc}
.Lmo_name:
    movs    r6, #0
.Lmo_lp:
    cmp     r6, #32
    bhs     .Lmo_done
    ldrb    r5, [r4, r6]
    cbz     r5, .Lmo_done
    cmp     r5, #'"'
    beq     .Lmo_esc
    cmp     r5, #'\\'
    beq     .Lmo_esc
    cmp     r5, #'\n'
    beq     .Lmo_n
    cmp     r5, #'\r'
    beq     .Lmo_r
    cmp     r5, #'\t'
    beq     .Lmo_t
    cmp     r5, #0x20
    bhs     .Lmo_raw
    movs    r5, #'_'
.Lmo_raw:
    cmp     r2, r1
    bhs     .Lmo_done
    strb    r5, [r0, r2]
    adds    r2, r2, #1
    b       .Lmo_nx
.Lmo_n:
    movs    r5, #'n'
    b       .Lmo_esc
.Lmo_r:
    movs    r5, #'r'
    b       .Lmo_esc
.Lmo_t:
    movs    r5, #'t'
.Lmo_esc:
    adds    r12, r2, #2
    cmp     r1, r12
    blo     .Lmo_done
    movs    r12, #'\\'
    strb    r12, [r0, r2]
    adds    r2, r2, #1
    strb    r5, [r0, r2]
    adds    r2, r2, #1
.Lmo_nx:
    adds    r6, r6, #1
    b       .Lmo_lp
.Lmo_done:
    mov     r0, r2
    pop     {r4-r6, pc}
    .size _mqu_put_origin, .-_mqu_put_origin

/* Hinnant epoch -> (Y, M, D, h, m, s) into r1[0..5] */
    .thumb_func
    .type _mqu_epoch_to_ymdhms, %function
_mqu_epoch_to_ymdhms:
    push    {r4-r9, lr}
    ldr     r2, =86400
    udiv    r3, r0, r2                      /* days */
    mls     r4, r3, r2, r0                  /* rem */
    ldr     r2, =3600
    udiv    r5, r4, r2                      /* hour */
    mls     r4, r5, r2, r4
    str     r5, [r1, #12]
    movs    r2, #60
    udiv    r5, r4, r2                      /* min */
    mls     r4, r5, r2, r4                  /* sec */
    str     r5, [r1, #16]
    str     r4, [r1, #20]

    ldr     r2, =719468
    add     r2, r3, r2                      /* z */
    ldr     r4, =146097
    udiv    r5, r2, r4                      /* era */
    mls     r6, r5, r4, r2                  /* doe */
    ldr     r2, =1460
    udiv    r7, r6, r2
    ldr     r2, =36524
    udiv    r8, r6, r2
    ldr     r2, =146096
    udiv    r9, r6, r2
    sub     r2, r6, r7
    add     r2, r2, r8
    sub     r2, r2, r9
    ldr     r4, =365
    udiv    r7, r2, r4                      /* yoe */
    ldr     r2, =400
    mla     r5, r5, r2, r7                  /* y */

    mul     r8, r7, r4                      /* 365*yoe */
    add     r8, r8, r7, lsr #2
    movs    r2, #100
    udiv    r9, r7, r2
    sub     r8, r8, r9
    sub     r6, r6, r8                      /* doy */

    add     r2, r6, r6, lsl #2              /* 5*doy */
    adds    r2, r2, #2
    movs    r4, #153
    udiv    r7, r2, r4                      /* mp */
    mla     r2, r7, r4, r4
    sub     r2, r2, r4                      /* 153*mp */
    adds    r2, r2, #2
    movs    r4, #5
    udiv    r2, r2, r4
    sub     r2, r6, r2
    adds    r2, r2, #1                      /* day */
    str     r2, [r1, #8]

    cmp     r7, #10
    blo     1f
    subs    r7, r7, #9
    adds    r5, r5, #1
    b       2f
1:  adds    r7, r7, #3
2:  str     r5, [r1, #0]                    /* year */
    str     r7, [r1, #4]                    /* month */
    pop     {r4-r9, pc}
    .size _mqu_epoch_to_ymdhms, .-_mqu_epoch_to_ymdhms

    .thumb_func
    .type _mqu_put_iso, %function
_mqu_put_iso:
    /* r0=out, r1=cap, r2=pos, r3=ymdhms */
    push    {r4-r6, lr}
    sub     sp, sp, #8
    mov     r4, r0
    mov     r5, r1
    mov     r6, r3
    movs    r3, #4; str r3, [sp, #0]; mov r0, r4; mov r1, r5; ldr r3, [r6, #0];  bl _mqu_put_u_pad; mov r2, r0
    mov     r0, r4; mov r1, r5; movs r3, #'-'; bl _mqu_putc; mov r2, r0
    movs    r3, #2; str r3, [sp, #0]; mov r0, r4; mov r1, r5; ldr r3, [r6, #4];  bl _mqu_put_u_pad; mov r2, r0
    mov     r0, r4; mov r1, r5; movs r3, #'-'; bl _mqu_putc; mov r2, r0
    movs    r3, #2; str r3, [sp, #0]; mov r0, r4; mov r1, r5; ldr r3, [r6, #8];  bl _mqu_put_u_pad; mov r2, r0
    mov     r0, r4; mov r1, r5; movs r3, #'T'; bl _mqu_putc; mov r2, r0
    movs    r3, #2; str r3, [sp, #0]; mov r0, r4; mov r1, r5; ldr r3, [r6, #12]; bl _mqu_put_u_pad; mov r2, r0
    mov     r0, r4; mov r1, r5; movs r3, #':'; bl _mqu_putc; mov r2, r0
    movs    r3, #2; str r3, [sp, #0]; mov r0, r4; mov r1, r5; ldr r3, [r6, #16]; bl _mqu_put_u_pad; mov r2, r0
    mov     r0, r4; mov r1, r5; movs r3, #':'; bl _mqu_putc; mov r2, r0
    movs    r3, #2; str r3, [sp, #0]; mov r0, r4; mov r1, r5; ldr r3, [r6, #20]; bl _mqu_put_u_pad; mov r2, r0
    mov     r0, r4; mov r1, r5; ldr r3, =.Lmqu_k_us; bl _mqu_puts
    add     sp, sp, #8
    pop     {r4-r6, pc}
    .size _mqu_put_iso, .-_mqu_put_iso

/* ============================================================================
 * u32 mc_mqtt_format_topic(const u8 *iata, const u8 *pub32, const u8 *leaf,
 *                          u8 *out, u32 cap)
 * ============================================================================ */
    .section .text.mc_mqtt_format_topic, "ax", %progbits
    .balign 4
    .globl mc_mqtt_format_topic
    .thumb_func
    .type mc_mqtt_format_topic, %function
mc_mqtt_format_topic:
    /* r0=iata, r1=pub32, r2=leaf, r3=out, [sp,#0]=cap */
    push    {r4-r8, lr}
    ldr     r8, [sp, #24]                   /* cap */
    sub     sp, sp, #8
    mov     r4, r0                          /* iata */
    mov     r5, r1                          /* pub32 */
    mov     r6, r2                          /* leaf */
    mov     r7, r3                          /* out */

    mov     r0, r7; mov r1, r8; movs r2, #0; ldr r3, =.Lmqu_pfx; bl _mqu_puts
    mov     r2, r0

    cbz     r4, .Lmft_def
    ldrb    r3, [r4]
    cbz     r3, .Lmft_def
    movs    r1, #0
.Lmft_lp:
    cmp     r1, #7
    bhs     .Lmft_sl1
    ldrb    r3, [r4, r1]
    cbz     r3, .Lmft_sl1
    cmp     r3, #'a'
    blo     .Lmft_chk
    cmp     r3, #'z'
    bhi     .Lmft_chk
    subs    r3, r3, #32
.Lmft_chk:
    cmp     r3, #'A'
    blo     1f
    cmp     r3, #'Z'
    bls     .Lmft_emit
1:  cmp     r3, #'0'
    blo     2f
    cmp     r3, #'9'
    bls     .Lmft_emit
2:  cmp     r3, #'_'
    beq     .Lmft_emit
    cmp     r3, #'-'
    beq     .Lmft_emit
    movs    r3, #'_'
.Lmft_emit:
    cmp     r2, r8
    bhs     .Lmft_sl1
    strb    r3, [r7, r2]
    adds    r2, r2, #1
    adds    r1, r1, #1
    b       .Lmft_lp
.Lmft_def:
    mov     r0, r7; mov r1, r8; ldr r3, =.Lmqu_def_iata; bl _mqu_puts
    mov     r2, r0
.Lmft_sl1:
    mov     r0, r7; mov r1, r8; movs r3, #'/'; bl _mqu_putc; mov r2, r0
    movs    r3, #MC_PUB_KEY_SIZE; str r3, [sp, #0]
    mov     r0, r7; mov r1, r8; mov r3, r5; bl _mqu_put_hex; mov r2, r0
    mov     r0, r7; mov r1, r8; movs r3, #'/'; bl _mqu_putc; mov r2, r0
    mov     r0, r7; mov r1, r8; mov r3, r6; bl _mqu_puts
    cmp     r0, r8
    bhs     3f
    movs    r1, #0
    strb    r1, [r7, r0]
3:  add     sp, sp, #8
    pop     {r4-r8, pc}
    .size mc_mqtt_format_topic, .-mc_mqtt_format_topic

/* ============================================================================
 * u32 mc_mqtt_format_packet_json(const NodeState *node, const u8 *raw,
 *                                u32 raw_len, u32 rx_meta, u8 *out, u32 cap)
 * ============================================================================ */
    .section .text.mc_mqtt_format_packet_json, "ax", %progbits
    .balign 4
    .globl mc_mqtt_format_packet_json
    .thumb_func
    .type mc_mqtt_format_packet_json, %function
mc_mqtt_format_packet_json:
    /* r0=node, r1=raw, r2=raw_len, r3=rx_meta, [sp,#0]=out, [sp,#4]=cap */
    push    {r4-r10, lr}
    ldr     r8, [sp, #32]                   /* out */
    ldr     r9, [sp, #36]                   /* cap */
    sub     sp, sp, #32                     /* sp+0..7=call args, sp+8..31=ymdhms[6] */
    mov     r4, r0                          /* node */
    mov     r5, r1                          /* raw */
    mov     r6, r2                          /* raw_len */
    mov     r7, r3                          /* rx_meta */

    ldr     r0, [r4, #NODE_OFF_RTC_SEC]
    add     r1, sp, #8
    bl      _mqu_epoch_to_ymdhms

    mov     r0, r8; mov r1, r9; movs r2, #0; ldr r3, =.Lmqu_k_orig; bl _mqu_puts; mov r2, r0
    mov     r0, r8; mov r1, r9; mov r3, r4; bl _mqu_put_origin; mov r2, r0
    mov     r0, r8; mov r1, r9; ldr r3, =.Lmqu_k_oid; bl _mqu_puts; mov r2, r0
    movs    r3, #MC_PUB_KEY_SIZE; str r3, [sp, #0]
    mov     r0, r8; mov r1, r9; add r3, r4, #NODE_OFF_PUB_KEY; bl _mqu_put_hex; mov r2, r0
    mov     r0, r8; mov r1, r9; ldr r3, =.Lmqu_k_ts; bl _mqu_puts; mov r2, r0
    mov     r0, r8; mov r1, r9; add r3, sp, #8; bl _mqu_put_iso; mov r2, r0
    mov     r0, r8; mov r1, r9; ldr r3, =.Lmqu_k_ptype; bl _mqu_puts; mov r2, r0
    tst     r7, #(1 << 16)
    ite     eq
    ldreq   r3, =.Lmqu_k_rx
    ldrne   r3, =.Lmqu_k_tx
    mov     r0, r8; mov r1, r9; bl _mqu_puts; mov r2, r0
    mov     r0, r8; mov r1, r9; ldr r3, =.Lmqu_k_time; bl _mqu_puts; mov r2, r0
    movs    r3, #2; str r3, [sp, #0]; mov r0, r8; mov r1, r9; ldr r3, [sp, #20]; bl _mqu_put_u_pad; mov r2, r0
    mov     r0, r8; mov r1, r9; movs r3, #':'; bl _mqu_putc; mov r2, r0
    movs    r3, #2; str r3, [sp, #0]; mov r0, r8; mov r1, r9; ldr r3, [sp, #24]; bl _mqu_put_u_pad; mov r2, r0
    mov     r0, r8; mov r1, r9; movs r3, #':'; bl _mqu_putc; mov r2, r0
    movs    r3, #2; str r3, [sp, #0]; mov r0, r8; mov r1, r9; ldr r3, [sp, #28]; bl _mqu_put_u_pad; mov r2, r0
    mov     r0, r8; mov r1, r9; ldr r3, =.Lmqu_k_date; bl _mqu_puts; mov r2, r0
    movs    r3, #2; str r3, [sp, #0]; mov r0, r8; mov r1, r9; ldr r3, [sp, #16]; bl _mqu_put_u_pad; mov r2, r0
    mov     r0, r8; mov r1, r9; movs r3, #'/'; bl _mqu_putc; mov r2, r0
    movs    r3, #2; str r3, [sp, #0]; mov r0, r8; mov r1, r9; ldr r3, [sp, #12]; bl _mqu_put_u_pad; mov r2, r0
    mov     r0, r8; mov r1, r9; movs r3, #'/'; bl _mqu_putc; mov r2, r0
    movs    r3, #4; str r3, [sp, #0]; mov r0, r8; mov r1, r9; ldr r3, [sp, #8];  bl _mqu_put_u_pad; mov r2, r0
    mov     r0, r8; mov r1, r9; ldr r3, =.Lmqu_k_len; bl _mqu_puts; mov r2, r0
    mov     r0, r8; mov r1, r9; mov r3, r6; bl _mqu_put_u32; mov r2, r0
    mov     r0, r8; mov r1, r9; ldr r3, =.Lmqu_k_pt; bl _mqu_puts; mov r2, r0
    movs    r3, #0
    cbz     r6, 1f
    ldrb    r3, [r5]
    ubfx    r3, r3, #MC_PH_TYPE_SHIFT, #4
1:  mov     r0, r8; mov r1, r9; bl _mqu_put_u32; mov r2, r0
    mov     r0, r8; mov r1, r9; ldr r3, =.Lmqu_k_rt; bl _mqu_puts; mov r2, r0
    movs    r3, #'F'
    cbz     r6, 2f
    ldrb    r10, [r5]
    and     r10, r10, #3
    cmp     r10, #2
    it      hs
    movhs   r3, #'D'
2:  mov     r0, r8; mov r1, r9; bl _mqu_putc; mov r2, r0
    mov     r0, r8; mov r1, r9; ldr r3, =.Lmqu_k_raw; bl _mqu_puts; mov r2, r0
    str     r6, [sp, #0]
    mov     r0, r8; mov r1, r9; mov r3, r5; bl _mqu_put_hex; mov r2, r0
    mov     r0, r8; mov r1, r9; ldr r3, =.Lmqu_k_snr; bl _mqu_puts; mov r2, r0
    sxtb    r10, r7                         /* signed snr_x4 */
    cmp     r10, #0
    bge     3f
    mov     r0, r8; mov r1, r9; movs r3, #'-'; bl _mqu_putc; mov r2, r0
    rsbs    r10, r10, #0
3:  mov     r0, r8; mov r1, r9; lsrs r3, r10, #2; bl _mqu_put_u32; mov r2, r0
    mov     r0, r8; mov r1, r9; movs r3, #'.'; bl _mqu_putc; mov r2, r0
    and     r10, r10, #3
    ldr     r3, =.Lmqu_snr_q
    ldrb    r3, [r3, r10]
    mov     r0, r8; mov r1, r9; bl _mqu_putc; mov r2, r0
    mov     r0, r8; mov r1, r9; ldr r3, =.Lmqu_k_rssi; bl _mqu_puts; mov r2, r0
    ubfx    r3, r7, #8, #8
    rsbs    r3, r3, #0
    mov     r0, r8; mov r1, r9; bl _mqu_put_i32; mov r2, r0
    mov     r0, r8; mov r1, r9; ldr r3, =.Lmqu_k_endq; bl _mqu_puts
    cmp     r0, r9
    bhs     4f
    movs    r1, #0
    strb    r1, [r8, r0]
4:  add     sp, sp, #32
    pop     {r4-r10, pc}
    .size mc_mqtt_format_packet_json, .-mc_mqtt_format_packet_json

/* ============================================================================
 * u32 mc_mqtt_format_status_json(const NodeState *node, const u8 *model_cstr,
 *                                i32 noise_floor, u32 online, u8 *out, u32 cap)
 * ============================================================================ */
    .section .text.mc_mqtt_format_status_json, "ax", %progbits
    .balign 4
    .globl mc_mqtt_format_status_json
    .thumb_func
    .type mc_mqtt_format_status_json, %function
mc_mqtt_format_status_json:
    /* r0=node, r1=model, r2=nf, r3=online, [sp,#0]=out, [sp,#4]=cap */
    push    {r4-r10, lr}
    ldr     r8, [sp, #32]                   /* out */
    ldr     r9, [sp, #36]                   /* cap */
    sub     sp, sp, #32                     /* sp+0..7=args, sp+8..31=ymdhms[6] */
    mov     r4, r0                          /* node */
    mov     r5, r1                          /* model */
    mov     r6, r2                          /* nf */
    mov     r7, r3                          /* online */

    ldr     r0, [r4, #NODE_OFF_RTC_SEC]
    add     r1, sp, #8
    bl      _mqu_epoch_to_ymdhms

    cmp     r7, #0
    ite     eq
    ldreq   r3, =.Lmqu_s_off
    ldrne   r3, =.Lmqu_s_on
    mov     r0, r8; mov r1, r9; movs r2, #0; bl _mqu_puts; mov r2, r0
    mov     r0, r8; mov r1, r9; add r3, sp, #8; bl _mqu_put_iso; mov r2, r0
    mov     r0, r8; mov r1, r9; ldr r3, =.Lmqu_s_orig; bl _mqu_puts; mov r2, r0
    mov     r0, r8; mov r1, r9; mov r3, r4; bl _mqu_put_origin; mov r2, r0
    mov     r0, r8; mov r1, r9; ldr r3, =.Lmqu_k_oid; bl _mqu_puts; mov r2, r0
    movs    r3, #MC_PUB_KEY_SIZE; str r3, [sp, #0]
    mov     r0, r8; mov r1, r9; add r3, r4, #NODE_OFF_PUB_KEY; bl _mqu_put_hex; mov r2, r0
    mov     r0, r8; mov r1, r9; ldr r3, =.Lmqu_s_mod; bl _mqu_puts; mov r2, r0
    ldr     r3, =.Lmqu_def_mod
    cbz     r5, 1f
    ldrb    r10, [r5]
    cmp     r10, #0
    beq     1f
    mov     r3, r5
1:  mov     r0, r8; mov r1, r9; bl _mqu_puts; mov r2, r0
    mov     r0, r8; mov r1, r9; ldr r3, =.Lmqu_s_fw; bl _mqu_puts; mov r2, r0

    /* radio: freq_mhz.6,bw_khz.1,sf,cr */
    ldr     r0, [r4, #(NODE_OFF_RADIO + RCFG_OFF_FREQ_HZ)]
    ldr     r1, =1000000
    udiv    r3, r0, r1
    mls     r10, r3, r1, r0
    mov     r0, r8; mov r1, r9; bl _mqu_put_u32; mov r2, r0
    mov     r0, r8; mov r1, r9; movs r3, #'.'; bl _mqu_putc; mov r2, r0
    movs    r3, #6; str r3, [sp, #0]
    mov     r0, r8; mov r1, r9; mov r3, r10; bl _mqu_put_u_pad; mov r2, r0
    mov     r0, r8; mov r1, r9; movs r3, #','; bl _mqu_putc; mov r2, r0

    ldr     r0, [r4, #(NODE_OFF_RADIO + RCFG_OFF_BW_HZ)]
    ldr     r1, =1000
    udiv    r3, r0, r1
    mls     r10, r3, r1, r0
    mov     r0, r8; mov r1, r9; bl _mqu_put_u32; mov r2, r0
    mov     r0, r8; mov r1, r9; movs r3, #'.'; bl _mqu_putc; mov r2, r0
    movs    r1, #100
    udiv    r3, r10, r1
    mov     r0, r8; mov r1, r9; bl _mqu_put_u32; mov r2, r0
    mov     r0, r8; mov r1, r9; movs r3, #','; bl _mqu_putc; mov r2, r0
    ldrb    r3, [r4, #(NODE_OFF_RADIO + RCFG_OFF_SF)]
    mov     r0, r8; mov r1, r9; bl _mqu_put_u32; mov r2, r0
    mov     r0, r8; mov r1, r9; movs r3, #','; bl _mqu_putc; mov r2, r0
    ldrb    r3, [r4, #(NODE_OFF_RADIO + RCFG_OFF_CR)]
    mov     r0, r8; mov r1, r9; bl _mqu_put_u32; mov r2, r0
    mov     r0, r8; mov r1, r9; ldr r3, =.Lmqu_s_cli; bl _mqu_puts; mov r2, r0

    cmp     r7, #0
    beq     .Lmfs_close1
    mov     r0, r8; mov r1, r9; ldr r3, =.Lmqu_s_st1; bl _mqu_puts; mov r2, r0
    ldrh    r3, [r4, #NODE_OFF_BATT_MV]
    mov     r0, r8; mov r1, r9; bl _mqu_put_u32; mov r2, r0
    mov     r0, r8; mov r1, r9; ldr r3, =.Lmqu_s_st2; bl _mqu_puts; mov r2, r0
    ldr     r0, [r4, #NODE_OFF_UPTIME_MS]
    ldr     r1, =1000
    udiv    r3, r0, r1
    mov     r0, r8; mov r1, r9; bl _mqu_put_u32; mov r2, r0
    mov     r0, r8; mov r1, r9; ldr r3, =.Lmqu_s_st3; bl _mqu_puts; mov r2, r0
    ldr     r3, [r4, #NODE_OFF_ERR_COUNT]
    mov     r0, r8; mov r1, r9; bl _mqu_put_u32; mov r2, r0
    mov     r0, r8; mov r1, r9; ldr r3, =.Lmqu_s_st4; bl _mqu_puts; mov r2, r0
    mov     r0, r8; mov r1, r9; mov r3, r6; bl _mqu_put_i32; mov r2, r0
    mov     r0, r8; mov r1, r9; ldr r3, =.Lmqu_s_st5; bl _mqu_puts; mov r2, r0
    ldr     r3, [r4, #NODE_OFF_ERR_COUNT]
    mov     r0, r8; mov r1, r9; bl _mqu_put_u32; mov r2, r0
    mov     r0, r8; mov r1, r9; ldr r3, =.Lmqu_s_end2; bl _mqu_puts
    b       .Lmfs_done
.Lmfs_close1:
    mov     r0, r8; mov r1, r9; movs r3, #'}'; bl _mqu_putc
.Lmfs_done:
    cmp     r0, r9
    bhs     2f
    movs    r1, #0
    strb    r1, [r8, r0]
2:  add     sp, sp, #32
    pop     {r4-r10, pc}
    .size mc_mqtt_format_status_json, .-mc_mqtt_format_status_json
