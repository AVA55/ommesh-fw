/* ============================================================================
 * MeshCore Pure Assembly — Xtensa LX7 (ESP32-S3, Windowed ABI)
 * All 7 MeshCore Wi-Fi Applications (~2.0 KB)
 * Compatible with BOTH qemu-xtensa-static (-cpu dc232b) AND ESP32-S3 silicon.
 * ============================================================================ */
#include "wifi_consts.inc"

    .section .rodata.wifi_apps, "a", @progbits
    .align 4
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

    .section .text._wa_util, "ax", @progbits
    .align 4
    .type _wa_memcpy, @function
_wa_memcpy:
    entry   sp, 16
.Lwamc_l:
    beqz    a4, .Lwamc_d
    l8ui    a5, a3, 0; s8i a5, a2, 0
    addi    a2, a2, 1; addi a3, a3, 1; addi a4, a4, -1
    j       .Lwamc_l
.Lwamc_d:
    retw.n

    .align 4
    .type _wa_find, @function
_wa_find:
    entry   sp, 16
    bltu    a3, a5, .Lwaf_no
    sub     a6, a3, a5                      /* max_i */
    movi    a7, 0
.Lwaf_o:
    bltu    a6, a7, .Lwaf_no
    movi    a8, 0
.Lwaf_i:
    bgeu    a8, a5, .Lwaf_hit
    add     a9, a2, a7; add a9, a9, a8; l8ui a10, a9, 0
    add     a9, a4, a8; l8ui a11, a9, 0
    bne     a10, a11, .Lwaf_nx
    addi    a8, a8, 1; j .Lwaf_i
.Lwaf_nx:
    addi    a7, a7, 1; j .Lwaf_o
.Lwaf_hit:
    mov     a2, a7; retw.n
.Lwaf_no:
    movi    a2, -1; retw.n

    .align 4
    .type _wa_parse_u32, @function
_wa_parse_u32:
    entry   sp, 16
    movi    a4, 0                           /* val */
    movi    a5, 0                           /* idx */
.Lwap_sp:
    bgeu    a5, a3, .Lwap_d
    add     a6, a2, a5; l8ui a7, a6, 0
    movi    a8, ' '; bne a7, a8, .Lwap_dig
    addi    a5, a5, 1; j .Lwap_sp
.Lwap_dig:
    bgeu    a5, a3, .Lwap_d
    add     a6, a2, a5; l8ui a7, a6, 0
    addi    a7, a7, -'0'
    bgeui   a7, 10, .Lwap_d
    addx4   a4, a4, a4                      /* val * 5 */
    slli    a4, a4, 1                       /* val * 10 */
    add     a4, a4, a7
    addi    a5, a5, 1; j .Lwap_dig
.Lwap_d:
    mov     a2, a4; retw.n

/* ============================================================================
 * void mc_wapp_init(WifiAppState *app)
 * ============================================================================ */
    .section .text.mc_wapp_init, "ax", @progbits
    .align 4
    .globl mc_wapp_init
    .type mc_wapp_init, @function
mc_wapp_init:
    entry   sp, 16
    movi    a3, 0; movi a4, 0
    movi    a5, WAPP_STATE_SIZE
.Lwi_z:
    add     a6, a2, a3; s32i a4, a6, 0
    addi    a3, a3, 4; bltu a3, a5, .Lwi_z
    movi    a3, 0xFF
    s8i     a3, a2, WAPP_OFF_OTA_SOCK
    s8i     a3, a2, (WAPP_OFF_BROKER0 + BRK_OFF_SOCK)
    s8i     a3, a2, (WAPP_OFF_BROKER1 + BRK_OFF_SOCK)
    s8i     a3, a2, WAPP_OFF_TF_SOCK
    s8i     a3, a2, WAPP_OFF_FS_SOCK
    s8i     a3, a2, WAPP_OFF_COMP_LISTEN_SOCK
    s8i     a3, a2, WAPP_OFF_COMP_CLI_SOCK
    retw.n
    .size mc_wapp_init, .-mc_wapp_init

/* ============================================================================
 * 1. Wi-Fi OTA HTTP Server
 * ============================================================================ */
    .section .text.mc_wapp_ota, "ax", @progbits
    .align 4
    .globl mc_wapp_ota_start
    .type mc_wapp_ota_start, @function
