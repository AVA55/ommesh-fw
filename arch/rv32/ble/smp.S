/* ============================================================================
 * MeshCore-RS Phase 2 — RISC-V RV32IMAC BLE LESC SMP & Bonding
 * Split from arch/rv32/ble/att_smp.S for modular navigation.
 * ============================================================================ */

    .include "meshcore_consts.inc"

/* --- BleHost Struct Offsets (720 bytes, 16-byte aligned) --- */
#include "ble_consts.inc"
.equ BLE_OFF_NAME,              24    /* u8[24] GAP device name */
.equ BLE_OFF_NAME_LEN,          48    /* u8     length of dev_name */
.equ BLE_OFF_SMP_STAGE,         49    /* u8     0=IDLE..7=ID_ADDR */
.equ BLE_OFF_SMP_ROUND,         50    /* u8     0..19 */
.equ BLE_OFF_SMP_FLAGS,         51    /* u8     bit0=bond, bit1=init_id, bit2=resp_id */
.equ BLE_OFF_FAIL_COUNT,        52    /* u32    consecutive pairing failures */
.equ BLE_OFF_LOCKOUT_UNTIL,     56    /* u32    lockout expiry (ms) */
.equ BLE_OFF_RNG_LO,            60    /* u32    xorshift64* state lo */
.equ BLE_OFF_RNG_HI,            64    /* u32    xorshift64* state hi */
.equ BLE_OFF_REQ_FEAT,          68    /* u8[6]  peer PAIRING_REQ features */
.equ BLE_OFF_RSP_FEAT,          74    /* u8[6]  local PAIRING_RSP features */
.equ BLE_OFF_PRIV_KEY,          80    /* u8[32] ephemeral P-256 priv (BE) */
.equ BLE_OFF_PUB_KEY,           112   /* u8[64] ephemeral P-256 pub X||Y (BE) */
.equ BLE_OFF_PEER_PUB_X,        176   /* u8[32] peer P-256 pub X (BE) */
.equ BLE_OFF_DH_KEY,            208   /* u8[32] P-256 shared secret (BE) */
.equ BLE_OFF_PEER_CONFIRM,      240   /* u8[16] spec MSB-first */
.equ BLE_OFF_PEER_NONCE,        256   /* u8[16] spec MSB-first */
.equ BLE_OFF_LOCAL_NONCE,       272   /* u8[16] spec MSB-first */
.equ BLE_OFF_SESSION_LTK,       288   /* u8[16] derived LTK (air LE) */
.equ BLE_OFF_SESSION_MACKEY,    304   /* u8[16] derived MacKey (spec BE) */
.equ BLE_OFF_PENDING_IRK,       320   /* u8[16] received peer IRK (air LE) */
.equ BLE_OFF_RX_LEN,            336   /* u32    length of last NUS RX frame */
.equ BLE_OFF_RX_BUF,            340   /* u8[180] last NUS RX frame (max 176B) */
.equ BLE_OFF_BOND_COUNT,        520   /* u32    0..4 */
.equ BLE_OFF_BONDS,             524   /* BondSlot[4] x 44B = 176B */
.equ BLE_OFF_LOCAL_IRK,         700   /* u8[16] local IRK (air LE) */
.equ BLE_HOST_SIZE,             720

/* --- BondSlot Layout (44 bytes) --- */

/* --- ATT Constants --- */
.equ ATT_OP_FIND_BY_TV_REQ,     0x06
.equ ATT_OP_FIND_BY_TV_RSP,     0x07
.equ ATT_LAST_HANDLE,           12

/* --- SMP Constants --- */
.equ SMP_STAGE_DHKEY_CHECK,     4
.equ SMP_STAGE_ID_INFO,         6
.equ SMP_STAGE_ID_ADDR,         7
.equ SMP_ERR_KEY_SIZE,          0x06
.equ SMP_ERR_DHKEY_FAILED,      0x0B
.equ SMP_FREE_PAIRINGS,         3
.equ SMP_PASSKEY_ROUNDS,        20

    .section .text.mc_ble_add_bond, "ax", @progbits
    .globl mc_ble_add_bond
    .balign 4
    .type mc_ble_add_bond, @function
mc_ble_add_bond:
    addi sp, sp, -48
    sw   ra, 44(sp)
    sw   s0, 40(sp)
    sw   s1, 36(sp)
    sw   s2, 32(sp)
    sw   s3, 28(sp)
    sw   s4, 24(sp)
    sw   s5, 20(sp)
    sw   s6, 16(sp)
    sw   s7, 12(sp)

    mv   s0, a0                 /* h */
    mv   s1, a1                 /* addr_type */
    mv   s2, a2                 /* addr6_air */
    mv   s3, a3                 /* ltk16 */
    mv   s4, a4                 /* irk16 */

    /* Check if irk16 is non-zero -> s7 */
    li   s7, 0
    beqz s4, .Lab_irk_done
    li   t0, 0
    li   t1, 16
.Lab_irk_nz:
    add  t2, s4, t0
    lbu  t2, 0(t2)
    or   s7, s7, t2
    addi t0, t0, 1
    bltu t0, t1, .Lab_irk_nz
