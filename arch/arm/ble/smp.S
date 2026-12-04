/* ============================================================================
 * MeshCore-RS Phase 2 — ARM Cortex-M4F (Thumb-2) BLE LESC SMP & Bonding
 * Split from arch/arm/ble/att_smp.S for modular navigation.
 * ============================================================================ */

    .syntax unified
    .cpu cortex-m4
    .thumb
    .include "meshcore_consts.inc"

/* --- BleHost Struct Offsets --- */
#include "ble_consts.inc"
.equ BLE_OFF_NAME,              24
.equ BLE_OFF_LOCAL_IRK,         48
.equ BLE_OFF_RX_LEN,            64
.equ BLE_OFF_WRITE_PENDING,     66
.equ BLE_OFF_SMP_STAGE,         67
.equ BLE_OFF_SMP_ROUND,         68
.equ BLE_OFF_SMP_FAIL_COUNT,    69
.equ BLE_OFF_SMP_BONDED_FLAG,   70
.equ BLE_OFF_BOND_COUNT,        71
.equ BLE_OFF_LOCKOUT_UNTIL_MS,  72
.equ BLE_OFF_PRNG_STATE,        76
.equ BLE_OFF_SMP_REQ,           80
.equ BLE_OFF_SMP_RSP,           86
.equ BLE_OFF_SMP_PRIV,          92
.equ BLE_OFF_SMP_PUB,           124
.equ BLE_OFF_SMP_PEER_X,        188
.equ BLE_OFF_SMP_DHKEY,         220
.equ BLE_OFF_SMP_CONFIRM,       252
.equ BLE_OFF_SMP_PEER_NONCE,    268
.equ BLE_OFF_SMP_NONCE,         284
.equ BLE_OFF_SMP_LTK,           300
.equ BLE_OFF_SMP_MACKEY,        316
.equ BLE_OFF_SMP_PEER_IRK,      332
.equ BLE_OFF_SMP_PEER_ID_KIND,  348
.equ BLE_OFF_SMP_PEER_ID_ADDR,  349
.equ BLE_OFF_SMP_LAST_BOND_IDX, 355
.equ BLE_OFF_BONDS,             356
.equ BLE_OFF_RX_BUF,            532
.equ BLE_HOST_SIZE,             768

/* --- BleBond Slot Offsets (44B) --- */

/* --- Additional ATT Constants --- */
.equ ATT_HANDLE_NAME,           3
.equ ATT_HANDLE_RX,             9
.equ ATT_HANDLE_TX,             11
.equ ATT_HANDLE_CCCD,           12
.equ ATT_HANDLE_LAST,           12

.equ ATT_OP_FIND_BY_TYPE_REQ,   0x06
.equ ATT_OP_FIND_BY_TYPE_RSP,   0x07

.equ ATT_ERR_INVALID_VAL_LEN,   0x0D
.equ ATT_ERR_UNSUPP_GROUP_TYPE, 0x10

/* --- Additional SMP Constants --- */
.equ SMP_OP_IDENTITY_INFO,      0x08
.equ SMP_OP_IDENTITY_ADDR_INFO, 0x09
.equ SMP_OP_KEYPRESS_NTF,       0x0E

.equ SMP_ERR_OOB_NOT_AVAIL,     0x02
.equ SMP_ERR_CONFIRM_FAILED,    0x04
.equ SMP_ERR_DHKEY_CHECK_FAIL,  0x0B

.equ SMP_STAGE_CHECK,           4
.equ SMP_STAGE_ID_INFO,         6
.equ SMP_STAGE_ID_ADDR,         7

    .section .text.ble_bonds, "ax", %progbits

/* ble_irk_nonzero(const u8 *irk16) -> r0 (1 if nonzero, 0 if all zero) */
    .thumb_func
    .type ble_irk_nonzero, %function
ble_irk_nonzero:
    movs    r1, #0
    movs    r2, #16
.Lirk_nz:
    ldrb    r3, [r0], #1
    orr     r1, r1, r3
    subs    r2, r2, #1
    bne     .Lirk_nz
    cmp     r1, #0
    ite     ne
    movne   r0, #1
    moveq   r0, #0
    bx      lr
    .size ble_irk_nonzero, .-ble_irk_nonzero

/* ble_bond_store(BleHost *h) -> r0 = slot_idx (0..3)
 * Stores/updates peer bond from h->smp_* into 4-slot table (FIFO evict oldest). */
    .thumb_func
    .type ble_bond_store, %function
ble_bond_store:
    push    {r4-r8, lr}
    mov     r4, r0                  /* h */
    add     r5, r4, #BLE_OFF_BONDS  /* base of 4 bond slots */

    /* Check if peer IRK is non-zero */
    add     r0, r4, #BLE_OFF_SMP_PEER_IRK
    bl      ble_irk_nonzero
    mov     r8, r0                  /* r8 = peer_irk_nonzero */

    /* 1. Search existing valid slot matching same peer (identity addr OR irk) */
    movs    r6, #0                  /* idx = 0..3 */
    mov     r7, r5                  /* slot ptr */