mc_wapp_ota_start:
    entry   sp, 16
    s32i    a3, a2, WAPP_OFF_OTA_CODE
    movi    a5, 0
    s8i     a5, a2, WAPP_OFF_OTA_BAD
    movi    a6, 1
    s8i     a6, a2, WAPP_OFF_OTA_ACTIVE
    s8i     a5, a2, WAPP_OFF_OTA_PHASE
    s32i    a4, a2, WAPP_OFF_OTA_START_MS
    s32i    a5, a2, WAPP_OFF_OTA_CONTENT_LEN
    s32i    a5, a2, WAPP_OFF_OTA_RX_BYTES
    s32i    a5, a2, WAPP_OFF_OTA_DONE_OK
    retw.n
    .size mc_wapp_ota_start, .-mc_wapp_ota_start

    .align 4
    .literal_position
    .globl mc_wapp_ota_check_code
    .type mc_wapp_ota_check_code, @function
mc_wapp_ota_check_code:
    entry   sp, 32
    l32i    a5, a2, WAPP_OFF_OTA_CODE
    beqz    a5, .Loc_f
    mov     a10, a3; mov a11, a4; movi a12, .Lwa_code_eq; movi a13, 5
    call8   _wa_find
    bltz    a10, .Loc_b
    addi    a5, a10, 5
    add     a10, a3, a5; sub a11, a4, a5; call8 _wa_parse_u32
    l32i    a5, a2, WAPP_OFF_OTA_CODE
    bne     a10, a5, .Loc_b
    movi    a2, 1; retw.n
.Loc_b:
    l8ui    a5, a2, WAPP_OFF_OTA_BAD; addi a5, a5, 1; s8i a5, a2, WAPP_OFF_OTA_BAD
    bltui   a5, WAPP_OTA_MAX_BAD, .Loc_f
    movi    a5, 0; s32i a5, a2, WAPP_OFF_OTA_CODE
.Loc_f:
    movi    a2, 0; retw.n
    .size mc_wapp_ota_check_code, .-mc_wapp_ota_check_code

    .align 4
    .literal_position
    .globl mc_wapp_ota_handle_http
    .type mc_wapp_ota_handle_http, @function
mc_wapp_ota_handle_http:
    /* a2=app, a3=rx, a4=rx_len, a5=now_ms, a6=http_rsp, a7=rsp_len,
     * 64(sp)=chunk_out, 68(sp)=chunk_len */
    entry   sp, 64                          /* +0=chunk_out, +4=chunk_len (+56 save) */
    l32i    a8, sp, 64; s32i a8, sp, 0
    l32i    a9, sp, 68; s32i a9, sp, 4
    movi    a8, 0; s32i a8, a7, 0; s32i a8, a9, 0

    l32i    a8, a2, WAPP_OFF_OTA_START_MS
    sub     a8, a5, a8
    movi    a9, WAPP_OTA_IDLE_MS_LIMIT
    bltu    a8, a9, .Loh_ok
    movi    a8, 0; s8i a8, a2, WAPP_OFF_OTA_ACTIVE
    movi    a2, -2; retw.n

.Loh_ok:
    l8ui    a8, a2, WAPP_OFF_OTA_PHASE
    bnez    a8, .Loh_sc

    mov     a10, a3; mov a11, a4; movi a12, .Lwa_get_sp; movi a13, 4; call8 _wa_find
    bnez    a10, .Loh_post
    movi    a11, .Lwa_ota_html; movi a12, .Lwa_ota_html_end; sub a12, a12, a11
    s32i    a12, a7, 0; mov a10, a6; call8 _wa_memcpy
    movi    a2, 1; retw.n

.Loh_post:
    mov     a10, a2; mov a11, a3; mov a12, a4; call8 mc_wapp_ota_check_code
    bnez    a10, .Loh_cok
    movi    a11, .Lwa_http_403; movi a12, .Lwa_http_403_end; sub a12, a12, a11
    s32i    a12, a7, 0; mov a10, a6; call8 _wa_memcpy
    movi    a2, 2; retw.n

