/* ============================================================================
 * MeshCore Pure RISC-V RV32IMAC — Repeater Over-the-Air Admin Login & ACL
 * Split from arch/rv32/core/repeater.S for modular navigation.
 * ============================================================================ */

.include "meshcore_consts.inc"

.equ NODE_FLAG_ADVERT_PENDING,  0x0100
.equ NODE_FLAG_REBOOT_PENDING,  0x0200
.equ NODE_FLAG_RADIO_DIRTY,     0x0400

/* Phase 2 per-node config fields inside NodeState._pad (996..1015) */
.equ NODE_OFF_SEEN_SIZE,        1002    /* u16 (0 -> default 160; 160..512) */
.equ NODE_OFF_FLOOD_TTL,        1004    /* u8  (0=off, 5..60) */


/* ============================================================================
 * Over-the-Air Admin Login, CLI, Status/Telemetry/MCRS REQ & Node Discover
 * ============================================================================ */
.weak mc_pass_throttle_check
.weak mc_mcrs_handle_cmd
.weak mc_telem_handle_sub
.weak mc_telem_handle_unsub
.weak mc_ota_dispatch_active

.section .rodata.repeater_admin, "a", @progbits
.Lrap_ver_nl:       .asciz "ommesh-fw 1\n"

.section .text.mc_repeater_admin_air, "ax", @progbits
.balign 4
.globl mc_repeater_acl_upsert
.type mc_repeater_acl_upsert, @function
mc_repeater_acl_upsert:
    li      a3, 0
.globl mc_repeater_acl_upsert_ex
.type mc_repeater_acl_upsert_ex, @function
mc_repeater_acl_upsert_ex:
    /* a0=pub32, a1=perm, a2=last_ts, a3=shared_login -> 1/0 (#3950, #4014) */
    beqz    a0, .Lrau_fail
    la      t0, g_rptr_admin_cnt
    lw      t1, 0(t0)
    la      t2, g_rptr_admin_acl
    li      t3, 0
.Lrau_find:
    bgeu    t3, t1, .Lrau_add
    li      t4, 0
1:  add     t5, t2, t4
    lbu     t5, 0(t5)
    add     t6, a0, t4
    lbu     t6, 0(t6)
    bne     t5, t6, .Lrau_next
    addi    t4, t4, 1
    li      t5, 32
    bltu    t4, t5, 1b
    /* Existing entry: shared_login must not overwrite saved entry (#4014) */
    beqz    a3, .Lrau_write
    lbu     t4, 32(t2)
    beqz    t4, .Lrau_write
    lbu     t4, 33(t2)
    bnez    t4, .Lrau_write
    sw      a2, 36(t2)
    li      a0, 1
    ret
.Lrau_next:
    addi    t2, t2, 40
    addi    t3, t3, 1
    j       .Lrau_find
.Lrau_add:
    li      t4, 16
    bgeu    t1, t4, .Lrau_evict
    addi    t3, t1, 1
    sw      t3, 0(t0)
    j       .Lrau_cp
.Lrau_evict:
    /* v1.19 (#3950, #4014): evict oldest unsaved first; shared never evicts saved; never evict admin */
    la      t2, g_rptr_admin_acl
    li      t3, 0
    li      a4, 0                   /* oldest_non_admin_ptr */
    li      a5, -1                  /* oldest_non_admin_ts */
    li      a6, 0                   /* oldest_unsaved_ptr */
    li      a7, -1                  /* oldest_unsaved_ts */
.Lrau_ev_lp:
    li      t4, 16
    bgeu    t3, t4, .Lrau_ev_done
    lbu     t4, 32(t2)
    andi    t5, t4, 3
    li      t6, 3
    beq     t5, t6, .Lrau_ev_nxt
    lw      t6, 36(t2)
    beqz    t4, .Lrau_ev_uns
    lbu     t5, 33(t2)
    beqz    t5, .Lrau_ev_any
.Lrau_ev_uns:
    beqz    a6, .Lrau_ev_uns_take
    bgeu    t6, a7, .Lrau_ev_any
.Lrau_ev_uns_take:
    mv      a6, t2
    mv      a7, t6
.Lrau_ev_any:
    beqz    a4, .Lrau_ev_take
    bgeu    t6, a5, .Lrau_ev_nxt
.Lrau_ev_take:
    mv      a4, t2
    mv      a5, t6
.Lrau_ev_nxt:
    addi    t2, t2, 40
    addi    t3, t3, 1
    j       .Lrau_ev_lp
.Lrau_ev_done:
    bnez    a6, .Lrau_use_uns
    bnez    a3, .Lrau_fail
    beqz    a4, .Lrau_fail
    mv      t2, a4
    j       .Lrau_cp
.Lrau_use_uns:
    mv      t2, a6
.Lrau_cp:
    li      t4, 0
2:  add     t5, a0, t4
    lbu     t5, 0(t5)
    add     t6, t2, t4
    sb      t5, 0(t6)
    addi    t4, t4, 1
    li      t5, 32
    bltu    t4, t5, 2b
.Lrau_write:
    sb      a1, 32(t2)
    sb      a3, 33(t2)
    sw      a2, 36(t2)
    li      a0, 1
    ret
.Lrau_fail:
    li      a0, 0
    ret
.size mc_repeater_acl_upsert_ex, .-mc_repeater_acl_upsert_ex
.size mc_repeater_acl_upsert, .-mc_repeater_acl_upsert

/* u32 mc_repeater_rx_admin_pkt(NodeState *node, const Packet *pkt,
 *                              Packet *out_reply_pkt, Packet *out_ack_pkt) */
.balign 4
.globl mc_repeater_rx_admin_pkt
.type mc_repeater_rx_admin_pkt, @function
mc_repeater_rx_admin_pkt:
    /* Frame: 432B (16B aligned):
     *   sp+0..31    secret32
     *   sp+32..215  plain_buf (184B)
     *   sp+216..375 reply_buf (160B)
     *   sp+376..431 saved ra, s0..s7 */
    addi    sp, sp, -432
    sw      ra, 428(sp)
    sw      s0, 424(sp)
    sw      s1, 420(sp)
    sw      s2, 416(sp)
    sw      s3, 412(sp)
    sw      s4, 408(sp)
    sw      s5, 404(sp)
    sw      s6, 400(sp)
    sw      s7, 396(sp)

    beqz    a0, .Lrap_ret0
    beqz    a1, .Lrap_ret0
    mv      s0, a0                      /* node */
    mv      s1, a1                      /* pkt */
    mv      s2, a2                      /* out_reply_pkt */
    mv      s3, a3                      /* out_ack_pkt */
    beqz    s2, 1f
    sh      zero, PKT_OFF_PAYLOAD_LEN(s2)
1:  beqz    s3, 2f
    sh      zero, PKT_OFF_PAYLOAD_LEN(s3)