.Lbs_find:
    ldrb    r0, [r7, #BOND_OFF_VALID]
    cmp     r0, #0
    beq     .Lbs_next
    /* Match addr_type + 6B addr */
    ldrb    r0, [r7, #BOND_OFF_ADDR_TYPE]
    ldrb    r1, [r4, #BLE_OFF_SMP_PEER_ID_KIND]
    cmp     r0, r1
    bne     .Lbs_chk_irk
    adds    r0, r7, #BOND_OFF_ADDR
    add     r1, r4, #BLE_OFF_SMP_PEER_ID_ADDR
    movs    r2, #6
    bl      att_ct_memeq
    cmp     r0, #0
    bne     .Lbs_write_slot
.Lbs_chk_irk:
    cmp     r8, #0
    beq     .Lbs_next
    adds    r0, r7, #BOND_OFF_IRK
    add     r1, r4, #BLE_OFF_SMP_PEER_IRK
    movs    r2, #16
    bl      att_ct_memeq
    cmp     r0, #0
    bne     .Lbs_write_slot
.Lbs_next:
    adds    r7, r7, #BLE_BOND_STRIDE
    adds    r6, r6, #1
    cmp     r6, #BLE_MAX_BONDS
    bne     .Lbs_find

    ldrb    r6, [r4, #BLE_OFF_BOND_COUNT]
    cmp     r6, #BLE_MAX_BONDS
    blo     .Lbs_append

    /* Table full (4 bonds): shift slots 1..3 -> 0..2, write at slot 3 */
    mov     r0, r5
    adds    r1, r5, #BLE_BOND_STRIDE
    movs    r2, #(3 * BLE_BOND_STRIDE)
    bl      att_memcpy
    movs    r6, #(BLE_MAX_BONDS - 1)
    movs    r0, #BLE_BOND_STRIDE
    mla     r7, r6, r0, r5
    b       .Lbs_write_slot

.Lbs_append:
    adds    r0, r6, #1
    strb    r0, [r4, #BLE_OFF_BOND_COUNT]
    movs    r0, #BLE_BOND_STRIDE
    mla     r7, r6, r0, r5

.Lbs_write_slot:
    movs    r0, #1
    strb    r0, [r7, #BOND_OFF_VALID]
    ldrb    r0, [r4, #BLE_OFF_SMP_PEER_ID_KIND]
    strb    r0, [r7, #BOND_OFF_ADDR_TYPE]
    adds    r0, r7, #BOND_OFF_ADDR
    add     r1, r4, #BLE_OFF_SMP_PEER_ID_ADDR
    movs    r2, #6
    bl      att_memcpy
    adds    r0, r7, #BOND_OFF_LTK
    add     r1, r4, #BLE_OFF_SMP_LTK
    movs    r2, #16
    bl      att_memcpy
    adds    r0, r7, #BOND_OFF_IRK
    add     r1, r4, #BLE_OFF_SMP_PEER_IRK
    movs    r2, #16
    bl      att_memcpy
    movs    r0, #1
    strb    r0, [r7, #BOND_OFF_AUTHENTICATED]
    strb    r0, [r7, #BOND_OFF_BONDED]

    strb    r6, [r4, #BLE_OFF_SMP_LAST_BOND_IDX]
    mov     r0, r6
    pop     {r4-r8, pc}
    .size ble_bond_store, .-ble_bond_store

/* ============================================================================
 * i32 mc_ble_match_rpa(const BleHost *h, const u8 *addr6_air) -> 0..3 or -1
 *   Resolves addr6_air against all valid bonds with non-zero IRK.
 * ============================================================================ */
    .section .text.mc_ble_match_rpa, "ax", %progbits
    .global mc_ble_match_rpa
    .thumb_func
    .type mc_ble_match_rpa, %function
mc_ble_match_rpa:
    push    {r4-r8, lr}
    add     r4, r0, #BLE_OFF_BONDS  /* slot ptr */
    mov     r5, r1                  /* addr6_air */
    movs    r6, #0                  /* idx */
.Lmrpa_loop:
    ldrb    r0, [r4, #BOND_OFF_VALID]
    cmp     r0, #0
    beq     .Lmrpa_next
    adds    r0, r4, #BOND_OFF_IRK
    bl      ble_irk_nonzero
    cmp     r0, #0
    beq     .Lmrpa_next
    adds    r0, r4, #BOND_OFF_IRK
    mov     r1, r5
    bl      mc_ble_rpa_resolves
    cmp     r0, #0
    bne     .Lmrpa_hit
.Lmrpa_next:
    adds    r4, r4, #BLE_BOND_STRIDE
    adds    r6, r6, #1
    cmp     r6, #BLE_MAX_BONDS
    bne     .Lmrpa_loop
    mov     r0, #-1
    pop     {r4-r8, pc}
.Lmrpa_hit:
    mov     r0, r6
    pop     {r4-r8, pc}
    .size mc_ble_match_rpa, .-mc_ble_match_rpa

/* ============================================================================
 * i32 mc_ble_find_bond(const BleHost *h, u8 addr_type, const u8 *addr6_air)
 *   Matches direct identity address OR (addr_type == 1 && RPA resolves).
 * ============================================================================ */
    .section .text.mc_ble_find_bond, "ax", %progbits
    .global mc_ble_find_bond
    .thumb_func
    .type mc_ble_find_bond, %function
mc_ble_find_bond:
    push    {r4-r8, lr}
    mov     r7, r0                  /* h */
    add     r4, r0, #BLE_OFF_BONDS
    mov     r5, r1                  /* addr_type */
    mov     r6, r2                  /* addr6_air */
    movs    r8, #0                  /* idx */
.Lfb_loop:
    ldrb    r0, [r4, #BOND_OFF_VALID]
    cmp     r0, #0
    beq     .Lfb_next
    ldrb    r0, [r4, #BOND_OFF_ADDR_TYPE]
    cmp     r0, r5
    bne     .Lfb_next
    adds    r0, r4, #BOND_OFF_ADDR
    mov     r1, r6
    movs    r2, #6
    bl      att_ct_memeq
    cmp     r0, #0
    bne     .Lfb_hit
.Lfb_next:
    adds    r4, r4, #BLE_BOND_STRIDE
    adds    r8, r8, #1
    cmp     r8, #BLE_MAX_BONDS
    bne     .Lfb_loop

    cmp     r5, #1
    bne     .Lfb_none
    mov     r0, r7
    mov     r1, r6
    pop     {r4-r8, lr}
    b       mc_ble_match_rpa
.Lfb_none:
    mov     r0, #-1
    pop     {r4-r8, pc}
.Lfb_hit:
    mov     r0, r8
    pop     {r4-r8, pc}
    .size mc_ble_find_bond, .-mc_ble_find_bond

/* ============================================================================
 * SMP LESC Passkey Pairing State Machine + Lockout Backoff
 * u32 mc_ble_handle_smp(BleHost *h, u32 now_ms, const u8 *req, u32 req_len,
 *                       u8 *rsp, u32 rsp_cap) -> rsp_len
 *   r0=h, r1=now_ms, r2=req, r3=req_len, [sp+0]=rsp, [sp+4]=rsp_cap
 * ============================================================================ */
    .section .text.mc_ble_handle_smp, "ax", %progbits

/* Local helper: record counted pairing failure & compute exponential backoff:
 *   after >= 3 failures: wait_ms = min(60000 << min(n - 3, 6), 3600000) */
    .thumb_func
    .type ble_smp_record_fail, %function
ble_smp_record_fail:
    ldrb    r2, [r0, #BLE_OFF_SMP_FAIL_COUNT]
    cmp     r2, #255
    it      lo
    addlo   r2, r2, #1
    strb    r2, [r0, #BLE_OFF_SMP_FAIL_COUNT]
    cmp     r2, #3
    blo     .Lrf_done
    subs    r2, r2, #3              /* shift = n - 3 */
    cmp     r2, #6
    it      hi
    movhi   r2, #6
    ldr     r3, =BLE_LOCKOUT_BASE_MS
    lsls    r3, r3, r2              /* 60000 << shift */
    ldr     r12, =BLE_LOCKOUT_MAX_MS
    cmp     r3, r12
    it      hi
    movhi   r3, r12
    adds    r1, r1, r3              /* lockout_until_ms = now_ms + wait_ms */
    str     r1, [r0, #BLE_OFF_LOCKOUT_UNTIL_MS]
.Lrf_done:
    bx      lr
    .size ble_smp_record_fail, .-ble_smp_record_fail

    .global mc_ble_handle_smp
    .thumb_func
    .type mc_ble_handle_smp, %function
mc_ble_handle_smp:
    push    {r4-r10, lr}            /* 32 bytes -> rsp at [sp+32], rsp_cap at [sp+36] */
    /* Local stack (128 bytes -> 32+128=160, 8B aligned):
     *   [sp+0..15]    outgoing stack args for mc_ble_f4/f5/f6 (up to 4 words)
     *   [sp+16..79]   tmp64 (64B: peer_pub_be / f5,f6 scratch)
     *   [sp+80..95]   tmp16a (16B: confirm / ltk_be / r16)
     *   [sp+96..111]  tmp16b (16B: ea / eb)
     *   [sp+112..119] peer_a1 (7B) + pad
     *   [sp+120..127] local_a2 (7B) + pad
     *   [sp+160]      incoming rsp
     *   [sp+164]      incoming rsp_cap */
    sub     sp, sp, #128

    mov     r4, r0                  /* h */
    mov     r5, r1                  /* now_ms */
    mov     r6, r2                  /* req */
    mov     r7, r3                  /* req_len */
    ldr     r8, [sp, #160]          /* rsp */
    ldr     r9, [sp, #164]          /* rsp_cap */

    cmp     r7, #0
    beq     .Lsmp_ret0

    ldrb    r10, [r6, #0]           /* SMP opcode */

    /* Determine expected total PDU length (1 + payload_size) */
    cmp     r10, #SMP_OP_PAIRING_REQ
    beq     .Lsmp_sz7
    cmp     r10, #SMP_OP_PAIRING_RSP
    beq     .Lsmp_sz7
    cmp     r10, #SMP_OP_PAIRING_CONFIRM
    beq     .Lsmp_sz17
    cmp     r10, #SMP_OP_PAIRING_RANDOM
    beq     .Lsmp_sz17
    cmp     r10, #SMP_OP_DHKEY_CHECK
    beq     .Lsmp_sz17
    cmp     r10, #SMP_OP_IDENTITY_INFO
    beq     .Lsmp_sz17
    cmp     r10, #SMP_OP_PAIRING_FAILED
    beq     .Lsmp_sz2
    cmp     r10, #SMP_OP_KEYPRESS_NTF
    beq     .Lsmp_sz2
    cmp     r10, #SMP_OP_IDENTITY_ADDR_INFO
    beq     .Lsmp_sz8
    cmp     r10, #SMP_OP_PUBLIC_KEY
    beq     .Lsmp_sz65
    /* Unknown command */
    movs    r0, #SMP_ERR_CMD_NOT_SUPP
    b       .Lsmp_fail_uncounted

.Lsmp_sz2:
    movs    r0, #2; b .Lsmp_chk_sz
.Lsmp_sz7:
    movs    r0, #7; b .Lsmp_chk_sz
.Lsmp_sz8:
    movs    r0, #8; b .Lsmp_chk_sz
.Lsmp_sz17:
    movs    r0, #17; b .Lsmp_chk_sz
.Lsmp_sz65:
    movs    r0, #65

.Lsmp_chk_sz:
    cmp     r7, r0
    beq     .Lsmp_dispatch
    movs    r0, #SMP_ERR_INVALID_PARAMS
    b       .Lsmp_fail_uncounted

.Lsmp_dispatch:
    /* Handle PAIRING_FAILED from peer (never answered) */
    cmp     r10, #SMP_OP_PAIRING_FAILED
    beq     .Lsmp_peer_failed

    /* Ignore KEYPRESS_NOTIFICATION */
    cmp     r10, #SMP_OP_KEYPRESS_NTF
    beq     .Lsmp_ret0

    ldrb    r0, [r4, #BLE_OFF_SMP_STAGE]

    cmp     r10, #SMP_OP_PAIRING_REQ
    beq     .Lsmp_do_req
    cmp     r10, #SMP_OP_PUBLIC_KEY
    beq     .Lsmp_do_pubkey
    cmp     r10, #SMP_OP_PAIRING_CONFIRM
    beq     .Lsmp_do_confirm
    cmp     r10, #SMP_OP_PAIRING_RANDOM
    beq     .Lsmp_do_random
    cmp     r10, #SMP_OP_DHKEY_CHECK
    beq     .Lsmp_do_check
    cmp     r10, #SMP_OP_IDENTITY_INFO
    beq     .Lsmp_do_id_info
    cmp     r10, #SMP_OP_IDENTITY_ADDR_INFO
    beq     .Lsmp_do_id_addr

    movs    r0, #SMP_ERR_UNSPECIFIED
    b       .Lsmp_fail_uncounted

/* --- Peer sent PAIRING_FAILED --- */
.Lsmp_peer_failed:
    /* If passkey was already entered (stage >= RANDOM or (CONFIRM && round > 0)), count failure */
    ldrb    r0, [r4, #BLE_OFF_SMP_STAGE]
    cmp     r0, #SMP_STAGE_RANDOM
    bhs     .Lsmp_pf_count
    cmp     r0, #SMP_STAGE_CONFIRM
    bne     .Lsmp_pf_reset
    ldrb    r1, [r4, #BLE_OFF_SMP_ROUND]
    cmp     r1, #0
    beq     .Lsmp_pf_reset
.Lsmp_pf_count:
    mov     r0, r4
    mov     r1, r5
    bl      ble_smp_record_fail
.Lsmp_pf_reset:
    movs    r0, #SMP_STAGE_IDLE
    strb    r0, [r4, #BLE_OFF_SMP_STAGE]
    b       .Lsmp_ret0

/* --- 0x01 PAIRING_REQ --- */
.Lsmp_do_req:
    cmp     r0, #SMP_STAGE_IDLE
    bne     .Lsmp_err_unspec

    /* Enforce lockout backoff if smp_fail_count >= 3 && (i32)(now_ms - lockout_until_ms) < 0 */
    ldrb    r0, [r4, #BLE_OFF_SMP_FAIL_COUNT]
    cmp     r0, #3
    blo     .Lsmp_req_unlocked
    ldr     r1, [r4, #BLE_OFF_LOCKOUT_UNTIL_MS]
    subs    r0, r5, r1
    bge     .Lsmp_req_unlocked      /* signed >= 0 -> lockout expired */
    movs    r0, #SMP_ERR_REPEATED_ATTEMPTS
    b       .Lsmp_fail_uncounted

.Lsmp_req_unlocked:
    /* Validate: [1]=io, [2]=oob, [3]=auth, [4]=key_size, [5]=init_keys, [6]=rsp_keys */
    ldrb    r0, [r6, #4]            /* key_size */
    cmp     r0, #7
    blo     .Lsmp_err_invparam
    cmp     r0, #16
    bhi     .Lsmp_err_invparam

    ldrb    r1, [r6, #3]            /* auth */
    tst     r1, #0x08               /* AUTH_SECURE_CONNECTIONS */
    beq     .Lsmp_err_authreq

    cmp     r0, #16                 /* must be 16-byte key */
    blo     .Lsmp_err_keysize

    ldrb    r2, [r6, #2]            /* oob */
    cmp     r2, #0
    bne     .Lsmp_err_oob

    ldrb    r3, [r6, #1]            /* io: must be KeyboardOnly(2) or KeyboardDisplay(4) */
    cmp     r3, #0x02
    beq     .Lsmp_req_io_ok
    cmp     r3, #0x04
    bne     .Lsmp_err_authreq

.Lsmp_req_io_ok:
    /* Save smp_req[0..5] = req[1..6] */
    add     r0, r4, #BLE_OFF_SMP_REQ
    adds    r1, r6, #1
    movs    r2, #6
    bl      att_memcpy

    /* Build smp_rsp[0..5] = [0x00, 0x00, 0x0D, 16, init&2, rsp&2] */
    add     r0, r4, #BLE_OFF_SMP_RSP
    movs    r1, #0x00               /* DisplayOnly */
    strb    r1, [r0, #0]
    strb    r1, [r0, #1]            /* OOB = 0 */
    movs    r1, #0x0D               /* Bonding | MITM | SC */
    strb    r1, [r0, #2]
    movs    r1, #16                 /* KeySize = 16 */
    strb    r1, [r0, #3]
    ldrb    r1, [r6, #5]
    and     r1, r1, #0x02
    strb    r1, [r0, #4]
    ldrb    r1, [r6, #6]
    and     r1, r1, #0x02
    strb    r1, [r0, #5]

    /* Record bonding flag & default identity address = connection peer addr */
    ldrb    r1, [r6, #3]
    and     r1, r1, #0x01
    strb    r1, [r4, #BLE_OFF_SMP_BONDED_FLAG]
    ldrb    r1, [r4, #BLE_OFF_PEER_ADDR_TYPE]
    strb    r1, [r4, #BLE_OFF_SMP_PEER_ID_KIND]
    add     r0, r4, #BLE_OFF_SMP_PEER_ID_ADDR
    add     r1, r4, #BLE_OFF_PEER_ADDR
    movs    r2, #6
    bl      att_memcpy

    /* Zero smp_peer_irk and reset last_bond_idx */
    movs    r0, #0
    add     r1, r4, #BLE_OFF_SMP_PEER_IRK
    str     r0, [r1, #0]
    str     r0, [r1, #4]
    str     r0, [r1, #8]
    str     r0, [r1, #12]
    movs    r0, #0xFF
    strb    r0, [r4, #BLE_OFF_SMP_LAST_BOND_IDX]

    movs    r0, #SMP_STAGE_PUBKEY
    strb    r0, [r4, #BLE_OFF_SMP_STAGE]

    /* Write PAIRING_RSP (7 bytes) */
    cmp     r9, #7
    blo     .Lsmp_ret0
    movs    r0, #SMP_OP_PAIRING_RSP
    strb    r0, [r8, #0]
    adds    r0, r8, #1
    add     r1, r4, #BLE_OFF_SMP_RSP
    movs    r2, #6
    bl      att_memcpy
    movs    r0, #7
    b       .Lsmp_exit

/* --- 0x0C PAIRING_PUBLIC_KEY --- */
.Lsmp_do_pubkey:
    cmp     r0, #SMP_STAGE_PUBKEY
    bne     .Lsmp_err_unspec

    /* Convert peer public key X(32B LE), Y(32B LE) -> big-endian in [sp+16..79] */
    add     r0, sp, #16
    adds    r1, r6, #1
    movs    r2, #32
    bl      att_flip_copy
    add     r0, sp, #48
    adds    r1, r6, #33
    movs    r2, #32
    bl      att_flip_copy

    /* Generate fresh ephemeral P-256 keypair */
.Lsmp_gen_key:
    mov     r0, r4
    add     r1, r4, #BLE_OFF_SMP_PRIV
    movs    r2, #32
    bl      ble_prng_bytes
    /* Mask MSB to ensure scalar < N quickly */
    ldrb    r0, [r4, #BLE_OFF_SMP_PRIV]
    and     r0, r0, #0x7F
    strb    r0, [r4, #BLE_OFF_SMP_PRIV]
    add     r0, r4, #BLE_OFF_SMP_PRIV
    add     r1, r4, #BLE_OFF_SMP_PUB
    bl      mc_p256_pubkey
    cmp     r0, #0
    beq     .Lsmp_gen_key

    /* Compute ECDH DHKey (rejects off-curve, infinity, >=P, own pubkey, DEBUG_PUBLIC_KEY!) */
    add     r0, r4, #BLE_OFF_SMP_PRIV
    add     r1, sp, #16             /* peer_pub_be */
    add     r2, r4, #BLE_OFF_SMP_DHKEY
    bl      mc_p256_ecdh
    cmp     r0, #0
    beq     .Lsmp_fail_dhkey_counted

    /* Save peer_x (BE) */
    add     r0, r4, #BLE_OFF_SMP_PEER_X
    add     r1, sp, #16
    movs    r2, #32
    bl      att_memcpy

    /* Advance to Confirm(0) */
    movs    r0, #SMP_STAGE_CONFIRM
    strb    r0, [r4, #BLE_OFF_SMP_STAGE]
    movs    r0, #0
    strb    r0, [r4, #BLE_OFF_SMP_ROUND]

    /* Output [0x0C, flip(pub.X), flip(pub.Y)] (65 bytes) */
    cmp     r9, #65
    blo     .Lsmp_ret0
    movs    r0, #SMP_OP_PUBLIC_KEY
    strb    r0, [r8, #0]
    adds    r0, r8, #1
    add     r1, r4, #BLE_OFF_SMP_PUB
    movs    r2, #32
    bl      att_flip_copy
    adds    r0, r8, #33
    add     r1, r4, #(BLE_OFF_SMP_PUB + 32)
    movs    r2, #32
    bl      att_flip_copy
    movs    r0, #65
    b       .Lsmp_exit

/* --- 0x03 PAIRING_CONFIRM (round 0..19) --- */
.Lsmp_do_confirm:
    cmp     r0, #SMP_STAGE_CONFIRM
    bne     .Lsmp_err_unspec

    /* Store peer confirm (BE) */
    add     r0, r4, #BLE_OFF_SMP_CONFIRM
    adds    r1, r6, #1
    movs    r2, #16
    bl      att_flip_copy

    /* Generate our round nonce (16B) */
    mov     r0, r4
    add     r1, r4, #BLE_OFF_SMP_NONCE
    movs    r2, #16
    bl      ble_prng_bytes

    /* z = 0x80 | ((passkey >> round) & 1) */
    ldr     r3, [r4, #BLE_OFF_PASSKEY]
    ldrb    r1, [r4, #BLE_OFF_SMP_ROUND]
    lsr     r3, r3, r1
    and     r3, r3, #1
    orr     r3, r3, #0x80

    /* our_confirm = f4(our_pub_x, peer_x, our_nonce, z) -> [sp+80] */
    add     r0, sp, #80
    str     r0, [sp, #0]            /* 5th arg = out16 */
    add     r0, r4, #BLE_OFF_SMP_PUB
    add     r1, r4, #BLE_OFF_SMP_PEER_X
    add     r2, r4, #BLE_OFF_SMP_NONCE
    /* r3 = z */
    bl      mc_ble_f4

    movs    r0, #SMP_STAGE_RANDOM
    strb    r0, [r4, #BLE_OFF_SMP_STAGE]

    /* Output [0x03, flip(our_confirm)] (17 bytes) */
    cmp     r9, #17
    blo     .Lsmp_ret0
    movs    r0, #SMP_OP_PAIRING_CONFIRM
    strb    r0, [r8, #0]
    adds    r0, r8, #1
    add     r1, sp, #80
    movs    r2, #16
    bl      att_flip_copy
    movs    r0, #17
    b       .Lsmp_exit

/* --- 0x04 PAIRING_RANDOM (round 0..19) --- */
.Lsmp_do_random:
    cmp     r0, #SMP_STAGE_RANDOM
    bne     .Lsmp_err_unspec

    /* Store peer nonce (BE) */
    add     r0, r4, #BLE_OFF_SMP_PEER_NONCE
    adds    r1, r6, #1
    movs    r2, #16
    bl      att_flip_copy

    /* z = 0x80 | ((passkey >> round) & 1) */
    ldr     r3, [r4, #BLE_OFF_PASSKEY]
    ldrb    r1, [r4, #BLE_OFF_SMP_ROUND]
    lsr     r3, r3, r1
    and     r3, r3, #1
    orr     r3, r3, #0x80

    /* expected = f4(peer_x, our_pub_x, peer_nonce, z) -> [sp+80] */
    add     r0, sp, #80
    str     r0, [sp, #0]
    add     r0, r4, #BLE_OFF_SMP_PEER_X
    add     r1, r4, #BLE_OFF_SMP_PUB
    add     r2, r4, #BLE_OFF_SMP_PEER_NONCE
    bl      mc_ble_f4

    /* Constant-time verify expected == smp_confirm */
    add     r0, sp, #80
    add     r1, r4, #BLE_OFF_SMP_CONFIRM
    movs    r2, #16
    bl      att_ct_memeq
    cmp     r0, #0
    beq     .Lsmp_fail_confirm_counted

    /* Advance round: 0..19 -> if round+1 == 20 -> CHECK else CONFIRM(round+1) */
    ldrb    r0, [r4, #BLE_OFF_SMP_ROUND]
    adds    r0, r0, #1
    strb    r0, [r4, #BLE_OFF_SMP_ROUND]
    cmp     r0, #20
    ite     eq
    moveq   r1, #SMP_STAGE_CHECK
    movne   r1, #SMP_STAGE_CONFIRM
    strb    r1, [r4, #BLE_OFF_SMP_STAGE]

    /* Output [0x04, flip(our_nonce)] (17 bytes) */
    cmp     r9, #17
    blo     .Lsmp_ret0
    movs    r0, #SMP_OP_PAIRING_RANDOM
    strb    r0, [r8, #0]
    adds    r0, r8, #1
    add     r1, r4, #BLE_OFF_SMP_NONCE
    movs    r2, #16
    bl      att_flip_copy
    movs    r0, #17
    b       .Lsmp_exit

/* --- 0x0D PAIRING_DHKEY_CHECK --- */
.Lsmp_do_check:
    cmp     r0, #SMP_STAGE_CHECK
    bne     .Lsmp_err_unspec

    /* Build peer_a1[7] at [sp+112] = [peer_addr_type, flip(peer_addr)] */
    ldrb    r0, [r4, #BLE_OFF_PEER_ADDR_TYPE]
    strb    r0, [sp, #112]
    add     r0, sp, #113
    add     r1, r4, #BLE_OFF_PEER_ADDR
    movs    r2, #6
    bl      att_flip_copy

    /* Build local_a2[7] at [sp+120] = [local_addr_type, flip(local_addr)] */
    ldrb    r0, [r4, #BLE_OFF_LOCAL_ADDR_TYPE]
    strb    r0, [sp, #120]
    add     r0, sp, #121
    add     r1, r4, #BLE_OFF_LOCAL_ADDR
    movs    r2, #6
    bl      att_flip_copy

    /* f5(dhkey, peer_nonce, our_nonce, peer_a1, local_a2, mackey, ltk_be=[sp+80]) */
    add     r0, sp, #120            /* a2 */
    str     r0, [sp, #0]
    add     r0, r4, #BLE_OFF_SMP_MACKEY
    str     r0, [sp, #4]
    add     r0, sp, #80             /* ltk_be */
    str     r0, [sp, #8]
    add     r0, r4, #BLE_OFF_SMP_DHKEY
    add     r1, r4, #BLE_OFF_SMP_PEER_NONCE
    add     r2, r4, #BLE_OFF_SMP_NONCE
    add     r3, sp, #112            /* a1 */
    bl      mc_ble_f5

    /* Save LTK in on-air LE order: smp_ltk = flip(ltk_be) */
    add     r0, r4, #BLE_OFF_SMP_LTK
    add     r1, sp, #80
    movs    r2, #16
    bl      att_flip_copy

    /* Build r16 at [sp+80] = [0*12, passkey_be32] */
    movs    r0, #0
    str     r0, [sp, #80]
    str     r0, [sp, #84]
    str     r0, [sp, #88]
    ldr     r0, [r4, #BLE_OFF_PASSKEY]
    rev     r0, r0                  /* big-endian u32 */
    str     r0, [sp, #92]

    /* Build iocap_req at [sp+16..18] = [smp_req[2], smp_req[1], smp_req[0]] */
    add     r1, r4, #BLE_OFF_SMP_REQ
    ldrb    r0, [r1, #2]; strb r0, [sp, #16]
    ldrb    r0, [r1, #1]; strb r0, [sp, #17]
    ldrb    r0, [r1, #0]; strb r0, [sp, #18]

    /* expected_ea = f6(mackey, peer_nonce, our_nonce, r16, iocap_req, peer_a1, local_a2) -> [sp+96] */
    add     r0, sp, #16             /* iocap_req */
    str     r0, [sp, #0]
    add     r0, sp, #112            /* peer_a1 */
    str     r0, [sp, #4]
    add     r0, sp, #120            /* local_a2 */
    str     r0, [sp, #8]
    add     r0, sp, #96             /* out = expected_ea */
    str     r0, [sp, #12]
    add     r0, r4, #BLE_OFF_SMP_MACKEY
    add     r1, r4, #BLE_OFF_SMP_PEER_NONCE
    add     r2, r4, #BLE_OFF_SMP_NONCE
    add     r3, sp, #80             /* r16 */
    bl      mc_ble_f6

    /* Flip received Ea into [sp+32..47] and verify constant-time */
    add     r0, sp, #32
    adds    r1, r6, #1
    movs    r2, #16
    bl      att_flip_copy
    add     r0, sp, #32
    add     r1, sp, #96
    movs    r2, #16
    bl      att_ct_memeq
    cmp     r0, #0
    beq     .Lsmp_fail_dhkey_counted

    /* Build iocap_rsp at [sp+16..18] = [smp_rsp[2], smp_rsp[1], smp_rsp[0]] */
    add     r1, r4, #BLE_OFF_SMP_RSP
    ldrb    r0, [r1, #2]; strb r0, [sp, #16]
    ldrb    r0, [r1, #1]; strb r0, [sp, #17]
    ldrb    r0, [r1, #0]; strb r0, [sp, #18]

    /* eb = f6(mackey, our_nonce, peer_nonce, r16, iocap_rsp, local_a2, peer_a1) -> [sp+96] */
    add     r0, sp, #16             /* iocap_rsp */
    str     r0, [sp, #0]
    add     r0, sp, #120            /* local_a2 */
    str     r0, [sp, #4]
    add     r0, sp, #112            /* peer_a1 */
    str     r0, [sp, #8]
    add     r0, sp, #96             /* out = eb */
    str     r0, [sp, #12]
    add     r0, r4, #BLE_OFF_SMP_MACKEY
    add     r1, r4, #BLE_OFF_SMP_NONCE
    add     r2, r4, #BLE_OFF_SMP_PEER_NONCE
    add     r3, sp, #80             /* r16 */
    bl      mc_ble_f6

    /* Pairing succeeded! Mark authenticated, clear lockout backoff */
    movs    r0, #1
    strb    r0, [r4, #BLE_OFF_AUTHENTICATED]
    movs    r0, #0
    strb    r0, [r4, #BLE_OFF_KEYED]
    strb    r0, [r4, #BLE_OFF_SMP_FAIL_COUNT]
    str     r0, [r4, #BLE_OFF_LOCKOUT_UNTIL_MS]

    /* If initiator requested KEY_IDENTITY (smp_rsp[4] & 0x02), expect ID_INFO + ID_ADDR
     * before storing final bond; otherwise store bond now if bonding requested. */
    ldrb    r0, [r4, #(BLE_OFF_SMP_RSP + 4)]
    tst     r0, #0x02
    bne     .Lsmp_expect_id
    ldrb    r0, [r4, #BLE_OFF_SMP_BONDED_FLAG]
    cmp     r0, #0
    beq     .Lsmp_done_idle
    mov     r0, r4
    bl      ble_bond_store
.Lsmp_done_idle:
    movs    r1, #SMP_STAGE_IDLE
    strb    r1, [r4, #BLE_OFF_SMP_STAGE]
    b       .Lsmp_emit_eb

.Lsmp_expect_id:
    movs    r1, #SMP_STAGE_ID_INFO
    strb    r1, [r4, #BLE_OFF_SMP_STAGE]

.Lsmp_emit_eb:
    /* Output [0x0D, flip(eb)] (17 bytes) */
    cmp     r9, #17
    blo     .Lsmp_ret0
    movs    r0, #SMP_OP_DHKEY_CHECK
    strb    r0, [r8, #0]
    adds    r0, r8, #1
    add     r1, sp, #96
    movs    r2, #16
    bl      att_flip_copy
    movs    r0, #17
    b       .Lsmp_exit

/* --- 0x08 IDENTITY_INFORMATION: [0x08, irk16_air] --- */
.Lsmp_do_id_info:
    cmp     r0, #SMP_STAGE_ID_INFO
    bne     .Lsmp_err_unspec
    add     r0, r4, #BLE_OFF_SMP_PEER_IRK
    adds    r1, r6, #1
    movs    r2, #16
    bl      att_memcpy
    movs    r0, #SMP_STAGE_ID_ADDR
    strb    r0, [r4, #BLE_OFF_SMP_STAGE]
    b       .Lsmp_ret0

/* --- 0x09 IDENTITY_ADDRESS_INFORMATION: [0x09, addr_type, addr6_air] --- */
.Lsmp_do_id_addr:
    cmp     r0, #SMP_STAGE_ID_ADDR
    bne     .Lsmp_err_unspec
    ldrb    r0, [r6, #1]
    cmp     r0, #1
    bhi     .Lsmp_err_invparam
    strb    r0, [r4, #BLE_OFF_SMP_PEER_ID_KIND]
    add     r0, r4, #BLE_OFF_SMP_PEER_ID_ADDR
    adds    r1, r6, #2
    movs    r2, #6
    bl      att_memcpy
    ldrb    r0, [r4, #BLE_OFF_SMP_BONDED_FLAG]
    cmp     r0, #0
    beq     .Lsmp_id_done
    mov     r0, r4
    bl      ble_bond_store
.Lsmp_id_done:
    movs    r0, #SMP_STAGE_IDLE
    strb    r0, [r4, #BLE_OFF_SMP_STAGE]
    b       .Lsmp_ret0

/* --- SMP Error Handlers --- */
.Lsmp_err_oob:
    movs    r0, #SMP_ERR_OOB_NOT_AVAIL
    b       .Lsmp_fail_uncounted
.Lsmp_err_authreq:
    movs    r0, #SMP_ERR_AUTH_REQ
    b       .Lsmp_fail_uncounted
.Lsmp_err_keysize:
    movs    r0, #SMP_ERR_ENC_KEY_SIZE
    b       .Lsmp_fail_uncounted
.Lsmp_err_invparam:
    movs    r0, #SMP_ERR_INVALID_PARAMS
    b       .Lsmp_fail_uncounted
.Lsmp_err_unspec:
    movs    r0, #SMP_ERR_UNSPECIFIED
    b       .Lsmp_fail_uncounted

.Lsmp_fail_confirm_counted:
    movs    r10, #SMP_ERR_CONFIRM_FAILED
    b       .Lsmp_fail_counted

.Lsmp_fail_dhkey_counted:
    movs    r10, #SMP_ERR_DHKEY_CHECK_FAIL

.Lsmp_fail_counted:
    mov     r0, r4
    mov     r1, r5
    bl      ble_smp_record_fail
    mov     r0, r10

.Lsmp_fail_uncounted:
    /* Reset stage to IDLE and emit [SMP_OP_PAIRING_FAILED, reason] */
    movs    r1, #SMP_STAGE_IDLE
    strb    r1, [r4, #BLE_OFF_SMP_STAGE]
    cmp     r9, #2
    blo     .Lsmp_ret0
    movs    r1, #SMP_OP_PAIRING_FAILED
    strb    r1, [r8, #0]
    strb    r0, [r8, #1]
    movs    r0, #2
    b       .Lsmp_exit

.Lsmp_ret0:
    movs    r0, #0

.Lsmp_exit:
    add     sp, sp, #128
    pop     {r4-r10, pc}
    .size mc_ble_handle_smp, .-mc_ble_handle_smp