.Loh_cok:
    mov     a10, a3; mov a11, a4; movi a12, .Lwa_clen; movi a13, 15; call8 _wa_find
    bltz    a10, .Loh_fb
    addi    a8, a10, 15; add a10, a3, a8; sub a11, a4, a8; call8 _wa_parse_u32
    s32i    a10, a2, WAPP_OFF_OTA_CONTENT_LEN

.Loh_fb:
    mov     a10, a3; mov a11, a4; movi a12, .Lwa_crlf2; movi a13, 4; call8 _wa_find
    bltz    a10, .Loh_none
    addi    a8, a10, 4; add a3, a3, a8; sub a4, a4, a8
    movi    a8, 1; s8i a8, a2, WAPP_OFF_OTA_PHASE
    movi    a8, 0; s32i a8, a2, WAPP_OFF_OTA_RX_BYTES

.Loh_sc:
    beqz    a4, .Loh_cd
    l32i    a10, sp, 0; mov a11, a3; mov a12, a4; call8 _wa_memcpy
    l32i    a8, sp, 4; s32i a4, a8, 0
    l32i    a8, a2, WAPP_OFF_OTA_RX_BYTES; add a8, a8, a4; s32i a8, a2, WAPP_OFF_OTA_RX_BYTES

.Loh_cd:
    l32i    a8, a2, WAPP_OFF_OTA_RX_BYTES
    l32i    a9, a2, WAPP_OFF_OTA_CONTENT_LEN
    beqz    a9, .Loh_more
    bltu    a8, a9, .Loh_more
    movi    a11, .Lwa_http_200_ok; movi a12, .Lwa_http_200_ok_end; sub a12, a12, a11
    s32i    a12, a7, 0; mov a10, a6; call8 _wa_memcpy
    movi    a8, 1; s32i a8, a2, WAPP_OFF_OTA_DONE_OK
    movi    a8, 0; s8i a8, a2, WAPP_OFF_OTA_PHASE
    movi    a2, 4; retw.n

.Loh_more:
    movi    a2, 3; retw.n
.Loh_none:
    movi    a2, 0; retw.n
    .size mc_wapp_ota_handle_http, .-mc_wapp_ota_handle_http

/* ============================================================================
 * 2. HTTP TimeFetch Client
 * ============================================================================ */
    .section .text.mc_wapp_timefetch, "ax", @progbits
    .align 4
    .literal_position
    .globl mc_wapp_timefetch_build_req
    .type mc_wapp_timefetch_build_req, @function
mc_wapp_timefetch_build_req:
    entry   sp, 32
    mov     a10, a5; movi a11, .Lwa_get_time; movi a12, 10; call8 _wa_memcpy
    movi    a6, .Lwa_hex
    movi    a7, 0
.Ltf_h:
    add     a8, a2, a7; l8ui a9, a8, 0
    srli    a10, a9, 4; add a10, a6, a10; l8ui a10, a10, 0
    extui   a9, a9, 0, 4; add a9, a6, a9; l8ui a9, a9, 0
    slli    a11, a7, 1; addi a11, a11, 10; add a11, a5, a11
    s8i     a10, a11, 0; s8i a9, a11, 1
    addi    a7, a7, 1; bltui a7, 8, .Ltf_h

    addi    a10, a5, 26; movi a11, .Lwa_http_host; movi a12, 17; call8 _wa_memcpy
    addi    a10, a5, 43; mov a11, a3; mov a12, a4; call8 _wa_memcpy
    addi    a10, a5, 43; add a10, a10, a4; movi a11, .Lwa_crlf2; movi a12, 4; call8 _wa_memcpy
    addi    a2, a4, 47
    retw.n
    .size mc_wapp_timefetch_build_req, .-mc_wapp_timefetch_build_req

    .align 4
    .literal_position
    .globl mc_wapp_timefetch_parse_rsp
    .type mc_wapp_timefetch_parse_rsp, @function