2:
    lbu     t0, PKT_OFF_HEADER(s1)
    srli    t0, t0, MC_PH_TYPE_SHIFT
    andi    t0, t0, MC_PH_TYPE_MASK
    li      t1, MC_PT_ANON_REQ; beq t0, t1, .Lrap_anon
    li      t1, MC_PT_TXT_MSG;  beq t0, t1, .Lrap_txt
    li      t1, MC_PT_REQ;      beq t0, t1, .Lrap_req
    li      t1, MC_PT_CONTROL;  beq t0, t1, .Lrap_ctrl
    j       .Lrap_ret0

/* --- ANON_REQ admin login --- */
.Lrap_anon:
    lhu     s4, PKT_OFF_PAYLOAD_LEN(s1)
    li      t0, 51; bltu s4, t0, .Lrap_ret0
    li      t0, MC_MAX_PACKET_PAYLOAD; bgtu s4, t0, .Lrap_ret0
    lbu     t0, PKT_OFF_PAYLOAD(s1)
    lbu     t1, NODE_OFF_PUB_KEY(s0)
    bne     t0, t1, .Lrap_ret0

    la      t0, mc_pass_throttle_check
    beqz    t0, 1f
    mv      a0, s0
    lw      a1, NODE_OFF_UPTIME_MS(s0)
    li      a2, 0
    jalr    ra, t0, 0
    beqz    a0, .Lrap_ret0
1:
    addi    a0, s0, NODE_OFF_PRV_KEY
    addi    a1, s1, (PKT_OFF_PAYLOAD + 1)
    mv      a2, sp
    call    mc_ed25519_key_exchange
    beqz    a0, .Lrap_ret0

    mv      a0, sp
    addi    a1, sp, 32
    addi    a2, s1, (PKT_OFF_PAYLOAD + 33)
    addi    a3, s4, -33
    call    mc_mac_then_decrypt
    li      t0, 5
    blt     a0, t0, .Lrap_ret0
    mv      s4, a0                      /* dec_len */
    addi    s5, sp, 32
    add     t0, s5, a0
    sb      zero, 0(t0)

    lbu     t0, 4(s5)
    beqz    t0, 2f
    li      t1, ' '
    bltu    t0, t1, .Lrap_anon_type
2:
    addi    t1, s5, 4
    addi    t2, s0, NODE_OFF_ADMIN_PASS
    li      t3, 0
3:  add     t4, t1, t3
    lbu     t4, 0(t4)
    add     t5, t2, t3
    lbu     t5, 0(t5)
    bne     t4, t5, .Lrap_try_ro
    beqz    t4, .Lrap_ok_admin
    addi    t3, t3, 1
    li      t6, 16
    bltu    t3, t6, 3b
    j       .Lrap_ok_admin

.Lrap_try_ro:
    la      t2, g_rptr_ro_pass
    lbu     t4, 0(t2)
    beqz    t4, .Lrap_try_guest
    li      t3, 0
31: add     t4, t1, t3
    lbu     t4, 0(t4)
    add     t5, t2, t3
    lbu     t5, 0(t5)
    bne     t4, t5, .Lrap_try_guest
    beqz    t4, .Lrap_ok_ro
    addi    t3, t3, 1
    li      t6, 16
    bltu    t3, t6, 31b
    j       .Lrap_ok_ro

.Lrap_try_guest:
    addi    t2, s0, NODE_OFF_GUEST_PASS
    lbu     t4, 0(t2)
    beqz    t4, .Lrap_bad_pw
    li      t3, 0
32: add     t4, t1, t3
    lbu     t4, 0(t4)
    add     t5, t2, t3
    lbu     t5, 0(t5)
    bne     t4, t5, .Lrap_bad_pw
    beqz    t4, .Lrap_ok_guest
    addi    t3, t3, 1
    li      t6, 16
    bltu    t3, t6, 32b
    j       .Lrap_ok_guest

.Lrap_ok_admin:
    li      s6, PERM_ACL_ADMIN
    li      s7, 0
    j       .Lrap_login_ok
.Lrap_ok_ro:
    li      s6, PERM_ACL_RO
    li      s7, 1
    j       .Lrap_login_ok
.Lrap_ok_guest:
    li      s6, PERM_ACL_GUEST
    li      s7, 1
    j       .Lrap_login_ok

.Lrap_bad_pw:
    la      t0, mc_pass_throttle_check
    beqz    t0, .Lrap_ret0
    mv      a0, s0
    lw      a1, NODE_OFF_UPTIME_MS(s0)
    li      a2, 1
    jalr    ra, t0, 0
    j       .Lrap_ret0

.Lrap_login_ok:
    addi    a0, s1, (PKT_OFF_PAYLOAD + 1)
    mv      a1, s6
    li      a2, 0
    mv      a3, s7
    call    mc_repeater_acl_upsert_ex
    beqz    a0, .Lrap_ret0

    beqz    s2, .Lrap_ret1
    mv      s7, s6                  /* save perm in s7 before reusing s6 for reply_buf */
    addi    s6, sp, 216
    lw      t0, NODE_OFF_RTC_SEC(s0)
    sb      t0, 0(s6)
    srli    t1, t0, 8;  sb t1, 1(s6)
    srli    t1, t0, 16; sb t1, 2(s6)
    srli    t1, t0, 24; sb t1, 3(s6)
    sb      zero, 4(s6); sb zero, 5(s6)
    li      t1, PERM_ACL_ADMIN
    li      t0, 0
    bne     s7, t1, 41f
    li      t0, 1
41: sb      t0, 6(s6)
    sb      s7, 7(s6)
    sb      zero, 8(s6); sb zero, 9(s6); sb zero, 10(s6); sb zero, 11(s6)
    li      t0, 11; sb t0, 12(s6)

    sw      zero, 0(s2); sw zero, 4(s2); sw zero, 8(s2)
    mv      a0, sp
    addi    a1, s2, (PKT_OFF_PAYLOAD + 2)
    mv      a2, s6
    li      a3, 13
    call    mc_encrypt_then_mac
    beqz    a0, .Lrap_ret1
    addi    a0, a0, 2
    sh      a0, PKT_OFF_PAYLOAD_LEN(s2)
    li      t0, ((MC_PT_RESPONSE << 2) | MC_ROUTE_FLOOD)
    sb      t0, PKT_OFF_HEADER(s2)
    lbu     t0, (PKT_OFF_PAYLOAD + 1)(s1)
    sb      t0, (PKT_OFF_PAYLOAD + 0)(s2)
    lbu     t0, NODE_OFF_PUB_KEY(s0)
    sb      t0, (PKT_OFF_PAYLOAD + 1)(s2)
    j       .Lrap_ret1

