/* ============================================================================
 * MeshCore Pure Assembly (ARM Thumb-2 Cortex-M4, AAPCS)
 * All 7 MeshCore Wi-Fi Applications (~1.6 KB)
 * ============================================================================ */
    .syntax unified
    .thumb
#include "wifi_consts.inc"

    .section .rodata.wifi_apps, "a", %progbits
    .balign 4
.Lwa_hex:
    .ascii "0123456789abcdef"
.Lwa_get_time:
    .ascii "GET /time/"
.Lwa_http_host:
    .ascii " HTTP/1.0\r\nHost: "
.Lwa_crlf2:
    .ascii "\r\n\r\n"
.Lwa_get_sp:
    .ascii "GET "
.Lwa_code_eq:
    .ascii "code="
.Lwa_clen:
    .ascii "Content-Length:"
.Lwa_200_sp:
    .ascii " 200 "
.Lwa_ota_html:
    .ascii "HTTP/1.0 200 OK\r\nContent-Type: text/html\r\n\r\n"
    .ascii "<h1>MeshCore ASM OTA</h1><form method=POST action=/update>"
    .ascii "<input type=file name=f><button>Flash</button></form>\n"
.Lwa_ota_html_end:
.Lwa_http_403:
    .ascii "HTTP/1.0 403 Forbidden\r\n\r\nBad code\n"
.Lwa_http_403_end:
.Lwa_http_200_ok:
    .ascii "HTTP/1.0 200 OK\r\n\r\nOK\n"
.Lwa_http_200_ok_end:
.Lwa_bcast:
    .byte 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF

    .section .text._wa_util, "ax", %progbits
    .thumb_func
    .type _wa_memcpy, %function
_wa_memcpy:
    cbz     r2, .Lwamc_d
    ldrb    r3, [r1], #1; strb r3, [r0], #1
    subs    r2, r2, #1; b _wa_memcpy
.Lwamc_d:
    bx      lr

    .thumb_func
    .type _wa_find, %function
_wa_find:
    push    {r4-r7, lr}
    cmp     r1, r3; blo .Lwaf_no
    subs    r4, r1, r3                      /* max_i */
    movs    r5, #0
.Lwaf_o:
    cmp     r5, r4; bhi .Lwaf_no
    movs    r6, #0
.Lwaf_i:
    cmp     r6, r3; bhs .Lwaf_hit
    add     r7, r0, r5; ldrb r7, [r7, r6]
    ldrb    r12, [r2, r6]
    cmp     r7, r12; bne .Lwaf_nx
    adds    r6, r6, #1; b .Lwaf_i
.Lwaf_nx:
    adds    r5, r5, #1; b .Lwaf_o
.Lwaf_hit:
    mov     r0, r5; pop {r4-r7, pc}
.Lwaf_no:
    mov     r0, #-1; pop {r4-r7, pc}

    .thumb_func
    .type _wa_parse_u32, %function
_wa_parse_u32:
    movs    r2, #0                          /* val */
    movs    r3, #0                          /* idx */
.Lwap_sp:
    cmp     r3, r1; bhs .Lwap_d
    ldrb    r12, [r0, r3]; cmp r12, #' '; bne .Lwap_dig
    adds    r3, r3, #1; b .Lwap_sp
.Lwap_dig:
    cmp     r3, r1; bhs .Lwap_d
    ldrb    r12, [r0, r3]
    sub     r12, r12, #'0'
    cmp     r12, #10; bhs .Lwap_d
    add     r2, r2, r2, lsl #2              /* val * 5 */
    lsls    r2, r2, #1                      /* val * 10 */
    add     r2, r2, r12
    adds    r3, r3, #1; b .Lwap_dig
.Lwap_d:
    mov     r0, r2; bx lr

/* ============================================================================
 * void mc_wapp_init(WifiAppState *app)
 * ============================================================================ */
    .section .text.mc_wapp_init, "ax", %progbits
    .global mc_wapp_init
    .thumb_func
    .type mc_wapp_init, %function
mc_wapp_init:
    movs    r1, #0
    movs    r2, #0
