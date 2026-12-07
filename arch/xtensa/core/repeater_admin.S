/* ============================================================================
 * MeshCore Pure Xtensa LX7 — Repeater Over-the-Air Admin Login & ACL
 * Split from arch/xtensa/core/repeater.S for modular navigation.
 * ============================================================================ */

#undef BOARD_HELTEC_V4
#undef BOARD_HELTEC_V3
#undef BOARD_HELTEC_PAPER
#undef BOARD_T3S3
#include "meshcore_consts.inc"


    .text

/* ============================================================================
 * Over-the-Air Admin Login, CLI, Status/Telemetry/MCRS REQ & Node Discover
 * ============================================================================ */
    .weak mc_pass_throttle_check
    .weak mc_mcrs_handle_cmd
    .weak mc_telem_handle_sub
    .weak mc_telem_handle_unsub
    .weak g_rptr_owner_info
    .weak mc_timeserve_handle_req
    .weak mc_ota_dispatch_active

    .section .rodata
    .align 4
.Lra_ver_nl:        .asciz "ommesh-fw 1\n"

    .text

    .align 4
    .global mc_repeater_acl_upsert
    .type mc_repeater_acl_upsert, @function
mc_repeater_acl_upsert:
    /* a2=pub32, a3=perm, a4=last_ts -> calls mc_repeater_acl_upsert_ex(..., 0) */
    entry   sp, 32
    mov     a10, a2
    mov     a11, a3
    mov     a12, a4
    movi    a13, 0
    call8   mc_repeater_acl_upsert_ex
    mov     a2, a10
    retw.n
    .size mc_repeater_acl_upsert, .-mc_repeater_acl_upsert

    .align 4
    .global mc_repeater_acl_upsert_ex
    .type mc_repeater_acl_upsert_ex, @function
mc_repeater_acl_upsert_ex:
    /* a2=pub32, a3=perm, a4=last_ts, a5=shared_login -> a2=1 ok, 0 full (#3950, #4014) */
    entry   sp, 48
    beqz    a2, .Lxrau_fail
    s32i    a5, sp, 0               /* shared_login */
    movi    a5, g_rptr_admin_cnt
    l32i    a6, a5, 0
    movi    a7, g_rptr_admin_acl
    movi    a8, 0
.Lxrau_find:
    bgeu    a8, a6, .Lxrau_add
    movi    a9, 0
1:  add     a10, a7, a9
    l8ui    a10, a10, 0
    add     a11, a2, a9
    l8ui    a11, a11, 0
    bne     a10, a11, .Lxrau_nxt
    addi    a9, a9, 1
    movi    a12, 32
    bltu    a9, a12, 1b
    /* Existing entry: shared_login must not overwrite saved entry (#4014) */
    l32i    a9, sp, 0
    beqz    a9, .Lxrau_wr
    l8ui    a10, a7, 32
    beqz    a10, .Lxrau_wr
    l8ui    a10, a7, 33
    bnez    a10, .Lxrau_wr
    s32i    a4, a7, 36
    movi    a2, 1
    retw.n
.Lxrau_nxt:
    addi    a7, a7, 40
    addi    a8, a8, 1
    j       .Lxrau_find
.Lxrau_add:
    movi    a9, 16
    bgeu    a6, a9, .Lxrau_evict
    addi    a8, a6, 1
    s32i    a8, a5, 0
    j       .Lxrau_cp
.Lxrau_evict:
    /* v1.19 (#3950, #4014): evict oldest unsaved first; shared never evicts saved; never evict admin */
    movi    a7, g_rptr_admin_acl
    movi    a8, 0
    movi    a13, 0                  /* oldest_non_admin_ptr */
    movi    a14, -1                 /* oldest_non_admin_ts */
    s32i    a13, sp, 4              /* oldest_unsaved_ptr */
    s32i    a14, sp, 8              /* oldest_unsaved_ts */
    movi    a15, 16
.Lxrau_ev_lp:
    bgeu    a8, a15, .Lxrau_ev_done
    l8ui    a9, a7, 32
    extui   a10, a9, 0, 2
    movi    a11, 3
    beq     a10, a11, .Lxrau_ev_nxt
    l32i    a11, a7, 36
    beqz    a9, .Lxrau_ev_uns
    l8ui    a10, a7, 33
    beqz    a10, .Lxrau_ev_any
.Lxrau_ev_uns:
    l32i    a12, sp, 4
    beqz    a12, .Lxrau_ev_uns_take
    l32i    a12, sp, 8
    bgeu    a11, a12, .Lxrau_ev_any
.Lxrau_ev_uns_take:
    s32i    a7, sp, 4
    s32i    a11, sp, 8
.Lxrau_ev_any:
    beqz    a13, .Lxrau_ev_take
    bgeu    a11, a14, .Lxrau_ev_nxt
.Lxrau_ev_take:
    mov     a13, a7
    mov     a14, a11
.Lxrau_ev_nxt:
    addi    a7, a7, 40
    addi    a8, a8, 1
    j       .Lxrau_ev_lp
.Lxrau_ev_done:
    l32i    a7, sp, 4
    bnez    a7, .Lxrau_cp
    l32i    a9, sp, 0
    bnez    a9, .Lxrau_fail
    beqz    a13, .Lxrau_fail
    mov     a7, a13
.Lxrau_cp:
    movi    a9, 0
2:  add     a10, a2, a9
    l8ui    a10, a10, 0
    add     a11, a7, a9
    s8i     a10, a11, 0
    addi    a9, a9, 1
    movi    a12, 32
    bltu    a9, a12, 2b
.Lxrau_wr:
    s8i     a3, a7, 32
    l32i    a9, sp, 0
    s8i     a9, a7, 33
    s32i    a4, a7, 36
    movi    a2, 1
    retw.n
.Lxrau_fail:
    movi    a2, 0
    retw.n
    .size mc_repeater_acl_upsert_ex, .-mc_repeater_acl_upsert_ex

/* u32 mc_repeater_rx_admin_pkt(NodeState *node, const Packet *pkt,
 *                              Packet *out_reply_pkt, Packet *out_ack_pkt)
 *   a2=node, a3=pkt, a4=out_reply_pkt, a5=out_ack_pkt -> 1 if handled, 0 otherwise
 *   Stack frame: 576B (locals in sp+0..520; sp+544..575 window spill):
 *     sp+0..31    secret32
 *     sp+32..215  plain_buf (184B)
 *     sp+216..375 reply_buf (160B)
 *     sp+376..483 sha256_ctx (108B)
 *     sp+488..520 locals
 */
    .align 4
    .global mc_repeater_rx_admin_pkt
    .type mc_repeater_rx_admin_pkt, @function
mc_repeater_rx_admin_pkt:
    entry   sp, 576
    beqz    a2, .Lxrap_ret0
    beqz    a3, .Lxrap_ret0
    beqz    a4, 1f
    movi    a8, 0; s16i a8, a4, PKT_OFF_PAYLOAD_LEN
1:  beqz    a5, 2f
    movi    a8, 0; s16i a8, a5, PKT_OFF_PAYLOAD_LEN
2:
    l8ui    a8, a3, PKT_OFF_HEADER
    extui   a8, a8, MC_PH_TYPE_SHIFT, 4
    movi    a9, MC_PT_ANON_REQ; beq a8, a9, .Lxrap_anon
    movi    a9, MC_PT_TXT_MSG;  beq a8, a9, .Lxrap_txt
    movi    a9, MC_PT_REQ;      beq a8, a9, .Lxrap_req
    movi    a9, MC_PT_CONTROL;  beq a8, a9, .Lxrap_ctrl
    j       .Lxrap_ret0

