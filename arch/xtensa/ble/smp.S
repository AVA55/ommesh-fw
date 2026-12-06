/* ============================================================================
 * MeshCore-RS Phase 2 — Xtensa LX7 (ESP32-S3) BLE LESC SMP
 * Split from arch/xtensa/ble/att_smp.S for modular navigation.
 * ============================================================================ */


#undef BOARD_HELTEC_V4
#undef BOARD_HELTEC_V3
#undef BOARD_HELTEC_PAPER
#undef BOARD_T3S3
#include "meshcore_consts.inc"

/* --- BleHost Struct Layout (640 bytes, 4-byte aligned) --- */
#include "ble_consts.inc"
.equ BLE_OFF_PRNG,              24      /* u32 xorshift32 state */
.equ BLE_OFF_SMP_STAGE,         28      /* u8 */
.equ BLE_OFF_SMP_ROUND,         29      /* u8 (0..19) */
.equ BLE_OFF_BOND_COUNT,        30      /* u8 (0..4) */
.equ BLE_OFF_NAME_LEN,          31      /* u8 (0..22) */
.equ BLE_OFF_FAIL_COUNT,        32      /* u32 */
.equ BLE_OFF_LOCKOUT_UNTIL,     36      /* u32 ms */
.equ BLE_OFF_SMP_REQ,           40      /* u8[6] */
.equ BLE_OFF_SMP_RSP,           46      /* u8[6] */
.equ BLE_OFF_NAME,              52      /* u8[24] */
.equ BLE_OFF_LOCAL_PUB_X,       76      /* u8[32] BE */
.equ BLE_OFF_PEER_PUB_X,        108     /* u8[32] BE */
.equ BLE_OFF_DHKEY,             140     /* u8[32] BE */
.equ BLE_OFF_PEER_CONFIRM,      172     /* u8[16] BE */
.equ BLE_OFF_LOCAL_NONCE,       188     /* u8[16] BE */
.equ BLE_OFF_PEER_NONCE,        204     /* u8[16] BE */
.equ BLE_OFF_LTK,               220     /* u8[16] air LE */
.equ BLE_OFF_PENDING_IRK,       236     /* u8[16] air LE */
.equ BLE_OFF_RX_LEN,            252     /* u32 */
.equ BLE_OFF_RX_BUF,            256     /* u8[180] */
.equ BLE_OFF_BONDS,             436     /* 4 * 44 = 176 bytes -> ends at 612 */
.equ BLE_BOND_VALID,            0
.equ BLE_BOND_KIND,             1
.equ BLE_BOND_ADDR,             2
.equ BLE_BOND_LTK,              8
.equ BLE_BOND_IRK,              24
.equ BLE_BOND_FLAGS,            40
.equ BLE_HOST_SIZE,             640

/* --- ATT Constants --- */

/* --- SMP Constants --- */
.equ SMP_ERR_DHKEY_FAIL,        0x0B

.equ SMP_STAGE_DHKEY,           4
.equ SMP_STAGE_ID_INFO,         5
.equ SMP_STAGE_ID_ADDR,         6


    .section .rodata
    .align 4
.Lzero16:
    .zero 16

    .text

/* Safe base + offset helper (dst must != base when off > 127) */
.macro ADD_OFF dst, base, off
    .if (\off) == 0
        mov     \dst, \base
    .elseif (\off) >= -128 && (\off) <= 127
        addi    \dst, \base, (\off)
    .else
        movi    \dst, (\off)
        add     \dst, \base, \dst
    .endif
.endm

.macro LEA_SP_AS reg, off
    .if (\off) == 0
        mov     \reg, sp
    .elseif (\off) >= -128 && (\off) <= 127
        addi    \reg, sp, (\off)
    .else
        movi    \reg, (\off)
        add     \reg, sp, \reg
    .endif
.endm

/* ============================================================================
 * SMP LESC PASSKEY PAIRING + LOCKOUT BACKOFF
 * ============================================================================ */

/* u32 .Lsmp_fail(BleHost *h=a2, u32 now_ms=a3, u8 *rsp=a4, u32 rsp_cap=a5,
 *                u32 reason=a6, u32 count_fail=a7) -> rsp_len (2 or 0) */
    .align 4
