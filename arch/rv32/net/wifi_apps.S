/* ============================================================================
 * MeshCore Pure Assembly (RISC-V RV32IMAC, ILP32)
 * All 7 MeshCore Wi-Fi Applications (~2.0 KB):
 *   1. Wi-Fi OTA HTTP Server (GET /, POST /update?code=, 3-strike lock, 15m idle)
 *   2. HTTP TimeFetch Client (GET /time/<hex16> -> 85B Ed25519 token)
 *   3. HTTP FwStream Client (GET <path> -> Content-Length + streaming chunks)
 *   4. MQTT Observer Helpers (Ed25519 JWT CONNECT, CONNACK, PINGREQ, backoff)
 *   5. TCP Companion Framing ('<' / '>' + u16 LE length)
 *   6. ESP-NOW Bridge Wrap/Unwrap glue
 *   7. Shared WifiAppState management
 * ============================================================================ */
#include "wifi_consts.inc"

    .section .rodata.wifi_apps, "a", @progbits
    .balign 4
.Lwa_hex:
    .ascii "0123456789abcdef"
.Lwa_get_time:
    .ascii "GET /time/"                    /* 10 */
.Lwa_http_host:
    .ascii " HTTP/1.0\r\nHost: "           /* 17 */
.Lwa_crlf2:
    .ascii "\r\n\r\n"                      /* 4 */
.Lwa_get_sp:
    .ascii "GET "                          /* 4 */
.Lwa_code_eq:
    .ascii "code="                         /* 5 */
.Lwa_clen:
    .ascii "Content-Length:"               /* 15 */
.Lwa_200_sp:
    .ascii " 200 "                         /* 5 */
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
    .type _wa_memcpy, @function
_wa_memcpy:
    beqz    a2, .Lwamc_d
    lbu     t0, 0(a1); sb t0, 0(a0)
    addi    a0, a0, 1; addi a1, a1, 1; addi a2, a2, -1
    j       _wa_memcpy
.Lwamc_d:
    ret

    /* _wa_find(a0=hay, a1=hlen, a2=needle, a3=nlen) -> i32 offset or -1 */
    .type _wa_find, @function
_wa_find:
    bltu    a1, a3, .Lwaf_no
    sub     t0, a1, a3
    li      t1, 0
.Lwaf_o:
    bgtu    t1, t0, .Lwaf_no
    li      t2, 0
.Lwaf_i:
    bgeu    t2, a3, .Lwaf_hit
    add     t3, a0, t1; add t3, t3, t2; lbu t4, 0(t3)
    add     t5, a2, t2; lbu t6, 0(t5)
    bne     t4, t6, .Lwaf_nx
    addi    t2, t2, 1; j .Lwaf_i
.Lwaf_nx:
    addi    t1, t1, 1; j .Lwaf_o
.Lwaf_hit:
    mv      a0, t1
    ret
.Lwaf_no:
    li      a0, -1
    ret

    /* _wa_parse_u32(a0=str, a1=max_len) -> u32 val (skips leading spaces) */
    .type _wa_parse_u32, @function
_wa_parse_u32:
    li      t0, 0
    li      t1, 0
.Lwap_sp:
    bgeu    t1, a1, .Lwap_d
    add     t2, a0, t1; lbu t3, 0(t2)
    li      t4, ' '; bne t3, t4, .Lwap_dig
    addi    t1, t1, 1; j .Lwap_sp
.Lwap_dig:
    bgeu    t1, a1, .Lwap_d
    add     t2, a0, t1; lbu t3, 0(t2)
    addi    t3, t3, -'0'
    li      t4, 10; bgeu t3, t4, .Lwap_d
    slli    t4, t0, 3
    slli    t5, t0, 1
    add     t0, t4, t5
    add     t0, t0, t3
    addi    t1, t1, 1
    j       .Lwap_dig
.Lwap_d:
    mv      a0, t0
    ret

/* ============================================================================
 * void mc_wapp_init(WifiAppState *app)
 * ============================================================================ */
    .section .text.mc_wapp_init, "ax", @progbits
    .globl mc_wapp_init
    .type mc_wapp_init, @function
mc_wapp_init:
    li      t0, 0