/* --- ANON_REQ admin login & direct ANON_REQ_TYPE_{REGIONS,OWNER,BASIC} --- */
.Lxrap_anon:
    l16ui   a6, a3, PKT_OFF_PAYLOAD_LEN
    movi    a8, 51; bltu a6, a8, .Lxrap_ret0
    movi    a8, MC_MAX_PACKET_PAYLOAD; bltu a8, a6, .Lxrap_ret0
    l8ui    a8, a3, PKT_OFF_PAYLOAD
    l8ui    a9, a2, NODE_OFF_PUB_KEY
    bne     a8, a9, .Lxrap_ret0

    addi    a10, a2, NODE_OFF_PRV_KEY
    addi    a11, a3, (PKT_OFF_PAYLOAD + 1)
    mov     a12, sp
    call8   mc_ed25519_key_exchange
    beqz    a10, .Lxrap_ret0

    mov     a10, sp
    addi    a11, sp, 32
    addi    a12, a3, (PKT_OFF_PAYLOAD + 33)
    addi    a13, a6, -33
    call8   mc_mac_then_decrypt
    movi    a8, 5
    blt     a10, a8, .Lxrap_ret0    /* signed check! */
    mov     a6, a10                 /* save dec_len */
    addi    a7, sp, 32

    /* Direct ANON_REQ_TYPE_REGIONS (1) / OWNER (2) / BASIC (3) / TIME (0x1E) */
    l8ui    a8, a7, 4
    movi    a9, ANON_REQ_TYPE_TIME
    bne     a8, a9, 10f
    movi    a9, mc_timeserve_handle_req
    beqz    a9, .Lxrap_ret0
    mov     a10, a2; mov a11, a3; mov a12, sp; mov a13, a7; mov a14, a6; mov a15, a4
    callx8  a9
    beqz    a10, .Lxrap_ret0
    j       .Lxrap_ret1
10: movi    a9, ANON_REQ_TYPE_REGIONS; beq a8, a9, .Lxrap_anon_q
    movi    a9, ANON_REQ_TYPE_OWNER;   beq a8, a9, .Lxrap_anon_q
    movi    a9, ANON_REQ_TYPE_BASIC;   beq a8, a9, .Lxrap_anon_q

    /* Password login path */
    add     a9, a7, a6; movi a10, 0; s8i a10, a9, 0
    beqz    a8, 1f
    movi    a9, ' '; bltu a8, a9, .Lxrap_ret0
1:  movi    a8, mc_pass_throttle_check; beqz a8, 2f
    mov     a10, a2; l32i a11, a2, NODE_OFF_UPTIME_MS; movi a12, 0
    callx8  a8
    beqz    a10, .Lxrap_ret0
2:  addi    a8, a7, 4
    movi    a9, NODE_OFF_ADMIN_PASS
    add     a9, a2, a9
    movi    a10, 0
3:  add     a11, a8, a10
    l8ui    a11, a11, 0
    add     a12, a9, a10
    l8ui    a12, a12, 0
    bne     a11, a12, .Lxrap_try_ro
    beqz    a11, .Lxrap_ok_admin
    addi    a10, a10, 1
    movi    a13, 16
    bltu    a10, a13, 3b
    j       .Lxrap_ok_admin

.Lxrap_try_ro:
    movi    a9, g_rptr_ro_pass
    l8ui    a11, a9, 0
    beqz    a11, .Lxrap_try_guest
    movi    a10, 0
31: add     a11, a8, a10
    l8ui    a11, a11, 0
    add     a12, a9, a10
    l8ui    a12, a12, 0
    bne     a11, a12, .Lxrap_try_guest
    beqz    a11, .Lxrap_ok_ro
    addi    a10, a10, 1
    movi    a13, 16
    bltu    a10, a13, 31b
    j       .Lxrap_ok_ro

.Lxrap_try_guest:
    movi    a9, NODE_OFF_GUEST_PASS
    add     a9, a2, a9
    l8ui    a11, a9, 0
    beqz    a11, .Lxrap_bad_pw
    movi    a10, 0
32: add     a11, a8, a10
    l8ui    a11, a11, 0
    add     a12, a9, a10
    l8ui    a12, a12, 0
    bne     a11, a12, .Lxrap_bad_pw
    beqz    a11, .Lxrap_ok_guest
    addi    a10, a10, 1
    movi    a13, 16
    bltu    a10, a13, 32b
    j       .Lxrap_ok_guest

.Lxrap_ok_admin:
    movi    a6, PERM_ACL_ADMIN
    movi    a7, 0
    j       .Lxrap_login_ok
.Lxrap_ok_ro:
    movi    a6, PERM_ACL_RO
    movi    a7, 1
    j       .Lxrap_login_ok
.Lxrap_ok_guest:
    movi    a6, PERM_ACL_GUEST
    movi    a7, 1
    j       .Lxrap_login_ok

.Lxrap_bad_pw:
    movi    a8, mc_pass_throttle_check; beqz a8, .Lxrap_ret0
    mov     a10, a2; l32i a11, a2, NODE_OFF_UPTIME_MS; movi a12, 1
    callx8  a8
    j       .Lxrap_ret0

.Lxrap_login_ok:
    addi    a10, a3, (PKT_OFF_PAYLOAD + 1)
    mov     a11, a6
    movi    a12, 0
    mov     a13, a7
    call8   mc_repeater_acl_upsert_ex
    beqz    a10, .Lxrap_ret0
    bnez    a7, 4f
    movi    a8, mc_mcrs_acl_add; beqz a8, 4f
    addi    a10, a3, (PKT_OFF_PAYLOAD + 1); mov a11, a6; callx8 a8
4:  beqz    a4, .Lxrap_ret1
    movi    a7, 216; add a7, sp, a7
    l32i    a8, a2, NODE_OFF_RTC_SEC
    s8i     a8, a7, 0
    extui   a9, a8, 8, 8;  s8i a9, a7, 1
    extui   a9, a8, 16, 8; s8i a9, a7, 2
    extui   a9, a8, 24, 8; s8i a9, a7, 3
    movi    a8, 0;  s8i a8, a7, 4; s8i a8, a7, 5
    movi    a9, PERM_ACL_ADMIN
    bne     a6, a9, 41f
    movi    a8, 1
41: s8i     a8, a7, 6
    s8i     a6, a7, 7
    movi    a8, 0;  s8i a8, a7, 8; s8i a8, a7, 9; s8i a8, a7, 10; s8i a8, a7, 11
    movi    a8, 11; s8i a8, a7, 12

    movi    a8, 0; s32i a8, a4, 0; s32i a8, a4, 4; s32i a8, a4, 8
    mov     a10, sp; addi a11, a4, (PKT_OFF_PAYLOAD + 2); mov a12, a7; movi a13, 13
    call8   mc_encrypt_then_mac
    beqz    a10, .Lxrap_ret1
    addi    a10, a10, 2; s16i a10, a4, PKT_OFF_PAYLOAD_LEN
    movi    a8, ((MC_PT_RESPONSE << 2) | MC_ROUTE_FLOOD); s8i a8, a4, PKT_OFF_HEADER
    l8ui    a8, a3, (PKT_OFF_PAYLOAD + 1); s8i a8, a4, (PKT_OFF_PAYLOAD + 0)
    l8ui    a8, a2, NODE_OFF_PUB_KEY;      s8i a8, a4, (PKT_OFF_PAYLOAD + 1)
    j       .Lxrap_ret1