mc_wapp_timefetch_parse_rsp:
    entry   sp, 32
    mov     a10, a2; mov a11, a3; movi a12, .Lwa_200_sp; movi a13, 5; call8 _wa_find
    bltz    a10, .Ltfp_e
    mov     a10, a2; mov a11, a3; movi a12, .Lwa_crlf2; movi a13, 4; call8 _wa_find
    bltz    a10, .Ltfp_e
    addi    a6, a10, 4
    sub     a7, a3, a6
    movi    a8, 85; bltu a7, a8, .Ltfp_e
    mov     a10, a4; add a11, a2, a6; movi a12, 85; call8 _wa_memcpy
    movi    a2, 85; retw.n
.Ltfp_e:
    movi    a2, -1; retw.n
    .size mc_wapp_timefetch_parse_rsp, .-mc_wapp_timefetch_parse_rsp

/* ============================================================================
 * 3. HTTP FwStream Delta Client
 * ============================================================================ */
    .section .text.mc_wapp_fwstream, "ax", @progbits
    .align 4
    .literal_position
    .globl mc_wapp_fwstream_build_req
    .type mc_wapp_fwstream_build_req, @function
mc_wapp_fwstream_build_req:
    entry   sp, 32
    mov     a10, a6;      movi a11, .Lwa_get_sp;    movi a12, 4;  call8 _wa_memcpy
    addi    a10, a6, 4;   mov  a11, a2;             mov  a12, a3; call8 _wa_memcpy
    addi    a10, a6, 4;   add  a10, a10, a3; movi a11, .Lwa_http_host; movi a12, 17; call8 _wa_memcpy
    addi    a10, a6, 21;  add  a10, a10, a3; mov  a11, a4; mov a12, a5; call8 _wa_memcpy
    addi    a10, a6, 21;  add  a10, a10, a3; add a10, a10, a5; movi a11, .Lwa_crlf2; movi a12, 4; call8 _wa_memcpy
    add     a2, a3, a5; addi a2, a2, 25
    retw.n
    .size mc_wapp_fwstream_build_req, .-mc_wapp_fwstream_build_req

    .align 4
    .literal_position
    .globl mc_wapp_fwstream_feed
    .type mc_wapp_fwstream_feed, @function
mc_wapp_fwstream_feed:
    entry   sp, 32
    l8ui    a6, a2, WAPP_OFF_FS_HDR_DONE
    bnez    a6, .Lfs_b
    mov     a10, a3; mov a11, a4; movi a12, .Lwa_200_sp; movi a13, 5; call8 _wa_find
    bltz    a10, .Lfs_e
    mov     a10, a3; mov a11, a4; movi a12, .Lwa_clen; movi a13, 15; call8 _wa_find
    bltz    a10, .Lfs_cr
    addi    a6, a10, 15; add a10, a3, a6; sub a11, a4, a6; call8 _wa_parse_u32
    s32i    a10, a2, WAPP_OFF_FS_CONTENT_LEN
.Lfs_cr:
    mov     a10, a3; mov a11, a4; movi a12, .Lwa_crlf2; movi a13, 4; call8 _wa_find
    bltz    a10, .Lfs_e
    addi    a6, a10, 4; add a3, a3, a6; sub a4, a4, a6
    movi    a6, 1; s8i a6, a2, WAPP_OFF_FS_HDR_DONE
    movi    a6, 0; s32i a6, a2, WAPP_OFF_FS_RX_BYTES
.Lfs_b:
    beqz    a4, .Lfs_z
    mov     a10, a5; mov a11, a3; mov a12, a4; call8 _wa_memcpy
    l32i    a6, a2, WAPP_OFF_FS_RX_BYTES; add a6, a6, a4; s32i a6, a2, WAPP_OFF_FS_RX_BYTES
.Lfs_z:
    mov     a2, a4; retw.n
.Lfs_e:
    movi    a2, -1; retw.n
    .size mc_wapp_fwstream_feed, .-mc_wapp_fwstream_feed

/* ============================================================================
 * 4. MQTT Observer Helpers
 * ============================================================================ */
    .section .text.mc_wapp_mqtt, "ax", @progbits
    .align 4
    .literal_position
    .globl mc_wapp_mqtt_backoff_ms
    .type mc_wapp_mqtt_backoff_ms, @function
mc_wapp_mqtt_backoff_ms:
    entry   sp, 16
    movi    a3, WAPP_MQTT_BACKOFF_MIN_MS
    beqz    a2, .Lmb_r
    addi    a2, a2, -1
    movi    a4, 5
    bgeu    a4, a2, .Lmb_sh
    mov     a2, a4