.Lab_irk_done:

    /* Search existing bonds for same peer; remove if found */
    lw   s5, BLE_OFF_BOND_COUNT(s0)
    li   s6, 0                  /* i = 0 */
.Lab_find:
    bgeu s6, s5, .Lab_insert
    li   t0, BOND_SLOT_STRIDE
    mul  t0, s6, t0
    addi t0, t0, BLE_OFF_BONDS
    add  t0, s0, t0             /* slot ptr */
    lbu  t1, BOND_OFF_VALID(t0)
    beqz t1, .Lab_next

    /* Check addr_type && addr6 */
    lbu  t1, BOND_OFF_ADDR_TYPE(t0)
    bne  t1, s1, .Lab_chk_irk
    addi a0, t0, BOND_OFF_ADDR
    mv   a1, s2
    li   a2, 6
    call ble_ct_eq
    bnez a0, .Lab_remove

.Lab_chk_irk:
    beqz s7, .Lab_next
    li   t0, BOND_SLOT_STRIDE
    mul  t0, s6, t0
    addi t0, t0, BLE_OFF_BONDS
    add  t0, s0, t0
    addi a0, t0, BOND_OFF_IRK
    mv   a1, s4
    li   a2, 16
    call ble_ct_eq
    bnez a0, .Lab_remove

.Lab_next:
    addi s6, s6, 1
    j    .Lab_find

.Lab_remove:
    /* Shift slots [s6+1 .. s5-1] down by 1 */
    addi t0, s6, 1
.Lab_shift:
    bgeu t0, s5, .Lab_shift_done
    li   t1, BOND_SLOT_STRIDE
    mul  t2, t0, t1
    addi t2, t2, BLE_OFF_BONDS
    add  a1, s0, t2             /* src = slot[t0] */
    sub  a0, a1, t1             /* dst = slot[t0-1] */
    mv   a2, t1
    mv   s7, t0
    call ble_copy
    addi t0, s7, 1
    j    .Lab_shift
.Lab_shift_done:
    addi s5, s5, -1
    sw   s5, BLE_OFF_BOND_COUNT(s0)

.Lab_insert:
    /* If bond_count == BLE_MAX_BONDS (4), evict slot 0 (shift 1..3 -> 0..2) */
    li   t0, BLE_MAX_BONDS
    bltu s5, t0, .Lab_write
    addi a0, s0, BLE_OFF_BONDS
    addi a1, a0, BOND_SLOT_STRIDE
    li   a2, (BLE_MAX_BONDS - 1) * BOND_SLOT_STRIDE
    call ble_copy
    li   s5, BLE_MAX_BONDS - 1

.Lab_write:
    /* Write new bond at slot s5 */
    li   t0, BOND_SLOT_STRIDE
    mul  t0, s5, t0
    addi t0, t0, BLE_OFF_BONDS
    add  s6, s0, t0             /* dst slot */

    li   t1, 1
    sb   t1, BOND_OFF_VALID(s6)
    sb   s1, BOND_OFF_ADDR_TYPE(s6)
    sb   t1, BOND_OFF_AUTH(s6)
    sb   t1, BOND_OFF_BONDED(s6)

    addi a0, s6, BOND_OFF_ADDR
    mv   a1, s2
    li   a2, 6
    call ble_copy

    addi a0, s6, BOND_OFF_LTK
    mv   a1, s3
    li   a2, 16
    call ble_copy

    /* Copy IRK or zero if s4 == NULL */
    addi a0, s6, BOND_OFF_IRK
    beqz s4, .Lab_zero_irk
    mv   a1, s4
    li   a2, 16
    call ble_copy
    j    .Lab_finish
.Lab_zero_irk:
    sw   zero,  0(a0)
    sw   zero,  4(a0)
    sw   zero,  8(a0)
    sw   zero, 12(a0)

.Lab_finish:
    addi t0, s5, 1
    sw   t0, BLE_OFF_BOND_COUNT(s0)
    mv   a0, s5                 /* return slot index */

    lw   s7, 12(sp)
    lw   s6, 16(sp)
    lw   s5, 20(sp)
    lw   s4, 24(sp)
    lw   s3, 28(sp)
    lw   s2, 32(sp)
    lw   s1, 36(sp)
    lw   s0, 40(sp)
    lw   ra, 44(sp)
    addi sp, sp, 48
    ret
    .size mc_ble_add_bond, .-mc_ble_add_bond

/* ============================================================================
 * Public API:
 *   i32 mc_ble_match_rpa(const BleHost *h, u8 addr_type, const u8 *addr6_air)
 * Matches peer address against 4-slot bond table (identity match OR IRK RPA).
 * Returns bond slot index (0..3) or -1 if no bond matches.
 * ============================================================================ */
    .section .text.mc_ble_match_rpa, "ax", @progbits
    .globl mc_ble_match_rpa
    .balign 4
    .type mc_ble_match_rpa, @function