/* --- Direct ANON_REQ_TYPE_{REGIONS,OWNER,BASIC} --- */
.Lxrap_anon_q:
    beqz    a4, .Lxrap_ret0
    l8ui    a9, a3, PKT_OFF_HEADER
    extui   a9, a9, 0, 2
    movi    a10, MC_ROUTE_DIRECT
    bltu    a9, a10, .Lxrap_ret0    /* must be DIRECT (2) or TRANSPORT_DIRECT (3) */

    /* Validate anon_prologue: dec_len >= 6, hash_sz <= 3, rpath_bytes <= 64, 6+rpath_bytes <= dec_len */
    movi    a9, 6
    bltu    a6, a9, .Lxrap_ret0
    l8ui    a9, a7, 5               /* rpath_len */
    extui   a10, a9, 6, 2           /* hash_mode */
    movi    a11, 3
    beq     a10, a11, .Lxrap_ret0
    addi    a10, a10, 1             /* hash_sz = 1..3 */
    extui   a11, a9, 0, 6           /* hop_cnt */
    mull    a12, a11, a10           /* rpath_bytes */
    movi    a13, 64
    bltu    a13, a12, .Lxrap_ret0
    addi    a13, a12, 6
    bltu    a6, a13, .Lxrap_ret0
    s32i    a9,  sp, 488            /* save rpath_len */
    s32i    a12, sp, 492            /* save rpath_bytes */

    /* Reply plaintext: [sender_ts(4B LE), rtc_sec(4B LE), body...] at sp+216 */
    movi    a10, 216
    add     a10, sp, a10
    l8ui    a9, a7, 0; s8i a9, a10, 0
    l8ui    a9, a7, 1; s8i a9, a10, 1
    l8ui    a9, a7, 2; s8i a9, a10, 2
    l8ui    a9, a7, 3; s8i a9, a10, 3
    l32i    a9, a2, NODE_OFF_RTC_SEC
    s8i     a9, a10, 4
    extui   a11, a9, 8, 8;  s8i a11, a10, 5
    extui   a11, a9, 16, 8; s8i a11, a10, 6
    extui   a11, a9, 24, 8; s8i a11, a10, 7

    movi    a9, ANON_REQ_TYPE_REGIONS
    beq     a8, a9, .Lxraq_regions
    movi    a9, ANON_REQ_TYPE_BASIC
    beq     a8, a9, .Lxraq_basic

    /* ANON_REQ_TYPE_OWNER (0x02): node_name + "\n" + g_rptr_owner_info (<=150B) */
    movi    a6, 8
    movi    a12, 150
    addi    a13, a2, NODE_OFF_NAME
1:  bgeu    a6, a12, 2f
    l8ui    a14, a13, 0
    beqz    a14, 2f
    add     a15, a10, a6
    s8i     a14, a15, 0
    addi    a6, a6, 1
    addi    a13, a13, 1
    j       1b
2:  bgeu    a6, a12, .Lxraq_send
    movi    a14, '\n'
    add     a15, a10, a6
    s8i     a14, a15, 0
    addi    a6, a6, 1
    movi    a13, g_rptr_owner_info
    beqz    a13, .Lxraq_send
3:  bgeu    a6, a12, .Lxraq_send
    l8ui    a14, a13, 0
    beqz    a14, .Lxraq_send
    add     a15, a10, a6
    s8i     a14, a15, 0
    addi    a6, a6, 1
    addi    a13, a13, 1
    j       3b

.Lxraq_regions:
    movi    a9, '*'
    s8i     a9, a10, 8
    movi    a6, 9
    j       .Lxraq_send

.Lxraq_basic:
    l16ui   a9, a2, NODE_OFF_FLAGS
    extui   a9, a9, 0, 1
    movi    a11, 0x80
    beqz    a9, 1f
    movi    a11, 0x00
1:  s8i     a11, a10, 8
    movi    a6, 9

.Lxraq_send:
    movi    a8, 0; s32i a8, a4, 0; s32i a8, a4, 4; s32i a8, a4, 8
    mov     a10, sp
    addi    a11, a4, (PKT_OFF_PAYLOAD + 2)
    movi    a12, 216; add a12, sp, a12
    mov     a13, a6
    call8   mc_encrypt_then_mac
    beqz    a10, .Lxrap_ret1
    addi    a10, a10, 2
    s16i    a10, a4, PKT_OFF_PAYLOAD_LEN
    movi    a8, ((MC_PT_RESPONSE << 2) | MC_ROUTE_DIRECT)
    s8i     a8, a4, PKT_OFF_HEADER
    l32i    a8, sp, 488             /* rpath_len */
    s8i     a8, a4, PKT_OFF_PATH_LEN
    l32i    a9, sp, 492             /* rpath_bytes */
    movi    a10, 0
1:  bgeu    a10, a9, 2f
    addi    a11, sp, 38; add a11, a11, a10; l8ui a11, a11, 0
    addi    a12, a4, PKT_OFF_PATH; add a12, a12, a10; s8i a11, a12, 0
    addi    a10, a10, 1
    j       1b
2:  l8ui    a8, a3, (PKT_OFF_PAYLOAD + 1); s8i a8, a4, (PKT_OFF_PAYLOAD + 0)
    l8ui    a8, a2, NODE_OFF_PUB_KEY;      s8i a8, a4, (PKT_OFF_PAYLOAD + 1)
    j       .Lxrap_ret1

/* --- TXT_MSG from ACL admin --- */
.Lxrap_txt:
    l16ui   a6, a3, PKT_OFF_PAYLOAD_LEN
    movi    a8, 20; bltu a6, a8, .Lxrap_ret0
    movi    a8, MC_MAX_PACKET_PAYLOAD; bltu a8, a6, .Lxrap_ret0
    l8ui    a8, a3, (PKT_OFF_PAYLOAD + 0)
    l8ui    a9, a2, NODE_OFF_PUB_KEY
    bne     a8, a9, .Lxrap_ret0

    movi    a8, 488; add a8, sp, a8
    l8ui    a9, a3, (PKT_OFF_PAYLOAD + 1); s32i a9, a8, 0 /* [488] = src_hash */
    movi    a9, g_rptr_admin_cnt; l32i a9, a9, 0; s32i a9, a8, 4 /* [492] = cnt */
    movi    a7, g_rptr_admin_acl
    movi    a9, 0; s32i a9, a8, 8   /* [496] = idx */

.Lxrap_acl_lp:
    movi    a8, 488; add a8, sp, a8
    l32i    a9, a8, 8; l32i a10, a8, 4
    bgeu    a9, a10, .Lxrap_ret0
    l8ui    a11, a7, 32; movi a12, 3; bltu a11, a12, .Lxrap_acl_nxt
    l8ui    a11, a7, 0; l32i a12, a8, 0; bne a11, a12, .Lxrap_acl_nxt

    addi    a10, a2, NODE_OFF_PRV_KEY; mov a11, a7; mov a12, sp
    call8   mc_ed25519_key_exchange
    beqz    a10, .Lxrap_acl_nxt
    mov     a10, sp; addi a11, sp, 32; addi a12, a3, (PKT_OFF_PAYLOAD + 2); addi a13, a6, -2
    call8   mc_mac_then_decrypt
    movi    a8, 6; bge a10, a8, .Lxrap_txt_dec

.Lxrap_acl_nxt:
    movi    a8, 488; add a8, sp, a8
    l32i    a9, a8, 8; addi a9, a9, 1; s32i a9, a8, 8
    addi    a7, a7, 40; j .Lxrap_acl_lp