.Lmb_sh:
    ssl     a2
    sll     a3, a3
    movi    a4, WAPP_MQTT_BACKOFF_MAX_MS
    bgeu    a4, a3, .Lmb_r
    mov     a3, a4
.Lmb_r:
    mov     a2, a3; retw.n
    .size mc_wapp_mqtt_backoff_ms, .-mc_wapp_mqtt_backoff_ms

    .align 4
    .globl mc_wapp_mqtt_build_pingreq
    .type mc_wapp_mqtt_build_pingreq, @function
mc_wapp_mqtt_build_pingreq:
    entry   sp, 16
    movi    a3, 0xC0; s8i a3, a2, 0
    movi    a3, 0;    s8i a3, a2, 1
    movi    a2, 2; retw.n
    .size mc_wapp_mqtt_build_pingreq, .-mc_wapp_mqtt_build_pingreq

    .align 4
    .globl mc_wapp_mqtt_check_connack
    .type mc_wapp_mqtt_check_connack, @function
mc_wapp_mqtt_check_connack:
    entry   sp, 16
    bltui   a3, 4, .Lmc_n
    l8ui    a4, a2, 0; movi a5, 0x20; bne a4, a5, .Lmc_n
    l8ui    a4, a2, 1; bnei a4, 0x02, .Lmc_n
    l8ui    a4, a2, 3; bnez a4, .Lmc_n
    movi    a2, 1; retw.n
.Lmc_n:
    movi    a2, 0; retw.n
    .size mc_wapp_mqtt_check_connack, .-mc_wapp_mqtt_check_connack

    .align 4
    .globl mc_wapp_mqtt_build_connect_jwt
    .type mc_wapp_mqtt_build_connect_jwt, @function
mc_wapp_mqtt_build_connect_jwt:
    /* a2=prv64, a3=pub32, a4=cid, a5=cid_len, a6=host, a7=host_len,
     * 640(sp)=now_sec, 644(sp)=out, 648(sp)=out_cap */
    /* sp+0..63=cid_cstr, +64..127=host_cstr, +128..575=jwt_cstr, +576=now_sec, +580=out, +584=out_cap (+52 save) */
    entry   sp, 640
    movi    a8, 640; add a8, sp, a8
    l32i    a9, a8, 0                       /* now_sec */
    l32i    a10, a8, 4                      /* out */
    l32i    a11, a8, 8                      /* out_cap */
    movi    a8, 576; add a8, sp, a8
    s32i    a9, a8, 0
    s32i    a10, a8, 4
    s32i    a11, a8, 8

    /* NUL-terminate cid at sp+0 */
    movi    a8, 63; bgeu a8, a5, .Lmj_c1; mov a5, a8
.Lmj_c1:
    mov     a10, sp; mov a11, a4; mov a12, a5; call8 _wa_memcpy
    add     a8, sp, a5; movi a9, 0; s8i a9, a8, 0

    /* NUL-terminate host at sp+64 */
    movi    a8, 63; bgeu a8, a7, .Lmj_h1; mov a7, a8