.Lwi_z:
    add     t1, a0, t0
    sw      zero, 0(t1)
    addi    t0, t0, 4
    li      t2, WAPP_STATE_SIZE
    bltu    t0, t2, .Lwi_z
    li      t0, 0xFF
    sb      t0, WAPP_OFF_OTA_SOCK(a0)
    sb      t0, WAPP_OFF_BROKER0 + BRK_OFF_SOCK(a0)
    sb      t0, WAPP_OFF_BROKER1 + BRK_OFF_SOCK(a0)
    sb      t0, WAPP_OFF_TF_SOCK(a0)
    sb      t0, WAPP_OFF_FS_SOCK(a0)
    sb      t0, WAPP_OFF_COMP_LISTEN_SOCK(a0)
    sb      t0, WAPP_OFF_COMP_CLI_SOCK(a0)
    ret
    .size mc_wapp_init, .-mc_wapp_init

/* ============================================================================
 * 1. Wi-Fi OTA HTTP Server (`start ota`)
 *   void mc_wapp_ota_start(WifiAppState *app, u32 code, u32 now_ms)
 *   u32  mc_wapp_ota_check_code(WifiAppState *app, const u8 *req, u32 req_len)
 *   i32  mc_wapp_ota_handle_http(app, rx, rx_len, now_ms,
 *                                http_rsp, rsp_len, chunk_out, chunk_len)
 *     Returns: -2=timeout, 0=none, 1=html_sent, 2=403_bad_code,
 *              3=chunk_ready, 4=upload_complete_200
 * ============================================================================ */
    .section .text.mc_wapp_ota, "ax", @progbits
    .globl mc_wapp_ota_start
    .type mc_wapp_ota_start, @function
mc_wapp_ota_start:
    sw      a1, WAPP_OFF_OTA_CODE(a0)
    sb      zero, WAPP_OFF_OTA_BAD(a0)
    li      t0, 1
    sb      t0, WAPP_OFF_OTA_ACTIVE(a0)
    sb      zero, WAPP_OFF_OTA_PHASE(a0)
    sw      a2, WAPP_OFF_OTA_START_MS(a0)
    sw      zero, WAPP_OFF_OTA_CONTENT_LEN(a0)
    sw      zero, WAPP_OFF_OTA_RX_BYTES(a0)
    sw      zero, WAPP_OFF_OTA_DONE_OK(a0)
    ret
    .size mc_wapp_ota_start, .-mc_wapp_ota_start

    .globl mc_wapp_ota_check_code
    .type mc_wapp_ota_check_code, @function
mc_wapp_ota_check_code:
    addi    sp, sp, -32
    sw      ra, 28(sp)
    sw      s0, 24(sp)
    sw      s1, 20(sp)
    sw      s2, 16(sp)
    mv      s0, a0; mv s1, a1; mv s2, a2

    lw      t0, WAPP_OFF_OTA_CODE(s0)
    beqz    t0, .Loc_fail

    mv      a0, s1; mv a1, s2; la a2, .Lwa_code_eq; li a3, 5
    call    _wa_find
    bltz    a0, .Loc_bad

    addi    t0, a0, 5
    add     a0, s1, t0
    sub     a1, s2, t0
    call    _wa_parse_u32
    lw      t0, WAPP_OFF_OTA_CODE(s0)
    bne     a0, t0, .Loc_bad
    li      a0, 1
    j       .Loc_ret

.Loc_bad:
    lbu     t0, WAPP_OFF_OTA_BAD(s0)
    addi    t0, t0, 1
    sb      t0, WAPP_OFF_OTA_BAD(s0)
    li      t1, WAPP_OTA_MAX_BAD
    bltu    t0, t1, .Loc_fail
    sw      zero, WAPP_OFF_OTA_CODE(s0)     /* Lock after 3 wrong codes */
.Loc_fail:
    li      a0, 0
.Loc_ret:
    lw      s2, 16(sp)
    lw      s1, 20(sp)
    lw      s0, 24(sp)
    lw      ra, 28(sp)
    addi    sp, sp, 32
    ret
    .size mc_wapp_ota_check_code, .-mc_wapp_ota_check_code

    .globl mc_wapp_ota_handle_http
    .type mc_wapp_ota_handle_http, @function