.Lxrap_txt_dec:
    mov     a6, a10                 /* dec_len; a7 = admin slot */
    l8ui    a8, sp, 36; srli a8, a8, 2
    movi    a9, MC_TXT_TYPE_CLI_COMMAND; bltu a9, a8, .Lxrap_ret0
    movi    a9, MC_TXT_TYPE_SIGNED_PLAIN; beq a8, a9, .Lxrap_ret0
    movi    a9, 488; add a9, sp, a9
    s32i    a8, a9, 0               /* [488] = txt_type */

    l8ui    a10, sp, 32
    l8ui    a11, sp, 33; slli a11, a11, 8;  or a10, a10, a11
    l8ui    a11, sp, 34; slli a11, a11, 16; or a10, a10, a11
    l8ui    a11, sp, 35; slli a11, a11, 24; or a10, a10, a11
    l32i    a11, a7, 36
    bltu    a10, a11, .Lxrap_ret1
    s32i    a10, a7, 36
    s32i    a10, a2, NODE_OFF_LAST_ADMIN_TS
    s32i    a10, a9, 4              /* [492] = sender_ts */

    addi    a11, sp, 37; addi a12, a6, -5; movi a13, 0
1:  bgeu    a13, a12, 2f
    add     a14, a11, a13; l8ui a14, a14, 0; beqz a14, 2f
    addi    a13, a13, 1; j 1b
2:  mov     a6, a13                 /* text_len */

    l32i    a8, a9, 0               /* txt_type */
    bnez    a8, .Lxrap_run_cli
    beqz    a5, .Lxrap_run_cli
    movi    a10, 376; add a10, sp, a10; call8 mc_sha256_init
    movi    a10, 376; add a10, sp, a10; addi a11, sp, 32; addi a12, a6, 5; call8 mc_sha256_update
    movi    a10, 376; add a10, sp, a10; mov a11, a7; movi a12, 32; call8 mc_sha256_update
    movi    a10, 376; add a10, sp, a10; movi a11, 216; add a11, sp, a11; call8 mc_sha256_final
    movi    a8, 0; s32i a8, a5, 0; s32i a8, a5, 4; s32i a8, a5, 8
    movi    a8, ((MC_PT_ACK << 2) | MC_ROUTE_FLOOD); s8i a8, a5, PKT_OFF_HEADER
    movi    a8, 4; s16i a8, a5, PKT_OFF_PAYLOAD_LEN
    movi    a8, 216; add a8, sp, a8
    l8ui    a9, a8, 0; s8i a9, a5, (PKT_OFF_PAYLOAD + 0)
    l8ui    a9, a8, 1; s8i a9, a5, (PKT_OFF_PAYLOAD + 1)
    l8ui    a9, a8, 2; s8i a9, a5, (PKT_OFF_PAYLOAD + 2)
    l8ui    a9, a8, 3; s8i a9, a5, (PKT_OFF_PAYLOAD + 3)

.Lxrap_run_cli:
    movi    a9, 488; add a9, sp, a9; l32i a10, a9, 4
    movi    a8, g_rptr_cli_sender_ts; s32i a10, a8, 0

    mov     a10, a2; addi a11, sp, 37; mov a12, a6
    movi    a13, (216 + 5); add a13, sp, a13
    movi    a14, 135
    call8   mc_repeater_cli

    movi    a8, g_rptr_cli_sender_ts; movi a9, 0; s32i a9, a8, 0
    beqz    a10, .Lxrap_ret1
    beqz    a4, .Lxrap_ret1
    mov     a6, a10                 /* reply_len */

    movi    a8, 216; add a8, sp, a8
    l32i    a9, a2, NODE_OFF_RTC_SEC
    movi    a10, 488; add a10, sp, a10; l32i a10, a10, 4
    bne     a9, a10, 1f; addi a9, a9, 1
1:  s8i     a9, a8, 0
    extui   a10, a9, 8, 8;  s8i a10, a8, 1
    extui   a10, a9, 16, 8; s8i a10, a8, 2
    extui   a10, a9, 24, 8; s8i a10, a8, 3
    movi    a9, (MC_TXT_TYPE_CLI_DATA << 2); s8i a9, a8, 4

    movi    a9, 0; s32i a9, a4, 0; s32i a9, a4, 4; s32i a9, a4, 8
    mov     a10, sp; addi a11, a4, (PKT_OFF_PAYLOAD + 2); mov a12, a8; addi a13, a6, 5
    call8   mc_encrypt_then_mac
    beqz    a10, .Lxrap_ret1
    addi    a10, a10, 2; s16i a10, a4, PKT_OFF_PAYLOAD_LEN
    movi    a8, ((MC_PT_TXT_MSG << 2) | MC_ROUTE_FLOOD); s8i a8, a4, PKT_OFF_HEADER
    l8ui    a8, a7, 0; s8i a8, a4, (PKT_OFF_PAYLOAD + 0)
    l8ui    a8, a2, NODE_OFF_PUB_KEY; s8i a8, a4, (PKT_OFF_PAYLOAD + 1)
    j       .Lxrap_ret1

/* --- MC_PT_CONTROL (0x0B): CTL_TYPE_NODE_DISCOVER_REQ (0x80) -> RESP (0x92) --- */
.Lxrap_ctrl:
    beqz    a4, .Lxrap_ret0
    l16ui   a6, a3, PKT_OFF_PAYLOAD_LEN
    movi    a8, 6; bltu a6, a8, .Lxrap_ret0
    addi    a7, a3, PKT_OFF_PAYLOAD
    l8ui    a8, a7, 0
    movi    a9, 0xF0; and a9, a8, a9
    movi    a10, CTL_TYPE_NODE_DISCOVER_REQ; bne a9, a10, .Lxrap_ret0
    l8ui    a9, a7, 1; extui a9, a9, MC_ADV_TYPE_REPEATER, 1
    beqz    a9, .Lxrap_ret0

    movi    a9, 0; s32i a9, a4, 0; s32i a9, a4, 4; s32i a9, a4, 8
    movi    a9, ((MC_PT_CONTROL << 2) | MC_ROUTE_DIRECT); s8i a9, a4, PKT_OFF_HEADER
    movi    a9, 0; s8i a9, a4, PKT_OFF_PATH_LEN
    extui   a8, a8, 0, 1
    movi    a9, 32; beqz a8, 1f; movi a9, 8
1:  addi    a10, a9, 6; s16i a10, a4, PKT_OFF_PAYLOAD_LEN
    addi    a10, a4, PKT_OFF_PAYLOAD
    movi    a11, (CTL_TYPE_NODE_DISCOVER_RESP | MC_ADV_TYPE_REPEATER); s8i a11, a10, 0
    l8ui    a11, a3, PKT_OFF_SNR; s8i a11, a10, 1
    movi    a11, 2
2:  add     a12, a7, a11; l8ui a12, a12, 0; add a13, a10, a11; s8i a12, a13, 0
    addi    a11, a11, 1; movi a12, 6; bltu a11, a12, 2b
    movi    a11, 0
3:  addi    a12, a2, NODE_OFF_PUB_KEY; add a12, a12, a11; l8ui a12, a12, 0
    addi    a13, a10, 6; add a13, a13, a11; s8i a12, a13, 0
    addi    a11, a11, 1; bltu a11, a9, 3b
    j       .Lxrap_ret1