mc_ble_match_rpa:
    addi sp, sp, -32
    sw   ra, 28(sp)
    sw   s0, 24(sp)
    sw   s1, 20(sp)
    sw   s2, 16(sp)
    sw   s3, 12(sp)
    sw   s4,  8(sp)
    sw   s5,  4(sp)

    mv   s0, a0                 /* h */
    mv   s1, a1                 /* addr_type */
    mv   s2, a2                 /* addr6_air */
    lw   s3, BLE_OFF_BOND_COUNT(s0)
    li   s4, 0                  /* i = 0 */

.Lmr_loop:
    bgeu s4, s3, .Lmr_none
    li   t0, BOND_SLOT_STRIDE
    mul  t0, s4, t0
    addi t0, t0, BLE_OFF_BONDS
    add  s5, s0, t0             /* slot ptr */

    lbu  t0, BOND_OFF_VALID(s5)
    beqz t0, .Lmr_next

    /* 1. Direct identity address match */
    lbu  t0, BOND_OFF_ADDR_TYPE(s5)
    bne  t0, s1, .Lmr_try_rpa
    addi a0, s5, BOND_OFF_ADDR
    mv   a1, s2
    li   a2, 6
    call ble_ct_eq
    bnez a0, .Lmr_found

.Lmr_try_rpa:
    /* 2. If random address (addr_type == 1) and slot has non-zero IRK -> RPA check */
    li   t0, 1
    bne  s1, t0, .Lmr_next
    addi t1, s5, BOND_OFF_IRK
    li   t2, 0
    li   t3, 16
.Lmr_irk_nz:
    lbu  t4, 0(t1)
    or   t2, t2, t4
    addi t1, t1, 1
    addi t3, t3, -1
    bnez t3, .Lmr_irk_nz
    beqz t2, .Lmr_next

    addi a0, s5, BOND_OFF_IRK
    mv   a1, s2
    call mc_ble_rpa_resolves
    bnez a0, .Lmr_found

.Lmr_next:
    addi s4, s4, 1
    j    .Lmr_loop

.Lmr_found:
    mv   a0, s4
    j    .Lmr_ret
.Lmr_none:
    li   a0, -1
.Lmr_ret:
    lw   s5,  4(sp)
    lw   s4,  8(sp)
    lw   s3, 12(sp)
    lw   s2, 16(sp)
    lw   s1, 20(sp)
    lw   s0, 24(sp)
    lw   ra, 28(sp)
    addi sp, sp, 32
    ret
    .size mc_ble_match_rpa, .-mc_ble_match_rpa

/* ============================================================================
 * Internal SMP Lockout & Failure Helpers
 * ============================================================================ */
    .section .text.ble_smp_internal, "ax", @progbits

/* smp_record_failure(BleHost *h, u32 now_ms)
 * Increments fail_count; if >= 3 sets exponential lockout 60s..3600s.
 */
    .balign 4
    .type smp_record_failure, @function
smp_record_failure:
    lw   t0, BLE_OFF_FAIL_COUNT(a0)
    addi t0, t0, 1
    sw   t0, BLE_OFF_FAIL_COUNT(a0)
    li   t1, SMP_FREE_PAIRINGS
    bltu t0, t1, .Lsrf_done

    sub  t2, t0, t1             /* shift = n - 3 */
    li   t3, 6
    bleu t2, t3, .Lsrf_sh_ok
    mv   t2, t3
.Lsrf_sh_ok:
    li   t3, BLE_LOCKOUT_BASE_MS
    sll  t3, t3, t2             /* 60000 << min(n-3, 6) */
    li   t4, BLE_LOCKOUT_MAX_MS
    bleu t3, t4, .Lsrf_cap_ok
    mv   t3, t4
.Lsrf_cap_ok:
    add  t3, a1, t3             /* now_ms + wait_ms */
    sw   t3, BLE_OFF_LOCKOUT_UNTIL(a0)
.Lsrf_done:
    ret
    .size smp_record_failure, .-smp_record_failure

/* smp_is_locked_out(const BleHost *h, u32 now_ms) -> u32 (1=locked, 0=allowed) */
    .balign 4
    .type smp_is_locked_out, @function
smp_is_locked_out:
    lw   t0, BLE_OFF_FAIL_COUNT(a0)
    li   t1, SMP_FREE_PAIRINGS
    bltu t0, t1, .Lsilo_no
    lw   t2, BLE_OFF_LOCKOUT_UNTIL(a0)
    sub  t3, t2, a1             /* lockout_until - now_ms (signed wrap-safe) */
    bgtz t3, .Lsilo_yes
.Lsilo_no:
    li   a0, 0
    ret
.Lsilo_yes:
    li   a0, 1
    ret
    .size smp_is_locked_out, .-smp_is_locked_out

/* ============================================================================
 * Public API:
 *   u32 mc_ble_handle_smp(BleHost *h, u32 now_ms, const u8 *req, u32 req_len,
 *                         u8 *rsp, u32 rsp_cap) -> u32 rsp_len
 * ============================================================================ */
    .section .text.mc_ble_handle_smp, "ax", @progbits
    .globl mc_ble_handle_smp
    .balign 4
    .type mc_ble_handle_smp, @function