/* --- Direct ANON_REQ types: REGIONS (0x01), OWNER (0x02), BASIC (0x03), TIME (0x1E) --- */
.weak mc_timeserve_handle_req
.Lrap_anon_type:
    li      t1, ANON_REQ_TYPE_TIME
    bne     t0, t1, 10f
    la      t2, mc_timeserve_handle_req
    beqz    t2, .Lrap_ret0
    mv      a0, s0
    mv      a1, s1
    mv      a2, sp
    mv      a3, s5
    mv      a4, s4
    mv      a5, s2
    jalr    ra, t2, 0
    beqz    a0, .Lrap_ret0
    j       .Lrap_ret1
10: beqz    s2, .Lrap_ret0
    li      t1, ANON_REQ_TYPE_REGIONS
    bltu    t0, t1, .Lrap_ret0
    li      t1, ANON_REQ_TYPE_BASIC
    bgtu    t0, t1, .Lrap_ret0
    sw      t0, 384(sp)                 /* save kind */

    /* Require direct route (MC_ROUTE_DIRECT=2 or MC_ROUTE_TRANSPORT_DIRECT=3) */
    lbu     t1, PKT_OFF_HEADER(s1)
    andi    t1, t1, MC_PH_ROUTE_MASK
    li      t2, MC_ROUTE_DIRECT
    bltu    t1, t2, .Lrap_ret0

    /* Validate anon_prologue: dec_len >= 6, hash_sz <= 3, rpath_bytes <= 64, 6 + rpath_bytes <= dec_len */
    li      t1, 6
    bltu    s4, t1, .Lrap_ret0
    lbu     s6, 5(s5)                   /* rpath_len */
    srli    t1, s6, 6
    li      t2, 3
    bgeu    t1, t2, .Lrap_ret0
    addi    t1, t1, 1                   /* hash_sz (1..3) */
    andi    t2, s6, 0x3F                /* hop_count */
    mul     s7, t1, t2                  /* rpath_bytes */
    li      t2, 64
    bgtu    s7, t2, .Lrap_ret0
    addi    t2, s7, 6
    bgtu    t2, s4, .Lrap_ret0

    /* Build reply plaintext in reply_buf (sp+216): [sender_ts(4B), rtc_sec(4B), ...] */
    addi    t3, sp, 216
    lbu     t0, 0(s5)
    sb      t0, 0(t3)
    lbu     t0, 1(s5)
    sb      t0, 1(t3)
    lbu     t0, 2(s5)
    sb      t0, 2(t3)
    lbu     t0, 3(s5)
    sb      t0, 3(t3)
    lw      t0, NODE_OFF_RTC_SEC(s0)
    sb      t0, 4(t3)
    srli    t1, t0, 8
    sb      t1, 5(t3)
    srli    t1, t0, 16
    sb      t1, 6(t3)
    srli    t1, t0, 24
    sb      t1, 7(t3)

    lw      t0, 384(sp)
    li      t1, ANON_REQ_TYPE_REGIONS
    beq     t0, t1, .Lan_regions
    li      t1, ANON_REQ_TYPE_OWNER
    beq     t0, t1, .Lan_owner

    /* ANON_REQ_TYPE_BASIC (0x03): ((flags & 1) == 0 ? 0x80 : 0x00) */
    lhu     t1, NODE_OFF_FLAGS(s0)
    andi    t1, t1, 1
    li      t2, 0x80
    beqz    t1, 1f
    li      t2, 0
1:  sb      t2, 8(t3)
    li      a3, 9
    j       .Lan_send

.Lan_regions:
    li      t1, '*'
    sb      t1, 8(t3)
    li      a3, 9
    j       .Lan_send

.Lan_owner:
    li      a3, 8
    li      t6, 150
    addi    t1, s0, NODE_OFF_NAME
1:  bgeu    a3, t6, .Lan_send
    lbu     t2, 0(t1)
    beqz    t2, 2f
    add     t4, t3, a3
    sb      t2, 0(t4)
    addi    a3, a3, 1
    addi    t1, t1, 1
    j       1b
2:  bgeu    a3, t6, .Lan_send
    li      t2, '\n'
    add     t4, t3, a3
    sb      t2, 0(t4)
    addi    a3, a3, 1
    la      t1, g_rptr_owner_info
3:  bgeu    a3, t6, .Lan_send
    lbu     t2, 0(t1)
    beqz    t2, .Lan_send
    add     t4, t3, a3
    sb      t2, 0(t4)
    addi    a3, a3, 1
    addi    t1, t1, 1
    j       3b

.Lan_send:
    sw      zero, 0(s2)
    sw      zero, 4(s2)
    sw      zero, 8(s2)
    li      t0, ((MC_PT_RESPONSE << 2) | MC_ROUTE_DIRECT)
    sb      t0, PKT_OFF_HEADER(s2)
    sb      s6, PKT_OFF_PATH_LEN(s2)
    li      t0, 0
1:  bgeu    t0, s7, 2f
    addi    t1, s5, 6
    add     t1, t1, t0
    lbu     t1, 0(t1)
    addi    t2, s2, PKT_OFF_PATH
    add     t2, t2, t0
    sb      t1, 0(t2)
    addi    t0, t0, 1
    j       1b
2:  mv      a0, sp
    addi    a1, s2, (PKT_OFF_PAYLOAD + 2)
    addi    a2, sp, 216
    call    mc_encrypt_then_mac
    beqz    a0, .Lrap_ret1
    addi    a0, a0, 2
    sh      a0, PKT_OFF_PAYLOAD_LEN(s2)
    lbu     t0, (PKT_OFF_PAYLOAD + 1)(s1)
    sb      t0, (PKT_OFF_PAYLOAD + 0)(s2)
    lbu     t0, NODE_OFF_PUB_KEY(s0)
    sb      t0, (PKT_OFF_PAYLOAD + 1)(s2)
    j       .Lrap_ret1

/* --- TXT_MSG from ACL admin --- */
.Lrap_txt:
    lhu     s4, PKT_OFF_PAYLOAD_LEN(s1)
    li      t0, 20; bltu s4, t0, .Lrap_ret0
    li      t0, MC_MAX_PACKET_PAYLOAD; bgtu s4, t0, .Lrap_ret0
    lbu     t0, (PKT_OFF_PAYLOAD + 0)(s1)
    lbu     t1, NODE_OFF_PUB_KEY(s0)
    bne     t0, t1, .Lrap_ret0

    lbu     s5, (PKT_OFF_PAYLOAD + 1)(s1) /* src_hash */
    la      t0, g_rptr_admin_cnt
    lw      s6, 0(t0)
    la      s7, g_rptr_admin_acl
    li      t0, 0
.Lrap_acl_lp:
    bgeu    t0, s6, .Lrap_ret0
    lbu     t1, 32(s7)
    li      t2, 3
    bltu    t1, t2, .Lrap_acl_nxt
    lbu     t1, 0(s7)
    bne     t1, s5, .Lrap_acl_nxt

    sw      t0, 388(sp)
    addi    a0, s0, NODE_OFF_PRV_KEY
    mv      a1, s7
    mv      a2, sp
    call    mc_ed25519_key_exchange
    beqz    a0, .Lrap_acl_nxt_r

    mv      a0, sp
    addi    a1, sp, 32
    addi    a2, s1, (PKT_OFF_PAYLOAD + 2)
    addi    a3, s4, -2
    call    mc_mac_then_decrypt
    lw      t0, 388(sp)
    li      t1, 6
    bge     a0, t1, .Lrap_txt_dec
    j       .Lrap_acl_nxt
