/* ============================================================================
 * MeshCore Pure ARM Thumb-2 — Repeater Over-the-Air Admin Login & ACL
 * Split from arch/arm/core/repeater.S for modular navigation.
 * ============================================================================ */
    .syntax unified
    .thumb
    .include "meshcore_consts.inc"

    .weak mc_pass_throttle_check
    .weak mc_mcrs_handle_cmd
    .weak mc_telem_handle_sub
    .weak mc_telem_handle_unsub
    .weak g_rptr_owner_info
    .weak mc_ota_dispatch_active

/* ============================================================================
 * Over-the-Air Admin Login (ANON_REQ) & Admin CLI / "clock sync" (TXT_MSG)
 * ============================================================================ */

/* u32 mc_repeater_acl_upsert(const u8 *pub32, u8 perm, u32 last_ts)
 * u32 mc_repeater_acl_upsert_ex(const u8 *pub32, u8 perm, u32 last_ts, u32 shared_login)
 * Returns 1 on success, 0 if pub32 is NULL or ACL is full of admins / saved entries (#3950, #4014). */
    .section .text.mc_repeater_admin_air, "ax", %progbits
    .balign 4
    .global mc_repeater_acl_upsert
    .type mc_repeater_acl_upsert, %function
    .thumb_func
mc_repeater_acl_upsert:
    movs    r3, #0
    .global mc_repeater_acl_upsert_ex
    .type mc_repeater_acl_upsert_ex, %function
    .thumb_func