/* --- MC_PT_REQ (0x00): GET_STATUS, GET_TELEMETRY, MCRS --- */
.Lxrap_req:
    beqz    a4, .Lxrap_ret0
    l16ui   a6, a3, PKT_OFF_PAYLOAD_LEN
    movi    a8, 20; bltu a6, a8, .Lxrap_ret0
    movi    a8, MC_MAX_PACKET_PAYLOAD; bltu a8, a6, .Lxrap_ret0
    l8ui    a8, a3, (PKT_OFF_PAYLOAD + 0)
    l8ui    a9, a2, NODE_OFF_PUB_KEY
    bne     a8, a9, .Lxrap_ret0

    movi    a8, 488; add a8, sp, a8
    l8ui    a9, a3, (PKT_OFF_PAYLOAD + 1); s32i a9, a8, 0 /* src_hash */
    movi    a9, g_rptr_admin_cnt; l32i a9, a9, 0; s32i a9, a8, 4 /* admin_cnt */
    l32i    a10, a2, NODE_OFF_NEIGHBOR_COUNT
    movi    a11, NEIGHBOR_MAX; bgeu a11, a10, 1f; mov a10, a11
1:  add     a10, a9, a10; s32i a10, a8, 8 /* total */
    movi    a10, 0; s32i a10, a8, 12      /* idx */

.Lxrap_req_lp:
    movi    a8, 488; add a8, sp, a8
    l32i    a10, a8, 12; l32i a11, a8, 8
    bgeu    a10, a11, .Lxrap_ret0
    l32i    a9, a8, 4
    bgeu    a10, a9, .Lxrap_req_nbr
    movi    a11, 40; mull a11, a10, a11
    movi    a7, g_rptr_admin_acl; add a7, a7, a11
    j       .Lxrap_req_chk
.Lxrap_req_nbr:
    sub     a11, a10, a9
    movi    a12, NEIGHBOR_STRIDE; mull a11, a11, a12
    movi    a7, NODE_OFF_NEIGHBORS; add a7, a2, a7; add a7, a7, a11
.Lxrap_req_chk:
    l8ui    a11, a7, 0; l32i a12, a8, 0; bne a11, a12, .Lxrap_req_nxt
    addi    a10, a2, NODE_OFF_PRV_KEY; mov a11, a7; mov a12, sp
    call8   mc_ed25519_key_exchange
    beqz    a10, .Lxrap_req_nxt
    mov     a10, sp; addi a11, sp, 32; addi a12, a3, (PKT_OFF_PAYLOAD + 2); addi a13, a6, -2
    call8   mc_mac_then_decrypt
    movi    a8, 5; bge a10, a8, .Lxrap_req_dec
.Lxrap_req_nxt:
    movi    a8, 488; add a8, sp, a8
    l32i    a10, a8, 12; addi a10, a10, 1; s32i a10, a8, 12
    j       .Lxrap_req_lp

.Lxrap_req_dec:
    mov     a6, a10                 /* dec_len; a7 = peer_pub32 */
    movi    a8, 216; add a8, sp, a8
    movi    a9, 0; movi a10, 0
1:  add     a11, a8, a9; s32i a10, a11, 0; addi a9, a9, 4; movi a12, 64; bltu a9, a12, 1b
    l8ui    a9, sp, 32; s8i a9, a8, 0
    l8ui    a9, sp, 33; s8i a9, a8, 1
    l8ui    a9, sp, 34; s8i a9, a8, 2
    l8ui    a9, sp, 35; s8i a9, a8, 3

    l8ui    a9, sp, 36
    movi    a10, REQ_TYPE_GET_STATUS;      beq a9, a10, .Lxrap_rq_st
    movi    a10, REQ_TYPE_GET_TELEMETRY;   beq a9, a10, .Lxrap_rq_tl
    movi    a10, REQ_TYPE_GET_ACCESS_LIST; beq a9, a10, .Lxrap_rq_acl
    movi    a10, REQ_TYPE_GET_NEIGHBOURS;  beq a9, a10, .Lxrap_rq_nbrs
    movi    a10, REQ_TYPE_GET_OWNER_INFO;  beq a9, a10, .Lxrap_rq_owner
    movi    a10, REQ_TYPE_SUBSCRIBE;       beq a9, a10, .Lxrap_rq_sub
    movi    a10, REQ_TYPE_UNSUBSCRIBE;     beq a9, a10, .Lxrap_rq_unsub
    movi    a10, MCRS_OPCODE;              beq a9, a10, .Lxrap_rq_mcrs
    movi    a10, REQ_TYPE_OTA_BEGIN
    bltu    a9, a10, .Lxrap_ret0
    movi    a10, REQ_TYPE_OTA_MANIFEST
    bltu    a10, a9, .Lxrap_ret0
    j       .Lxrap_rq_ota

.Lxrap_rq_acl:
    /* Requires admin ACL entry & dec_len >= 7 && plain[5] == 0 && plain[6] == 0 */
    l32i    a9,  sp, 500            /* idx */
    l32i    a10, sp, 492            /* admin_cnt */
    bgeu    a9, a10, .Lxrap_ret0
    l8ui    a9, a7, 32              /* acl->perm */
    extui   a9, a9, 0, 2
    movi    a10, PERM_ACL_ADMIN
    bne     a9, a10, .Lxrap_ret0
    movi    a9, 7
    bltu    a6, a9, .Lxrap_ret0
    l8ui    a9, sp, 37; bnez a9, .Lxrap_ret0
    l8ui    a9, sp, 38; bnez a9, .Lxrap_ret0

    movi    a6, 4                   /* reply_len (sender_ts already at a8+0..3) */
    movi    a9, g_rptr_admin_cnt; l32i a9, a9, 0
    movi    a10, 16; bgeu a10, a9, 1f; mov a9, a10
1:  movi    a10, g_rptr_admin_acl
    movi    a11, 0                  /* i */
.Lxra_acl_lp:
    bgeu    a11, a9, .Lxrap_rq_send
    l8ui    a12, a10, 32            /* perm */
    beqz    a12, .Lxra_acl_nx
    addi    a13, a6, 7
    movi    a14, 144
    bltu    a14, a13, .Lxrap_rq_send
    movi    a13, 0
2:  add     a14, a10, a13; l8ui a14, a14, 0
    add     a15, a8, a6;   add a15, a15, a13; s8i a14, a15, 0
    addi    a13, a13, 1
    movi    a14, 6; bltu a13, a14, 2b
    add     a15, a8, a6;   s8i a12, a15, 6
    addi    a6, a6, 7
.Lxra_acl_nx:
    addi    a10, a10, 40
    addi    a11, a11, 1
    j       .Lxra_acl_lp

.Lxrap_rq_nbrs:
    /* Requires dec_len >= 11 && plain[5] == 0 */
    movi    a9, 11
    bltu    a6, a9, .Lxrap_ret0
    l8ui    a9, sp, 37; bnez a9, .Lxrap_ret0

    s32i    a7, sp, 504             /* save peer_pub32 */
    l8ui    a9, sp, 38; s32i a9, sp, 488            /* count */
    l8ui    a9, sp, 39
    l8ui    a10, sp, 40; slli a10, a10, 8; or a9, a9, a10
    s32i    a9, sp, 492                             /* offset */
    l8ui    a9, sp, 41; s32i a9, sp, 496            /* order_by */
    l8ui    a9, sp, 42
    movi    a10, 32; bgeu a10, a9, 1f; mov a9, a10