.Lrap_acl_nxt_r:
    lw      t0, 388(sp)
.Lrap_acl_nxt:
    addi    s7, s7, 40
    addi    t0, t0, 1
    j       .Lrap_acl_lp

.Lrap_txt_dec:
    mv      s4, a0                      /* dec_len */
    addi    s5, sp, 32                  /* plain_buf */
    lbu     t0, 4(s5)
    srli    t0, t0, 2
    li      t1, MC_TXT_TYPE_CLI_COMMAND
    bgtu    t0, t1, .Lrap_ret0
    li      t1, MC_TXT_TYPE_SIGNED_PLAIN
    beq     t0, t1, .Lrap_ret0
    mv      s6, t0                      /* txt_type */

    lbu     t2, 0(s5)
    lbu     t1, 1(s5); slli t1, t1, 8;  or t2, t2, t1
    lbu     t1, 2(s5); slli t1, t1, 16; or t2, t2, t1
    lbu     t1, 3(s5); slli t1, t1, 24; or t2, t2, t1
    lw      t3, 36(s7)
    bltu    t2, t3, .Lrap_ret1
    sw      t2, 36(s7)
    sw      t2, NODE_OFF_LAST_ADMIN_TS(s0)
    sw      t2, 388(sp)                 /* save sender_ts */

    addi    t1, s5, 5
    addi    t3, s4, -5
    li      t0, 0
1:  bgeu    t0, t3, 2f
    add     t4, t1, t0; lbu t4, 0(t4)
    beqz    t4, 2f
    addi    t0, t0, 1
    j       1b
2:  mv      s4, t0                      /* text_len */

    bnez    s6, .Lrap_run_cli
    beqz    s3, .Lrap_run_cli
    addi    sp, sp, -144
    mv      a0, sp; call mc_sha256_init
    mv      a0, sp; addi a1, sp, (144 + 32); addi a2, s4, 5; call mc_sha256_update
    mv      a0, sp; mv a1, s7; li a2, 32; call mc_sha256_update
    mv      a0, sp; addi a1, sp, 108; call mc_sha256_final
    sw      zero, 0(s3); sw zero, 4(s3); sw zero, 8(s3)
    li      t0, ((MC_PT_ACK << 2) | MC_ROUTE_FLOOD)
    sb      t0, PKT_OFF_HEADER(s3)
    li      t0, 4
    sh      t0, PKT_OFF_PAYLOAD_LEN(s3)
    lbu     t0, 108(sp); sb t0, (PKT_OFF_PAYLOAD + 0)(s3)
    lbu     t0, 109(sp); sb t0, (PKT_OFF_PAYLOAD + 1)(s3)
    lbu     t0, 110(sp); sb t0, (PKT_OFF_PAYLOAD + 2)(s3)
    lbu     t0, 111(sp); sb t0, (PKT_OFF_PAYLOAD + 3)(s3)
    addi    sp, sp, 144

.Lrap_run_cli:
    lw      t2, 388(sp)
    la      t0, g_rptr_cli_sender_ts
    sw      t2, 0(t0)

    mv      a0, s0
    addi    a1, s5, 5
    mv      a2, s4
    addi    a3, sp, (216 + 5)
    li      a4, 135
    call    mc_repeater_cli

    la      t0, g_rptr_cli_sender_ts
    sw      zero, 0(t0)

    beqz    a0, .Lrap_ret1
    beqz    s2, .Lrap_ret1
    mv      s4, a0                      /* reply_len */

    addi    t2, sp, 216
    lw      t0, NODE_OFF_RTC_SEC(s0)
    lw      t1, 388(sp)
    bne     t0, t1, 1f
    addi    t0, t0, 1
1:  sb      t0, 0(t2)
    srli    t1, t0, 8;  sb t1, 1(t2)
    srli    t1, t0, 16; sb t1, 2(t2)
    srli    t1, t0, 24; sb t1, 3(t2)
    li      t0, (MC_TXT_TYPE_CLI_DATA << 2)
    sb      t0, 4(t2)

    sw      zero, 0(s2); sw zero, 4(s2); sw zero, 8(s2)
    mv      a0, sp
    addi    a1, s2, (PKT_OFF_PAYLOAD + 2)
    mv      a2, t2
    addi    a3, s4, 5
    call    mc_encrypt_then_mac
    beqz    a0, .Lrap_ret1
    addi    a0, a0, 2
    sh      a0, PKT_OFF_PAYLOAD_LEN(s2)
    li      t0, ((MC_PT_TXT_MSG << 2) | MC_ROUTE_FLOOD)
    sb      t0, PKT_OFF_HEADER(s2)
    lbu     t0, 0(s7)
    sb      t0, (PKT_OFF_PAYLOAD + 0)(s2)
    lbu     t0, NODE_OFF_PUB_KEY(s0)
    sb      t0, (PKT_OFF_PAYLOAD + 1)(s2)
    j       .Lrap_ret1

/* --- MC_PT_CONTROL (0x0B): CTL_TYPE_NODE_DISCOVER_REQ (0x80) -> RESP (0x92) --- */
.Lrap_ctrl:
    beqz    s2, .Lrap_ret0
    lhu     s4, PKT_OFF_PAYLOAD_LEN(s1)
    li      t0, 6; bltu s4, t0, .Lrap_ret0
    addi    s5, s1, PKT_OFF_PAYLOAD
    lbu     t0, 0(s5)
    andi    t1, t0, 0xF0
    li      t2, CTL_TYPE_NODE_DISCOVER_REQ
    bne     t1, t2, .Lrap_ret0
    lbu     t1, 1(s5)
    andi    t1, t1, (1 << MC_ADV_TYPE_REPEATER)
    beqz    t1, .Lrap_ret0

    sw      zero, 0(s2); sw zero, 4(s2); sw zero, 8(s2)
    li      t1, ((MC_PT_CONTROL << 2) | MC_ROUTE_DIRECT)
    sb      t1, PKT_OFF_HEADER(s2)
    sb      zero, PKT_OFF_PATH_LEN(s2)
    andi    t0, t0, 1
    li      t3, 32
    beqz    t0, 1f
    li      t3, 8
1:  addi    t2, t3, 6
    sh      t2, PKT_OFF_PAYLOAD_LEN(s2)
    addi    s6, s2, PKT_OFF_PAYLOAD
    li      t0, (CTL_TYPE_NODE_DISCOVER_RESP | MC_ADV_TYPE_REPEATER)
    sb      t0, 0(s6)
    lbu     t0, PKT_OFF_SNR(s1)
    sb      t0, 1(s6)
    li      t1, 2