.Lsmp_fail:
    entry   sp, 32

    movi    a8, SMP_STAGE_IDLE
    s8i     a8, a2, BLE_OFF_SMP_STAGE
    s8i     a8, a2, BLE_OFF_SMP_ROUND

    beqz    a7, .Lsf_reply
    l32i    a8, a2, BLE_OFF_FAIL_COUNT
    addi    a8, a8, 1
    s32i    a8, a2, BLE_OFF_FAIL_COUNT

    movi    a9, 3
    bltu    a8, a9, .Lsf_reply
    /* shift = min(fail_count - 3, 6) */
    addi    a8, a8, -3
    movi    a9, 6
    bltu    a8, a9, .Lsf_sh_ok
    mov     a8, a9
.Lsf_sh_ok:
    movi    a9, BLE_LOCKOUT_BASE_MS
    ssl     a8
    sll     a9, a9                  /* wait = 60000 << shift */
    movi    a10, BLE_LOCKOUT_MAX_MS
    bltu    a9, a10, .Lsf_cap_ok
    mov     a9, a10
.Lsf_cap_ok:
    add     a9, a3, a9              /* lockout_until = now_ms + wait */
    s32i    a9, a2, BLE_OFF_LOCKOUT_UNTIL

.Lsf_reply:
    movi    a8, 2
    bltu    a5, a8, .Lsf_zero
    movi    a8, SMP_OP_PAIRING_FAILED
    s8i     a8, a4, 0
    s8i     a6, a4, 1
    movi    a2, 2
    retw.n
.Lsf_zero:
    movi    a2, 0
    retw.n

/* u32 .Lsmp_step_pubkey(BleHost *h=a2, u32 now_ms=a3, const u8 *req=a4,
 *                       u8 *rsp=a5, u32 rsp_cap=a6)
 * Locals (160B): peer_be[64] at sp+0, priv[32] at sp+64, pub_be[64] at sp+96
 * Frame: 160 + 32 = 192. */
    .align 4
.Lsmp_step_pubkey:
    entry   sp, 192

    /* Reverse peer X (req+1..32) and Y (req+33..64) from LE air -> BE spec */
    LEA_SP_AS a10, 0
    addi    a11, a4, 1
    movi    a12, 32
    call8   mc_ble_as_rev_copy

    LEA_SP_AS a10, 32
    addi    a11, a4, 33
    movi    a12, 32
    call8   mc_ble_as_rev_copy

    /* Generate valid ephemeral P-256 keypair (priv in sp+64, pub_be in sp+96) */
.Lspk_gen:
    mov     a10, a2
    LEA_SP_AS a11, 64
    movi    a12, 32
    call8   mc_ble_as_rand_bytes
    /* Clear MSB bit to guarantee d < N */
    l8ui    a8, sp, 64
    extui   a8, a8, 0, 7
    s8i     a8, sp, 64

    LEA_SP_AS a10, 64
    LEA_SP_AS a11, 96
    call8   mc_p256_pubkey
    beqz    a10, .Lspk_gen

    /* Compute ECDH shared secret (rejects infinity, >=P, off-curve, debug, own) */
    LEA_SP_AS a10, 64
    LEA_SP_AS a11, 0
    ADD_OFF a12, a2, BLE_OFF_DHKEY
    call8   mc_p256_ecdh
    bnez    a10, .Lspk_dh_ok

    /* Invalid peer public key -> DhKeyCheckFailed (0x0B) */
    mov     a10, a2
    mov     a11, a3
    mov     a12, a5
    mov     a13, a6
    movi    a14, SMP_ERR_DHKEY_FAIL
    movi    a15, 1
    call8   .Lsmp_fail
    mov     a2, a10
    retw.n