mc_ble_handle_smp:
    beqz a3, .Lsmp_ret0
    /* Stack layout (192 bytes):
     *   0..63    : peer_pub_be[64] / tmp64
     *   64..79   : tmp16_a[16] (confirm / mackey / r)
     *   80..95   : tmp16_b[16] (ltk / given / ours)
     *   96..111  : tmp16_c[16] (theirs / mackey)
     *   112..118 : a_peer[7]
     *   120..126 : a_local[7]
     *   128..131 : io_cap[3]
     *   144..191 : saved ra, s0..s7
     */
    addi sp, sp, -192
    sw   ra, 188(sp)
    sw   s0, 184(sp)
    sw   s1, 180(sp)
    sw   s2, 176(sp)
    sw   s3, 172(sp)
    sw   s4, 168(sp)
    sw   s5, 164(sp)
    sw   s6, 160(sp)
    sw   s7, 156(sp)

    mv   s0, a0                 /* h */
    mv   s1, a1                 /* now_ms */
    mv   s2, a2                 /* req */
    mv   s3, a3                 /* req_len */
    mv   s4, a4                 /* rsp */
    mv   s5, a5                 /* rsp_cap */

    lbu  s6, 0(s2)              /* code */
    addi s7, s3, -1             /* payload_len */

    /* Validate expected payload length per SMP opcode */
    li   t0, SMP_OP_PAIRING_REQ
    beq  s6, t0, .Lsmp_len6
    li   t0, SMP_OP_PAIRING_RSP
    beq  s6, t0, .Lsmp_len6
    li   t0, SMP_OP_PAIRING_CONFIRM
    beq  s6, t0, .Lsmp_len16
    li   t0, SMP_OP_PAIRING_RANDOM
    beq  s6, t0, .Lsmp_len16
    li   t0, SMP_OP_DHKEY_CHECK
    beq  s6, t0, .Lsmp_len16
    li   t0, SMP_OP_ID_INFO
    beq  s6, t0, .Lsmp_len16
    li   t0, 0x06
    beq  s6, t0, .Lsmp_len16
    li   t0, 0x0A
    beq  s6, t0, .Lsmp_len16
    li   t0, SMP_OP_PAIRING_FAILED
    beq  s6, t0, .Lsmp_len1
    li   t0, SMP_OP_KEYPRESS
    beq  s6, t0, .Lsmp_len1
    li   t0, 0x0B
    beq  s6, t0, .Lsmp_len1
    li   t0, 0x07
    beq  s6, t0, .Lsmp_len10
    li   t0, SMP_OP_ID_ADDR
    beq  s6, t0, .Lsmp_len7
    li   t0, SMP_OP_PUBLIC_KEY
    beq  s6, t0, .Lsmp_len64
    /* Unknown command */
    li   a0, SMP_ERR_CMD_NOT_SUPP
    j    .Lsmp_fail_nocount

.Lsmp_len1:
    li   t0, 1
    j    .Lsmp_chk_len
.Lsmp_len6:
    li   t0, 6
    j    .Lsmp_chk_len
.Lsmp_len7:
    li   t0, 7
    j    .Lsmp_chk_len
.Lsmp_len10:
    li   t0, 10
    j    .Lsmp_chk_len
.Lsmp_len16:
    li   t0, 16
    j    .Lsmp_chk_len
.Lsmp_len64:
    li   t0, 64
.Lsmp_chk_len:
    beq  s7, t0, .Lsmp_dispatch
    li   a0, SMP_ERR_INVALID_PARAMS
    j    .Lsmp_fail_nocount

.Lsmp_dispatch:
    /* PAIRING_FAILED from peer: never reply; count failure if passkey entered */
    li   t0, SMP_OP_PAIRING_FAILED
    beq  s6, t0, .Lsmp_peer_failed
    /* KEYPRESS_NOTIFICATION: ignore */
    li   t0, SMP_OP_KEYPRESS
    beq  s6, t0, .Lsmp_none

    lbu  t0, BLE_OFF_SMP_STAGE(s0)
    li   t1, SMP_STAGE_IDLE
    beq  t0, t1, .Lsmp_st_idle
    li   t1, SMP_STAGE_PUBLIC_KEY
    beq  t0, t1, .Lsmp_st_pk
    li   t1, SMP_STAGE_CONFIRM
    beq  t0, t1, .Lsmp_st_confirm
    li   t1, SMP_STAGE_RANDOM
    beq  t0, t1, .Lsmp_st_random
    li   t1, SMP_STAGE_DHKEY_CHECK
    beq  t0, t1, .Lsmp_st_dhcheck
    li   t1, SMP_STAGE_ID_INFO
    beq  t0, t1, .Lsmp_st_idinfo
    li   t1, SMP_STAGE_ID_ADDR
    beq  t0, t1, .Lsmp_st_idaddr
    li   a0, SMP_ERR_UNSPECIFIED
    j    .Lsmp_fail_nocount