mc_wapp_ota_handle_http:
    /* a0=app, a1=rx, a2=rx_len, a3=now_ms, a4=http_rsp, a5=rsp_len, a6=chunk_out, a7=chunk_len */
    addi    sp, sp, -48
    sw      ra, 44(sp)
    sw      s0, 40(sp)
    sw      s1, 36(sp)
    sw      s2, 32(sp)
    sw      s3, 28(sp)
    sw      s4, 24(sp)
    sw      s5, 20(sp)
    sw      s6, 16(sp)

    mv      s0, a0; mv s1, a1; mv s2, a2
    mv      s3, a4; mv s4, a5; mv s5, a6; mv s6, a7
    sw      zero, 0(s4)
    sw      zero, 0(s6)

    /* Idle timeout check (15 min = 900000 ms) */
    lw      t0, WAPP_OFF_OTA_START_MS(s0)
    sub     t1, a3, t0
    li      t2, WAPP_OTA_IDLE_MS_LIMIT
    bltu    t1, t2, .Loh_ok_tm
    sb      zero, WAPP_OFF_OTA_ACTIVE(s0)
    li      a0, -2
    j       .Loh_ret

.Loh_ok_tm:
    lbu     t0, WAPP_OFF_OTA_PHASE(s0)
    bnez    t0, .Loh_stream_chunk

    /* Phase 0: HTTP request line + headers */
    mv      a0, s1; mv a1, s2; la a2, .Lwa_get_sp; li a3, 4
    call    _wa_find
    bnez    a0, .Loh_post

    /* GET / -> serve upload HTML page */
    la      a1, .Lwa_ota_html
    la      t0, .Lwa_ota_html_end
    sub     t0, t0, a1
    sw      t0, 0(s4)
    mv      a0, s3; mv a2, t0; call _wa_memcpy
    li      a0, 1
    j       .Loh_ret

.Loh_post:
    mv      a0, s0; mv a1, s1; mv a2, s2
    call    mc_wapp_ota_check_code
    bnez    a0, .Loh_code_ok
    la      a1, .Lwa_http_403
    la      t0, .Lwa_http_403_end
    sub     t0, t0, a1
    sw      t0, 0(s4)
    mv      a0, s3; mv a2, t0; call _wa_memcpy
    li      a0, 2
    j       .Loh_ret

.Loh_code_ok:
    /* Parse Content-Length if present */
    mv      a0, s1; mv a1, s2; la a2, .Lwa_clen; li a3, 15
    call    _wa_find
    bltz    a0, .Loh_find_body
    addi    t0, a0, 15
    add     a0, s1, t0
    sub     a1, s2, t0
    call    _wa_parse_u32
    sw      a0, WAPP_OFF_OTA_CONTENT_LEN(s0)

.Loh_find_body:
    mv      a0, s1; mv a1, s2; la a2, .Lwa_crlf2; li a3, 4
    call    _wa_find
    bltz    a0, .Loh_none
    addi    t0, a0, 4
    add     s1, s1, t0
    sub     s2, s2, t0
    li      t0, 1
    sb      t0, WAPP_OFF_OTA_PHASE(s0)
    sw      zero, WAPP_OFF_OTA_RX_BYTES(s0)

.Loh_stream_chunk:
    beqz    s2, .Loh_chk_done
    mv      a0, s5; mv a1, s1; mv a2, s2; call _wa_memcpy
    sw      s2, 0(s6)
    lw      t0, WAPP_OFF_OTA_RX_BYTES(s0)
    add     t0, t0, s2
    sw      t0, WAPP_OFF_OTA_RX_BYTES(s0)

.Loh_chk_done:
    lw      t0, WAPP_OFF_OTA_RX_BYTES(s0)
    lw      t1, WAPP_OFF_OTA_CONTENT_LEN(s0)
    beqz    t1, .Loh_more
    bltu    t0, t1, .Loh_more
    /* Complete! Send 200 OK */
    la      a1, .Lwa_http_200_ok
    la      t0, .Lwa_http_200_ok_end
    sub     t0, t0, a1
    sw      t0, 0(s4)
    mv      a0, s3; mv a2, t0; call _wa_memcpy
    li      t0, 1
    sw      t0, WAPP_OFF_OTA_DONE_OK(s0)
    sb      zero, WAPP_OFF_OTA_PHASE(s0)
    li      a0, 4
    j       .Loh_ret