2:  add     t2, s5, t1; lbu t2, 0(t2); add t4, s6, t1; sb t2, 0(t4)
    addi    t1, t1, 1; li t2, 6; bltu t1, t2, 2b
    li      t1, 0
3:  addi    t2, s0, NODE_OFF_PUB_KEY; add t2, t2, t1; lbu t2, 0(t2)
    addi    t4, s6, 6; add t4, t4, t1; sb t2, 0(t4)
    addi    t1, t1, 1; bltu t1, t3, 3b
    j       .Lrap_ret1

/* --- MC_PT_REQ (0x00): GET_STATUS (0x01), GET_TELEMETRY (0x03), MCRS (0x70) --- */
.Lrap_req:
    beqz    s2, .Lrap_ret0
    lhu     s4, PKT_OFF_PAYLOAD_LEN(s1)
    li      t0, 20; bltu s4, t0, .Lrap_ret0
    li      t0, MC_MAX_PACKET_PAYLOAD; bgtu s4, t0, .Lrap_ret0
    lbu     t0, (PKT_OFF_PAYLOAD + 0)(s1)
    lbu     t1, NODE_OFF_PUB_KEY(s0)
    bne     t0, t1, .Lrap_ret0

    lbu     s5, (PKT_OFF_PAYLOAD + 1)(s1)
    la      t0, g_rptr_admin_cnt; lw s6, 0(t0)
    lw      t1, NODE_OFF_NEIGHBOR_COUNT(s0)
    li      t2, NEIGHBOR_MAX; bleu t1, t2, 1f; mv t1, t2
1:  add     t2, s6, t1
    sw      t2, 384(sp)                 /* total candidates */
    li      t0, 0
.Lrap_req_lp:
    lw      t2, 384(sp)
    bgeu    t0, t2, .Lrap_ret0
    bgeu    t0, s6, .Lrap_req_nbr
    la      t1, g_rptr_admin_acl
    li      t3, 40
    mul     t3, t0, t3
    add     s7, t1, t3
    j       .Lrap_req_chk
.Lrap_req_nbr:
    sub     t1, t0, s6
    li      t3, NEIGHBOR_STRIDE
    mul     t3, t1, t3
    addi    s7, s0, NODE_OFF_NEIGHBORS
    add     s7, s7, t3
.Lrap_req_chk:
    lbu     t1, 0(s7)
    bne     t1, s5, .Lrap_req_nxt
    sw      t0, 388(sp)
    addi    a0, s0, NODE_OFF_PRV_KEY
    mv      a1, s7
    mv      a2, sp
    call    mc_ed25519_key_exchange
    beqz    a0, .Lrap_req_nxt_r
    mv      a0, sp
    addi    a1, sp, 32
    addi    a2, s1, (PKT_OFF_PAYLOAD + 2)
    addi    a3, s4, -2
    call    mc_mac_then_decrypt
    lw      t0, 388(sp)
    li      t1, 5
    bge     a0, t1, .Lrap_req_dec
    j       .Lrap_req_nxt
.Lrap_req_nxt_r:
    lw      t0, 388(sp)
.Lrap_req_nxt:
    addi    t0, t0, 1
    j       .Lrap_req_lp

.Lrap_req_dec:
    /* Save acl_slot_or_null in 384(sp): (idx=t0 < admin_cnt=s6 ? s7 : 0) */
    li      t1, 0
    bgeu    t0, s6, 10f
    mv      t1, s7
10: sw      t1, 384(sp)
    mv      s4, a0
    addi    s5, sp, 32                  /* plain_buf */
    addi    s6, sp, 216                 /* reply_buf */
    li      t0, 0
1:  add     t1, s6, t0; sw zero, 0(t1); addi t0, t0, 4; li t2, 64; bltu t0, t2, 1b
    lbu     t0, 0(s5); sb t0, 0(s6)
    lbu     t0, 1(s5); sb t0, 1(s6)
    lbu     t0, 2(s5); sb t0, 2(s6)
    lbu     t0, 3(s5); sb t0, 3(s6)

    lbu     t0, 4(s5)
    li      t1, REQ_TYPE_GET_STATUS;      beq t0, t1, .Lrap_rq_status
    li      t1, REQ_TYPE_GET_TELEMETRY;   beq t0, t1, .Lrap_rq_telem
    li      t1, REQ_TYPE_GET_ACCESS_LIST; beq t0, t1, .Lrap_rq_acl
    li      t1, REQ_TYPE_GET_NEIGHBOURS;  beq t0, t1, .Lrap_rq_nbrs
    li      t1, REQ_TYPE_GET_OWNER_INFO;  beq t0, t1, .Lrap_rq_owner
    li      t1, REQ_TYPE_SUBSCRIBE;       beq t0, t1, .Lrap_rq_sub
    li      t1, REQ_TYPE_UNSUBSCRIBE;     beq t0, t1, .Lrap_rq_unsub
    li      t1, MCRS_OPCODE;              beq t0, t1, .Lrap_rq_mcrs
    li      t1, REQ_TYPE_OTA_BEGIN
    bltu    t0, t1, .Lrap_ret0
    li      t1, REQ_TYPE_OTA_MANIFEST
    bgtu    t0, t1, .Lrap_ret0
    j       .Lrap_rq_ota

/* REQ_TYPE_GET_ACCESS_LIST (0x05) — admin only */
.Lrap_rq_acl:
    lw      t0, 384(sp)
    beqz    t0, .Lrap_ret0
    lbu     t1, 32(t0)
    andi    t1, t1, PERM_ACL_ROLE_MASK
    li      t2, PERM_ACL_ADMIN
    bne     t1, t2, .Lrap_ret0
    li      t0, 7
    bltu    s4, t0, .Lrap_ret0
    lbu     t0, 5(s5)
    bnez    t0, .Lrap_ret0
    lbu     t0, 6(s5)
    bnez    t0, .Lrap_ret0

    la      t0, g_rptr_admin_cnt
    lw      t1, 0(t0)
    li      t2, 16
    bleu    t1, t2, 1f
    mv      t1, t2
1:  la      t2, g_rptr_admin_acl
    li      a3, 4
    li      t3, 0
.Lrq_acl_lp:
    bgeu    t3, t1, .Lrap_rq_send
    lbu     t4, 32(t2)
    beqz    t4, .Lrq_acl_nxt
    addi    t5, a3, 7
    li      t6, 144
    bgtu    t5, t6, .Lrap_rq_send
    add     a4, s6, a3
    lbu     t5, 0(t2)
    sb      t5, 0(a4)
    lbu     t5, 1(t2)
    sb      t5, 1(a4)
    lbu     t5, 2(t2)
    sb      t5, 2(a4)
    lbu     t5, 3(t2)
    sb      t5, 3(a4)
    lbu     t5, 4(t2)
    sb      t5, 4(a4)
    lbu     t5, 5(t2)
    sb      t5, 5(a4)
    sb      t4, 6(a4)
    addi    a3, a3, 7