.Lsmp_peer_failed:
    lbu  t0, BLE_OFF_SMP_STAGE(s0)
    lbu  t1, BLE_OFF_SMP_ROUND(s0)
    sb   zero, BLE_OFF_SMP_STAGE(s0)
    /* Count failure if past Confirm(0) (passkey was entered) */
    li   t2, SMP_STAGE_CONFIRM
    bltu t0, t2, .Lsmp_none
    bne  t0, t2, .Lsmp_pf_cnt
    beqz t1, .Lsmp_none
.Lsmp_pf_cnt:
    mv   a0, s0
    mv   a1, s1
    call smp_record_failure
    j    .Lsmp_none

/* --- Stage IDLE: expect PAIRING_REQ (0x01) --- */
.Lsmp_st_idle:
    li   t0, SMP_OP_PAIRING_REQ
    bne  s6, t0, .Lsmp_unspec

    /* Lockout check (does NOT extend lockout if already locked) */
    mv   a0, s0
    mv   a1, s1
    call smp_is_locked_out
    beqz a0, .Lsmp_req_allowed
    li   a0, SMP_ERR_REPEATED_ATTEMPTS
    j    .Lsmp_fail_nocount

.Lsmp_req_allowed:
    lbu  t0, 1(s2)              /* io */
    lbu  t1, 2(s2)              /* oob */
    lbu  t2, 3(s2)              /* auth */
    lbu  t3, 4(s2)              /* key_size */
    lbu  t4, 5(s2)              /* init_keys */
    lbu  t5, 6(s2)              /* resp_keys */

    /* Validate key_size in 7..16 */
    li   t6, 7
    bltu t3, t6, .Lsmp_err_inv
    li   t6, 16
    bgtu t3, t6, .Lsmp_err_inv
    /* Require Secure Connections (bit 3) */
    andi t6, t2, 0x08
    beqz t6, .Lsmp_err_auth
    /* Require 16-byte encryption key */
    li   t6, 16
    bltu t3, t6, .Lsmp_err_ksz
    /* OOB not available */
    bnez t1, .Lsmp_err_oob
    /* Peer must have keyboard (0x02 or 0x04) for Passkey Entry */
    li   t6, 0x02
    beq  t0, t6, .Lsmp_io_ok
    li   t6, 0x04
    bne  t0, t6, .Lsmp_err_auth
.Lsmp_io_ok:
    /* Save smp_req_feat[6] */
    addi a0, s0, BLE_OFF_REQ_FEAT
    addi a1, s2, 1
    li   a2, 6
    call ble_copy

    /* Build smp_rsp_feat[6]: [0x00 (DisplayOnly), 0x00, 0x0D (Bond|MITM|SC), 16, init&2, resp&2] */
    lbu  t4, 5(s2)
    lbu  t5, 6(s2)
    andi t4, t4, 0x02
    andi t5, t5, 0x02
    sb   zero, BLE_OFF_RSP_FEAT+0(s0)
    sb   zero, BLE_OFF_RSP_FEAT+1(s0)
    li   t0, 0x0D
    sb   t0,   BLE_OFF_RSP_FEAT+2(s0)
    li   t0, 16
    sb   t0,   BLE_OFF_RSP_FEAT+3(s0)
    sb   t4,   BLE_OFF_RSP_FEAT+4(s0)
    sb   t5,   BLE_OFF_RSP_FEAT+5(s0)

    li   t0, SMP_STAGE_PUBLIC_KEY
    sb   t0, BLE_OFF_SMP_STAGE(s0)
    sb   zero, BLE_OFF_SMP_ROUND(s0)

    /* Reply [0x02, rsp_feat[0..5]] (7 bytes) */
    li   t0, 7
    bltu s5, t0, .Lsmp_none
    li   t0, SMP_OP_PAIRING_RSP
    sb   t0, 0(s4)
    addi a0, s4, 1
    addi a1, s0, BLE_OFF_RSP_FEAT
    li   a2, 6
    call ble_copy
    li   a0, 7
    j    .Lsmp_done

/* --- Stage PUBLIC_KEY: expect PUBLIC_KEY (0x0C) --- */
.Lsmp_st_pk:
    li   t0, SMP_OP_PUBLIC_KEY
    bne  s6, t0, .Lsmp_unspec

    /* Reverse peer X (payload 0..31) and Y (payload 32..63) to BE at sp+0..63 */
    mv   a0, sp
    addi a1, s2, 1
    li   a2, 32
    call ble_rev_copy
    addi a0, sp, 32
    addi a1, s2, 33
    li   a2, 32
    call ble_rev_copy

    /* Generate valid ephemeral P-256 key pair */