.Lspk_dh_ok:
    /* Save peer_pub_x and local_pub_x (BE 32B) */
    ADD_OFF a10, a2, BLE_OFF_PEER_PUB_X
    LEA_SP_AS a11, 0
    movi    a12, 32
    call8   mc_ble_as_memcpy

    ADD_OFF a10, a2, BLE_OFF_LOCAL_PUB_X
    LEA_SP_AS a11, 96
    movi    a12, 32
    call8   mc_ble_as_memcpy

    /* Zeroize ephemeral private key on stack */
    movi    a8, 0
    LEA_SP_AS a9, 64
    s32i    a8, a9, 0
    s32i    a8, a9, 4
    s32i    a8, a9, 8
    s32i    a8, a9, 12
    s32i    a8, a9, 16
    s32i    a8, a9, 20
    s32i    a8, a9, 24
    s32i    a8, a9, 28

    /* Advance to STAGE_CONFIRM round 0 */
    movi    a8, SMP_STAGE_CONFIRM
    s8i     a8, a2, BLE_OFF_SMP_STAGE
    movi    a8, 0
    s8i     a8, a2, BLE_OFF_SMP_ROUND

    movi    a8, 65
    bltu    a6, a8, .Lspk_zero
    movi    a8, SMP_OP_PUBLIC_KEY
    s8i     a8, a5, 0

    addi    a10, a5, 1
    LEA_SP_AS a11, 96
    movi    a12, 32
    call8   mc_ble_as_rev_copy

    addi    a10, a5, 33
    LEA_SP_AS a11, 128
    movi    a12, 32
    call8   mc_ble_as_rev_copy

    movi    a2, 65
    retw.n

.Lspk_zero:
    movi    a2, 0
    retw.n

/* u32 .Lsmp_step_confirm(BleHost *h=a2, u32 now_ms=a3, const u8 *req=a4,
 *                        u8 *rsp=a5, u32 rsp_cap=a6)
 * Locals (16B): confirm_be[16] at sp+0 -> frame 48. */
    .align 4
.Lsmp_step_confirm:
    entry   sp, 48

    /* Save peer_confirm = flip16(req[1..17]) */
    ADD_OFF a10, a2, BLE_OFF_PEER_CONFIRM
    addi    a11, a4, 1
    movi    a12, 16
    call8   mc_ble_as_rev_copy

    /* Generate local_nonce (16B) */
    mov     a10, a2
    ADD_OFF a11, a2, BLE_OFF_LOCAL_NONCE
    movi    a12, 16
    call8   mc_ble_as_rand_bytes

    /* z = 0x80 | ((passkey >> round) & 1) */
    l32i    a8, a2, BLE_OFF_PASSKEY
    l8ui    a9, a2, BLE_OFF_SMP_ROUND
    ssr     a9
    srl     a8, a8
    extui   a8, a8, 0, 1
    movi    a9, 0x80
    or      a13, a8, a9             /* z */

    /* confirm_be = f4(local_pub_x, peer_pub_x, local_nonce, z) */
    ADD_OFF a10, a2, BLE_OFF_LOCAL_PUB_X
    ADD_OFF a11, a2, BLE_OFF_PEER_PUB_X
    ADD_OFF a12, a2, BLE_OFF_LOCAL_NONCE
    mov     a14, sp
    call8   mc_ble_f4

    movi    a8, SMP_STAGE_RANDOM
    s8i     a8, a2, BLE_OFF_SMP_STAGE

    movi    a8, 17
    bltu    a6, a8, .Lsc_zero
    movi    a8, SMP_OP_PAIRING_CONFIRM
    s8i     a8, a5, 0
    addi    a10, a5, 1
    mov     a11, sp
    movi    a12, 16
    call8   mc_ble_as_rev_copy
    movi    a2, 17
    retw.n
.Lsc_zero:
    movi    a2, 0
    retw.n

/* u32 .Lsmp_step_random(BleHost *h=a2, u32 now_ms=a3, const u8 *req=a4,
 *                       u8 *rsp=a5, u32 rsp_cap=a6)
 * Locals (16B): expected_confirm[16] at sp+0 -> frame 48. */
    .align 4
.Lsmp_step_random:
    entry   sp, 48

    /* Save peer_nonce = flip16(req[1..17]) */
    ADD_OFF a10, a2, BLE_OFF_PEER_NONCE
    addi    a11, a4, 1
    movi    a12, 16
    call8   mc_ble_as_rev_copy

    /* z = 0x80 | ((passkey >> round) & 1) */
    l32i    a8, a2, BLE_OFF_PASSKEY
    l8ui    a9, a2, BLE_OFF_SMP_ROUND
    ssr     a9
    srl     a8, a8
    extui   a8, a8, 0, 1
    movi    a9, 0x80
    or      a13, a8, a9

    /* expected = f4(peer_pub_x, local_pub_x, peer_nonce, z) */
    ADD_OFF a10, a2, BLE_OFF_PEER_PUB_X
    ADD_OFF a11, a2, BLE_OFF_LOCAL_PUB_X
    ADD_OFF a12, a2, BLE_OFF_PEER_NONCE
    mov     a14, sp
    call8   mc_ble_f4

    /* Verify expected == peer_confirm */
    mov     a10, sp
    ADD_OFF a11, a2, BLE_OFF_PEER_CONFIRM
    movi    a12, 16
    call8   mc_ble_as_memeq
    bnez    a10, .Lsr_ok

    /* Confirm mismatch -> ConfirmValueFailed (0x04), count failure! */
    mov     a10, a2
    mov     a11, a3
    mov     a12, a5
    mov     a13, a6
    movi    a14, SMP_ERR_CONFIRM_FAIL
    movi    a15, 1
    call8   .Lsmp_fail
    mov     a2, a10
    retw.n