.Loh_more:
    li      a0, 3
    j       .Loh_ret
.Loh_none:
    li      a0, 0
.Loh_ret:
    lw      s6, 16(sp)
    lw      s5, 20(sp)
    lw      s4, 24(sp)
    lw      s3, 28(sp)
    lw      s2, 32(sp)
    lw      s1, 36(sp)
    lw      s0, 40(sp)
    lw      ra, 44(sp)
    addi    sp, sp, 48
    ret
    .size mc_wapp_ota_handle_http, .-mc_wapp_ota_handle_http

/* ============================================================================
 * 2. HTTP TimeFetch Client (`GET /time/<hex16>` -> 85-byte signed token)
 * ============================================================================ */
    .section .text.mc_wapp_timefetch, "ax", @progbits
    .globl mc_wapp_timefetch_build_req
    .type mc_wapp_timefetch_build_req, @function
mc_wapp_timefetch_build_req:
    /* a0=nonce8, a1=host, a2=host_len, a3=out -> u32 len */
    addi    sp, sp, -32
    sw      ra, 28(sp)
    sw      s0, 24(sp)
    sw      s1, 20(sp)
    sw      s2, 16(sp)
    sw      s3, 12(sp)
    mv      s0, a0; mv s1, a1; mv s2, a2; mv s3, a3

    mv      a0, s3; la a1, .Lwa_get_time; li a2, 10; call _wa_memcpy
    /* Encode 8 nonce bytes -> 16 lower-hex chars at s3+10 */
    la      t4, .Lwa_hex
    li      t0, 0
.Ltf_hex:
    add     t1, s0, t0; lbu t2, 0(t1)
    srli    t3, t2, 4; add t3, t4, t3; lbu t3, 0(t3)
    andi    t2, t2, 15; add t2, t4, t2; lbu t2, 0(t2)
    slli    t5, t0, 1; addi t5, t5, 10; add t5, s3, t5
    sb      t3, 0(t5); sb t2, 1(t5)
    addi    t0, t0, 1
    li      t1, 8; bltu t0, t1, .Ltf_hex

    addi    a0, s3, 26; la a1, .Lwa_http_host; li a2, 17; call _wa_memcpy
    addi    a0, s3, 43; mv a1, s1; mv a2, s2; call _wa_memcpy
    addi    t0, s2, 43
    add     a0, s3, t0; la a1, .Lwa_crlf2; li a2, 4; call _wa_memcpy
    addi    a0, s2, 47

    lw      s3, 12(sp)
    lw      s2, 16(sp)
    lw      s1, 20(sp)
    lw      s0, 24(sp)
    lw      ra, 28(sp)
    addi    sp, sp, 32
    ret
    .size mc_wapp_timefetch_build_req, .-mc_wapp_timefetch_build_req

    .globl mc_wapp_timefetch_parse_rsp
    .type mc_wapp_timefetch_parse_rsp, @function
mc_wapp_timefetch_parse_rsp:
    /* a0=rsp, a1=rsp_len, a2=out_tok85 -> 85 or -1 */
    addi    sp, sp, -32
    sw      ra, 28(sp)
    sw      s0, 24(sp)
    sw      s1, 20(sp)
    sw      s2, 16(sp)
    mv      s0, a0; mv s1, a1; mv s2, a2

    mv      a0, s0; mv a1, s1; la a2, .Lwa_200_sp; li a3, 5; call _wa_find
    bltz    a0, .Ltfp_err
    mv      a0, s0; mv a1, s1; la a2, .Lwa_crlf2; li a3, 4; call _wa_find
    bltz    a0, .Ltfp_err
    addi    t0, a0, 4
    sub     t1, s1, t0
    li      t2, 85
    bltu    t1, t2, .Ltfp_err
    mv      a0, s2; add a1, s0, t0; li a2, 85; call _wa_memcpy
    li      a0, 85
    j       .Ltfp_ret