mc_repeater_acl_upsert_ex:
    push    {r4-r11, lr}            /* 36 bytes */
    sub     sp, sp, #12             /* 48 bytes total (8B aligned): sp+0=shared, sp+4=uns_ptr, sp+8=uns_ts */
    str     r3, [sp, #0]
    cmp     r0, #0
    beq     .Lrau_fail
    ldr     r3, =g_rptr_admin_cnt
    ldr     r4, [r3]
    ldr     r5, =g_rptr_admin_acl
    movs    r6, #0
.Lrau_find:
    cmp     r6, r4
    bhs     .Lrau_add
    movs    r7, #0
1:  ldrb    r12, [r5, r7]
    ldrb    r8, [r0, r7]
    cmp     r12, r8
    bne     .Lrau_next
    adds    r7, r7, #1
    cmp     r7, #32
    blo     1b
    /* Existing entry: shared_login must not downgrade/overwrite saved entry (#4014) */
    ldr     r7, [sp, #0]
    cmp     r7, #0
    beq     .Lrau_write
    ldrb    r8, [r5, #32]
    cmp     r8, #0
    beq     .Lrau_write
    ldrb    r8, [r5, #33]
    cmp     r8, #0
    bne     .Lrau_write
    str     r2, [r5, #36]           /* update last_ts only */
    b       .Lrau_ok
.Lrau_next:
    adds    r5, r5, #40
    adds    r6, r6, #1
    b       .Lrau_find
.Lrau_add:
    cmp     r4, #16
    bhs     .Lrau_evict
    adds    r6, r4, #1
    str     r6, [r3]
    b       .Lrau_copy
.Lrau_evict:
    /* v1.19 (#3950, #4014): evict oldest unsaved entry first; shared logins never evict saved entries; never evict admins */
    ldr     r5, =g_rptr_admin_acl
    movs    r6, #0
    movs    r8, #0                  /* oldest_non_admin_ptr = NULL */
    mvn     r9, #0                  /* oldest_non_admin_ts = 0xFFFFFFFF */
    str     r8, [sp, #4]            /* oldest_unsaved_ptr = NULL */
    str     r9, [sp, #8]            /* oldest_unsaved_ts = 0xFFFFFFFF */
.Lrau_ev_lp:
    cmp     r6, #16
    bhs     .Lrau_ev_done
    ldrb    r7, [r5, #32]
    and     r11, r7, #3
    cmp     r11, #3
    beq     .Lrau_ev_nxt
    ldr     r10, [r5, #36]
    /* Check if unsaved (perm == 0 || shared_login != 0) */
    cmp     r7, #0
    beq     .Lrau_ev_uns
    ldrb    r11, [r5, #33]
    cmp     r11, #0
    beq     .Lrau_ev_any
.Lrau_ev_uns:
    ldr     r11, [sp, #4]
    cmp     r11, #0
    beq     .Lrau_ev_uns_take
    ldr     r11, [sp, #8]
    cmp     r10, r11
    bhs     .Lrau_ev_any
.Lrau_ev_uns_take:
    str     r5, [sp, #4]
    str     r10, [sp, #8]
.Lrau_ev_any:
    cmp     r8, #0
    beq     .Lrau_ev_take
    cmp     r10, r9
    bhs     .Lrau_ev_nxt
.Lrau_ev_take:
    mov     r8, r5
    mov     r9, r10
.Lrau_ev_nxt:
    adds    r5, r5, #40
    adds    r6, r6, #1
    b       .Lrau_ev_lp
.Lrau_ev_done:
    ldr     r5, [sp, #4]
    cmp     r5, #0
    bne     .Lrau_copy
    ldr     r7, [sp, #0]            /* shared_login? */
    cmp     r7, #0
    bne     .Lrau_fail
    cmp     r8, #0
    beq     .Lrau_fail
    mov     r5, r8
.Lrau_copy:
    movs    r7, #0
2:  ldrb    r12, [r0, r7]
    strb    r12, [r5, r7]
    adds    r7, r7, #1
    cmp     r7, #32
    blo     2b
.Lrau_write:
    strb    r1, [r5, #32]           /* perm */
    ldr     r7, [sp, #0]
    strb    r7, [r5, #33]           /* shared_login */
    str     r2, [r5, #36]           /* last_ts */
.Lrau_ok:
    movs    r0, #1
    add     sp, sp, #12
    pop     {r4-r11, pc}
.Lrau_fail:
    movs    r0, #0
    add     sp, sp, #12
    pop     {r4-r11, pc}
    .size mc_repeater_acl_upsert_ex, . - mc_repeater_acl_upsert_ex
    .size mc_repeater_acl_upsert, . - mc_repeater_acl_upsert

/* u32 mc_repeater_rx_admin_pkt(NodeState *node, const Packet *pkt,
 *                              Packet *out_reply_pkt, Packet *out_ack_pkt)
 * Handles:
 *   - MC_PT_ANON_REQ admin password login -> registers ACL admin, builds RESPONSE
 *   - MC_PT_TXT_MSG from ACL admin (e.g. "clock sync", "time ...", "set ...") ->
 *     executes mc_repeater_cli with sender_ts, builds TXT_MSG reply (+ ACK if PLAIN)
 * Returns 1 if handled as admin packet, else 0.
 */
    .global mc_repeater_rx_admin_pkt
    .type mc_repeater_rx_admin_pkt, %function
    .thumb_func
mc_repeater_rx_admin_pkt:
    push    {r4-r11, lr}            /* 36 bytes */
    sub     sp, sp, #380            /* 36+380=416 (8B aligned):
                                     * sp+0..31   secret32
                                     * sp+32..215 plain_buf (184B)
                                     * sp+216..375 reply_buf (160B) */
    cmp     r0, #0
    beq     .Lrap_ret0
    cmp     r1, #0
    beq     .Lrap_ret0
    mov     r4, r0                  /* node */
    mov     r5, r1                  /* pkt */
    mov     r6, r2                  /* out_reply_pkt */
    mov     r7, r3                  /* out_ack_pkt */
    cbz     r6, 1f
    movs    r0, #0
    strh    r0, [r6, #PKT_OFF_PAYLOAD_LEN]
1:  cbz     r7, 2f
    movs    r0, #0
    strh    r0, [r7, #PKT_OFF_PAYLOAD_LEN]
2:
    ldrb    r0, [r5, #PKT_OFF_HEADER]
    lsrs    r0, r0, #MC_PH_TYPE_SHIFT
    ands    r0, r0, #MC_PH_TYPE_MASK
    cmp     r0, #MC_PT_ANON_REQ
    beq     .Lrap_anon
    cmp     r0, #MC_PT_TXT_MSG
    beq     .Lrap_txt
    cmp     r0, #MC_PT_REQ
    beq     .Lrap_req
    cmp     r0, #MC_PT_CONTROL
    beq     .Lrap_ctrl
    b       .Lrap_ret0

/* --- ANON_REQ admin login: [dest_hash(1) | sender_pub(32) | mac(2) | cipher(>=16)] --- */
.Lrap_anon:
    ldrh    r8, [r5, #PKT_OFF_PAYLOAD_LEN]
    cmp     r8, #51                 /* 33 + 2 + 16 */
    blo     .Lrap_ret0
    cmp     r8, #MC_MAX_PACKET_PAYLOAD
    bhi     .Lrap_ret0
    ldrb    r0, [r5, #PKT_OFF_PAYLOAD]
    ldrb    r1, [r4, #NODE_OFF_PUB_KEY]
    cmp     r0, r1
    bne     .Lrap_ret0

    /* Throttle check before attempting password */
    ldr     r12, =mc_pass_throttle_check
    cmp     r12, #0
    beq     1f
    mov     r0, r4
    ldr     r1, [r4, #NODE_OFF_UPTIME_MS]
    movs    r2, #0
    blx     r12
    cmp     r0, #0
    beq     .Lrap_ret0
1:
    add     r0, r4, #NODE_OFF_PRV_KEY
    add     r1, r5, #(PKT_OFF_PAYLOAD + 1) /* sender_pub32 */
    mov     r2, sp                         /* secret32 */
    bl      mc_ed25519_key_exchange
    cmp     r0, #0
    beq     .Lrap_ret0

    mov     r0, sp
    add     r1, sp, #32
    add     r2, r5, #(PKT_OFF_PAYLOAD + 33)
    subs    r3, r8, #33
    bl      mc_mac_then_decrypt
    cmp     r0, #5
    blt     .Lrap_ret0
    mov     r9, r0                  /* dec_len */
    add     r10, sp, #32
    movs    r0, #0
    strb    r0, [r10, r9]           /* NUL-terminate password */

    /* kind = plain[4]: login iff kind == 0 || kind >= ' '; else typed ANON_REQ (1..3) */
    ldrb    r0, [r10, #4]
    cmp     r0, #0
    beq     2f
    cmp     r0, #' '
    blo     .Lrap_anon_typed
2:
    /* Compare plain+4 with: 1) admin_pass, 2) ro_pass (#4014), 3) guest_pass */
    adds    r1, r10, #4
    add     r2, r4, #NODE_OFF_ADMIN_PASS
    movs    r3, #0
3:  ldrb    r0, [r1, r3]
    ldrb    r12, [r2, r3]
    cmp     r0, r12
    bne     .Lrap_try_ro
    cbz     r0, .Lrap_ok_admin
    adds    r3, r3, #1
    cmp     r3, #16
    blo     3b
    b       .Lrap_ok_admin

.Lrap_try_ro:
    ldr     r2, =g_rptr_ro_pass
    ldrb    r0, [r2, #0]
    cmp     r0, #0
    beq     .Lrap_try_guest
    movs    r3, #0
31: ldrb    r0, [r1, r3]
    ldrb    r12, [r2, r3]
    cmp     r0, r12
    bne     .Lrap_try_guest
    cbz     r0, .Lrap_ok_ro
    adds    r3, r3, #1
    cmp     r3, #16
    blo     31b
    b       .Lrap_ok_ro

.Lrap_try_guest:
    add     r2, r4, #NODE_OFF_GUEST_PASS
    ldrb    r0, [r2, #0]
    cmp     r0, #0
    beq     .Lrap_bad_pw
    movs    r3, #0
32: ldrb    r0, [r1, r3]
    ldrb    r12, [r2, r3]
    cmp     r0, r12
    bne     .Lrap_bad_pw
    cbz     r0, .Lrap_ok_guest
    adds    r3, r3, #1
    cmp     r3, #16
    blo     32b
    b       .Lrap_ok_guest

.Lrap_ok_admin:
    movs    r8, #PERM_ACL_ADMIN
    movs    r9, #0                  /* shared_login = 0 */
    b       .Lrap_login_ok
.Lrap_ok_ro:
    movs    r8, #PERM_ACL_RO
    movs    r9, #1                  /* shared_login = 1 */
    b       .Lrap_login_ok
.Lrap_ok_guest:
    movs    r8, #PERM_ACL_GUEST
    movs    r9, #1                  /* shared_login = 1 */
    b       .Lrap_login_ok

.Lrap_bad_pw:
    ldr     r12, =mc_pass_throttle_check
    cmp     r12, #0
    beq     .Lrap_ret0
    mov     r0, r4
    ldr     r1, [r4, #NODE_OFF_UPTIME_MS]
    movs    r2, #1                  /* record failed attempt */
    blx     r12
    b       .Lrap_ret0

.Lrap_login_ok:
    /* Upsert ACL entry (perm=r8, shared_login=r9) with last_ts = 0 */
    add     r0, r5, #(PKT_OFF_PAYLOAD + 1)
    mov     r1, r8
    movs    r2, #0
    mov     r3, r9
    bl      mc_repeater_acl_upsert_ex
    cmp     r0, #0
    beq     .Lrap_ret0

    cmp     r9, #0
    bne     4f                      /* shared logins are transient, never persisted (#4014) */
    ldr     r12, =mc_acl_add
    cmp     r12, #0
    beq     4f
    add     r0, r5, #(PKT_OFF_PAYLOAD + 1)
    mov     r1, r8
    blx     r12
4:
    cmp     r6, #0
    beq     .Lrap_ret1
    /* Build 13B login RESPONSE: [rtc_sec(4) | 0(LOGIN_OK) | 0 | is_admin | perm | 0,0,0,0 | 11] */
    add     r11, sp, #216
    ldr     r0, [r4, #NODE_OFF_RTC_SEC]
    strb    r0, [r11, #0]
    lsrs    r1, r0, #8;  strb r1, [r11, #1]
    lsrs    r1, r0, #16; strb r1, [r11, #2]
    lsrs    r1, r0, #24; strb r1, [r11, #3]
    movs    r0, #0;  strb r0, [r11, #4]; strb r0, [r11, #5]
    cmp     r8, #PERM_ACL_ADMIN
    ite     eq
    moveq   r0, #1
    movne   r0, #0
    strb    r0, [r11, #6]
    strb    r8, [r11, #7]
    movs    r0, #0;  strb r0, [r11, #8]; strb r0, [r11, #9]; strb r0, [r11, #10]; strb r0, [r11, #11]
    movs    r0, #11; strb r0, [r11, #12]

    movs    r0, #0
    str     r0, [r6, #0]; str r0, [r6, #4]; str r0, [r6, #8]
    mov     r0, sp                  /* secret32 */
    add     r1, r6, #(PKT_OFF_PAYLOAD + 2)
    mov     r2, r11
    movs    r3, #13
    bl      mc_encrypt_then_mac
    cmp     r0, #0
    beq     .Lrap_ret1
    adds    r0, r0, #2
    strh    r0, [r6, #PKT_OFF_PAYLOAD_LEN]
    movs    r0, #((MC_PT_RESPONSE << 2) | MC_ROUTE_FLOOD)
    strb    r0, [r6, #PKT_OFF_HEADER]
    ldrb    r0, [r5, #(PKT_OFF_PAYLOAD + 1)] /* sender hash */
    strb    r0, [r6, #(PKT_OFF_PAYLOAD + 0)]
    ldrb    r0, [r4, #NODE_OFF_PUB_KEY]
    strb    r0, [r6, #(PKT_OFF_PAYLOAD + 1)]
    b       .Lrap_ret1

/* --- Typed ANON_REQ (0x01=REGIONS, 0x02=OWNER, 0x03=BASIC, 0x1E=TIME) --- */
    .weak mc_timeserve_handle_req
.Lrap_anon_typed:
    cmp     r0, #ANON_REQ_TYPE_TIME
    bne     10f
    ldr     r12, =mc_timeserve_handle_req
    cmp     r12, #0
    beq     .Lrap_ret0
    sub     sp, sp, #8
    str     r9, [sp, #0]            /* plain_len */
    str     r6, [sp, #4]            /* out_reply_pkt */
    mov     r0, r4
    mov     r1, r5
    add     r2, sp, #8              /* secret32 (was sp before sub #8) */
    mov     r3, r10                 /* plain */
    blx     r12
    add     sp, sp, #8
    cmp     r0, #0
    beq     .Lrap_ret0
    b       .Lrap_ret1
10: cmp     r0, #ANON_REQ_TYPE_REGIONS
    blo     .Lrap_ret0
    cmp     r0, #ANON_REQ_TYPE_BASIC
    bhi     .Lrap_ret0
    mov     r7, r0                  /* save kind */

    /* Only allow direct packets (MC_ROUTE_DIRECT=2 or MC_ROUTE_TRANSPORT_DIRECT=3) */
    ldrb    r1, [r5, #PKT_OFF_HEADER]
    and     r1, r1, #MC_PH_ROUTE_MASK
    cmp     r1, #MC_ROUTE_DIRECT
    blo     .Lrap_ret0

    /* Validate anon_prologue: dec_len >= 6, hash_sz <= 3, rpath_bytes <= 64, 6 + rpath_bytes <= dec_len */
    cmp     r9, #6
    blo     .Lrap_ret0
    ldrb    r8, [r10, #5]           /* rpath_len */
    lsrs    r1, r8, #6
    adds    r1, r1, #1              /* hash_sz */
    cmp     r1, #3
    bhi     .Lrap_ret0
    and     r2, r8, #MC_PATH_HASH_COUNT_MASK
    mul     r1, r1, r2              /* rpath_bytes */
    cmp     r1, #MC_MAX_PATH_SIZE
    bhi     .Lrap_ret0
    adds    r2, r1, #6
    cmp     r2, r9
    bhi     .Lrap_ret0
    mov     r9, r1                  /* r9 = rpath_bytes */

    cmp     r6, #0
    beq     .Lrap_ret1

    /* Build reply plaintext at r11 = sp + 216: [sender_ts(4B LE), node->rtc_sec(4B LE), ...] */
    add     r11, sp, #216
    ldrb    r0, [r10, #0]
    strb    r0, [r11, #0]
    ldrb    r0, [r10, #1]
    strb    r0, [r11, #1]
    ldrb    r0, [r10, #2]
    strb    r0, [r11, #2]
    ldrb    r0, [r10, #3]
    strb    r0, [r11, #3]
    ldr     r0, [r4, #NODE_OFF_RTC_SEC]
    strb    r0, [r11, #4]
    lsrs    r1, r0, #8
    strb    r1, [r11, #5]
    lsrs    r1, r0, #16
    strb    r1, [r11, #6]
    lsrs    r1, r0, #24
    strb    r1, [r11, #7]

    cmp     r7, #ANON_REQ_TYPE_REGIONS
    beq     .Lrap_at_reg
    cmp     r7, #ANON_REQ_TYPE_OWNER
    beq     .Lrap_at_own

    /* ANON_REQ_TYPE_BASIC (0x03): bit 7 set when repeat disabled */
    ldrh    r0, [r4, #NODE_OFF_FLAGS]
    tst     r0, #1
    ite     eq
    moveq   r0, #0x80
    movne   r0, #0x00
    strb    r0, [r11, #8]
    movs    r3, #9
    b       .Lrap_at_enc

.Lrap_at_reg:
    movs    r0, #'*'
    strb    r0, [r11, #8]
    movs    r3, #9
    b       .Lrap_at_enc

.Lrap_at_own:
    movs    r3, #8
    add     r1, r4, #NODE_OFF_NAME
1:  cmp     r3, #150
    bhs     .Lrap_at_enc
    ldrb    r0, [r1], #1
    cbz     r0, 2f
    strb    r0, [r11, r3]
    adds    r3, r3, #1
    b       1b
2:  cmp     r3, #150
    bhs     .Lrap_at_enc
    movs    r0, #'\n'
    strb    r0, [r11, r3]
    adds    r3, r3, #1
    ldr     r1, =g_rptr_owner_info
    cmp     r1, #0
    beq     .Lrap_at_enc
3:  cmp     r3, #150
    bhs     .Lrap_at_enc
    ldrb    r0, [r1], #1
    cbz     r0, .Lrap_at_enc
    strb    r0, [r11, r3]
    adds    r3, r3, #1
    b       3b

.Lrap_at_enc:
    movs    r0, #0
    str     r0, [r6, #0]
    str     r0, [r6, #4]
    str     r0, [r6, #8]
    mov     r0, sp                  /* secret32 */
    add     r1, r6, #(PKT_OFF_PAYLOAD + 2)
    mov     r2, r11                 /* reply_plain */
    bl      mc_encrypt_then_mac
    cmp     r0, #0
    beq     .Lrap_ret1
    adds    r0, r0, #2
    strh    r0, [r6, #PKT_OFF_PAYLOAD_LEN]
    movs    r0, #((MC_PT_RESPONSE << MC_PH_TYPE_SHIFT) | MC_ROUTE_DIRECT)
    strb    r0, [r6, #PKT_OFF_HEADER]
    strb    r8, [r6, #PKT_OFF_PATH_LEN]
    movs    r0, #0
    adds    r1, r10, #6
    add     r2, r6, #PKT_OFF_PATH
4:  cmp     r0, r9
    bhs     5f
    ldrb    r3, [r1, r0]
    strb    r3, [r2, r0]
    adds    r0, r0, #1
    b       4b
5:  ldrb    r0, [r5, #(PKT_OFF_PAYLOAD + 1)]
    strb    r0, [r6, #(PKT_OFF_PAYLOAD + 0)]
    ldrb    r0, [r4, #NODE_OFF_PUB_KEY]
    strb    r0, [r6, #(PKT_OFF_PAYLOAD + 1)]
    b       .Lrap_ret1

/* --- TXT_MSG from ACL admin: [dest_hash(1) | src_hash(1) | mac(2) | cipher(>=16)] --- */
.Lrap_txt:
    ldrh    r8, [r5, #PKT_OFF_PAYLOAD_LEN]
    cmp     r8, #20
    blo     .Lrap_ret0
    cmp     r8, #MC_MAX_PACKET_PAYLOAD
    bhi     .Lrap_ret0
    ldrb    r0, [r5, #(PKT_OFF_PAYLOAD + 0)]
    ldrb    r1, [r4, #NODE_OFF_PUB_KEY]
    cmp     r0, r1
    bne     .Lrap_ret0

    ldrb    r9, [r5, #(PKT_OFF_PAYLOAD + 1)] /* src_hash */
    ldr     r10, =g_rptr_admin_cnt
    ldr     r10, [r10]
    ldr     r11, =g_rptr_admin_acl
    movs    r0, #0
.Lrap_acl_lp:
    cmp     r0, r10
    bhs     .Lrap_ret0
    ldrb    r1, [r11, #32]          /* perm */
    cmp     r1, #3                  /* PERM_ACL_ADMIN = 3 */
    blo     .Lrap_acl_nxt
    ldrb    r1, [r11, #0]
    cmp     r1, r9
    bne     .Lrap_acl_nxt

    push    {r0, r10}
    add     r0, r4, #NODE_OFF_PRV_KEY
    mov     r1, r11                 /* admin pub32 */
    mov     r2, sp
    adds    r2, r2, #8              /* secret32 at old sp+0 */
    bl      mc_ed25519_key_exchange
    mov     r12, r0
    pop     {r0, r10}
    cmp     r12, #0
    beq     .Lrap_acl_nxt

    push    {r0, r10}
    add     r0, sp, #8              /* secret32 */
    add     r1, sp, #(8 + 32)       /* plain_buf */
    add     r2, r5, #(PKT_OFF_PAYLOAD + 2)
    subs    r3, r8, #2
    bl      mc_mac_then_decrypt
    mov     r12, r0
    pop     {r0, r10}
    cmp     r12, #6                 /* 4B ts + 1B flags + >=1B text */
    bge     .Lrap_txt_dec

.Lrap_acl_nxt:
    adds    r11, r11, #40
    adds    r0, r0, #1
    b       .Lrap_acl_lp

.Lrap_txt_dec:
    /* Decrypted admin TXT_MSG of length r12 at sp+32! */
    mov     r8, r12                 /* dec_len */
    add     r9, sp, #32             /* plain_buf */
    ldrb    r0, [r9, #4]
    lsrs    r0, r0, #2              /* flags = txt_type */
    cmp     r0, #MC_TXT_TYPE_CLI_COMMAND /* PLAIN(0), CLI_DATA(1), SIGNED(2), CLI_CMD(3) */
    bhi     .Lrap_ret0
    cmp     r0, #MC_TXT_TYPE_SIGNED_PLAIN
    beq     .Lrap_ret0
    mov     r10, r0                 /* save txt_type */

    /* sender_ts = u32_le(plain[0..3]) */
    ldrb    r2, [r9, #0]
    ldrb    r0, [r9, #1]; orr r2, r2, r0, lsl #8
    ldrb    r0, [r9, #2]; orr r2, r2, r0, lsl #16
    ldrb    r0, [r9, #3]; orr r2, r2, r0, lsl #24
    ldr     r3, [r11, #36]          /* acl.last_ts */
    cmp     r2, r3
    blo     .Lrap_ret1              /* replay -> ignore */
    str     r2, [r11, #36]
    str     r2, [r4, #NODE_OFF_LAST_ADMIN_TS]

    /* Measure C-string length of command at plain[5..dec_len) */
    adds    r1, r9, #5
    subs    r3, r8, #5
    movs    r0, #0
1:  cmp     r0, r3
    bhs     2f
    ldrb    r12, [r1, r0]
    cmp     r12, #0
    beq     2f
    adds    r0, r0, #1
    b       1b
2:  mov     r8, r0                  /* text_len */

    /* If txt_type == MC_TXT_TYPE_PLAIN (0) and out_ack_pkt != NULL: build 4B SHA-256 ACK */
    cmp     r10, #0
    bne     .Lrap_run_cli
    cmp     r7, #0
    beq     .Lrap_run_cli
    sub     sp, sp, #144            /* sp+0..107 sha_ctx, sp+108..139 digest */
    mov     r0, sp
    bl      mc_sha256_init
    mov     r0, sp
    add     r1, sp, #(144 + 32)     /* plain_buf */
    adds    r2, r8, #5              /* 5 + text_len */
    bl      mc_sha256_update
    mov     r0, sp
    mov     r1, r11                 /* admin pub32 */
    movs    r2, #32
    bl      mc_sha256_update
    mov     r0, sp
    add     r1, sp, #108
    bl      mc_sha256_final
    ldr     r2, [sp, #108]
    add     sp, sp, #144

    movs    r0, #0
    str     r0, [r7, #0]; str r0, [r7, #4]; str r0, [r7, #8]
    movs    r0, #((MC_PT_ACK << 2) | MC_ROUTE_FLOOD)
    strb    r0, [r7, #PKT_OFF_HEADER]
    movs    r0, #4
    strh    r0, [r7, #PKT_OFF_PAYLOAD_LEN]
    str     r2, [r7, #PKT_OFF_PAYLOAD]

.Lrap_run_cli:
    /* Set g_rptr_cli_sender_ts = sender_ts, run mc_repeater_cli, then clear it */
    ldrb    r2, [r9, #0]
    ldrb    r0, [r9, #1]; orr r2, r2, r0, lsl #8
    ldrb    r0, [r9, #2]; orr r2, r2, r0, lsl #16
    ldrb    r0, [r9, #3]; orr r2, r2, r0, lsl #24
    mov     r10, r2                 /* save sender_ts */
    ldr     r0, =g_rptr_cli_sender_ts
    str     r2, [r0]

    sub     sp, sp, #8
    movs    r0, #135
    str     r0, [sp, #0]
    mov     r0, r4
    adds    r1, r9, #5
    mov     r2, r8
    add     r3, sp, #(8 + 216 + 5)  /* leave 5B at reply_buf[0..4] for [ts4 | 0x04]! */
    bl      mc_repeater_cli
    add     sp, sp, #8

    ldr     r1, =g_rptr_cli_sender_ts
    movs    r2, #0
    str     r2, [r1]

    cmp     r0, #0
    beq     .Lrap_ret1
    cmp     r6, #0
    beq     .Lrap_ret1
    mov     r8, r0                  /* reply_len */

    /* Build encrypted TXT_MSG CLI reply: [ts4 | (MC_TXT_TYPE_CLI_DATA << 2) | reply_bytes] */
    add     r2, sp, #216
    ldr     r0, [r4, #NODE_OFF_RTC_SEC]
    cmp     r0, r10
    it      eq
    addeq   r0, r0, #1              /* reply ts must differ from sender_ts */
    strb    r0, [r2, #0]
    lsrs    r1, r0, #8;  strb r1, [r2, #1]
    lsrs    r1, r0, #16; strb r1, [r2, #2]
    lsrs    r1, r0, #24; strb r1, [r2, #3]
    movs    r0, #(MC_TXT_TYPE_CLI_DATA << 2)
    strb    r0, [r2, #4]

    movs    r0, #0
    str     r0, [r6, #0]; str r0, [r6, #4]; str r0, [r6, #8]
    mov     r0, sp                  /* secret32 */
    add     r1, r6, #(PKT_OFF_PAYLOAD + 2)
    adds    r3, r8, #5
    bl      mc_encrypt_then_mac
    cmp     r0, #0
    beq     .Lrap_ret1
    adds    r0, r0, #2
    strh    r0, [r6, #PKT_OFF_PAYLOAD_LEN]
    movs    r0, #((MC_PT_TXT_MSG << 2) | MC_ROUTE_FLOOD)
    strb    r0, [r6, #PKT_OFF_HEADER]
    ldrb    r0, [r11, #0]           /* admin hash */
    strb    r0, [r6, #(PKT_OFF_PAYLOAD + 0)]
    ldrb    r0, [r4, #NODE_OFF_PUB_KEY]
    strb    r0, [r6, #(PKT_OFF_PAYLOAD + 1)]

.Lrap_ret1:
    movs    r0, #1
    add     sp, sp, #380
    pop     {r4-r11, pc}

/* --- MC_PT_CONTROL (0x0B): CTL_TYPE_NODE_DISCOVER_REQ (0x80) -> RESP (0x92) --- */
.Lrap_ctrl:
    cmp     r6, #0
    beq     .Lrap_ret0
    ldrh    r8, [r5, #PKT_OFF_PAYLOAD_LEN]
    cmp     r8, #6
    blo     .Lrap_ret0
    add     r9, r5, #PKT_OFF_PAYLOAD
    ldrb    r0, [r9, #0]
    and     r1, r0, #0xF0
    cmp     r1, #CTL_TYPE_NODE_DISCOVER_REQ
    bne     .Lrap_ret0
    ldrb    r1, [r9, #1]            /* filter mask */
    tst     r1, #(1 << MC_ADV_TYPE_REPEATER)
    beq     .Lrap_ret0
    movs    r2, #0
    str     r2, [r6, #0]; str r2, [r6, #4]; str r2, [r6, #8]
    movs    r2, #((MC_PT_CONTROL << 2) | MC_ROUTE_DIRECT)
    strb    r2, [r6, #PKT_OFF_HEADER]
    movs    r2, #0
    strb    r2, [r6, #PKT_OFF_PATH_LEN]
    ands    r0, r0, #1              /* prefix_only */
    ite     ne
    movne   r3, #8
    moveq   r3, #32
    adds    r2, r3, #6
    strh    r2, [r6, #PKT_OFF_PAYLOAD_LEN]
    add     r10, r6, #PKT_OFF_PAYLOAD
    movs    r0, #(CTL_TYPE_NODE_DISCOVER_RESP | MC_ADV_TYPE_REPEATER)
    strb    r0, [r10, #0]
    ldrb    r0, [r5, #PKT_OFF_SNR]
    strb    r0, [r10, #1]
    movs    r1, #2
1:  ldrb    r0, [r9, r1]; strb r0, [r10, r1]; adds r1, r1, #1; cmp r1, #6; blo 1b
    movs    r1, #0
2:  add     r0, r4, #NODE_OFF_PUB_KEY; ldrb r0, [r0, r1]
    adds    r2, r1, #6; strb r0, [r10, r2]
    adds    r1, r1, #1; cmp r1, r3; blo 2b
    b       .Lrap_ret1

/* --- MC_PT_REQ (0x00): GET_STATUS (0x01), GET_TELEMETRY (0x03), MCRS (0x70) --- */
.Lrap_req:
    cmp     r6, #0
    beq     .Lrap_ret0
    ldrh    r8, [r5, #PKT_OFF_PAYLOAD_LEN]
    cmp     r8, #20
    blo     .Lrap_ret0
    cmp     r8, #MC_MAX_PACKET_PAYLOAD
    bhi     .Lrap_ret0
    ldrb    r0, [r5, #(PKT_OFF_PAYLOAD + 0)]
    ldrb    r1, [r4, #NODE_OFF_PUB_KEY]
    cmp     r0, r1
    bne     .Lrap_ret0

    ldrb    r9, [r5, #(PKT_OFF_PAYLOAD + 1)] /* src_hash */
    ldr     r10, =g_rptr_admin_cnt
    ldr     r10, [r10]
    ldr     r0, [r4, #NODE_OFF_NEIGHBOR_COUNT]
    cmp     r0, #NEIGHBOR_MAX; it hi; movhi r0, #NEIGHBOR_MAX
    add     r12, r10, r0
    movs    r0, #0
.Lrap_req_lp:
    cmp     r0, r12
    bhs     .Lrap_ret0
    cmp     r0, r10
    bhs     .Lrap_req_nbr
    ldr     r1, =g_rptr_admin_acl
    movs    r2, #40
    mla     r11, r0, r2, r1
    b       .Lrap_req_chk
.Lrap_req_nbr:
    sub     r1, r0, r10
    movs    r2, #NEIGHBOR_STRIDE
    add     r11, r4, #NODE_OFF_NEIGHBORS
    mla     r11, r1, r2, r11
.Lrap_req_chk:
    ldrb    r1, [r11, #0]
    cmp     r1, r9
    bne     .Lrap_req_nxt
    push    {r0, r10, r12}
    add     r0, r4, #NODE_OFF_PRV_KEY
    mov     r1, r11
    add     r2, sp, #12
    bl      mc_ed25519_key_exchange
    cmp     r0, #0
    beq     1f
    add     r0, sp, #12
    add     r1, sp, #(12 + 32)
    add     r2, r5, #(PKT_OFF_PAYLOAD + 2)
    subs    r3, r8, #2
    bl      mc_mac_then_decrypt
1:  mov     r1, r0
    pop     {r0, r10, r12}
    cmp     r1, #5
    bge     .Lrap_req_dec
.Lrap_req_nxt:
    adds    r0, r0, #1
    b       .Lrap_req_lp

.Lrap_req_dec:
    /* Save acl_slot_or_null in r7 (idx=r0 < admin_cnt=r10 ? r11 : 0) */
    cmp     r0, r10
    ite     lo
    movlo   r7, r11
    movhs   r7, #0
    mov     r8, r1                  /* dec_len */
    add     r9, sp, #32             /* plain_buf: [ts4, req_type, ...] */
    add     r10, sp, #216           /* reply_buf */
    movs    r0, #0
1:  str     r0, [r10, r0]; adds r0, r0, #4; cmp r0, #64; blo 1b
    /* Echo sender_ts[0..4] (or server rtc_sec for GET_STATUS? repeater.rs echoes sender_ts on telem/mcrs & stats!) */
    ldrb    r0, [r9, #0]; strb r0, [r10, #0]
    ldrb    r0, [r9, #1]; strb r0, [r10, #1]
    ldrb    r0, [r9, #2]; strb r0, [r10, #2]
    ldrb    r0, [r9, #3]; strb r0, [r10, #3]

    ldrb    r0, [r9, #4]            /* req_type */
    cmp     r0, #REQ_TYPE_GET_STATUS
    beq     .Lrap_rq_status
    cmp     r0, #REQ_TYPE_GET_TELEMETRY
    beq     .Lrap_rq_telem
    cmp     r0, #REQ_TYPE_GET_ACCESS_LIST
    beq     .Lrap_rq_acl
    cmp     r0, #REQ_TYPE_GET_NEIGHBOURS
    beq     .Lrap_rq_nbrs
    cmp     r0, #REQ_TYPE_GET_OWNER_INFO
    beq     .Lrap_rq_owner
    cmp     r0, #REQ_TYPE_SUBSCRIBE
    beq     .Lrap_rq_sub
    cmp     r0, #REQ_TYPE_UNSUBSCRIBE
    beq     .Lrap_rq_unsub
    cmp     r0, #MCRS_OPCODE
    beq     .Lrap_rq_mcrs
    cmp     r0, #REQ_TYPE_OTA_BEGIN
    blo     .Lrap_ret0
    cmp     r0, #REQ_TYPE_OTA_MANIFEST
    bhi     .Lrap_ret0
    b       .Lrap_rq_ota

.Lrap_rq_acl:
    /* Admin-only: acl_slot != NULL, role == ADMIN, dec_len >= 7, plain[5]==0, plain[6]==0 */
    cmp     r7, #0
    beq     .Lrap_ret0
    ldrb    r0, [r7, #32]
    and     r0, r0, #PERM_ACL_ROLE_MASK
    cmp     r0, #PERM_ACL_ADMIN
    bne     .Lrap_ret0
    cmp     r8, #7
    blo     .Lrap_ret0
    ldrb    r0, [r9, #5]
    cmp     r0, #0
    bne     .Lrap_ret0
    ldrb    r0, [r9, #6]
    cmp     r0, #0
    bne     .Lrap_ret0

    movs    r3, #4                  /* reply_len (sender_ts already at reply_buf[0..3]) */
    ldr     r0, =g_rptr_admin_cnt
    ldr     r1, [r0]
    cmp     r1, #16
    it      hi
    movhi   r1, #16
    ldr     r2, =g_rptr_admin_acl
    movs    r7, #0
1:  cmp     r7, r1
    bhs     .Lrap_rq_send
    ldrb    r8, [r2, #32]           /* perm */
    cmp     r8, #0
    beq     3f
    adds    r0, r3, #7
    cmp     r0, #144
    bhi     .Lrap_rq_send
    movs    r0, #0
2:  ldrb    r12, [r2, r0]
    adds    r9, r3, r0
    strb    r12, [r10, r9]
    adds    r0, r0, #1
    cmp     r0, #6
    blo     2b
    adds    r9, r3, #6
    strb    r8, [r10, r9]
    adds    r3, r3, #7
3:  adds    r2, r2, #40
    adds    r7, r7, #1
    b       1b

.Lrap_rq_nbrs:
    /* REQ_TYPE_GET_NEIGHBOURS (0x06): dec_len >= 11, plain[5] == 0 (v0) */
    cmp     r8, #11
    blo     .Lrap_ret0
    ldrb    r0, [r9, #5]
    cmp     r0, #0
    bne     .Lrap_ret0

    sub     sp, sp, #24             /* sp+0..15: indices[16], +16: count, +17: order_by, +18: prefix_len, +20: offset */
    ldrb    r0, [r9, #6]
    strb    r0, [sp, #16]           /* count */
    ldrb    r0, [r9, #7]
    ldrb    r1, [r9, #8]
    orr     r0, r0, r1, lsl #8
    str     r0, [sp, #20]           /* offset */
    ldrb    r0, [r9, #9]
    strb    r0, [sp, #17]           /* order_by */
    ldrb    r0, [r9, #10]
    cmp     r0, #32
    it      hi
    movhi   r0, #32
    strb    r0, [sp, #18]           /* prefix_len */

    /* Collect valid neighbor indices where last_seen > 0 */
    ldr     r1, [r4, #NODE_OFF_NEIGHBOR_COUNT]
    cmp     r1, #NEIGHBOR_MAX
    it      hi
    movhi   r1, #NEIGHBOR_MAX
    add     r2, r4, #NODE_OFF_NEIGHBORS
    movs    r0, #0
    movs    r7, #0                  /* total valid */
.Lrn_col:
    cmp     r0, r1
    bhs     .Lrn_sort
    ldr     r3, [r2, #32]           /* last_seen */
    cbz     r3, 1f
    strb    r0, [sp, r7]
    adds    r7, r7, #1
1:  adds    r2, r2, #NEIGHBOR_STRIDE
    adds    r0, r0, #1
    b       .Lrn_col

.Lrn_sort:
    cmp     r7, #2
    blo     .Lrn_emit
    movs    r8, #0                  /* i */
.Lrn_s_out:
    adds    r0, r8, #1
    cmp     r0, r7
    bhs     .Lrn_emit
    subs    r9, r7, #1
    subs    r9, r9, r8              /* limit = total - 1 - i */
    movs    r0, #0                  /* j */
.Lrn_s_in:
    cmp     r0, r9
    bhs     .Lrn_s_nxt_i
    ldrb    r1, [sp, r0]            /* idx_a */
    adds    r2, r0, #1
    ldrb    r2, [sp, r2]            /* idx_b */
    ldrb    r3, [sp, #17]           /* order_by */
    cmp     r3, #0
    beq     .Lrn_o0
    cmp     r3, #1
    beq     .Lrn_o1
    cmp     r3, #2
    beq     .Lrn_o2
    cmp     r3, #3
    beq     .Lrn_o3
    b       .Lrn_noswap

.Lrn_o0:
    movs    r3, #NEIGHBOR_STRIDE
    mul     r3, r1, r3
    add     r3, r3, r4
    ldr     r3, [r3, #(NODE_OFF_NEIGHBORS + 32)]
    movs    r12, #NEIGHBOR_STRIDE
    mul     r12, r2, r12
    add     r12, r12, r4
    ldr     r12, [r12, #(NODE_OFF_NEIGHBORS + 32)]
    cmp     r3, r12
    blo     .Lrn_swap
    b       .Lrn_noswap

.Lrn_o1:
    movs    r3, #NEIGHBOR_STRIDE
    mul     r3, r1, r3
    add     r3, r3, r4
    ldr     r3, [r3, #(NODE_OFF_NEIGHBORS + 32)]
    movs    r12, #NEIGHBOR_STRIDE
    mul     r12, r2, r12
    add     r12, r12, r4
    ldr     r12, [r12, #(NODE_OFF_NEIGHBORS + 32)]
    cmp     r3, r12
    bhi     .Lrn_swap
    b       .Lrn_noswap

.Lrn_o2:
    movs    r3, #NEIGHBOR_STRIDE
    mul     r3, r1, r3
    add     r3, r3, r4
    ldrsb   r3, [r3, #(NODE_OFF_NEIGHBORS + 36)]
    movs    r12, #NEIGHBOR_STRIDE
    mul     r12, r2, r12
    add     r12, r12, r4
    ldrsb   r12, [r12, #(NODE_OFF_NEIGHBORS + 36)]
    cmp     r3, r12
    blt     .Lrn_swap
    b       .Lrn_noswap

.Lrn_o3:
    movs    r3, #NEIGHBOR_STRIDE
    mul     r3, r1, r3
    add     r3, r3, r4
    ldrsb   r3, [r3, #(NODE_OFF_NEIGHBORS + 36)]
    movs    r12, #NEIGHBOR_STRIDE
    mul     r12, r2, r12
    add     r12, r12, r4
    ldrsb   r12, [r12, #(NODE_OFF_NEIGHBORS + 36)]
    cmp     r3, r12
    bgt     .Lrn_swap
    b       .Lrn_noswap

.Lrn_swap:
    strb    r2, [sp, r0]
    adds    r3, r0, #1
    strb    r1, [sp, r3]
.Lrn_noswap:
    adds    r0, r0, #1
    b       .Lrn_s_in
.Lrn_s_nxt_i:
    adds    r8, r8, #1
    b       .Lrn_s_out

.Lrn_emit:
    /* Write total_count (u16 LE) at reply_buf[4..5], reserve [6..7] for results_count */
    strb    r7, [r10, #4]
    lsrs    r0, r7, #8
    strb    r0, [r10, #5]
    movs    r3, #8                  /* reply_len */
    movs    r8, #0                  /* results_count */
    ldr     r9, [sp, #20]           /* k = offset */
.Lrn_emit_lp:
    cmp     r9, r7
    bhs     .Lrn_emit_done
    ldrb    r0, [sp, #16]           /* count */
    cmp     r8, r0
    bhs     .Lrn_emit_done
    ldrb    r1, [sp, #18]           /* prefix_len */
    adds    r0, r3, r1
    adds    r0, r0, #5
    cmp     r0, #138                /* 8 + 130 */
    bhi     .Lrn_emit_done

    ldrb    r0, [sp, r9]
    movs    r2, #NEIGHBOR_STRIDE
    mul     r2, r0, r2
    add     r2, r2, r4
    add     r2, r2, #NODE_OFF_NEIGHBORS
    movs    r0, #0
1:  cmp     r0, r1
    bhs     2f
    ldrb    r12, [r2, r0]
    strb    r12, [r10, r3]
    adds    r3, r3, #1
    adds    r0, r0, #1
    b       1b
2:  ldr     r0, [r4, #NODE_OFF_RTC_SEC]
    ldr     r1, [r2, #32]
    subs    r0, r0, r1
    strb    r0, [r10, r3]
    adds    r3, r3, #1
    lsrs    r1, r0, #8
    strb    r1, [r10, r3]
    adds    r3, r3, #1
    lsrs    r1, r0, #16
    strb    r1, [r10, r3]
    adds    r3, r3, #1
    lsrs    r1, r0, #24
    strb    r1, [r10, r3]
    adds    r3, r3, #1
    ldrb    r0, [r2, #36]           /* snr */
    strb    r0, [r10, r3]
    adds    r3, r3, #1
    adds    r8, r8, #1
    adds    r9, r9, #1
    b       .Lrn_emit_lp

.Lrn_emit_done:
    strb    r8, [r10, #6]
    lsrs    r0, r8, #8
    strb    r0, [r10, #7]
    add     sp, sp, #24
    b       .Lrap_rq_send

.Lrap_rq_owner:
    /* [sender_ts(4B LE), "v1.19.0-asm\n", node_name, "\n", g_rptr_owner_info] <= 150B */
    movs    r3, #4
    ldr     r1, =.Ls_rap_ver_nl
1:  cmp     r3, #150
    bhs     .Lrap_rq_send
    ldrb    r0, [r1], #1
    cbz     r0, 2f
    strb    r0, [r10, r3]
    adds    r3, r3, #1
    b       1b
2:  add     r1, r4, #NODE_OFF_NAME
3:  cmp     r3, #150
    bhs     .Lrap_rq_send
    ldrb    r0, [r1], #1
    cbz     r0, 4f
    strb    r0, [r10, r3]
    adds    r3, r3, #1
    b       3b
4:  cmp     r3, #150
    bhs     .Lrap_rq_send
    movs    r0, #'\n'
    strb    r0, [r10, r3]
    adds    r3, r3, #1
    ldr     r1, =g_rptr_owner_info
    cmp     r1, #0
    beq     .Lrap_rq_send
5:  cmp     r3, #150
    bhs     .Lrap_rq_send
    ldrb    r0, [r1], #1
    cmp     r0, #0
    beq     .Lrap_rq_send
    strb    r0, [r10, r3]
    adds    r3, r3, #1
    b       5b

.Lrap_rq_sub:
    ldr     r12, =mc_telem_handle_sub
    cmp     r12, #0
    beq     .Lrap_ret0
    sub     sp, sp, #8
    adds    r0, r10, #4
    str     r0, [sp, #0]
    mov     r0, r4
    mov     r1, r7
    adds    r2, r9, #5
    subs    r3, r8, #5
    blx     r12
    add     sp, sp, #8
    cmp     r0, #0
    beq     .Lrap_ret0
    adds    r3, r0, #4
    b       .Lrap_rq_send

.Lrap_rq_unsub:
    ldr     r12, =mc_telem_handle_unsub
    cmp     r12, #0
    beq     .Lrap_ret0
    mov     r0, r4
    mov     r1, r7
    adds    r2, r10, #4
    blx     r12
    cmp     r0, #0
    beq     .Lrap_ret0
    adds    r3, r0, #4
    b       .Lrap_rq_send

.Lrap_rq_status:
    /* 4B tag + 52B RepeaterStats = 56B */
    ldrh    r0, [r4, #NODE_OFF_BATT_MV]; strh r0, [r10, #4]
    movw    r0, #0xFF90;                 strh r0, [r10, #8]   /* noise_floor -112 */
    movw    r0, #0xFFAA;                 strh r0, [r10, #10]  /* last_rssi -86 */
    ldr     r0, [r4, #NODE_OFF_RX_COUNT]; str r0, [r10, #12]
    ldr     r0, [r4, #NODE_OFF_TX_COUNT]; str r0, [r10, #16]
    ldr     r0, [r4, #NODE_OFF_UPTIME_MS]
    movw    r1, #1000; udiv r0, r0, r1;  str r0, [r10, #24]
    ldr     r0, [r4, #NODE_OFF_TX_COUNT]; str r0, [r10, #28]
    ldr     r0, [r4, #NODE_OFF_RX_COUNT]; str r0, [r10, #36]
    ldr     r0, [r4, #NODE_OFF_DUP_COUNT]
    movw    r1, #0xFFFF
    cmp     r0, r1
    it      hi
    movhi   r0, r1
    strh    r0, [r10, #46]
    ldr     r0, [r4, #NODE_OFF_ERR_COUNT]; str r0, [r10, #52]
    movs    r3, #56
    b       .Lrap_rq_send

.Lrap_rq_telem:
    .weak hal_sensors_poll_lpp
    movs    r0, #1;   strb r0, [r10, #4]
    movs    r0, #116; strb r0, [r10, #5]
    ldrh    r0, [r4, #NODE_OFF_BATT_MV]
    adds    r0, r0, #5; movs r1, #10; udiv r0, r0, r1
    lsrs    r1, r0, #8; strb r1, [r10, #6]
    strb    r0, [r10, #7]
    movs    r3, #8
    ldrb    r0, [r4, #NODE_OFF_TEMP_VALID]
    cmp     r0, #0
    beq     1f
    movs    r0, #1;               strb r0, [r10, #8]
    movs    r0, #LPP_TEMPERATURE; strb r0, [r10, #9]
    ldrh    r0, [r4, #NODE_OFF_TEMP_DC]
    lsrs    r1, r0, #8;           strb r1, [r10, #10]
    strb    r0, [r10, #11]
    movs    r3, #12
1:  ldr     r12, =hal_sensors_poll_lpp
    cmp     r12, #0
    beq     .Lrap_rq_send
    adds    r0, r10, #4
    movs    r1, #140
    subs    r2, r3, #4
    blx     r12
    adds    r3, r0, #4
    b       .Lrap_rq_send

.Lrap_rq_mcrs:
    /* Require dec_len >= 6: [sender_ts(4), 0x70, subcmd, ...] */
    cmp     r8, #6
    blo     .Lrap_ret0
    ldrb    r0, [r9, #5]            /* subcmd */
    cmp     r0, #MCRS_SUB_INFO
    beq     .Lrap_rq_mcrs_info
    cmp     r0, #MCRS_SUB_ACL_PAGE
    beq     .Lrap_rq_mcrs_acl
    b       .Lrap_ret0              /* silent drop for any other subcmd */

.Lrap_rq_mcrs_info:
    ldr     r12, =mc_mcrs_handle_cmd
    cmp     r12, #0
    beq     .Lrap_ret0
    sub     sp, sp, #8
    movs    r0, #120
    str     r0, [sp, #0]
    mov     r0, r4
    adds    r1, r9, #4
    movs    r2, #2                  /* [0x70, 0x00] */
    adds    r3, r10, #4
    blx     r12
    add     sp, sp, #8
    cmp     r0, #2
    blo     .Lrap_ret0
    ldrb    r1, [r10, #4]
    cmp     r1, #MCRS_OPCODE
    bne     .Lrap_ret0
    /* Strip leading 0x70: LoRa reply plaintext is [sender_ts(4), 0x00, ...body] */
    subs    r1, r0, #1
    movs    r2, #0
1:  cmp     r2, r1
    bhs     2f
    adds    r3, r2, #5
    ldrb    r3, [r10, r3]
    adds    r12, r2, #4
    strb    r3, [r10, r12]
    adds    r2, r2, #1
    b       1b
2:  adds    r3, r1, #4
    b       .Lrap_rq_send

.Lrap_rq_mcrs_acl:
    /* Admin-only SUB_ACL_PAGE (0x04) served directly from g_rptr_admin_acl:
     * reply plaintext = [sender_ts(4), 0x04, total(u8), returned(u8), (pub6+perm)*returned] */
    cmp     r7, #0
    beq     .Lrap_ret0
    ldrb    r0, [r7, #32]
    and     r0, r0, #PERM_ACL_ROLE_MASK
    cmp     r0, #PERM_ACL_ADMIN
    bne     .Lrap_ret0

    movs    r12, #0                 /* offset = (dec_len >= 7) ? plain[6] : 0 */
    cmp     r8, #7
    it      hs
    ldrbhs  r12, [r9, #6]

    ldr     r0, =g_rptr_admin_cnt
    ldr     r1, [r0]
    cmp     r1, #16
    it      hi
    movhi   r1, #16                 /* r1 = slot count (<=16) */

    /* First pass: count total active entries (perm != 0) */
    ldr     r2, =g_rptr_admin_acl
    movs    r0, #0                  /* total */
    movs    r3, #0                  /* slot idx */
1:  cmp     r3, r1
    bhs     2f
    ldrb    r7, [r2, #32]
    cmp     r7, #0
    it      ne
    addne   r0, r0, #1
    adds    r2, r2, #40
    adds    r3, r3, #1
    b       1b
2:  movs    r7, #MCRS_SUB_ACL_PAGE
    strb    r7, [r10, #4]
    strb    r0, [r10, #5]           /* total */

    /* Second pass: skip 'offset' active rows, emit (pub6 + perm) up to 144B reply cap */
    ldr     r2, =g_rptr_admin_acl
    movs    r3, #7                  /* reply_len (4B ts + 3B hdr) */
    movs    r7, #0                  /* returned */
    movs    r8, #0                  /* active_seen */
    movs    r9, #0                  /* slot idx */
3:  cmp     r9, r1
    bhs     6f
    ldrb    r0, [r2, #32]           /* perm */
    cmp     r0, #0
    beq     5f
    cmp     r8, r12                 /* active_seen < offset? */
    blo     4f
    adds    r0, r3, #7
    cmp     r0, #144
    bhi     6f
    /* Copy 6B pubkey + 1B perm */
    push    {r1, r8}
    movs    r1, #0
7:  ldrb    r8, [r2, r1]
    adds    r0, r3, r1
    strb    r8, [r10, r0]
    adds    r1, r1, #1
    cmp     r1, #6
    blo     7b
    ldrb    r8, [r2, #32]
    adds    r0, r3, #6
    strb    r8, [r10, r0]
    pop     {r1, r8}
    adds    r3, r3, #7
    adds    r7, r7, #1
4:  adds    r8, r8, #1
5:  adds    r2, r2, #40
    adds    r9, r9, #1
    b       3b
6:  strb    r7, [r10, #6]           /* returned */
    b       .Lrap_rq_send

.Lrap_rq_ota:
    /* Admin-only LoRa OTA (0xF0..0xF6) -> mc_ota_dispatch_active */
    cmp     r7, #0
    beq     .Lrap_ret0
    ldrb    r1, [r7, #32]
    and     r1, r1, #PERM_ACL_ROLE_MASK
    cmp     r1, #PERM_ACL_ADMIN
    bne     .Lrap_ret0
    ldr     r12, =mc_ota_dispatch_active
    cmp     r12, #0
    beq     .Lrap_ret0
    sub     sp, sp, #8
    movs    r1, #140
    str     r1, [sp, #0]
    ldrb    r0, [r9, #4]
    adds    r1, r9, #5
    subs    r2, r8, #5
    adds    r3, r10, #4
    blx     r12
    add     sp, sp, #8
    cmp     r0, #0
    beq     .Lrap_rq_ota_nr
    adds    r3, r0, #4
    b       .Lrap_rq_send
.Lrap_rq_ota_nr:
    cmp     r6, #0
    beq     .Lrap_ret1
    movs    r0, #0
    strh    r0, [r6, #PKT_OFF_PAYLOAD_LEN]
    b       .Lrap_ret1

.Lrap_rq_send:
    movs    r0, #0
    str     r0, [r6, #0]; str r0, [r6, #4]; str r0, [r6, #8]
    /* If incoming REQ was flood, return MC_PT_PATH + embedded MC_PT_RESPONSE so path discovery works! */
    ldrb    r0, [r5, #PKT_OFF_HEADER]
    and     r0, r0, #MC_PH_ROUTE_MASK
    cmp     r0, #1
    bhi     .Lrap_rq_direct_resp
    ldrb    r0, [r5, #PKT_OFF_PATH_LEN]
    lsrs    r1, r0, #6
    cmp     r1, #3
    beq     .Lrap_rq_direct_resp
    adds    r1, r1, #1
    and     r2, r0, #MC_PATH_HASH_COUNT_MASK
    mul     r1, r1, r2              /* path_bytes */
    adds    r2, r1, r3
    adds    r2, r2, #2
    cmp     r2, #158
    bhi     .Lrap_rq_direct_resp

    /* Build [path_len, path[0..r1], MC_PT_RESPONSE, reply[0..r3]] in plain_buf (sp+32) */
    add     r9, sp, #32
    strb    r0, [r9, #0]
    movs    r0, #0
1:  cmp     r0, r1; bhs 2f
    add     r2, r5, #PKT_OFF_PATH; ldrb r2, [r2, r0]
    adds    r12, r0, #1; strb r2, [r9, r12]
    adds    r0, r0, #1; b 1b
2:  adds    r12, r1, #1
    movs    r0, #MC_PT_RESPONSE
    strb    r0, [r9, r12]
    adds    r12, r12, #1
    movs    r0, #0
3:  cmp     r0, r3; bhs 4f
    ldrb    r2, [r10, r0]; adds r8, r12, r0; strb r2, [r9, r8]
    adds    r0, r0, #1; b 3b
4:  adds    r3, r12, r3
    mov     r0, sp
    add     r1, r6, #(PKT_OFF_PAYLOAD + 2)
    mov     r2, r9
    bl      mc_encrypt_then_mac
    adds    r0, r0, #2
    strh    r0, [r6, #PKT_OFF_PAYLOAD_LEN]
    movs    r0, #((MC_PT_PATH << 2) | MC_ROUTE_FLOOD)
    strb    r0, [r6, #PKT_OFF_HEADER]
    ldrb    r0, [r11, #0]; strb r0, [r6, #(PKT_OFF_PAYLOAD + 0)]
    ldrb    r0, [r4, #NODE_OFF_PUB_KEY]; strb r0, [r6, #(PKT_OFF_PAYLOAD + 1)]
    b       .Lrap_ret1

.Lrap_rq_direct_resp:
    mov     r0, sp
    add     r1, r6, #(PKT_OFF_PAYLOAD + 2)
    mov     r2, r10
    bl      mc_encrypt_then_mac
    adds    r0, r0, #2
    strh    r0, [r6, #PKT_OFF_PAYLOAD_LEN]
    movs    r0, #((MC_PT_RESPONSE << 2) | MC_ROUTE_FLOOD)
    strb    r0, [r6, #PKT_OFF_HEADER]
    ldrb    r0, [r11, #0]; strb r0, [r6, #(PKT_OFF_PAYLOAD + 0)]
    ldrb    r0, [r4, #NODE_OFF_PUB_KEY]; strb r0, [r6, #(PKT_OFF_PAYLOAD + 1)]
    b       .Lrap_ret1

.Lrap_ret0:
    movs    r0, #0
    add     sp, sp, #380
    pop     {r4-r11, pc}
    .size mc_repeater_rx_admin_pkt, . - mc_repeater_rx_admin_pkt
    .ltorg

    .section .rodata
.Ls_rap_ver_nl:     .asciz "ommesh-fw 1\n"