.Lsr_ok:
    l8ui    a8, a2, BLE_OFF_SMP_ROUND
    addi    a8, a8, 1
    s8i     a8, a2, BLE_OFF_SMP_ROUND
    movi    a9, 20
    beq     a8, a9, .Lsr_to_check
    movi    a8, SMP_STAGE_CONFIRM
    j       .Lsr_set_st
.Lsr_to_check:
    movi    a8, SMP_STAGE_DHKEY
.Lsr_set_st:
    s8i     a8, a2, BLE_OFF_SMP_STAGE

    movi    a8, 17
    bltu    a6, a8, .Lsr_zero
    movi    a8, SMP_OP_PAIRING_RANDOM
    s8i     a8, a5, 0
    addi    a10, a5, 1
    ADD_OFF a11, a2, BLE_OFF_LOCAL_NONCE
    movi    a12, 16
    call8   mc_ble_as_rev_copy
    movi    a2, 17
    retw.n
.Lsr_zero:
    movi    a2, 0
    retw.n

/* u32 .Lsmp_step_dhkey(BleHost *h=a2, u32 now_ms=a3, const u8 *req=a4,
 *                      u8 *rsp=a5, u32 rsp_cap=a6)
 * Outgoing stack args (for 7-arg f5 and 8-arg f6): sp+0, sp+4 (16B area).
 * Locals (128B, starting at sp+16):
 *   sp+16  : a1_spec[8]  (peer 7B)
 *   sp+24  : a2_spec[8]  (local 7B)
 *   sp+32  : mackey[16]
 *   sp+48  : ltk_be[16]
 *   sp+64  : r_passkey[16]
 *   sp+80  : iocap[4]
 *   sp+84  : check_val[16]
 *   sp+100 : given_ea[16]
 * Frame: 144 + 32 = 176. */
    .align 4