.Ltfp_err:
    li      a0, -1
.Ltfp_ret:
    lw      s2, 16(sp)
    lw      s1, 20(sp)
    lw      s0, 24(sp)
    lw      ra, 28(sp)
    addi    sp, sp, 32
    ret
    .size mc_wapp_timefetch_parse_rsp, .-mc_wapp_timefetch_parse_rsp

/* ============================================================================
 * 3. HTTP FwStream Delta Client
 * ============================================================================ */
    .section .text.mc_wapp_fwstream, "ax", @progbits
    .globl mc_wapp_fwstream_build_req
    .type mc_wapp_fwstream_build_req, @function
mc_wapp_fwstream_build_req:
    /* a0=path, a1=path_len, a2=host, a3=host_len, a4=out -> len */
    addi    sp, sp, -32
    sw      ra, 28(sp)
    sw      s0, 24(sp)
    sw      s1, 20(sp)
    sw      s2, 16(sp)
    sw      s3, 12(sp)
    sw      s4, 8(sp)
    mv      s0, a0; mv s1, a1; mv s2, a2; mv s3, a3; mv s4, a4

    mv      a0, s4; la a1, .Lwa_get_sp; li a2, 4; call _wa_memcpy
    addi    a0, s4, 4; mv a1, s0; mv a2, s1; call _wa_memcpy
    addi    t0, s1, 4
    add     a0, s4, t0; la a1, .Lwa_http_host; li a2, 17; call _wa_memcpy
    addi    t0, s1, 21
    add     a0, s4, t0; mv a1, s2; mv a2, s3; call _wa_memcpy
    add     t0, s1, s3
    addi    t0, t0, 21
    add     a0, s4, t0; la a1, .Lwa_crlf2; li a2, 4; call _wa_memcpy
    add     a0, s1, s3
    addi    a0, a0, 25

    lw      s4, 8(sp)
    lw      s3, 12(sp)
    lw      s2, 16(sp)
    lw      s1, 20(sp)
    lw      s0, 24(sp)
    lw      ra, 28(sp)
    addi    sp, sp, 32
    ret
    .size mc_wapp_fwstream_build_req, .-mc_wapp_fwstream_build_req

    .globl mc_wapp_fwstream_feed
    .type mc_wapp_fwstream_feed, @function
mc_wapp_fwstream_feed:
    /* a0=app, a1=rx, a2=rx_len, a3=chunk_out -> i32 bytes written or -1 */
    addi    sp, sp, -32
    sw      ra, 28(sp)
    sw      s0, 24(sp)
    sw      s1, 20(sp)
    sw      s2, 16(sp)
    sw      s3, 12(sp)
    mv      s0, a0; mv s1, a1; mv s2, a2; mv s3, a3

    lbu     t0, WAPP_OFF_FS_HDR_DONE(s0)
    bnez    t0, .Lfs_body

    mv      a0, s1; mv a1, s2; la a2, .Lwa_200_sp; li a3, 5; call _wa_find
    bltz    a0, .Lfs_err
    mv      a0, s1; mv a1, s2; la a2, .Lwa_clen; li a3, 15; call _wa_find
    bltz    a0, .Lfs_crlf
    addi    t0, a0, 15
    add     a0, s1, t0; sub a1, s2, t0; call _wa_parse_u32
    sw      a0, WAPP_OFF_FS_CONTENT_LEN(s0)
.Lfs_crlf:
    mv      a0, s1; mv a1, s2; la a2, .Lwa_crlf2; li a3, 4; call _wa_find
    bltz    a0, .Lfs_err
    addi    t0, a0, 4
    add     s1, s1, t0
    sub     s2, s2, t0
    li      t0, 1
    sb      t0, WAPP_OFF_FS_HDR_DONE(s0)
    sw      zero, WAPP_OFF_FS_RX_BYTES(s0)

.Lfs_body:
    beqz    s2, .Lfs_z
    mv      a0, s3; mv a1, s1; mv a2, s2; call _wa_memcpy
    lw      t0, WAPP_OFF_FS_RX_BYTES(s0)
    add     t0, t0, s2
    sw      t0, WAPP_OFF_FS_RX_BYTES(s0)