1:  s32i    a9, sp, 500                             /* prefix_len */

    /* Collect valid neighbor indices (last_seen > 0) into sp+376..391 */
    movi    a7, NODE_OFF_NEIGHBORS; add a7, a2, a7  /* nbr_base */
    movi    a9, 376; add a9, sp, a9                 /* idxs ptr */
    movi    a10, 0                                  /* total = 0 */
    movi    a11, 0                                  /* slot i = 0..15 */
    movi    a12, NEIGHBOR_MAX
.Lxrn_col:
    bgeu    a11, a12, .Lxrn_col_done
    movi    a13, NEIGHBOR_STRIDE; mull a13, a11, a13
    add     a13, a7, a13
    l32i    a14, a13, 32                            /* last_seen */
    beqz    a14, 2f
    add     a15, a9, a10
    s8i     a11, a15, 0
    addi    a10, a10, 1
2:  addi    a11, a11, 1
    j       .Lxrn_col

.Lxrn_col_done:
    s32i    a10, sp, 508                            /* total_count */

    /* Sort idxs[0..total-1] according to order_by (sp+496) */
    movi    a11, 0                                  /* i */
.Lxrn_si:
    bgeu    a11, a10, .Lxrn_sort_done
    addi    a12, a11, 1                             /* j = i + 1 */
.Lxrn_sj:
    bgeu    a12, a10, .Lxrn_si_nx
    add     a13, a9, a11; l8ui a13, a13, 0          /* ia */
    add     a14, a9, a12; l8ui a14, a14, 0          /* ib */
    movi    a15, NEIGHBOR_STRIDE
    mull    a6,  a13, a15; add a6,  a7, a6          /* sa */
    mull    a15, a14, a15; add a15, a7, a15         /* sb */
    l32i    a8, sp, 496                             /* order_by */
    movi    a13, 1; beq a8, a13, .Lxrn_o1
    movi    a13, 2; beq a8, a13, .Lxrn_o2
    movi    a13, 3; beq a8, a13, .Lxrn_o3
    /* order_by == 0: desc last_seen -> swap if sa.ls < sb.ls */
    l32i    a6,  a6,  32
    l32i    a15, a15, 32
    bltu    a6, a15, .Lxrn_swap
    j       .Lxrn_sj_nx
.Lxrn_o1:
    /* asc last_seen -> swap if sb.ls < sa.ls */
    l32i    a6,  a6,  32
    l32i    a15, a15, 32
    bltu    a15, a6, .Lxrn_swap
    j       .Lxrn_sj_nx
.Lxrn_o2:
    /* desc signed snr -> swap if sa.snr < sb.snr */
    l8ui    a6,  a6,  36; slli a6,  a6,  24; srai a6,  a6,  24
    l8ui    a15, a15, 36; slli a15, a15, 24; srai a15, a15, 24
    blt     a6, a15, .Lxrn_swap
    j       .Lxrn_sj_nx
.Lxrn_o3:
    /* asc signed snr -> swap if sb.snr < sa.snr */
    l8ui    a6,  a6,  36; slli a6,  a6,  24; srai a6,  a6,  24
    l8ui    a15, a15, 36; slli a15, a15, 24; srai a15, a15, 24
    blt     a15, a6, .Lxrn_swap
    j       .Lxrn_sj_nx
.Lxrn_swap:
    add     a6,  a9, a11; l8ui a13, a6,  0
    add     a15, a9, a12; l8ui a14, a15, 0
    s8i     a14, a6,  0
    s8i     a13, a15, 0
.Lxrn_sj_nx:
    addi    a12, a12, 1
    j       .Lxrn_sj
.Lxrn_si_nx:
    addi    a11, a11, 1
    j       .Lxrn_si

.Lxrn_sort_done:
    /* Output [sender_ts(4), total(u16 LE), res_cnt(u16 LE), rows...] at sp+216 */
    movi    a8, 216; add a8, sp, a8
    l32i    a10, sp, 508                            /* total */
    s8i     a10, a8, 4
    extui   a11, a10, 8, 8; s8i a11, a8, 5
    movi    a6, 8                                   /* pos */
    movi    a11, 0                                  /* res_bytes */
    s32i    a11, sp, 512                            /* res_cnt */
    l32i    a12, sp, 492                            /* k = offset */

.Lxrn_out_lp:
    l32i    a10, sp, 508                            /* total */
    bgeu    a12, a10, .Lxrn_out_done
    l32i    a13, sp, 512                            /* res_cnt */
    l32i    a14, sp, 488                            /* count */
    bgeu    a13, a14, .Lxrn_out_done
    l32i    a14, sp, 500                            /* prefix_len */
    add     a15, a11, a14; addi a15, a15, 5
    movi    a13, 130
    bltu    a13, a15, .Lxrn_out_done                /* results_bytes + prefix_len + 5 <= 130 */

    /* slot = nbr_base + idxs[k] * 48 */
    add     a13, a9, a12; l8ui a13, a13, 0
    movi    a15, NEIGHBOR_STRIDE; mull a13, a13, a15
    add     a13, a7, a13                            /* slot */

    /* Copy pub[0..prefix_len] */
    movi    a15, 0
3:  bgeu    a15, a14, 4f
    add     a10, a13, a15; l8ui a10, a10, 0
    s32i    a12, sp, 516                            /* temp save k */
    add     a12, a8, a6; add a12, a12, a15; s8i a10, a12, 0
    l32i    a12, sp, 516
    addi    a15, a15, 1
    j       3b
4:  add     a6, a6, a14

    /* (rtc_sec - last_seen) u32 LE */
    l32i    a10, a2, NODE_OFF_RTC_SEC
    l32i    a15, a13, 32                            /* last_seen */
    s32i    a12, sp, 516
    movi    a12, 0
    bltu    a10, a15, 5f
    sub     a12, a10, a15
5:  add     a10, a8, a6
    s8i     a12, a10, 0
    extui   a15, a12, 8, 8;  s8i a15, a10, 1
    extui   a15, a12, 16, 8; s8i a15, a10, 2
    extui   a15, a12, 24, 8; s8i a15, a10, 3
    l8ui    a15, a13, 36                            /* snr */
    s8i     a15, a10, 4
    l32i    a12, sp, 516

    addi    a6, a6, 5
    add     a11, a11, a14; addi a11, a11, 5
    l32i    a13, sp, 512; addi a13, a13, 1; s32i a13, sp, 512
    addi    a12, a12, 1
    j       .Lxrn_out_lp

.Lxrn_out_done:
    l32i    a13, sp, 512                            /* res_cnt */
    s8i     a13, a8, 6
    extui   a14, a13, 8, 8; s8i a14, a8, 7
    l32i    a7, sp, 504                             /* restore peer_pub32 */
    j       .Lxrap_rq_send

.Lxrap_rq_owner:
    /* [sender_ts(4B), "ommesh-fw 1\n", node_name, "\n", g_rptr_owner_info] (<=150B) */
    movi    a6, 4
    movi    a12, 150
    movi    a13, .Lra_ver_nl
1:  bgeu    a6, a12, .Lxrap_rq_send
    l8ui    a14, a13, 0; beqz a14, 2f
    add     a15, a8, a6; s8i a14, a15, 0
    addi    a6, a6, 1; addi a13, a13, 1; j 1b
2:  addi    a13, a2, NODE_OFF_NAME
3:  bgeu    a6, a12, .Lxrap_rq_send
    l8ui    a14, a13, 0; beqz a14, 4f
    add     a15, a8, a6; s8i a14, a15, 0
    addi    a6, a6, 1; addi a13, a13, 1; j 3b