.Lsmp_step_dhkey:
    entry   sp, 176

    /* a1_spec = [peer_type, flip6(peer_addr)] at sp+16 */
    l8ui    a8, a2, BLE_OFF_PEER_TYPE
    s8i     a8, sp, 16
    LEA_SP_AS a10, 17
    addi    a11, a2, BLE_OFF_PEER_ADDR
    movi    a12, 6
    call8   mc_ble_as_rev_copy

    /* a2_spec = [local_type, flip6(local_addr)] at sp+24 */
    l8ui    a8, a2, BLE_OFF_LOCAL_TYPE
    s8i     a8, sp, 24
    LEA_SP_AS a10, 25
    mov     a11, a2
    movi    a12, 6
    call8   mc_ble_as_rev_copy

    /* (mackey, ltk_be) = f5(dhkey, peer_nonce, local_nonce, a1_spec, a2_spec) */
    LEA_SP_AS a8, 48
    s32i    a8, sp, 0               /* arg 7: ltk_be */
    ADD_OFF a10, a2, BLE_OFF_DHKEY
    ADD_OFF a11, a2, BLE_OFF_PEER_NONCE
    ADD_OFF a12, a2, BLE_OFF_LOCAL_NONCE
    LEA_SP_AS a13, 16
    LEA_SP_AS a14, 24
    LEA_SP_AS a15, 32
    call8   mc_ble_f5

    /* r_passkey[0..15] = [0*12, passkey_be32] at sp+64 */
    movi    a8, 0
    s32i    a8, sp, 64
    s32i    a8, sp, 68
    s32i    a8, sp, 72
    l32i    a8, a2, BLE_OFF_PASSKEY
    srli    a9, a8, 24
    s8i     a9, sp, 76
    srli    a9, a8, 16
    s8i     a9, sp, 77
    srli    a9, a8, 8
    s8i     a9, sp, 78
    s8i     a8, sp, 79

    /* iocap_req = [smp_req[2], smp_req[1], smp_req[0]] at sp+80 */
    l8ui    a8, a2, BLE_OFF_SMP_REQ + 2
    s8i     a8, sp, 80
    l8ui    a8, a2, BLE_OFF_SMP_REQ + 1
    s8i     a8, sp, 81
    l8ui    a8, a2, BLE_OFF_SMP_REQ + 0
    s8i     a8, sp, 82

    /* expected_ea = f6(mackey, peer_nonce, local_nonce, r, iocap_req, a1_spec, a2_spec) */
    LEA_SP_AS a8, 24
    s32i    a8, sp, 0               /* arg 7: a2_spec */
    LEA_SP_AS a8, 84
    s32i    a8, sp, 4               /* arg 8: check_val */
    LEA_SP_AS a10, 32               /* mackey */
    ADD_OFF a11, a2, BLE_OFF_PEER_NONCE
    ADD_OFF a12, a2, BLE_OFF_LOCAL_NONCE
    LEA_SP_AS a13, 64               /* r_passkey */
    LEA_SP_AS a14, 80               /* iocap_req */
    LEA_SP_AS a15, 16               /* a1_spec */
    call8   mc_ble_f6

    /* given_ea = flip16(req[1..17]) at sp+100 */
    LEA_SP_AS a10, 100
    addi    a11, a4, 1
    movi    a12, 16
    call8   mc_ble_as_rev_copy

    /* Constant-time compare expected_ea == given_ea */
    LEA_SP_AS a10, 84
    LEA_SP_AS a11, 100
    movi    a12, 16
    call8   mc_ble_as_memeq
    bnez    a10, .Lsdh_ok

    /* DHKey check mismatch -> DhKeyCheckFailed (0x0B), count failure! */
    mov     a10, a2
    mov     a11, a3
    mov     a12, a5
    mov     a13, a6
    movi    a14, SMP_ERR_DHKEY_FAIL
    movi    a15, 1
    call8   .Lsmp_fail
    mov     a2, a10
    retw.n

.Lsdh_ok:
    /* iocap_rsp = [smp_rsp[2], smp_rsp[1], smp_rsp[0]] at sp+80 */
    l8ui    a8, a2, BLE_OFF_SMP_RSP + 2
    s8i     a8, sp, 80
    l8ui    a8, a2, BLE_OFF_SMP_RSP + 1
    s8i     a8, sp, 81
    l8ui    a8, a2, BLE_OFF_SMP_RSP + 0
    s8i     a8, sp, 82

    /* eb = f6(mackey, local_nonce, peer_nonce, r, iocap_rsp, a2_spec, a1_spec) */
    LEA_SP_AS a8, 16
    s32i    a8, sp, 0               /* arg 7: a1_spec */
    LEA_SP_AS a8, 84
    s32i    a8, sp, 4               /* arg 8: check_val = eb */
    LEA_SP_AS a10, 32
    ADD_OFF a11, a2, BLE_OFF_LOCAL_NONCE
    ADD_OFF a12, a2, BLE_OFF_PEER_NONCE
    LEA_SP_AS a13, 64
    LEA_SP_AS a14, 80
    LEA_SP_AS a15, 24
    call8   mc_ble_f6

    /* Save h->ltk = flip16(ltk_be) (air/controller LE order) */
    ADD_OFF a10, a2, BLE_OFF_LTK
    LEA_SP_AS a11, 48
    movi    a12, 16
    call8   mc_ble_as_rev_copy

    /* Pairing succeeded: mark authenticated, clear failure/lockout counters! */
    movi    a8, 1
    s8i     a8, a2, BLE_OFF_AUTH
    movi    a8, 0
    s8i     a8, a2, BLE_OFF_KEYED
    s32i    a8, a2, BLE_OFF_FAIL_COUNT
    s32i    a8, a2, BLE_OFF_LOCKOUT_UNTIL

    /* Store bond if bonding bit (bit 0 of smp_req[2]) was set */
    l8ui    a8, a2, BLE_OFF_SMP_REQ + 2
    bbci    a8, 0, .Lsdh_no_bond

    mov     a10, a2
    l8ui    a11, a2, BLE_OFF_PEER_TYPE
    addi    a12, a2, BLE_OFF_PEER_ADDR
    ADD_OFF a13, a2, BLE_OFF_LTK
    movi    a14, .Lzero16
    call8   mc_ble_bond_store

    /* If initiator promised Identity Key (bit 1 of smp_rsp[4]), await ID_INFO */
    l8ui    a8, a2, BLE_OFF_SMP_RSP + 4
    bbci    a8, 1, .Lsdh_no_bond
    movi    a8, SMP_STAGE_ID_INFO
    s8i     a8, a2, BLE_OFF_SMP_STAGE
    j       .Lsdh_reply