.Lfs_z:
    mv      a0, s2
    j       .Lfs_ret
.Lfs_err:
    li      a0, -1
.Lfs_ret:
    lw      s3, 12(sp)
    lw      s2, 16(sp)
    lw      s1, 20(sp)
    lw      s0, 24(sp)
    lw      ra, 28(sp)
    addi    sp, sp, 32
    ret
    .size mc_wapp_fwstream_feed, .-mc_wapp_fwstream_feed

/* ============================================================================
 * 4. MQTT Observer Helpers (backoff, PINGREQ, CONNACK, Ed25519 JWT CONNECT)
 * ============================================================================ */
    .section .text.mc_wapp_mqtt, "ax", @progbits
    .globl mc_wapp_mqtt_backoff_ms
    .type mc_wapp_mqtt_backoff_ms, @function
mc_wapp_mqtt_backoff_ms:
    /* a0 = failures -> min(10000 << min(sat_sub(failures,1), 5), 300000) */
    beqz    a0, .Lmb_0
    addi    a0, a0, -1
    li      t0, 5
    bleu    a0, t0, .Lmb_sh
    mv      a0, t0
.Lmb_sh:
    li      t1, WAPP_MQTT_BACKOFF_MIN_MS
    sll     t1, t1, a0
    li      t2, WAPP_MQTT_BACKOFF_MAX_MS
    bleu    t1, t2, .Lmb_ok
    mv      t1, t2
.Lmb_ok:
    mv      a0, t1
    ret
.Lmb_0:
    li      a0, WAPP_MQTT_BACKOFF_MIN_MS
    ret
    .size mc_wapp_mqtt_backoff_ms, .-mc_wapp_mqtt_backoff_ms

    .globl mc_wapp_mqtt_build_pingreq
    .type mc_wapp_mqtt_build_pingreq, @function
mc_wapp_mqtt_build_pingreq:
    li      t0, 0xC0; sb t0, 0(a0)
    sb      zero, 1(a0)
    li      a0, 2
    ret
    .size mc_wapp_mqtt_build_pingreq, .-mc_wapp_mqtt_build_pingreq

    .globl mc_wapp_mqtt_check_connack
    .type mc_wapp_mqtt_check_connack, @function
mc_wapp_mqtt_check_connack:
    li      t0, 4; bltu a1, t0, .Lmc_no
    lbu     t0, 0(a0); li t1, 0x20; bne t0, t1, .Lmc_no
    lbu     t0, 1(a0); li t1, 0x02; bne t0, t1, .Lmc_no
    lbu     t0, 3(a0); bnez t0, .Lmc_no
    li      a0, 1
    ret
.Lmc_no:
    li      a0, 0
    ret
    .size mc_wapp_mqtt_check_connack, .-mc_wapp_mqtt_check_connack

    /* u32 mc_wapp_mqtt_build_connect_jwt(prv64, pub32, cid, cid_len,
     *                                    host, host_len, now_sec, out, out_cap) */
    .globl mc_wapp_mqtt_build_connect_jwt
    .type mc_wapp_mqtt_build_connect_jwt, @function
mc_wapp_mqtt_build_connect_jwt:
    /* 9th arg (out_cap) at 0(sp) on entry; sp_local+0..447=jwt_buf */
    addi    sp, sp, -512
    sw      ra, 508(sp)
    sw      s0, 504(sp)
    sw      s1, 500(sp)
    sw      s2, 496(sp)
    sw      s3, 492(sp)

    lw      s3, 512(sp)                     /* out_cap */
    mv      s0, a2                          /* cid */
    mv      s1, a3                          /* cid_len */
    mv      s2, a7                          /* out */

    /* Build Ed25519 JWT at sp+0: (prv64, pub32, aud=host, aud_len, now_sec, jwt_buf, 448) */
    mv      a2, a4
    mv      a3, a5
    mv      a4, a6
    mv      a5, sp
    li      a6, 448
    call    mc_jwt_build_ed25519
    beqz    a0, .Lmj_ret

    /* mc_mqtt_encode_connect(cid, cid_len, user=cid, ulen=cid_len,
     *                        pass=jwt, plen=a0, keepalive=30, out, out_cap) */
    mv      a5, a0                          /* jwt_len */
    mv      a0, s0
    mv      a1, s1
    mv      a2, s0
    mv      a3, s1
    mv      a4, sp
    li      a6, 30
    mv      a7, s2
    addi    sp, sp, -16
    sw      s3, 0(sp)
    call    mc_mqtt_encode_connect
    addi    sp, sp, 16