.Lsmp_gen_kp:
    mv   a0, s0
    addi a1, s0, BLE_OFF_PRIV_KEY
    li   a2, 32
    call ble_prng_bytes
    addi a0, s0, BLE_OFF_PRIV_KEY
    addi a1, s0, BLE_OFF_PUB_KEY
    call mc_p256_pubkey
    beqz a0, .Lsmp_gen_kp

    /* Compute ECDH (rejects off-curve, >=P, inf, own pubkey, DEBUG_PUBLIC_KEY) */
    addi a0, s0, BLE_OFF_PRIV_KEY
    mv   a1, sp
    addi a2, s0, BLE_OFF_DH_KEY
    call mc_p256_ecdh
    beqz a0, .Lsmp_fail_dhkey

    /* Save peer_pub_x (BE) */
    addi a0, s0, BLE_OFF_PEER_PUB_X
    mv   a1, sp
    li   a2, 32
    call ble_copy

    li   t0, SMP_STAGE_CONFIRM
    sb   t0, BLE_OFF_SMP_STAGE(s0)
    sb   zero, BLE_OFF_SMP_ROUND(s0)

    /* Reply [0x0C, rev(pub_x), rev(pub_y)] (65 bytes) */
    li   t0, 65
    bltu s5, t0, .Lsmp_none
    li   t0, SMP_OP_PUBLIC_KEY
    sb   t0, 0(s4)
    addi a0, s4, 1
    addi a1, s0, BLE_OFF_PUB_KEY
    li   a2, 32
    call ble_rev_copy
    addi a0, s4, 33
    addi a1, s0, BLE_OFF_PUB_KEY + 32
    li   a2, 32
    call ble_rev_copy
    li   a0, 65
    j    .Lsmp_done

/* --- Stage CONFIRM: expect PAIRING_CONFIRM (0x03) --- */
.Lsmp_st_confirm:
    li   t0, SMP_OP_PAIRING_CONFIRM
    bne  s6, t0, .Lsmp_unspec

    /* peer_confirm = rev(payload[0..15]) */
    addi a0, s0, BLE_OFF_PEER_CONFIRM
    addi a1, s2, 1
    li   a2, 16
    call ble_rev_copy

    /* local_nonce = random(16) */
    mv   a0, s0
    addi a1, s0, BLE_OFF_LOCAL_NONCE
    li   a2, 16
    call ble_prng_bytes

    /* z = 0x80 | ((passkey >> round) & 1) */
    lw   t0, BLE_OFF_PASSKEY(s0)
    lbu  t1, BLE_OFF_SMP_ROUND(s0)
    srl  t0, t0, t1
    andi t0, t0, 1
    ori  a3, t0, 0x80

    /* confirm = f4(pub_key_x, peer_pub_x, local_nonce, z) -> sp+64 */
    addi a0, s0, BLE_OFF_PUB_KEY
    addi a1, s0, BLE_OFF_PEER_PUB_X
    addi a2, s0, BLE_OFF_LOCAL_NONCE
    addi a4, sp, 64
    call mc_ble_f4

    li   t0, SMP_STAGE_RANDOM
    sb   t0, BLE_OFF_SMP_STAGE(s0)

    /* Reply [0x03, rev(confirm)] (17 bytes) */
    li   t0, 17
    bltu s5, t0, .Lsmp_none
    li   t0, SMP_OP_PAIRING_CONFIRM
    sb   t0, 0(s4)
    addi a0, s4, 1
    addi a1, sp, 64
    li   a2, 16
    call ble_rev_copy
    li   a0, 17
    j    .Lsmp_done

/* --- Stage RANDOM: expect PAIRING_RANDOM (0x04) --- */
.Lsmp_st_random:
    li   t0, SMP_OP_PAIRING_RANDOM
    bne  s6, t0, .Lsmp_unspec

    /* peer_nonce = rev(payload[0..15]) */
    addi a0, s0, BLE_OFF_PEER_NONCE
    addi a1, s2, 1
    li   a2, 16
    call ble_rev_copy

    /* z = 0x80 | ((passkey >> round) & 1) */
    lw   t0, BLE_OFF_PASSKEY(s0)
    lbu  t1, BLE_OFF_SMP_ROUND(s0)
    srl  t0, t0, t1
    andi t0, t0, 1
    ori  a3, t0, 0x80

    /* exp = f4(peer_pub_x, pub_key_x, peer_nonce, z) -> sp+64 */
    addi a0, s0, BLE_OFF_PEER_PUB_X
    addi a1, s0, BLE_OFF_PUB_KEY
    addi a2, s0, BLE_OFF_PEER_NONCE
    addi a4, sp, 64
    call mc_ble_f4

    /* Constant-time compare exp == peer_confirm */
    addi a0, sp, 64
    addi a1, s0, BLE_OFF_PEER_CONFIRM
    li   a2, 16
    call ble_ct_eq
    beqz a0, .Lsmp_fail_confirm

    /* Advance round: 0..19 -> if 20 go to DHKEY_CHECK else CONFIRM */
    lbu  t0, BLE_OFF_SMP_ROUND(s0)
    addi t0, t0, 1
    sb   t0, BLE_OFF_SMP_ROUND(s0)
    li   t1, SMP_PASSKEY_ROUNDS
    li   t2, SMP_STAGE_CONFIRM
    bltu t0, t1, .Lsmp_rnd_next
    li   t2, SMP_STAGE_DHKEY_CHECK