.Lrq_acl_nxt:
    addi    t2, t2, 40
    addi    t3, t3, 1
    j       .Lrq_acl_lp

/* REQ_TYPE_GET_NEIGHBOURS (0x06) */
.Lrap_rq_nbrs:
    li      t0, 11
    bltu    s4, t0, .Lrap_ret0
    lbu     t0, 5(s5)
    bnez    t0, .Lrap_ret0

    /* Local sub-frame (32B): sp+0..15=idx[16], sp+16=count, sp+20=offset, sp+24=order, sp+28=prefix_len */
    addi    sp, sp, -32
    lbu     t0, 6(s5)
    sw      t0, 16(sp)
    lbu     t0, 7(s5)
    lbu     t1, 8(s5)
    slli    t1, t1, 8
    or      t0, t0, t1
    sw      t0, 20(sp)
    lbu     t0, 9(s5)
    sw      t0, 24(sp)
    lbu     t0, 10(s5)
    li      t1, 32
    bleu    t0, t1, 1f
    mv      t0, t1
1:  sw      t0, 28(sp)

    /* Collect valid neighbor indices (last_seen > 0) */
    li      s3, 0                       /* total_count */
    li      t0, 0                       /* i = 0..15 */
    addi    t1, s0, NODE_OFF_NEIGHBORS
.Lrq_nb_col:
    li      t2, NEIGHBOR_MAX
    bgeu    t0, t2, .Lrq_nb_sort
    lw      t3, 32(t1)                  /* last_seen */
    beqz    t3, .Lrq_nb_cnxt
    add     t4, sp, s3
    sb      t0, 0(t4)
    addi    s3, s3, 1
.Lrq_nb_cnxt:
    addi    t1, t1, NEIGHBOR_STRIDE
    addi    t0, t0, 1
    j       .Lrq_nb_col

    /* Bubble sort idx[0..s3-1] according to order_by */
.Lrq_nb_sort:
    li      t0, 2
    bltu    s3, t0, .Lrq_nb_emit
    lw      s4, 24(sp)                  /* order_by */
    addi    t0, s3, -1                  /* outer_limit */
.Lrq_nb_so:
    beqz    t0, .Lrq_nb_emit
    li      t1, 0                       /* j */
.Lrq_nb_si:
    bgeu    t1, t0, .Lrq_nb_son
    add     t2, sp, t1
    lbu     a4, 0(t2)                   /* idx[j] */
    lbu     a5, 1(t2)                   /* idx[j+1] */
    li      t3, NEIGHBOR_STRIDE
    mul     t4, a4, t3
    addi    a6, s0, NODE_OFF_NEIGHBORS
    add     a6, a6, t4                  /* nbr_a */
    mul     t4, a5, t3
    addi    a7, s0, NODE_OFF_NEIGHBORS
    add     a7, a7, t4                  /* nbr_b */

    li      t5, 1
    beq     s4, t5, .Lrq_nb_o1
    li      t5, 2
    beq     s4, t5, .Lrq_nb_o2
    li      t5, 3
    beq     s4, t5, .Lrq_nb_o3
    /* order 0: desc last_seen */
    lw      t5, 32(a6)
    lw      t6, 32(a7)
    bgeu    t5, t6, .Lrq_nb_sin
    j       .Lrq_nb_swp
.Lrq_nb_o1:
    /* order 1: asc last_seen */
    lw      t5, 32(a6)
    lw      t6, 32(a7)
    bleu    t5, t6, .Lrq_nb_sin
    j       .Lrq_nb_swp
.Lrq_nb_o2:
    /* order 2: desc signed snr */
    lb      t5, 36(a6)
    lb      t6, 36(a7)
    bge     t5, t6, .Lrq_nb_sin
    j       .Lrq_nb_swp
.Lrq_nb_o3:
    /* order 3: asc signed snr */
    lb      t5, 36(a6)
    lb      t6, 36(a7)
    ble     t5, t6, .Lrq_nb_sin
.Lrq_nb_swp:
    sb      a5, 0(t2)
    sb      a4, 1(t2)
.Lrq_nb_sin:
    addi    t1, t1, 1
    j       .Lrq_nb_si
.Lrq_nb_son:
    addi    t0, t0, -1
    j       .Lrq_nb_so

.Lrq_nb_emit:
    sb      s3, 4(s6)                   /* total_count u16 LE */
    srli    t0, s3, 8
    sb      t0, 5(s6)

    lw      s4, 16(sp)                  /* max count */
    lw      t0, 20(sp)                  /* k = offset */
    lw      s5, 28(sp)                  /* prefix_len */
    li      a3, 8                       /* reply_pos */
    li      a4, 0                       /* results_bytes */
    li      a5, 0                       /* results_count */
    addi    a6, s5, 5                   /* row_size = prefix_len + 5 */
    lw      a7, NODE_OFF_RTC_SEC(s0)    /* rtc_sec */

.Lrq_nb_row:
    bgeu    t0, s3, .Lrq_nb_done
    bgeu    a5, s4, .Lrq_nb_done
    add     t1, a4, a6
    li      t2, 130
    bgtu    t1, t2, .Lrq_nb_done

    add     t2, sp, t0
    lbu     t2, 0(t2)                   /* nbr index */
    li      t3, NEIGHBOR_STRIDE
    mul     t2, t2, t3
    addi    t2, t2, NODE_OFF_NEIGHBORS
    add     t2, s0, t2                  /* nbr ptr */

    /* Copy prefix_len bytes of pubkey */
    li      t3, 0
1:  bgeu    t3, s5, 2f
    add     t4, t2, t3
    lbu     t4, 0(t4)
    add     t5, s6, a3
    sb      t4, 0(t5)
    addi    a3, a3, 1
    addi    t3, t3, 1
    j       1b

2:  /* Age = saturating(rtc_sec - last_seen) u32 LE */
    lw      t3, 32(t2)
    li      t4, 0
    bltu    a7, t3, 3f
    sub     t4, a7, t3
3:  add     t5, s6, a3
    sb      t4, 0(t5)
    srli    t6, t4, 8
    sb      t6, 1(t5)
    srli    t6, t4, 16
    sb      t6, 2(t5)
    srli    t6, t4, 24
    sb      t6, 3(t5)
    lbu     t4, 36(t2)                  /* snr u8 */
    sb      t4, 4(t5)
    addi    a3, a3, 5
    add     a4, a4, a6
    addi    a5, a5, 1
    addi    t0, t0, 1
    j       .Lrq_nb_row

.Lrq_nb_done:
    sb      a5, 6(s6)                   /* results_count u16 LE */
    srli    t0, a5, 8
    sb      t0, 7(s6)
    addi    sp, sp, 32
    j       .Lrap_rq_send