.Lmj_ret:
    lw      s3, 492(sp)
    lw      s2, 496(sp)
    lw      s1, 500(sp)
    lw      s0, 504(sp)
    lw      ra, 508(sp)
    addi    sp, sp, 512
    ret
    .size mc_wapp_mqtt_build_connect_jwt, .-mc_wapp_mqtt_build_connect_jwt

/* ============================================================================
 * 5. TCP Companion Framing ('<' host->radio, '>' radio->host + u16 LE len)
 * ============================================================================ */
    .section .text.mc_wapp_comp, "ax", @progbits
    .globl mc_wapp_comp_wrap_tx
    .type mc_wapp_comp_wrap_tx, @function
mc_wapp_comp_wrap_tx:
    /* a0=frame, a1=len, a2=out -> len + 3 */
    addi    sp, sp, -16
    sw      ra, 12(sp)
    sw      s0, 8(sp)
    mv      s0, a1
    li      t0, '>'; sb t0, 0(a2)
    sb      a1, 1(a2)
    srli    t0, a1, 8; sb t0, 2(a2)
    mv      a1, a0
    addi    a0, a2, 3
    mv      a2, s0
    call    _wa_memcpy
    addi    a0, s0, 3
    lw      s0, 8(sp)
    lw      ra, 12(sp)
    addi    sp, sp, 16
    ret
    .size mc_wapp_comp_wrap_tx, .-mc_wapp_comp_wrap_tx

    .globl mc_wapp_comp_unwrap_rx
    .type mc_wapp_comp_unwrap_rx, @function
mc_wapp_comp_unwrap_rx:
    /* a0=rx, a1=rx_len, a2=out_frame, a3=out_cap -> flen or -1 */
    addi    sp, sp, -16
    sw      ra, 12(sp)
    sw      s0, 8(sp)
    li      t0, 3; bltu a1, t0, .Lcu_err
    lbu     t0, 0(a0); li t1, '<'; bne t0, t1, .Lcu_err
    lbu     t0, 1(a0); lbu t1, 2(a0); slli t1, t1, 8; or s0, t0, t1
    addi    t2, s0, 3; bltu a1, t2, .Lcu_err
    bltu    a3, s0, .Lcu_err
    addi    a1, a0, 3; mv a0, a2; mv a2, s0; call _wa_memcpy
    mv      a0, s0
    j       .Lcu_ret
.Lcu_err:
    li      a0, -1
.Lcu_ret:
    lw      s0, 8(sp)
    lw      ra, 12(sp)
    addi    sp, sp, 16
    ret
    .size mc_wapp_comp_unwrap_rx, .-mc_wapp_comp_unwrap_rx

/* ============================================================================
 * 6. ESP-NOW Bridge Broadcast Glue
 * ============================================================================ */
    .section .text.mc_wapp_espnow_bridge, "ax", @progbits
    .globl mc_wapp_espnow_tx_bridge
    .type mc_wapp_espnow_tx_bridge, @function
mc_wapp_espnow_tx_bridge:
    /* a0=src_mac6, a1=pkt_wire, a2=pkt_len, a3=out80211 -> u32 */
    mv      a4, a3
    mv      a3, a2
    mv      a2, a1
    mv      a1, a0
    la      a0, .Lwa_bcast
    tail    mc_wifi_wrap_espnow
    .size mc_wapp_espnow_tx_bridge, .-mc_wapp_espnow_tx_bridge

    .globl mc_wapp_espnow_rx_bridge
    .type mc_wapp_espnow_rx_bridge, @function
mc_wapp_espnow_rx_bridge:
    tail    mc_wifi_unwrap_espnow
    .size mc_wapp_espnow_rx_bridge, .-mc_wapp_espnow_rx_bridge