.Lsdh_no_bond:
    movi    a8, SMP_STAGE_IDLE
    s8i     a8, a2, BLE_OFF_SMP_STAGE

.Lsdh_reply:
    movi    a8, 17
    bltu    a6, a8, .Lsdh_zero
    movi    a8, SMP_OP_DHKEY_CHECK
    s8i     a8, a5, 0
    addi    a10, a5, 1
    LEA_SP_AS a11, 84
    movi    a12, 16
    call8   mc_ble_as_rev_copy
    movi    a2, 17
    retw.n
.Lsdh_zero:
    movi    a2, 0
    retw.n

/* ----------------------------------------------------------------------------
 * u32 mc_ble_handle_smp(BleHost *h, u32 now_ms, const u8 *req, u32 req_len,
 *                       u8 *rsp, u32 rsp_cap)
 *   a2 = h, a3 = now_ms, a4 = req, a5 = req_len, a6 = rsp, a7 = rsp_cap
 *   Returns response PDU length (0 if silent).
 * ---------------------------------------------------------------------------- */
    .global mc_ble_handle_smp
    .align 4
    .type mc_ble_handle_smp, @function
mc_ble_handle_smp:
    entry   sp, 32

    beqz    a5, .Lsmp_silent

    l8ui    a8, a4, 0               /* SMP opcode */

    /* Peer sent PAIRING_FAILED (0x05): reset to Idle, never reply */
    beqi    a8, SMP_OP_PAIRING_FAILED, .Lsmp_peer_failed

    /* KEYPRESS_NOTIFICATION (0x0E): ignore */
    movi    a9, SMP_OP_KEYPRESS
    beq     a8, a9, .Lsmp_silent

    /* Dispatch by opcode & check exact PDU length */
    beqi    a8, SMP_OP_PAIRING_REQ, .Lsmp_do_req
    beqi    a8, SMP_OP_PUBLIC_KEY, .Lsmp_do_pubkey
    beqi    a8, SMP_OP_PAIRING_CONFIRM, .Lsmp_do_confirm
    beqi    a8, SMP_OP_PAIRING_RANDOM, .Lsmp_do_random
    movi    a9, SMP_OP_DHKEY_CHECK
    beq     a8, a9, .Lsmp_do_dhkey
    beqi    a8, SMP_OP_ID_INFO, .Lsmp_do_id_info
    movi    a9, SMP_OP_ID_ADDR
    beq     a8, a9, .Lsmp_do_id_addr

    /* Unknown command */
    mov     a10, a2
    mov     a11, a3
    mov     a12, a6
    mov     a13, a7
    movi    a14, SMP_ERR_CMD_NOT_SUPP
    movi    a15, 0
    call8   .Lsmp_fail
    mov     a2, a10
    retw.n

.Lsmp_peer_failed:
    movi    a8, SMP_STAGE_IDLE
    s8i     a8, a2, BLE_OFF_SMP_STAGE
    s8i     a8, a2, BLE_OFF_SMP_ROUND
    movi    a2, 0
    retw.n

/* --- PAIRING_REQ (0x01, len == 7) --- */
.Lsmp_do_req:
    bnei    a5, 7, .Lsmp_inv_param

    /* Allow PAIRING_REQ in IDLE (or if previous ID_INFO was skipped) */
    l8ui    a8, a2, BLE_OFF_SMP_STAGE
    beqz    a8, .Lsmp_req_lockchk
    beqi    a8, SMP_STAGE_ID_INFO, .Lsmp_req_lockchk
    j       .Lsmp_unspec