/* REQ_TYPE_GET_OWNER_INFO (0x07) */
.Lrap_rq_owner:
    li      a3, 4
    li      t6, 150
    la      t1, .Lrap_ver_nl
1:  bgeu    a3, t6, .Lrap_rq_send
    lbu     t2, 0(t1)
    beqz    t2, 2f
    add     t3, s6, a3
    sb      t2, 0(t3)
    addi    a3, a3, 1
    addi    t1, t1, 1
    j       1b
2:  addi    t1, s0, NODE_OFF_NAME
3:  bgeu    a3, t6, .Lrap_rq_send
    lbu     t2, 0(t1)
    beqz    t2, 4f
    add     t3, s6, a3
    sb      t2, 0(t3)
    addi    a3, a3, 1
    addi    t1, t1, 1
    j       3b
4:  bgeu    a3, t6, .Lrap_rq_send
    li      t2, '\n'
    add     t3, s6, a3
    sb      t2, 0(t3)
    addi    a3, a3, 1
    la      t1, g_rptr_owner_info
5:  bgeu    a3, t6, .Lrap_rq_send
    lbu     t2, 0(t1)
    beqz    t2, .Lrap_rq_send
    add     t3, s6, a3
    sb      t2, 0(t3)
    addi    a3, a3, 1
    addi    t1, t1, 1
    j       5b

.Lrap_rq_sub:
    la      t0, mc_telem_handle_sub
    beqz    t0, .Lrap_ret0
    mv      a0, s0
    lw      a1, 384(sp)
    addi    a2, s5, 5
    addi    a3, s4, -5
    addi    a4, s6, 4
    jalr    ra, t0, 0
    beqz    a0, .Lrap_ret0
    addi    a3, a0, 4
    j       .Lrap_rq_send

.Lrap_rq_unsub:
    la      t0, mc_telem_handle_unsub
    beqz    t0, .Lrap_ret0
    mv      a0, s0
    lw      a1, 384(sp)
    addi    a2, s6, 4
    jalr    ra, t0, 0
    beqz    a0, .Lrap_ret0
    addi    a3, a0, 4
    j       .Lrap_rq_send

.Lrap_rq_status:
    lhu     t0, NODE_OFF_BATT_MV(s0); sh t0, 4(s6)
    li      t0, 0xFF90;               sh t0, 8(s6)
    li      t0, 0xFFAA;               sh t0, 10(s6)
    lw      t0, NODE_OFF_RX_COUNT(s0); sw t0, 12(s6)
    lw      t0, NODE_OFF_TX_COUNT(s0); sw t0, 16(s6)
    lw      t0, NODE_OFF_UPTIME_MS(s0); li t1, 1000; divu t0, t0, t1; sw t0, 24(s6)
    lw      t0, NODE_OFF_TX_COUNT(s0); sw t0, 28(s6)
    lw      t0, NODE_OFF_RX_COUNT(s0); sw t0, 36(s6)
    lw      t0, NODE_OFF_DUP_COUNT(s0)
    li      t1, 0xFFFF
    bleu    t0, t1, 1f
    mv      t0, t1
1:  sh      t0, 46(s6)
    lw      t0, NODE_OFF_ERR_COUNT(s0); sw t0, 52(s6)
    li      a3, 56
    j       .Lrap_rq_send

.Lrap_rq_telem:
    .weak hal_sensors_poll_lpp
    li      t0, 1;   sb t0, 4(s6)
    li      t0, 116; sb t0, 5(s6)
    lhu     t0, NODE_OFF_BATT_MV(s0); addi t0, t0, 5; li t1, 10; divu t0, t0, t1
    srli    t1, t0, 8; sb t1, 6(s6); sb t0, 7(s6)
    li      a3, 8
    lbu     t0, NODE_OFF_TEMP_VALID(s0)
    beqz    t0, 1f
    li      t0, 1;               sb t0, 8(s6)
    li      t0, LPP_TEMPERATURE; sb t0, 9(s6)
    lhu     t0, NODE_OFF_TEMP_DC(s0)
    srli    t1, t0, 8;           sb t1, 10(s6)
    sb      t0, 11(s6)
    li      a3, 12
1:  la      t0, hal_sensors_poll_lpp
    beqz    t0, .Lrap_rq_send
    addi    a0, s6, 4
    li      a1, 140
    addi    a2, a3, -4
    jalr    ra, t0, 0
    addi    a3, a0, 4
    j       .Lrap_rq_send

.Lrap_rq_mcrs:
    /* Require dec_len >= 6: [ts(4), 0x70, subcmd, ...] */
    li      t0, 6
    bltu    s4, t0, .Lrap_ret0
    lbu     t0, 5(s5)
    li      t1, MCRS_SUB_INFO
    beq     t0, t1, .Lrap_mcrs_info
    li      t1, MCRS_SUB_ACL_PAGE
    beq     t0, t1, .Lrap_mcrs_acl
    j       .Lrap_ret0

.Lrap_mcrs_info:
    la      t0, mc_mcrs_handle_cmd
    beqz    t0, .Lrap_ret0
    mv      a0, s0
    addi    a1, s5, 4
    li      a2, 2
    addi    a3, s6, 4
    li      a4, 120
    jalr    ra, t0, 0
    li      t0, 2
    bltu    a0, t0, .Lrap_ret0
    lbu     t0, 4(s6)
    li      t1, MCRS_OPCODE
    bne     t0, t1, .Lrap_ret0
    /* Strip leading 0x70: reply = [sender_ts(4 LE), subcmd, ...body] */
    addi    t2, a0, -1
    li      t3, 0
1:  bgeu    t3, t2, 2f
    addi    t4, s6, 5
    add     t4, t4, t3
    lbu     t5, 0(t4)
    addi    t4, s6, 4
    add     t4, t4, t3
    sb      t5, 0(t4)
    addi    t3, t3, 1
    j       1b
2:  addi    a3, t2, 4
    j       .Lrap_rq_send

.Lrap_mcrs_acl:
    /* Admin-only SUB_ACL_PAGE served directly from g_rptr_admin_acl (40B stride) */
    lw      t0, 384(sp)
    beqz    t0, .Lrap_ret0
    lbu     t1, 32(t0)
    andi    t1, t1, PERM_ACL_ROLE_MASK
    li      t2, PERM_ACL_ADMIN
    bne     t1, t2, .Lrap_ret0

    li      a5, 0                       /* offset = 0 default */
    li      t0, 7
    bltu    s4, t0, 1f
    lbu     a5, 6(s5)