.Lsmp_rnd_next:
    sb   t2, BLE_OFF_SMP_STAGE(s0)

    /* Reply [0x04, rev(local_nonce)] (17 bytes) */
    li   t0, 17
    bltu s5, t0, .Lsmp_none
    li   t0, SMP_OP_PAIRING_RANDOM
    sb   t0, 0(s4)
    addi a0, s4, 1
    addi a1, s0, BLE_OFF_LOCAL_NONCE
    li   a2, 16
    call ble_rev_copy
    li   a0, 17
    j    .Lsmp_done

/* --- Stage DHKEY_CHECK: expect PAIRING_DHKEY_CHECK (0x0D) --- */
.Lsmp_st_dhcheck:
    li   t0, SMP_OP_DHKEY_CHECK
    bne  s6, t0, .Lsmp_unspec

    /* Build a_peer[7] at sp+112 = [peer_type, rev(peer_addr)] */
    lbu  t0, BLE_OFF_PEER_TYPE(s0)
    sb   t0, 112(sp)
    addi a0, sp, 113
    addi a1, s0, BLE_OFF_PEER_ADDR
    li   a2, 6
    call ble_rev_copy

    /* Build a_local[7] at sp+120 = [local_type, rev(local_addr)] */
    lbu  t0, BLE_OFF_LOCAL_TYPE(s0)
    sb   t0, 120(sp)
    addi a0, sp, 121
    addi a1, s0, BLE_OFF_LOCAL_ADDR
    li   a2, 6
    call ble_rev_copy

    /* (mackey -> sp+96, ltk -> sp+80) = f5(dh_key, peer_nonce, local_nonce, a_peer, a_local) */
    addi a0, s0, BLE_OFF_DH_KEY
    addi a1, s0, BLE_OFF_PEER_NONCE
    addi a2, s0, BLE_OFF_LOCAL_NONCE
    addi a3, sp, 112
    addi a4, sp, 120
    addi a5, sp, 96
    addi a6, sp, 80
    call mc_ble_f5

    /* Build r[16] at sp+64 = 0^12 || passkey_be[4] */
    sw   zero, 64(sp)
    sw   zero, 68(sp)
    sw   zero, 72(sp)
    lw   t0, BLE_OFF_PASSKEY(s0)
    srli t1, t0, 24
    sb   t1, 76(sp)
    srli t1, t0, 16
    sb   t1, 77(sp)
    srli t1, t0, 8
    sb   t1, 78(sp)
    sb   t0, 79(sp)

    /* io_req[3] at sp+128 = [req[2] (auth), req[1] (oob), req[0] (io)] */
    lbu  t0, BLE_OFF_REQ_FEAT+2(s0)
    sb   t0, 128(sp)
    lbu  t0, BLE_OFF_REQ_FEAT+1(s0)
    sb   t0, 129(sp)
    lbu  t0, BLE_OFF_REQ_FEAT+0(s0)
    sb   t0, 130(sp)

    /* theirs -> sp+0 = f6(mackey, peer_nonce, local_nonce, r, io_req, a_peer, a_local) */
    addi a0, sp, 96
    addi a1, s0, BLE_OFF_PEER_NONCE
    addi a2, s0, BLE_OFF_LOCAL_NONCE
    addi a3, sp, 64
    addi a4, sp, 128
    addi a5, sp, 112
    addi a6, sp, 120
    mv   a7, sp
    call mc_ble_f6

    /* Reverse peer DHKey check -> sp+16 and constant-time compare */
    addi a0, sp, 16
    addi a1, s2, 1
    li   a2, 16
    call ble_rev_copy

    mv   a0, sp
    addi a1, sp, 16
    li   a2, 16
    call ble_ct_eq
    beqz a0, .Lsmp_fail_dhkey

    /* Build io_rsp[3] at sp+128 = [rsp[2], rsp[1], rsp[0]] */
    lbu  t0, BLE_OFF_RSP_FEAT+2(s0)
    sb   t0, 128(sp)
    lbu  t0, BLE_OFF_RSP_FEAT+1(s0)
    sb   t0, 129(sp)
    lbu  t0, BLE_OFF_RSP_FEAT+0(s0)
    sb   t0, 130(sp)

    /* ours -> sp+32 = f6(mackey, local_nonce, peer_nonce, r, io_rsp, a_local, a_peer) */
    addi a0, sp, 96
    addi a1, s0, BLE_OFF_LOCAL_NONCE
    addi a2, s0, BLE_OFF_PEER_NONCE
    addi a3, sp, 64
    addi a4, sp, 128
    addi a5, sp, 120
    addi a6, sp, 112
    addi a7, sp, 32
    call mc_ble_f6

    /* Pairing succeeded! Save LTK (air LE) and MacKey, clear lockout, mark authenticated */
    addi a0, s0, BLE_OFF_SESSION_LTK
    addi a1, sp, 80
    li   a2, 16
    call ble_rev_copy

    addi a0, s0, BLE_OFF_SESSION_MACKEY
    addi a1, sp, 96
    li   a2, 16
    call ble_copy

    sw   zero, BLE_OFF_FAIL_COUNT(s0)
    sw   zero, BLE_OFF_LOCKOUT_UNTIL(s0)
    li   t0, 1
    sb   t0, BLE_OFF_AUTH(s0)
    sb   zero, BLE_OFF_KEYED(s0)

    /* If initiator distributes identity key (rsp_feat[4] & 2), wait for ID_INFO;
     * otherwise store bond now (if bonding bit set) and go IDLE.
     */
    lbu  t0, BLE_OFF_RSP_FEAT+4(s0)
    andi t0, t0, 0x02
    bnez t0, .Lsmp_wait_id

    lbu  t0, BLE_OFF_REQ_FEAT+2(s0)
    andi t0, t0, 0x01
    beqz t0, .Lsmp_dhc_idle
    mv   a0, s0
    lbu  a1, BLE_OFF_PEER_TYPE(s0)
    addi a2, s0, BLE_OFF_PEER_ADDR
    addi a3, s0, BLE_OFF_SESSION_LTK
    li   a4, 0
    call mc_ble_add_bond