.Lmj_h1:
    addi    a10, sp, 64; mov a11, a6; mov a12, a7; call8 _wa_memcpy
    addi    a8, sp, 64; add a8, a8, a7; movi a9, 0; s8i a9, a8, 0

    /* Xtensa mc_jwt_build_ed25519(prv64, pub32, aud_cstr, iat_sec, out, out_cap) */
    movi    a8, 576; add a8, sp, a8
    l32i    a13, a8, 0                      /* now_sec */
    mov     a10, a2; mov a11, a3; addi a12, sp, 64
    movi    a14, 128; add a14, sp, a14      /* jwt_cstr */
    movi    a15, 444
    call8   mc_jwt_build_ed25519
    beqz    a10, .Lmj_zero
    movi    a8, 128; add a8, sp, a8; add a8, a8, a10; movi a9, 0; s8i a9, a8, 0

    /* Xtensa mc_mqtt_encode_connect(const MqttConnectOpts *opts, u8 *out, u32 out_cap)
     * Build 44B MqttConnectOpts in sp+0..43 (reusing cid_cstr area since a4/a5 have cid/len!) */
    s32i    a4, sp, 0                       /* client_id */
    s32i    a5, sp, 4                       /* client_id_len */
    s32i    a4, sp, 8                       /* user = cid */
    s32i    a5, sp, 12                      /* user_len */
    movi    a9, 128; add a9, sp, a9
    s32i    a9, sp, 16                      /* pass = jwt */
    s32i    a10, sp, 20                     /* pass_len = jwt_len */
    movi    a9, 0
    s32i    a9, sp, 24                      /* will_topic = NULL */
    s32i    a9, sp, 28
    s32i    a9, sp, 32
    s32i    a9, sp, 36
    movi    a9, 30
    s32i    a9, sp, 40                      /* keepalive=30, will_qos=0, will_retain=0 */

    movi    a8, 576; add a8, sp, a8
    l32i    a11, a8, 4                      /* out */
    l32i    a12, a8, 8                      /* out_cap */
    mov     a10, sp                         /* opts */
    call8   mc_mqtt_encode_connect
    mov     a2, a10
    retw.n
.Lmj_zero:
    movi    a2, 0
    retw.n
    .size mc_wapp_mqtt_build_connect_jwt, .-mc_wapp_mqtt_build_connect_jwt

/* ============================================================================
 * 5. TCP Companion Framing + 6. ESP-NOW Bridge Glue
 * ============================================================================ */
    .section .text.mc_wapp_comp, "ax", @progbits
    .align 4
    .globl mc_wapp_comp_wrap_tx
    .type mc_wapp_comp_wrap_tx, @function
mc_wapp_comp_wrap_tx:
    entry   sp, 32
    movi    a5, '>'; s8i a5, a4, 0
    s8i     a3, a4, 1
    srli    a5, a3, 8; s8i a5, a4, 2
    addi    a10, a4, 3; mov a11, a2; mov a12, a3; call8 _wa_memcpy
    addi    a2, a3, 3
    retw.n
    .size mc_wapp_comp_wrap_tx, .-mc_wapp_comp_wrap_tx

    .align 4
    .globl mc_wapp_comp_unwrap_rx
    .type mc_wapp_comp_unwrap_rx, @function
mc_wapp_comp_unwrap_rx:
    entry   sp, 32
    bltui   a3, 3, .Lcu_e
    l8ui    a6, a2, 0; movi a7, '<'; bne a6, a7, .Lcu_e
    l8ui    a6, a2, 1; l8ui a7, a2, 2; slli a7, a7, 8; or a6, a6, a7
    addi    a7, a6, 3; bltu a3, a7, .Lcu_e
    bltu    a5, a6, .Lcu_e
    mov     a10, a4; addi a11, a2, 3; mov a12, a6; call8 _wa_memcpy
    mov     a2, a6; retw.n
.Lcu_e:
    movi    a2, -1; retw.n
    .size mc_wapp_comp_unwrap_rx, .-mc_wapp_comp_unwrap_rx

    .section .text.mc_wapp_espnow_bridge, "ax", @progbits
    .align 4
    .literal_position
    .globl mc_wapp_espnow_tx_bridge
    .type mc_wapp_espnow_tx_bridge, @function
mc_wapp_espnow_tx_bridge:
    entry   sp, 32
    movi    a10, .Lwa_bcast
    mov     a11, a2
    mov     a12, a3
    mov     a13, a4
    mov     a14, a5
    call8   mc_wifi_wrap_espnow
    mov     a2, a10
    retw.n
    .size mc_wapp_espnow_tx_bridge, .-mc_wapp_espnow_tx_bridge

    .align 4
    .globl mc_wapp_espnow_rx_bridge
    .type mc_wapp_espnow_rx_bridge, @function
mc_wapp_espnow_rx_bridge:
    entry   sp, 32
    mov     a10, a2; mov a11, a3; mov a12, a4; mov a13, a5; mov a14, a6
    call8   mc_wifi_unwrap_espnow
    mov     a2, a10
    retw.n
    .size mc_wapp_espnow_rx_bridge, .-mc_wapp_espnow_rx_bridge