1:  /* Flood-safe max_rows (cap 20) */
    li      a6, 20
    lbu     t0, PKT_OFF_HEADER(s1)
    andi    t0, t0, MC_PH_ROUTE_MASK
    li      t1, 1
    bgtu    t0, t1, 2f
    lbu     t0, PKT_OFF_PATH_LEN(s1)
    srli    t1, t0, 6
    li      t2, 3
    beq     t1, t2, 2f
    addi    t1, t1, 1
    andi    t2, t0, MC_PATH_HASH_COUNT_MASK
    mul     t1, t1, t2                  /* path_bytes */
    li      t2, 149                     /* 156 - 7B header */
    li      a6, 0
    bgeu    t1, t2, 2f
    sub     t2, t2, t1
    li      t3, 7
    divu    a6, t2, t3
    li      t3, 20
    bleu    a6, t3, 2f
    mv      a6, t3
2:  la      t0, g_rptr_admin_cnt
    lw      t1, 0(t0)
    li      t2, 16
    bleu    t1, t2, 3f
    mv      t1, t2
3:  la      t2, g_rptr_admin_acl
    li      t3, 0                       /* i */
    li      a4, 0                       /* total visible */
    li      a7, 0                       /* returned */
    li      a3, 7                       /* cursor in s6 */
    li      t0, MCRS_SUB_ACL_PAGE
    sb      t0, 4(s6)
.Lrmc_acl_lp:
    bgeu    t3, t1, .Lrmc_acl_dn
    lbu     t4, 32(t2)
    beqz    t4, .Lrmc_acl_nx
    bltu    a4, a5, .Lrmc_acl_it
    bgeu    a7, a6, .Lrmc_acl_it
    add     t6, s6, a3
    lbu     t5, 0(t2)
    sb      t5, 0(t6)
    lbu     t5, 1(t2)
    sb      t5, 1(t6)
    lbu     t5, 2(t2)
    sb      t5, 2(t6)
    lbu     t5, 3(t2)
    sb      t5, 3(t6)
    lbu     t5, 4(t2)
    sb      t5, 4(t6)
    lbu     t5, 5(t2)
    sb      t5, 5(t6)
    sb      t4, 6(t6)
    addi    a3, a3, 7
    addi    a7, a7, 1
.Lrmc_acl_it:
    addi    a4, a4, 1
.Lrmc_acl_nx:
    addi    t2, t2, 40
    addi    t3, t3, 1
    j       .Lrmc_acl_lp
.Lrmc_acl_dn:
    sb      a4, 5(s6)                   /* total */
    sb      a7, 6(s6)                   /* returned */
    j       .Lrap_rq_send

.Lrap_rq_ota:
    /* Admin-only LoRa OTA (0xF0..0xF6) -> mc_ota_dispatch_active */
    lw      t0, 384(sp)
    beqz    t0, .Lrap_ret0
    lbu     t1, 32(t0)
    andi    t1, t1, PERM_ACL_ROLE_MASK
    li      t2, PERM_ACL_ADMIN
    bne     t1, t2, .Lrap_ret0
    la      t1, mc_ota_dispatch_active
    beqz    t1, .Lrap_ret0
    lbu     a0, 4(s5)
    addi    a1, s5, 5
    addi    a2, s4, -5
    addi    a3, s6, 4
    li      a4, 140
    jalr    ra, t1, 0
    beqz    a0, .Lrap_rq_ota_nr
    addi    a3, a0, 4
    j       .Lrap_rq_send
.Lrap_rq_ota_nr:
    beqz    s2, .Lrap_ret1
    sh      zero, PKT_OFF_PAYLOAD_LEN(s2)
    j       .Lrap_ret1

.Lrap_rq_send:
    sw      zero, 0(s2); sw zero, 4(s2); sw zero, 8(s2)
    lbu     t0, PKT_OFF_HEADER(s1); andi t0, t0, MC_PH_ROUTE_MASK
    li      t1, 1; bgtu t0, t1, .Lrap_rq_direct
    lbu     t0, PKT_OFF_PATH_LEN(s1)
    srli    t1, t0, 6; li t2, 3; beq t1, t2, .Lrap_rq_direct
    addi    t1, t1, 1
    andi    t2, t0, MC_PATH_HASH_COUNT_MASK
    mul     t1, t1, t2                  /* path_bytes */
    add     t2, t1, a3; addi t2, t2, 2
    li      t4, 158; bgtu t2, t4, .Lrap_rq_direct

    addi    s5, sp, 32
    sb      t0, 0(s5)
    li      t0, 0
1:  bgeu    t0, t1, 2f
    addi    t2, s1, PKT_OFF_PATH; add t2, t2, t0; lbu t2, 0(t2)
    addi    t4, s5, 1; add t4, t4, t0; sb t2, 0(t4)
    addi    t0, t0, 1; j 1b
2:  addi    t4, t1, 1
    li      t0, MC_PT_RESPONSE; add t2, s5, t4; sb t0, 0(t2)
    addi    t4, t4, 1
    li      t0, 0
3:  bgeu    t0, a3, 4f
    add     t2, s6, t0; lbu t2, 0(t2)
    add     t5, s5, t4; add t5, t5, t0; sb t2, 0(t5)
    addi    t0, t0, 1; j 3b
4:  add     a3, t4, a3
    mv      a0, sp
    addi    a1, s2, (PKT_OFF_PAYLOAD + 2)
    mv      a2, s5
    call    mc_encrypt_then_mac
    addi    a0, a0, 2
    sh      a0, PKT_OFF_PAYLOAD_LEN(s2)
    li      t0, ((MC_PT_PATH << 2) | MC_ROUTE_FLOOD)
    sb      t0, PKT_OFF_HEADER(s2)
    lbu     t0, 0(s7); sb t0, (PKT_OFF_PAYLOAD + 0)(s2)
    lbu     t0, NODE_OFF_PUB_KEY(s0); sb t0, (PKT_OFF_PAYLOAD + 1)(s2)
    j       .Lrap_ret1

.Lrap_rq_direct:
    mv      a0, sp
    addi    a1, s2, (PKT_OFF_PAYLOAD + 2)
    mv      a2, s6
    call    mc_encrypt_then_mac
    addi    a0, a0, 2
    sh      a0, PKT_OFF_PAYLOAD_LEN(s2)
    li      t0, ((MC_PT_RESPONSE << 2) | MC_ROUTE_FLOOD)
    sb      t0, PKT_OFF_HEADER(s2)
    lbu     t0, 0(s7); sb t0, (PKT_OFF_PAYLOAD + 0)(s2)
    lbu     t0, NODE_OFF_PUB_KEY(s0); sb t0, (PKT_OFF_PAYLOAD + 1)(s2)

.Lrap_ret1:
    li      a0, 1
    j       .Lrap_ret
.Lrap_ret0:
    li      a0, 0
.Lrap_ret:
    lw      s7, 396(sp)
    lw      s6, 400(sp)
    lw      s5, 404(sp)
    lw      s4, 408(sp)
    lw      s3, 412(sp)
    lw      s2, 416(sp)
    lw      s1, 420(sp)
    lw      s0, 424(sp)
    lw      ra, 428(sp)
    addi    sp, sp, 432
    ret
.size mc_repeater_rx_admin_pkt, .-mc_repeater_rx_admin_pkt