.Lwi_z:
    str     r2, [r0, r1]
    adds    r1, r1, #4
    cmp     r1, #WAPP_STATE_SIZE
    blo     .Lwi_z
    movs    r1, #0xFF
    strb    r1, [r0, #WAPP_OFF_OTA_SOCK]
    strb    r1, [r0, #(WAPP_OFF_BROKER0 + BRK_OFF_SOCK)]
    strb    r1, [r0, #(WAPP_OFF_BROKER1 + BRK_OFF_SOCK)]
    strb    r1, [r0, #WAPP_OFF_TF_SOCK]
    strb    r1, [r0, #WAPP_OFF_FS_SOCK]
    strb    r1, [r0, #WAPP_OFF_COMP_LISTEN_SOCK]
    strb    r1, [r0, #WAPP_OFF_COMP_CLI_SOCK]
    bx      lr
    .size mc_wapp_init, .-mc_wapp_init

/* ============================================================================
 * 1. Wi-Fi OTA HTTP Server
 * ============================================================================ */
    .section .text.mc_wapp_ota, "ax", %progbits
    .global mc_wapp_ota_start
    .thumb_func
    .type mc_wapp_ota_start, %function
mc_wapp_ota_start:
    str     r1, [r0, #WAPP_OFF_OTA_CODE]
    movs    r3, #0
    strb    r3, [r0, #WAPP_OFF_OTA_BAD]
    movs    r1, #1
    strb    r1, [r0, #WAPP_OFF_OTA_ACTIVE]
    strb    r3, [r0, #WAPP_OFF_OTA_PHASE]
    str     r2, [r0, #WAPP_OFF_OTA_START_MS]
    str     r3, [r0, #WAPP_OFF_OTA_CONTENT_LEN]
    str     r3, [r0, #WAPP_OFF_OTA_RX_BYTES]
    str     r3, [r0, #WAPP_OFF_OTA_DONE_OK]
    bx      lr
    .size mc_wapp_ota_start, .-mc_wapp_ota_start

    .global mc_wapp_ota_check_code
    .thumb_func
    .type mc_wapp_ota_check_code, %function
mc_wapp_ota_check_code:
    push    {r4-r6, lr}
    mov     r4, r0; mov r5, r1; mov r6, r2
    ldr     r0, [r4, #WAPP_OFF_OTA_CODE]
    cmp     r0, #0; beq .Loc_f
    mov     r0, r5; mov r1, r6; ldr r2, =.Lwa_code_eq; movs r3, #5
    bl      _wa_find
    cmp     r0, #0; blt .Loc_b
    adds    r0, r0, #5
    subs    r1, r6, r0
    add     r0, r5, r0
    bl      _wa_parse_u32
    ldr     r1, [r4, #WAPP_OFF_OTA_CODE]
    cmp     r0, r1; bne .Loc_b
    movs    r0, #1; pop {r4-r6, pc}
.Loc_b:
    ldrb    r0, [r4, #WAPP_OFF_OTA_BAD]; adds r0, r0, #1; strb r0, [r4, #WAPP_OFF_OTA_BAD]
    cmp     r0, #WAPP_OTA_MAX_BAD; blo .Loc_f
    movs    r0, #0; str r0, [r4, #WAPP_OFF_OTA_CODE]
.Loc_f:
    movs    r0, #0; pop {r4-r6, pc}
    .size mc_wapp_ota_check_code, .-mc_wapp_ota_check_code

    .global mc_wapp_ota_handle_http
    .thumb_func
    .type mc_wapp_ota_handle_http, %function
mc_wapp_ota_handle_http:
    /* 36B pushed -> http_rsp=+36, rsp_len=+40, chunk_out=+44, chunk_len=+48 */
    push    {r4-r11, lr}
    ldr     r8, [sp, #36]                   /* http_rsp */
    ldr     r9, [sp, #40]                   /* rsp_len */
    ldr     r10, [sp, #44]                  /* chunk_out */
    ldr     r11, [sp, #48]                  /* chunk_len */
    mov     r4, r0; mov r5, r1; mov r6, r2; mov r7, r3
    movs    r0, #0; str r0, [r9]; str r0, [r11]

    ldr     r0, [r4, #WAPP_OFF_OTA_START_MS]
    subs    r0, r7, r0
    ldr     r1, =WAPP_OTA_IDLE_MS_LIMIT
    cmp     r0, r1; blo .Loh_ok
    movs    r0, #0; strb r0, [r4, #WAPP_OFF_OTA_ACTIVE]
    mov     r0, #-2; pop {r4-r11, pc}

.Loh_ok:
    ldrb    r0, [r4, #WAPP_OFF_OTA_PHASE]
    cmp     r0, #0; bne .Loh_sc

    mov     r0, r5; mov r1, r6; ldr r2, =.Lwa_get_sp; movs r3, #4; bl _wa_find
    cmp     r0, #0; bne .Loh_post
    ldr     r1, =.Lwa_ota_html
    ldr     r2, =.Lwa_ota_html_end
    subs    r2, r2, r1
    str     r2, [r9]
    mov     r0, r8; bl _wa_memcpy
    movs    r0, #1; pop {r4-r11, pc}

.Loh_post:
    mov     r0, r4; mov r1, r5; mov r2, r6; bl mc_wapp_ota_check_code
    cmp     r0, #0; bne .Loh_cok
    ldr     r1, =.Lwa_http_403
    ldr     r2, =.Lwa_http_403_end
    subs    r2, r2, r1
    str     r2, [r9]
    mov     r0, r8; bl _wa_memcpy
    movs    r0, #2; pop {r4-r11, pc}

.Loh_cok:
    mov     r0, r5; mov r1, r6; ldr r2, =.Lwa_clen; movs r3, #15; bl _wa_find
    cmp     r0, #0; blt .Loh_fb
    adds    r0, r0, #15
    subs    r1, r6, r0
    add     r0, r5, r0
    bl      _wa_parse_u32
    str     r0, [r4, #WAPP_OFF_OTA_CONTENT_LEN]

.Loh_fb:
    mov     r0, r5; mov r1, r6; ldr r2, =.Lwa_crlf2; movs r3, #4; bl _wa_find
    cmp     r0, #0; blt .Loh_none
    adds    r0, r0, #4
    add     r5, r5, r0
    subs    r6, r6, r0
    movs    r0, #1; strb r0, [r4, #WAPP_OFF_OTA_PHASE]
    movs    r0, #0; str r0, [r4, #WAPP_OFF_OTA_RX_BYTES]

.Loh_sc:
    cmp     r6, #0; beq .Loh_cd
    mov     r0, r10; mov r1, r5; mov r2, r6; bl _wa_memcpy
    str     r6, [r11]
    ldr     r0, [r4, #WAPP_OFF_OTA_RX_BYTES]; add r0, r0, r6; str r0, [r4, #WAPP_OFF_OTA_RX_BYTES]

.Loh_cd:
    ldr     r0, [r4, #WAPP_OFF_OTA_RX_BYTES]
    ldr     r1, [r4, #WAPP_OFF_OTA_CONTENT_LEN]
    cmp     r1, #0; beq .Loh_more
    cmp     r0, r1; blo .Loh_more
    ldr     r1, =.Lwa_http_200_ok
    ldr     r2, =.Lwa_http_200_ok_end
    subs    r2, r2, r1
    str     r2, [r9]
    mov     r0, r8; bl _wa_memcpy
    movs    r0, #1; str r0, [r4, #WAPP_OFF_OTA_DONE_OK]
    movs    r0, #0; strb r0, [r4, #WAPP_OFF_OTA_PHASE]
    movs    r0, #4; pop {r4-r11, pc}

.Loh_more:
    movs    r0, #3; pop {r4-r11, pc}
.Loh_none:
    movs    r0, #0; pop {r4-r11, pc}
    .size mc_wapp_ota_handle_http, .-mc_wapp_ota_handle_http

/* ============================================================================
 * 2. HTTP TimeFetch Client
 * ============================================================================ */
    .section .text.mc_wapp_timefetch, "ax", %progbits
    .global mc_wapp_timefetch_build_req
    .thumb_func
    .type mc_wapp_timefetch_build_req, %function
mc_wapp_timefetch_build_req:
    push    {r4-r7, lr}
    mov     r4, r0; mov r5, r1; mov r6, r2; mov r7, r3
    mov     r0, r7; ldr r1, =.Lwa_get_time; movs r2, #10; bl _wa_memcpy
    ldr     r1, =.Lwa_hex
    movs    r0, #0
.Ltf_h:
    ldrb    r2, [r4, r0]
    lsrs    r3, r2, #4; ldrb r3, [r1, r3]
    and     r2, r2, #15; ldrb r2, [r1, r2]
    add     r12, r7, #10
    add     r12, r12, r0, lsl #1
    strb    r3, [r12, #0]; strb r2, [r12, #1]
    adds    r0, r0, #1; cmp r0, #8; blo .Ltf_h

    add     r0, r7, #26; ldr r1, =.Lwa_http_host; movs r2, #17; bl _wa_memcpy
    add     r0, r7, #43; mov r1, r5; mov r2, r6; bl _wa_memcpy
    add     r0, r7, #43; add r0, r0, r6; ldr r1, =.Lwa_crlf2; movs r2, #4; bl _wa_memcpy
    adds    r0, r6, #47
    pop     {r4-r7, pc}
    .size mc_wapp_timefetch_build_req, .-mc_wapp_timefetch_build_req

    .global mc_wapp_timefetch_parse_rsp
    .thumb_func
    .type mc_wapp_timefetch_parse_rsp, %function
mc_wapp_timefetch_parse_rsp:
    push    {r4-r6, lr}
    mov     r4, r0; mov r5, r1; mov r6, r2
    mov     r0, r4; mov r1, r5; ldr r2, =.Lwa_200_sp; movs r3, #5; bl _wa_find
    cmp     r0, #0; blt .Ltfp_e
    mov     r0, r4; mov r1, r5; ldr r2, =.Lwa_crlf2; movs r3, #4; bl _wa_find
    cmp     r0, #0; blt .Ltfp_e
    adds    r0, r0, #4
    subs    r1, r5, r0
    cmp     r1, #85; blo .Ltfp_e
    add     r1, r4, r0; mov r0, r6; movs r2, #85; bl _wa_memcpy
    movs    r0, #85; pop {r4-r6, pc}
.Ltfp_e:
    mov     r0, #-1; pop {r4-r6, pc}
    .size mc_wapp_timefetch_parse_rsp, .-mc_wapp_timefetch_parse_rsp

/* ============================================================================
 * 3. HTTP FwStream Delta Client
 * ============================================================================ */
    .section .text.mc_wapp_fwstream, "ax", %progbits
    .global mc_wapp_fwstream_build_req
    .thumb_func
    .type mc_wapp_fwstream_build_req, %function
mc_wapp_fwstream_build_req:
    push    {r4-r8, lr}                     /* 24B -> out=+24 */
    ldr     r8, [sp, #24]
    mov     r4, r0; mov r5, r1; mov r6, r2; mov r7, r3
    mov     r0, r8;      ldr r1, =.Lwa_get_sp;    movs r2, #4;  bl _wa_memcpy
    add     r0, r8, #4;  mov r1, r4;              mov r2, r5;   bl _wa_memcpy
    add     r0, r8, #4;  add r0, r0, r5; ldr r1, =.Lwa_http_host; movs r2, #17; bl _wa_memcpy
    add     r0, r8, #21; add r0, r0, r5; mov r1, r6; mov r2, r7; bl _wa_memcpy
    add     r0, r8, #21; add r0, r0, r5; add r0, r0, r7; ldr r1, =.Lwa_crlf2; movs r2, #4; bl _wa_memcpy
    adds    r0, r5, r7; adds r0, r0, #25
    pop     {r4-r8, pc}
    .size mc_wapp_fwstream_build_req, .-mc_wapp_fwstream_build_req

    .global mc_wapp_fwstream_feed
    .thumb_func
    .type mc_wapp_fwstream_feed, %function
mc_wapp_fwstream_feed:
    push    {r4-r7, lr}
    mov     r4, r0; mov r5, r1; mov r6, r2; mov r7, r3
    ldrb    r0, [r4, #WAPP_OFF_FS_HDR_DONE]
    cmp     r0, #0; bne .Lfs_b
    mov     r0, r5; mov r1, r6; ldr r2, =.Lwa_200_sp; movs r3, #5; bl _wa_find
    cmp     r0, #0; blt .Lfs_e
    mov     r0, r5; mov r1, r6; ldr r2, =.Lwa_clen; movs r3, #15; bl _wa_find
    cmp     r0, #0; blt .Lfs_cr
    adds    r0, r0, #15; subs r1, r6, r0; add r0, r5, r0; bl _wa_parse_u32
    str     r0, [r4, #WAPP_OFF_FS_CONTENT_LEN]
.Lfs_cr:
    mov     r0, r5; mov r1, r6; ldr r2, =.Lwa_crlf2; movs r3, #4; bl _wa_find
    cmp     r0, #0; blt .Lfs_e
    adds    r0, r0, #4; add r5, r5, r0; subs r6, r6, r0
    movs    r0, #1; strb r0, [r4, #WAPP_OFF_FS_HDR_DONE]
    movs    r0, #0; str r0, [r4, #WAPP_OFF_FS_RX_BYTES]
.Lfs_b:
    cmp     r6, #0; beq .Lfs_z
    mov     r0, r7; mov r1, r5; mov r2, r6; bl _wa_memcpy
    ldr     r0, [r4, #WAPP_OFF_FS_RX_BYTES]; add r0, r0, r6; str r0, [r4, #WAPP_OFF_FS_RX_BYTES]
.Lfs_z:
    mov     r0, r6; pop {r4-r7, pc}
.Lfs_e:
    mov     r0, #-1; pop {r4-r7, pc}
    .size mc_wapp_fwstream_feed, .-mc_wapp_fwstream_feed

/* ============================================================================
 * 4. MQTT Observer Helpers
 * ============================================================================ */
    .section .text.mc_wapp_mqtt, "ax", %progbits
    .global mc_wapp_mqtt_backoff_ms
    .thumb_func
    .type mc_wapp_mqtt_backoff_ms, %function
mc_wapp_mqtt_backoff_ms:
    ldr     r1, =WAPP_MQTT_BACKOFF_MIN_MS
    cbz     r0, .Lmb_r
    subs    r0, r0, #1
    cmp     r0, #5
    it      hi
    movhi   r0, #5
    lsls    r1, r1, r0
    ldr     r2, =WAPP_MQTT_BACKOFF_MAX_MS
    cmp     r1, r2
    it      hi
    movhi   r1, r2
.Lmb_r:
    mov     r0, r1; bx lr
    .size mc_wapp_mqtt_backoff_ms, .-mc_wapp_mqtt_backoff_ms

    .global mc_wapp_mqtt_build_pingreq
    .thumb_func
    .type mc_wapp_mqtt_build_pingreq, %function
mc_wapp_mqtt_build_pingreq:
    movs    r1, #0xC0; strb r1, [r0, #0]
    movs    r1, #0;    strb r1, [r0, #1]
    movs    r0, #2; bx lr
    .size mc_wapp_mqtt_build_pingreq, .-mc_wapp_mqtt_build_pingreq

    .global mc_wapp_mqtt_check_connack
    .thumb_func
    .type mc_wapp_mqtt_check_connack, %function
mc_wapp_mqtt_check_connack:
    cmp     r1, #4; blo .Lmc_n
    ldrb    r2, [r0, #0]; cmp r2, #0x20; bne .Lmc_n
    ldrb    r2, [r0, #1]; cmp r2, #0x02; bne .Lmc_n
    ldrb    r2, [r0, #3]; cbnz r2, .Lmc_n
    movs    r0, #1; bx lr
.Lmc_n:
    movs    r0, #0; bx lr
    .size mc_wapp_mqtt_check_connack, .-mc_wapp_mqtt_check_connack

    .global mc_wapp_mqtt_build_connect_jwt
    .thumb_func
    .type mc_wapp_mqtt_build_connect_jwt, %function
mc_wapp_mqtt_build_connect_jwt:
    /* 36B pushed -> host=+36, host_len=+40, now_sec=+44, out=+48, out_cap=+52 */
    push    {r4-r11, lr}
    ldr     r8, [sp, #36]                   /* host */
    ldr     r9, [sp, #40]                   /* host_len */
    ldr     r10, [sp, #44]                  /* now_sec */
    ldr     r11, [sp, #48]                  /* out */
    ldr     r12, [sp, #52]                  /* out_cap */
    /* sp+0..7=call args, +8=out_cap, +12..75=cid_cstr(64), +76..139=host_cstr(64), +140..587=jwt_cstr(448) */
    sub     sp, sp, #596
    str     r12, [sp, #8]
    mov     r4, r0; mov r5, r1; mov r6, r2; mov r7, r3

    /* NUL-terminate cid & host */
    cmp     r7, #63; it hi; movhi r7, #63
    add     r0, sp, #12; mov r1, r6; mov r2, r7; bl _wa_memcpy
    movs    r0, #0; add r1, sp, #12; strb r0, [r1, r7]

    cmp     r9, #63; it hi; movhi r9, #63
    add     r0, sp, #76; mov r1, r8; mov r2, r9; bl _wa_memcpy
    movs    r0, #0; add r1, sp, #76; strb r0, [r1, r9]

    /* ARM mc_jwt_build_ed25519(prv64, pub32, aud_cstr, iat_sec, out, out_cap) */
    add     r0, sp, #140; str r0, [sp, #0]
    mov     r0, #444;     str r0, [sp, #4]
    mov     r0, r4; mov r1, r5; add r2, sp, #76; mov r3, r10
    bl      mc_jwt_build_ed25519
    cmp     r0, #0; beq .Lmj_r
    add     r1, sp, #140; movs r2, #0; strb r2, [r1, r0] /* NUL-terminate JWT */

    /* ARM mc_mqtt_encode_connect(cid_cstr, user_cstr, pass_cstr, keepalive, out, out_cap) */
    str     r11, [sp, #0]
    ldr     r0, [sp, #8]; str r0, [sp, #4]
    add     r0, sp, #12
    add     r1, sp, #12
    add     r2, sp, #140
    movs    r3, #30
    bl      mc_mqtt_encode_connect

.Lmj_r:
    add     sp, sp, #596
    pop     {r4-r11, pc}
    .size mc_wapp_mqtt_build_connect_jwt, .-mc_wapp_mqtt_build_connect_jwt

/* ============================================================================
 * 5. TCP Companion Framing + 6. ESP-NOW Bridge Glue
 * ============================================================================ */
    .section .text.mc_wapp_comp, "ax", %progbits
    .global mc_wapp_comp_wrap_tx
    .thumb_func
    .type mc_wapp_comp_wrap_tx, %function
mc_wapp_comp_wrap_tx:
    push    {r4, lr}
    mov     r4, r1
    movs    r3, #'>'; strb r3, [r2, #0]
    strb    r1, [r2, #1]
    lsrs    r3, r1, #8; strb r3, [r2, #2]
    mov     r1, r0; add r0, r2, #3; mov r2, r4; bl _wa_memcpy
    adds    r0, r4, #3
    pop     {r4, pc}
    .size mc_wapp_comp_wrap_tx, .-mc_wapp_comp_wrap_tx

    .global mc_wapp_comp_unwrap_rx
    .thumb_func
    .type mc_wapp_comp_unwrap_rx, %function
mc_wapp_comp_unwrap_rx:
    push    {r4, lr}
    cmp     r1, #3; blo .Lcu_e
    ldrb    r4, [r0, #0]; cmp r4, #'<'; bne .Lcu_e
    ldrb    r4, [r0, #1]; ldrb r12, [r0, #2]; orr r4, r4, r12, lsl #8
    adds    r12, r4, #3; cmp r1, r12; blo .Lcu_e
    cmp     r3, r4; blo .Lcu_e
    add     r1, r0, #3; mov r0, r2; mov r2, r4; bl _wa_memcpy
    mov     r0, r4; pop {r4, pc}
.Lcu_e:
    mov     r0, #-1; pop {r4, pc}
    .size mc_wapp_comp_unwrap_rx, .-mc_wapp_comp_unwrap_rx

    .section .text.mc_wapp_espnow_bridge, "ax", %progbits
    .global mc_wapp_espnow_tx_bridge
    .thumb_func
    .type mc_wapp_espnow_tx_bridge, %function
mc_wapp_espnow_tx_bridge:
    push    {lr}
    sub     sp, sp, #12
    str     r3, [sp, #0]                    /* 5th arg: out80211 */
    mov     r3, r2                          /* len */
    mov     r2, r1                          /* payload */
    mov     r1, r0                          /* src6 */
    ldr     r0, =.Lwa_bcast                 /* dst6 */
    bl      mc_wifi_wrap_espnow
    add     sp, sp, #12
    pop     {pc}
    .size mc_wapp_espnow_tx_bridge, .-mc_wapp_espnow_tx_bridge

    .global mc_wapp_espnow_rx_bridge
    .thumb_func
    .type mc_wapp_espnow_rx_bridge, %function
mc_wapp_espnow_rx_bridge:
    b       mc_wifi_unwrap_espnow
    .size mc_wapp_espnow_rx_bridge, .-mc_wapp_espnow_rx_bridge