4:  bgeu    a6, a12, .Lxrap_rq_send
    movi    a14, '\n'
    add     a15, a8, a6; s8i a14, a15, 0
    addi    a6, a6, 1
    movi    a13, g_rptr_owner_info
    beqz    a13, .Lxrap_rq_send
5:  bgeu    a6, a12, .Lxrap_rq_send
    l8ui    a14, a13, 0; beqz a14, .Lxrap_rq_send
    add     a15, a8, a6; s8i a14, a15, 0
    addi    a6, a6, 1; addi a13, a13, 1; j 5b

.Lxrap_rq_sub:
    movi    a9, mc_telem_handle_sub
    beqz    a9, .Lxrap_ret0
    movi    a10, 488; add a10, sp, a10
    l32i    a11, a10, 12            /* idx */
    l32i    a12, a10, 4             /* admin_cnt */
    mov     a11, a7
    l32i    a13, a10, 12
    bltu    a13, a12, 1f
    movi    a11, 0
1:  mov     a10, a2
    addi    a12, sp, 37             /* plain+5 */
    addi    a13, a6, -5             /* pay_len */
    addi    a14, a8, 4              /* reply+4 */
    callx8  a9
    beqz    a10, .Lxrap_ret0
    addi    a6, a10, 4
    j       .Lxrap_rq_send

.Lxrap_rq_unsub:
    movi    a9, mc_telem_handle_unsub
    beqz    a9, .Lxrap_ret0
    movi    a10, 488; add a10, sp, a10
    l32i    a12, a10, 4             /* admin_cnt */
    l32i    a13, a10, 12            /* idx */
    mov     a11, a7
    bltu    a13, a12, 1f
    movi    a11, 0
1:  mov     a10, a2
    addi    a12, a8, 4              /* reply+4 */
    callx8  a9
    beqz    a10, .Lxrap_ret0
    addi    a6, a10, 4
    j       .Lxrap_rq_send

.Lxrap_rq_st:
    l16ui   a9, a2, NODE_OFF_BATT_MV; s16i a9, a8, 4
    movi    a9, 0xFF90; s16i a9, a8, 8
    movi    a9, 0xFFAA; s16i a9, a8, 10
    l32i    a9, a2, NODE_OFF_RX_COUNT; s32i a9, a8, 12
    l32i    a9, a2, NODE_OFF_TX_COUNT; s32i a9, a8, 16
    l32i    a10, a2, NODE_OFF_UPTIME_MS; movi a11, 1000; call8 xt_udiv32
    movi    a8, 216; add a8, sp, a8
    s32i    a10, a8, 24
    l32i    a9, a2, NODE_OFF_TX_COUNT; s32i a9, a8, 28
    l32i    a9, a2, NODE_OFF_RX_COUNT; s32i a9, a8, 36
    l32i    a9, a2, NODE_OFF_DUP_COUNT
    movi    a10, 0xFFFF
    bgeu    a10, a9, 1f
    mov     a9, a10
1:  s16i    a9, a8, 46
    l32i    a9, a2, NODE_OFF_ERR_COUNT; s32i a9, a8, 52
    movi    a6, 56
    j       .Lxrap_rq_send

.Lxrap_rq_tl:
    .weak hal_sensors_poll_lpp
    movi    a9, 1;           s8i a9, a8, 4
    movi    a9, LPP_VOLTAGE; s8i a9, a8, 5
    l16ui   a10, a2, NODE_OFF_BATT_MV; addi a10, a10, 5; movi a11, 10; call8 xt_udiv32
    movi    a8, 216; add a8, sp, a8
    extui   a9, a10, 8, 8; s8i a9, a8, 6; s8i a10, a8, 7
    movi    a6, 8
    movi    a9, NODE_OFF_TEMP_VALID
    add     a9, a2, a9
    l8ui    a9, a9, 0
    beqz    a9, 1f
    movi    a9, 1;               s8i a9, a8, 8
    movi    a9, LPP_TEMPERATURE; s8i a9, a8, 9
    movi    a9, NODE_OFF_TEMP_DC
    add     a9, a2, a9
    l16ui   a10, a9, 0
    extui   a9, a10, 8, 8; s8i a9, a8, 10; s8i a10, a8, 11
    movi    a6, 12
1:  movi    a9, hal_sensors_poll_lpp
    beqz    a9, .Lxrap_rq_send
    addi    a10, a8, 4
    movi    a11, 140
    addi    a12, a6, -4
    callx8  a9
    addi    a6, a10, 4
    j       .Lxrap_rq_send

.Lxrap_rq_mcrs:
    /* LoRa REQ_TYPE_MCRS (0x70): NO leading 0x70 in reply!
     * Allow ONLY SUB_INFO (0x00, any client) and SUB_ACL_PAGE (0x04, admin-only). */
    movi    a9, 6
    bltu    a6, a9, .Lxrap_ret0
    l8ui    a9, sp, 37              /* subcmd = plain[5] */
    beqz    a9, .Lxrap_rq_mcrs_info
    movi    a10, MCRS_SUB_ACL_PAGE
    beq     a9, a10, .Lxrap_rq_mcrs_acl
    j       .Lxrap_ret0

.Lxrap_rq_mcrs_info:
    movi    a9, mc_mcrs_handle_cmd
    beqz    a9, .Lxrap_ret0
    mov     a10, a2
    addi    a11, sp, 36
    addi    a12, a6, -4
    addi    a13, a8, 4
    movi    a14, 120
    callx8  a9
    movi    a8, 216
    add     a8, sp, a8
    movi    a9, 2
    bltu    a10, a9, .Lxrap_ret0
    l8ui    a9, a8, 4
    movi    a11, MCRS_OPCODE
    bne     a9, a11, .Lxrap_ret0
    /* Strip leading 0x70: shift a8[5..4+n-1] -> a8[4..4+n-2] */
    addi    a11, a10, -1
    movi    a12, 0
1:  bgeu    a12, a11, 2f
    add     a13, a8, a12
    l8ui    a14, a13, 5
    s8i     a14, a13, 4
    addi    a12, a12, 1
    j       1b
2:  addi    a6, a11, 4
    j       .Lxrap_rq_send

.Lxrap_rq_mcrs_acl:
    /* Admin-only check: idx < admin_cnt && (perm & 3) == PERM_ACL_ADMIN */
    l32i    a9, sp, 500             /* idx */
    l32i    a10, sp, 492            /* admin_cnt */
    bgeu    a9, a10, .Lxrap_ret0
    l8ui    a9, a7, 32              /* acl->perm */
    extui   a9, a9, 0, 2
    movi    a10, PERM_ACL_ADMIN
    bne     a9, a10, .Lxrap_ret0

    /* offset = (dec_len >= 7) ? plain[6] : 0 */
    movi    a9, 0
    movi    a10, 7
    bltu    a6, a10, 1f
    l8ui    a9, sp, 38
1:  s32i    a9, sp, 508             /* [508] = offset */

    /* Compute flood-safe max_bytes = 144 (or 156 - path_bytes when flood) */
    movi    a14, 144
    l8ui    a10, a3, PKT_OFF_HEADER
    extui   a10, a10, 0, 2
    movi    a11, 1
    bltu    a11, a10, 2f
    l8ui    a10, a3, PKT_OFF_PATH_LEN
    extui   a11, a10, 6, 2
    movi    a12, 3
    beq     a11, a12, 2f
    addi    a11, a11, 1
    extui   a10, a10, 0, 6
    mull    a10, a11, a10           /* path_bytes */
    movi    a11, 156
    bgeu    a10, a11, 2f
    sub     a11, a11, a10
    bgeu    a11, a14, 2f
    mov     a14, a11
    movi    a11, 14                 /* at least 1 row (7+7) */
    bgeu    a14, a11, 2f
    mov     a14, a11