.Lsmp_req_lockchk:
    /* Check exponential lockout timer: locked if lockout_until != 0 && (i32)(now_ms - until) < 0 */
    l32i    a8, a2, BLE_OFF_LOCKOUT_UNTIL
    beqz    a8, .Lsmp_req_validate
    sub     a9, a3, a8
    bgez    a9, .Lsmp_req_validate  /* lockout expired */

    /* Still locked out: reply PAIRING_FAILED(Repeated Attempts = 0x09), don't re-increment */
    mov     a10, a2
    mov     a11, a3
    mov     a12, a6
    mov     a13, a7
    movi    a14, SMP_ERR_REPEATED_ATTEMPTS
    movi    a15, 0
    call8   .Lsmp_fail
    mov     a2, a10
    retw.n

.Lsmp_req_validate:
    /* req[1..6] = [io, oob, auth, key_size, init_keys, resp_keys] */
    l8ui    a8, a4, 4               /* key_size */
    bltui   a8, 7, .Lsmp_inv_param_cnt
    movi    a9, 16
    bltu    a9, a8, .Lsmp_inv_param_cnt

    l8ui    a9, a4, 3               /* auth */
    bbci    a9, 3, .Lsmp_auth_err   /* require AUTH_SECURE_CONNECTIONS (0x08) */

    bnei    a8, 16, .Lsmp_keysize_err

    l8ui    a9, a4, 2               /* oob */
    bnez    a9, .Lsmp_oob_err

    l8ui    a9, a4, 1               /* io: must be KeyboardOnly(2) or KeyboardDisplay(4) */
    beqi    a9, 2, .Lsmp_req_ok
    beqi    a9, 4, .Lsmp_req_ok
    j       .Lsmp_auth_err

.Lsmp_req_ok:
    /* Save smp_req[0..5] */
    addi    a10, a2, BLE_OFF_SMP_REQ
    addi    a11, a4, 1
    movi    a12, 6
    call8   mc_ble_as_memcpy

    /* Build smp_rsp[0..5] = [0x00, 0x00, 0x0D, 16, init_keys&2, 0]
     * Responder uses a fixed Public BD_ADDR so responder_key_distribution = 0
     * (prevents 30s SMP Key Distribution timeout waiting for responder IRK). */
    movi    a8, 0
    s8i     a8, a2, BLE_OFF_SMP_RSP + 0
    s8i     a8, a2, BLE_OFF_SMP_RSP + 1
    movi    a8, 0x0D                /* BONDING | MITM | SC */
    s8i     a8, a2, BLE_OFF_SMP_RSP + 2
    movi    a8, 16
    s8i     a8, a2, BLE_OFF_SMP_RSP + 3
    l8ui    a8, a4, 5
    extui   a8, a8, 0, 2
    movi    a9, 2
    and     a8, a8, a9
    s8i     a8, a2, BLE_OFF_SMP_RSP + 4
    movi    a8, 0
    s8i     a8, a2, BLE_OFF_SMP_RSP + 5

    movi    a8, SMP_STAGE_PUBKEY
    s8i     a8, a2, BLE_OFF_SMP_STAGE
    movi    a8, 0
    s8i     a8, a2, BLE_OFF_SMP_ROUND

    movi    a8, 7
    bltu    a7, a8, .Lsmp_silent
    movi    a8, SMP_OP_PAIRING_RSP
    s8i     a8, a6, 0
    addi    a10, a6, 1
    addi    a11, a2, BLE_OFF_SMP_RSP
    movi    a12, 6
    call8   mc_ble_as_memcpy
    movi    a2, 7
    retw.n

/* --- PUBLIC_KEY (0x0C, len == 65) --- */
.Lsmp_do_pubkey:
    movi    a8, 65
    bne     a5, a8, .Lsmp_inv_param_cnt
    l8ui    a8, a2, BLE_OFF_SMP_STAGE
    bnei    a8, SMP_STAGE_PUBKEY, .Lsmp_unspec
    mov     a10, a2
    mov     a11, a3
    mov     a12, a4
    mov     a13, a6
    mov     a14, a7
    call8   .Lsmp_step_pubkey
    mov     a2, a10
    retw.n

/* --- PAIRING_CONFIRM (0x03, len == 17) --- */
.Lsmp_do_confirm:
    movi    a8, 17
    bne     a5, a8, .Lsmp_inv_param_cnt
    l8ui    a8, a2, BLE_OFF_SMP_STAGE
    bnei    a8, SMP_STAGE_CONFIRM, .Lsmp_unspec
    mov     a10, a2
    mov     a11, a3
    mov     a12, a4
    mov     a13, a6
    mov     a14, a7
    call8   .Lsmp_step_confirm
    mov     a2, a10
    retw.n