.Lsmp_dhc_idle:
    sb   zero, BLE_OFF_SMP_STAGE(s0)
    j    .Lsmp_dhc_reply

.Lsmp_wait_id:
    li   t0, SMP_STAGE_ID_INFO
    sb   t0, BLE_OFF_SMP_STAGE(s0)

.Lsmp_dhc_reply:
    /* Reply [0x0D, rev(ours)] (17 bytes) */
    li   t0, 17
    bltu s5, t0, .Lsmp_none
    li   t0, SMP_OP_DHKEY_CHECK
    sb   t0, 0(s4)
    addi a0, s4, 1
    addi a1, sp, 32
    li   a2, 16
    call ble_rev_copy
    li   a0, 17
    j    .Lsmp_done

/* --- Stage ID_INFO: expect IDENTITY_INFORMATION (0x08) --- */
.Lsmp_st_idinfo:
    li   t0, SMP_OP_ID_INFO
    bne  s6, t0, .Lsmp_unspec
    addi a0, s0, BLE_OFF_PENDING_IRK
    addi a1, s2, 1
    li   a2, 16
    call ble_copy
    li   t0, SMP_STAGE_ID_ADDR
    sb   t0, BLE_OFF_SMP_STAGE(s0)
    j    .Lsmp_none

/* --- Stage ID_ADDR: expect IDENTITY_ADDRESS_INFORMATION (0x09) --- */
.Lsmp_st_idaddr:
    li   t0, SMP_OP_ID_ADDR
    bne  s6, t0, .Lsmp_unspec
    lbu  t0, 1(s2)              /* addr_type */
    li   t1, 1
    bgtu t0, t1, .Lsmp_err_inv
    lbu  t1, BLE_OFF_REQ_FEAT+2(s0)
    andi t1, t1, 0x01
    beqz t1, .Lsmp_ida_done
    mv   a0, s0
    mv   a1, t0
    addi a2, s2, 2
    addi a3, s0, BLE_OFF_SESSION_LTK
    addi a4, s0, BLE_OFF_PENDING_IRK
    call mc_ble_add_bond
.Lsmp_ida_done:
    sb   zero, BLE_OFF_SMP_STAGE(s0)
    j    .Lsmp_none

/* --- Error / Failure Handlers --- */
.Lsmp_err_oob:
    li   a0, SMP_ERR_OOB_UNAVAIL
    j    .Lsmp_fail_nocount
.Lsmp_err_auth:
    li   a0, SMP_ERR_AUTH_REQ
    j    .Lsmp_fail_nocount
.Lsmp_err_ksz:
    li   a0, SMP_ERR_KEY_SIZE
    j    .Lsmp_fail_nocount
.Lsmp_err_inv:
    li   a0, SMP_ERR_INVALID_PARAMS
    j    .Lsmp_fail_nocount
.Lsmp_unspec:
    li   a0, SMP_ERR_UNSPECIFIED
    j    .Lsmp_fail_nocount

.Lsmp_fail_confirm:
    li   s7, SMP_ERR_CONFIRM_FAIL
    j    .Lsmp_fail_count
.Lsmp_fail_dhkey:
    li   s7, SMP_ERR_DHKEY_FAILED
.Lsmp_fail_count:
    mv   a0, s0
    mv   a1, s1
    call smp_record_failure
    mv   a0, s7

.Lsmp_fail_nocount:
    sb   zero, BLE_OFF_SMP_STAGE(s0)
    li   t0, 2
    bltu s5, t0, .Lsmp_none
    li   t1, SMP_OP_PAIRING_FAILED
    sb   t1, 0(s4)
    sb   a0, 1(s4)
    li   a0, 2
    j    .Lsmp_done

.Lsmp_none:
    li   a0, 0
.Lsmp_done:
    lw   s7, 156(sp)
    lw   s6, 160(sp)
    lw   s5, 164(sp)
    lw   s4, 168(sp)
    lw   s3, 172(sp)
    lw   s2, 176(sp)
    lw   s1, 180(sp)
    lw   s0, 184(sp)
    lw   ra, 188(sp)
    addi sp, sp, 192
    ret
.Lsmp_ret0:
    li   a0, 0
    ret
    .size mc_ble_handle_smp, .-mc_ble_handle_smp