2:  s32i    a14, sp, 512            /* [512] = max_bytes */

    /* Serve directly from g_rptr_admin_acl (40B stride, perm != 0) */
    movi    a9, g_rptr_admin_cnt
    l32i    a9, a9, 0
    movi    a10, 16
    bgeu    a10, a9, 3f
    mov     a9, a10
3:  s32i    a9, sp, 516             /* [516] = cnt */

    movi    a10, g_rptr_admin_acl   /* slot ptr */
    movi    a11, 0                  /* i */
    movi    a6, 7                   /* reply_len (4B ts + 3B hdr) */
    movi    a12, 0                  /* total visible */
    movi    a13, 0                  /* returned */
    s32i    a12, sp, 488            /* [488] = total */
    s32i    a13, sp, 496            /* [496] = returned */

.Lxra_macl_lp:
    l32i    a9, sp, 516
    bgeu    a11, a9, .Lxra_macl_done
    l8ui    a12, a10, 32            /* perm */
    beqz    a12, .Lxra_macl_nx
    /* Room filter: if room mode enabled (flags bit 2), show admins only */
    l16ui   a13, a2, NODE_OFF_FLAGS
    extui   a13, a13, 2, 1
    beqz    a13, 4f
    extui   a14, a12, 0, 2
    movi    a15, PERM_ACL_ADMIN
    bne     a14, a15, .Lxra_macl_nx
4:  l32i    a13, sp, 488            /* total */
    l32i    a14, sp, 508            /* offset */
    bltu    a13, a14, 6f
    addi    a14, a6, 7
    l32i    a15, sp, 512            /* max_bytes */
    bltu    a15, a14, 6f
    /* Emit 6B pub + 1B perm at a8 + a6 */
    add     a15, a8, a6
    l8ui    a14, a10, 0; s8i a14, a15, 0
    l8ui    a14, a10, 1; s8i a14, a15, 1
    l8ui    a14, a10, 2; s8i a14, a15, 2
    l8ui    a14, a10, 3; s8i a14, a15, 3
    l8ui    a14, a10, 4; s8i a14, a15, 4
    l8ui    a14, a10, 5; s8i a14, a15, 5
    s8i     a12, a15, 6
    addi    a6, a6, 7
    l32i    a14, sp, 496
    addi    a14, a14, 1
    s32i    a14, sp, 496            /* returned++ */
6:  addi    a13, a13, 1
    s32i    a13, sp, 488            /* total++ */
.Lxra_macl_nx:
    addi    a10, a10, 40
    addi    a11, a11, 1
    j       .Lxra_macl_lp

.Lxra_macl_done:
    movi    a9, MCRS_SUB_ACL_PAGE
    s8i     a9, a8, 4
    l32i    a9, sp, 488
    s8i     a9, a8, 5               /* total */
    l32i    a9, sp, 496
    s8i     a9, a8, 6               /* returned */
    j       .Lxrap_rq_send

.Lxrap_rq_ota:
    /* Admin-only LoRa OTA (0xF0..0xF6) -> mc_ota_dispatch_active */
    l32i    a10, sp, 500
    l32i    a11, sp, 492
    bgeu    a10, a11, .Lxrap_ret0
    l8ui    a10, a7, 32
    extui   a10, a10, 0, 2
    movi    a11, PERM_ACL_ADMIN
    bne     a10, a11, .Lxrap_ret0
    movi    a9, mc_ota_dispatch_active
    beqz    a9, .Lxrap_ret0
    l8ui    a10, sp, 36
    addi    a11, sp, 37
    addi    a12, a6, -5
    movi    a13, 220
    add     a13, sp, a13
    movi    a14, 140
    callx8  a9
    beqz    a10, .Lxrap_rq_ota_nr
    addi    a6, a10, 4
    j       .Lxrap_rq_send
.Lxrap_rq_ota_nr:
    beqz    a4, .Lxrap_ret1
    s16i    a10, a4, PKT_OFF_PAYLOAD_LEN
    j       .Lxrap_ret1

.Lxrap_rq_send:
    movi    a9, 0; s32i a9, a4, 0; s32i a9, a4, 4; s32i a9, a4, 8
    l8ui    a8, a3, PKT_OFF_HEADER; extui a8, a8, 0, 2
    movi    a9, 1; bltu a9, a8, .Lxrap_rq_dir
    l8ui    a8, a3, PKT_OFF_PATH_LEN
    extui   a9, a8, 6, 2; movi a10, 3; beq a9, a10, .Lxrap_rq_dir
    addi    a9, a9, 1; extui a10, a8, 0, 6; mull a9, a9, a10 /* path_bytes */
    add     a10, a9, a6; addi a10, a10, 2
    movi    a11, 158; bltu a11, a10, .Lxrap_rq_dir

    addi    a10, sp, 32
    s8i     a8, a10, 0
    movi    a11, 0
1:  bgeu    a11, a9, 2f
    addi    a12, a3, PKT_OFF_PATH; add a12, a12, a11; l8ui a12, a12, 0
    addi    a13, a10, 1; add a13, a13, a11; s8i a12, a13, 0
    addi    a11, a11, 1; j 1b
2:  addi    a11, a9, 1
    movi    a12, MC_PT_RESPONSE; add a13, a10, a11; s8i a12, a13, 0
    addi    a11, a11, 1
    movi    a12, 216; add a12, sp, a12
    movi    a13, 0
3:  bgeu    a13, a6, 4f
    add     a14, a12, a13; l8ui a14, a14, 0
    add     a15, a10, a11; add a15, a15, a13; s8i a14, a15, 0
    addi    a13, a13, 1; j 3b
4:  add     a13, a11, a6
    mov     a10, sp; addi a11, a4, (PKT_OFF_PAYLOAD + 2); addi a12, sp, 32
    call8   mc_encrypt_then_mac
    addi    a10, a10, 2; s16i a10, a4, PKT_OFF_PAYLOAD_LEN
    movi    a8, ((MC_PT_PATH << 2) | MC_ROUTE_FLOOD); s8i a8, a4, PKT_OFF_HEADER
    l8ui    a8, a7, 0; s8i a8, a4, (PKT_OFF_PAYLOAD + 0)
    l8ui    a8, a2, NODE_OFF_PUB_KEY; s8i a8, a4, (PKT_OFF_PAYLOAD + 1)
    j       .Lxrap_ret1

.Lxrap_rq_dir:
    mov     a10, sp; addi a11, a4, (PKT_OFF_PAYLOAD + 2)
    movi    a12, 216; add a12, sp, a12; mov a13, a6
    call8   mc_encrypt_then_mac
    addi    a10, a10, 2; s16i a10, a4, PKT_OFF_PAYLOAD_LEN
    movi    a8, ((MC_PT_RESPONSE << 2) | MC_ROUTE_FLOOD); s8i a8, a4, PKT_OFF_HEADER
    l8ui    a8, a7, 0; s8i a8, a4, (PKT_OFF_PAYLOAD + 0)
    l8ui    a8, a2, NODE_OFF_PUB_KEY; s8i a8, a4, (PKT_OFF_PAYLOAD + 1)

.Lxrap_ret1:
    movi    a2, 1
    retw.n
.Lxrap_ret0:
    movi    a2, 0
    retw.n
    .size mc_repeater_rx_admin_pkt, .-mc_repeater_rx_admin_pkt