/* --- PAIRING_RANDOM (0x04, len == 17) --- */
.Lsmp_do_random:
    movi    a8, 17
    bne     a5, a8, .Lsmp_inv_param_cnt
    l8ui    a8, a2, BLE_OFF_SMP_STAGE
    bnei    a8, SMP_STAGE_RANDOM, .Lsmp_unspec
    mov     a10, a2
    mov     a11, a3
    mov     a12, a4
    mov     a13, a6
    mov     a14, a7
    call8   .Lsmp_step_random
    mov     a2, a10
    retw.n

/* --- DHKEY_CHECK (0x0D, len == 17) --- */
.Lsmp_do_dhkey:
    movi    a8, 17
    bne     a5, a8, .Lsmp_inv_param_cnt
    l8ui    a8, a2, BLE_OFF_SMP_STAGE
    bnei    a8, SMP_STAGE_DHKEY, .Lsmp_unspec
    mov     a10, a2
    mov     a11, a3
    mov     a12, a4
    mov     a13, a6
    mov     a14, a7
    call8   .Lsmp_step_dhkey
    mov     a2, a10
    retw.n

/* --- IDENTITY_INFORMATION (0x08, len == 17) --- */
.Lsmp_do_id_info:
    movi    a8, 17
    bne     a5, a8, .Lsmp_inv_param
    l8ui    a8, a2, BLE_OFF_SMP_STAGE
    bnei    a8, SMP_STAGE_ID_INFO, .Lsmp_unspec
    ADD_OFF a10, a2, BLE_OFF_PENDING_IRK
    addi    a11, a4, 1
    movi    a12, 16
    call8   mc_ble_as_memcpy
    movi    a8, SMP_STAGE_ID_ADDR
    s8i     a8, a2, BLE_OFF_SMP_STAGE
    movi    a2, 0
    retw.n

/* --- IDENTITY_ADDRESS_INFORMATION (0x09, len == 8) --- */
.Lsmp_do_id_addr:
    bnei    a5, 8, .Lsmp_inv_param
    l8ui    a8, a2, BLE_OFF_SMP_STAGE
    bnei    a8, SMP_STAGE_ID_ADDR, .Lsmp_unspec
    l8ui    a8, a4, 1               /* identity address kind: 0 or 1 */
    movi    a9, 1
    bltu    a9, a8, .Lsmp_inv_param

    mov     a10, a2
    mov     a11, a8
    addi    a12, a4, 2              /* identity addr 6B */
    ADD_OFF a13, a2, BLE_OFF_LTK
    ADD_OFF a14, a2, BLE_OFF_PENDING_IRK
    call8   mc_ble_bond_store

    movi    a8, SMP_STAGE_IDLE
    s8i     a8, a2, BLE_OFF_SMP_STAGE
    movi    a2, 0
    retw.n

/* Error shortcuts */
.Lsmp_inv_param:
    movi    a14, SMP_ERR_INVALID_PARAMS
    movi    a15, 0
    j       .Lsmp_call_fail
.Lsmp_inv_param_cnt:
    movi    a14, SMP_ERR_INVALID_PARAMS
    movi    a15, 1
    j       .Lsmp_call_fail
.Lsmp_auth_err:
    movi    a14, SMP_ERR_AUTH_REQ
    movi    a15, 1
    j       .Lsmp_call_fail
.Lsmp_keysize_err:
    movi    a14, SMP_ERR_ENC_KEY_SIZE
    movi    a15, 1
    j       .Lsmp_call_fail
.Lsmp_oob_err:
    movi    a14, SMP_ERR_OOB_UNAVAIL
    movi    a15, 1
    j       .Lsmp_call_fail
.Lsmp_unspec:
    movi    a14, SMP_ERR_UNSPECIFIED
    movi    a15, 0
.Lsmp_call_fail:
    mov     a10, a2
    mov     a11, a3
    mov     a12, a6
    mov     a13, a7
    call8   .Lsmp_fail
    mov     a2, a10
    retw.n

.Lsmp_silent:
    movi    a2, 0
    retw.n
    .size mc_ble_handle_smp, .-mc_ble_handle_smp
