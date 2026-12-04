/* ============================================================================
 * MeshCore Pure Assembly (RISC-V RV32IMAC, ILP32)
 * BLE Host Stack: ATT/GATT Nordic UART Service + SMP LESC Passkey Pairing
 *                 + 4-Bond IRK Table + Exponential Lockout Backoff
 *
 * Port of C:\projects\meshcore_rust\firmware\ble\src\{att.rs, smp.rs, lib.rs}
 *         + firmware\fw-core\src\links.rs
 *
 * Exports:
 *   void mc_ble_init(BleHost *h, const u8 *addr6, u32 passkey)
 *   u32  mc_ble_handle_att(BleHost *h, const u8 *req, u32 req_len,
 *                          u8 *rsp, u32 rsp_cap) -> u32 rsp_len
 *   u32  mc_ble_build_notify(const BleHost *h, const u8 *data, u32 len,
 *                            u8 *out, u32 cap) -> u32 out_len
 *   u32  mc_ble_handle_smp(BleHost *h, u32 now_ms, const u8 *req, u32 req_len,
 *                          u8 *rsp, u32 rsp_cap) -> u32 rsp_len
 *   u32  mc_ble_add_bond(BleHost *h, u8 addr_type, const u8 *addr6_air,
 *                        const u8 *ltk16, const u8 *irk16) -> u32 slot_idx
 *   i32  mc_ble_match_rpa(const BleHost *h, u8 addr_type,
 *                         const u8 *addr6_air) -> i32 slot_or_neg1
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

/* ============================================================================
 * Read-Only Tables (UUIDs & Fixed Attribute Values)
 * ============================================================================ */
    .section .rodata.ble_att_smp, "a", @progbits
    .balign 4

ble_default_name:
    .ascii "MeshCore-ASM"

/* Nordic UART Service UUIDs (on-the-air little-endian order):
 *   Service: 6E400001-B5A3-F393-E0A9-E50E24DCCA9E
 *   RX:      6E400002-B5A3-F393-E0A9-E50E24DCCA9E
 *   TX:      6E400003-B5A3-F393-E0A9-E50E24DCCA9E
 */
ble_uuid_nus_svc:
    .byte 0x9E,0xCA,0xDC,0x24,0x0E,0xE5,0xA9,0xE0,0x93,0xF3,0xA3,0xB5,0x01,0x00,0x40,0x6E
ble_uuid_nus_rx:
    .byte 0x9E,0xCA,0xDC,0x24,0x0E,0xE5,0xA9,0xE0,0x93,0xF3,0xA3,0xB5,0x02,0x00,0x40,0x6E
ble_uuid_nus_tx:
    .byte 0x9E,0xCA,0xDC,0x24,0x0E,0xE5,0xA9,0xE0,0x93,0xF3,0xA3,0xB5,0x03,0x00,0x40,0x6E

/* Fixed characteristic declarations */
ble_char_name:
    .byte 0x02, 0x03, 0x00, 0x00, 0x2A
ble_char_appear:
    .byte 0x02, 0x05, 0x00, 0x01, 0x2A
ble_char_nus_rx:
    .byte 0x0C, 0x09, 0x00
    .byte 0x9E,0xCA,0xDC,0x24,0x0E,0xE5,0xA9,0xE0,0x93,0xF3,0xA3,0xB5,0x02,0x00,0x40,0x6E
ble_char_nus_tx:
    .byte 0x12, 0x0B, 0x00
    .byte 0x9E,0xCA,0xDC,0x24,0x0E,0xE5,0xA9,0xE0,0x93,0xF3,0xA3,0xB5,0x03,0x00,0x40,0x6E

/* Primary service handle table: (handle, group_end) */
    .balign 2
ble_services_tbl:
    .half 1, 5
    .half 6, 6
    .half 7, 0xFFFF

/* ============================================================================
 * Internal Utilities (Copy, Reverse, Constant-Time Compare, PRNG)
 * ============================================================================ */
    .section .text.ble_att_smp_helpers, "ax", @progbits

/* ble_copy(u8 *dst, const u8 *src, u32 len) */
    .balign 4
    .type ble_copy, @function
.globl ble_copy
ble_copy:
    beqz a2, .Lbcp_done
.Lbcp_loop:
    lbu  t0, 0(a1)
    sb   t0, 0(a0)
    addi a0, a0, 1
    addi a1, a1, 1
    addi a2, a2, -1
    bnez a2, .Lbcp_loop
.Lbcp_done:
    ret
    .size ble_copy, .-ble_copy

/* ble_rev_copy(u8 *dst, const u8 *src, u32 len) -- copies reversed bytes (dst != src) */
    .balign 4
    .type ble_rev_copy, @function
.globl ble_rev_copy
ble_rev_copy:
    beqz a2, .Lbrc_done
    add  a1, a1, a2
.Lbrc_loop:
    addi a1, a1, -1
    lbu  t0, 0(a1)
    sb   t0, 0(a0)
    addi a0, a0, 1
    addi a2, a2, -1
    bnez a2, .Lbrc_loop
.Lbrc_done:
    ret
    .size ble_rev_copy, .-ble_rev_copy

/* ble_ct_eq(const u8 *a, const u8 *b, u32 len) -> u32 (1=equal, 0=not) */
    .balign 4
    .type ble_ct_eq, @function
.globl ble_ct_eq
ble_ct_eq:
    li   t0, 0
.Lbce_loop:
    beqz a2, .Lbce_done
    lbu  t1, 0(a0)
    lbu  t2, 0(a1)
    xor  t1, t1, t2
    or   t0, t0, t1
    addi a0, a0, 1
    addi a1, a1, 1
    addi a2, a2, -1
    j    .Lbce_loop
.Lbce_done:
    seqz a0, t0
    ret
    .size ble_ct_eq, .-ble_ct_eq

/* ble_prng_bytes(BleHost *h, u8 *out, u32 len)
 * 64-bit xorshift64 PRNG (matching firmware/ble/src/tests.rs)
 */
    .balign 4
    .type ble_prng_bytes, @function
.globl ble_prng_bytes
ble_prng_bytes:
    lw   t0, BLE_OFF_RNG_LO(a0)
    lw   t1, BLE_OFF_RNG_HI(a0)
    or   t2, t0, t1
    bnez t2, .Lprng_loop
    li   t0, 0x4F6CDD1D
    li   t1, 0x2545F491
.Lprng_loop:
    beqz a2, .Lprng_done
    /* x ^= x << 13 */
    slli t2, t0, 13
    slli t3, t1, 13
    srli t4, t0, 19
    or   t3, t3, t4
    xor  t0, t0, t2
    xor  t1, t1, t3
    /* x ^= x >> 7 */
    srli t2, t0, 7
    slli t4, t1, 25
    or   t2, t2, t4
    srli t3, t1, 7
    xor  t0, t0, t2
    xor  t1, t1, t3
    /* x ^= x << 17 */
    slli t2, t0, 17
    slli t3, t1, 17
    srli t4, t0, 15
    or   t3, t3, t4
    xor  t0, t0, t2
    xor  t1, t1, t3

    srli t2, t0, 24
    sb   t2, 0(a1)
    addi a1, a1, 1
    addi a2, a2, -1
    j    .Lprng_loop
.Lprng_done:
    sw   t0, BLE_OFF_RNG_LO(a0)
    sw   t1, BLE_OFF_RNG_HI(a0)
    ret
    .size ble_prng_bytes, .-ble_prng_bytes

/* ============================================================================
 * Public API: void mc_ble_init(BleHost *h, const u8 *addr6, u32 passkey)
 * ============================================================================ */
    .section .text.mc_ble_init, "ax", @progbits
    .globl mc_ble_init
    .balign 4
    .type mc_ble_init, @function
mc_ble_init:
    /* Zero entire BleHost struct (720 bytes = 180 words) */
    mv   t0, a0
    addi t1, a0, BLE_HOST_SIZE
.Lbi_zero:
    sw   zero, 0(t0)
    addi t0, t0, 4
    bltu t0, t1, .Lbi_zero

    /* Copy 6-byte local address */
    li   t2, 0
    li   t3, 6
.Lbi_addr:
    add  t4, a1, t2
    lbu  t5, 0(t4)
    add  t6, a0, t2
    sb   t5, BLE_OFF_LOCAL_ADDR(t6)
    addi t2, t2, 1
    bltu t2, t3, .Lbi_addr

    /* Defaults: local_type=1, peer_type=1, mtu=23 */
    li   t0, 1
    sb   t0, BLE_OFF_LOCAL_TYPE(a0)
    sb   t0, BLE_OFF_PEER_TYPE(a0)
    li   t0, ATT_MTU_DEFAULT
    sh   t0, BLE_OFF_MTU(a0)

    /* Passkey mod 1,000,000 */
    li   t0, 1000000
    remu t1, a2, t0
    sw   t1, BLE_OFF_PASSKEY(a0)

    /* Default device name "MeshCore-ASM" (12 bytes) */
    la   t0, ble_default_name
    addi t1, a0, BLE_OFF_NAME
    li   t2, 12
.Lbi_name:
    lbu  t3, 0(t0)
    sb   t3, 0(t1)
    addi t0, t0, 1
    addi t1, t1, 1
    addi t2, t2, -1
    bnez t2, .Lbi_name
    li   t0, 12
    sb   t0, BLE_OFF_NAME_LEN(a0)

    /* Seed PRNG from addr6 ^ passkey ^ constant */
    lbu  t0, 0(a1)
    lbu  t1, 1(a1)
    slli t1, t1, 8
    or   t0, t0, t1
    lbu  t1, 2(a1)
    slli t1, t1, 16
    or   t0, t0, t1
    lbu  t1, 3(a1)
    slli t1, t1, 24
    or   t0, t0, t1
    li   t2, 0x4F6CDD1D
    xor  t0, t0, t2
    xor  t0, t0, a2

    lbu  t1, 4(a1)
    lbu  t2, 5(a1)
    slli t2, t2, 8
    or   t1, t1, t2
    li   t2, 0x2545F491
    xor  t1, t1, t2
    sw   t0, BLE_OFF_RNG_LO(a0)
    sw   t1, BLE_OFF_RNG_HI(a0)

    /* Deterministic non-zero local IRK derived from local_addr */
    li   t0, 0
    li   t1, 16
    li   t2, 6
.Lbi_irk:
    remu t3, t0, t2
    add  t3, a1, t3
    lbu  t3, 0(t3)
    xori t3, t3, 0xD0
    xor  t3, t3, t0
    addi t4, a0, BLE_OFF_LOCAL_IRK
    add  t4, t4, t0
    sb   t3, 0(t4)
    addi t0, t0, 1
    bltu t0, t1, .Lbi_irk

    ret
    .size mc_ble_init, .-mc_ble_init

/* ============================================================================
 * Internal ATT Helpers: att_handle_uuid, att_read_attr, att_group_end, att_err_rsp
 * ============================================================================ */
    .section .text.ble_att_internal, "ax", @progbits

/* att_handle_uuid(u16 handle, u8 *uuid_buf) -> u32 len (2, 16, or 0) */
    .balign 4
    .type att_handle_uuid, @function
att_handle_uuid:
    li   t0, 1
    beq  a0, t0, .Lhu_psvc
    li   t0, 6
    beq  a0, t0, .Lhu_psvc
    li   t0, 7
    beq  a0, t0, .Lhu_psvc
    li   t0, 2
    beq  a0, t0, .Lhu_char
    li   t0, 4
    beq  a0, t0, .Lhu_char
    li   t0, 8
    beq  a0, t0, .Lhu_char
    li   t0, 10
    beq  a0, t0, .Lhu_char
    li   t0, 3
    beq  a0, t0, .Lhu_name
    li   t0, 5
    beq  a0, t0, .Lhu_appear
    li   t0, 9
    beq  a0, t0, .Lhu_rx
    li   t0, 11
    beq  a0, t0, .Lhu_tx
    li   t0, 12
    beq  a0, t0, .Lhu_cccd
    li   a0, 0
    ret
.Lhu_psvc:
    sb   zero, 0(a1)
    li   t0, 0x28
    sb   t0, 1(a1)
    li   a0, 2
    ret
.Lhu_char:
    li   t0, 0x03
    sb   t0, 0(a1)
    li   t0, 0x28
    sb   t0, 1(a1)
    li   a0, 2
    ret
.Lhu_name:
    sb   zero, 0(a1)
    li   t0, 0x2A
    sb   t0, 1(a1)
    li   a0, 2
    ret
.Lhu_appear:
    li   t0, 0x01
    sb   t0, 0(a1)
    li   t0, 0x2A
    sb   t0, 1(a1)
    li   a0, 2
    ret
.Lhu_cccd:
    li   t0, 0x02
    sb   t0, 0(a1)
    li   t0, 0x29
    sb   t0, 1(a1)
    li   a0, 2
    ret
.Lhu_rx:
    la   t1, ble_uuid_nus_rx
    j    .Lhu_copy16
.Lhu_tx:
    la   t1, ble_uuid_nus_tx
.Lhu_copy16:
    li   t2, 16
.Lhu_c16_l:
    lbu  t3, 0(t1)
    sb   t3, 0(a1)
    addi t1, t1, 1
    addi a1, a1, 1
    addi t2, t2, -1
    bnez t2, .Lhu_c16_l
    li   a0, 16
    ret
    .size att_handle_uuid, .-att_handle_uuid

/* att_group_end(u16 handle) -> u16 end */
    .balign 4
    .type att_group_end, @function
att_group_end:
    li   t0, 1
    beq  a0, t0, .Lge_1
    li   t0, 7
    beq  a0, t0, .Lge_7
    ret
.Lge_1:
    li   a0, 5
    ret
.Lge_7:
    li   a0, 0xFFFF
    ret
    .size att_group_end, .-att_group_end

/* att_refusal(const BleHost *h) -> u8 error code (0x0F if keyed else 0x05) */
    .balign 4
    .type att_refusal, @function
att_refusal:
    lbu  t0, BLE_OFF_KEYED(a0)
    bnez t0, .Lref_enc
    li   a0, ATT_ERR_INSUFF_AUTH
    ret
.Lref_enc:
    li   a0, ATT_ERR_INSUFF_ENC
    ret
    .size att_refusal, .-att_refusal

/* att_read_attr(const BleHost *h, u16 handle, u8 *val_buf) -> i32 len (>=0) or -err */
    .balign 4
    .type att_read_attr, @function
att_read_attr:
    li   t0, 1
    beq  a1, t0, .Lra_h1
    li   t0, 2
    beq  a1, t0, .Lra_h2
    li   t0, 3
    beq  a1, t0, .Lra_h3
    li   t0, 4
    beq  a1, t0, .Lra_h4
    li   t0, 5
    beq  a1, t0, .Lra_h5
    li   t0, 6
    beq  a1, t0, .Lra_h6
    li   t0, 7
    beq  a1, t0, .Lra_h7
    li   t0, 8
    beq  a1, t0, .Lra_h8
    li   t0, 9
    beq  a1, t0, .Lra_h9
    li   t0, 10
    beq  a1, t0, .Lra_h10
    li   t0, 11
    beq  a1, t0, .Lra_h11
    li   t0, 12
    beq  a1, t0, .Lra_h12
    li   a0, -ATT_ERR_INVALID_HANDLE
    ret
.Lra_h1:
    sb   zero, 0(a2)
    li   t0, 0x18
    sb   t0, 1(a2)
    li   a0, 2
    ret
.Lra_h2:
    la   t1, ble_char_name
    li   t2, 5
    j    .Lra_copy
.Lra_h3:
    addi t1, a0, BLE_OFF_NAME
    lbu  t2, BLE_OFF_NAME_LEN(a0)
    li   t0, 24
    bleu t2, t0, .Lra_copy
    mv   t2, t0
    j    .Lra_copy
.Lra_h4:
    la   t1, ble_char_appear
    li   t2, 5
    j    .Lra_copy
.Lra_h5:
    sb   zero, 0(a2)
    sb   zero, 1(a2)
    li   a0, 2
    ret
.Lra_h6:
    li   t0, 0x01
    sb   t0, 0(a2)
    li   t0, 0x18
    sb   t0, 1(a2)
    li   a0, 2
    ret
.Lra_h7:
    la   t1, ble_uuid_nus_svc
    li   t2, 16
    j    .Lra_copy
.Lra_h8:
    la   t1, ble_char_nus_rx
    li   t2, 19
    j    .Lra_copy
.Lra_h9:
    li   a0, -ATT_ERR_READ_NOT_PERM
    ret
.Lra_h10:
    la   t1, ble_char_nus_tx
    li   t2, 19
    j    .Lra_copy
.Lra_h11:
    lbu  t0, BLE_OFF_AUTH(a0)
    bnez t0, .Lra_h11_ok
    lbu  t0, BLE_OFF_KEYED(a0)
    bnez t0, .Lra_h11_enc
    li   a0, -ATT_ERR_INSUFF_AUTH
    ret
.Lra_h11_enc:
    li   a0, -ATT_ERR_INSUFF_ENC
    ret
.Lra_h11_ok:
    li   a0, 0                  /* TX value is empty (notified only) */
    ret
.Lra_h12:
    lhu  t0, BLE_OFF_CCCD(a0)
    sb   t0, 0(a2)
    srli t0, t0, 8
    sb   t0, 1(a2)
    li   a0, 2
    ret
.Lra_copy:
    mv   a0, t2
    beqz t2, .Lra_ret
.Lra_cloop:
    lbu  t3, 0(t1)
    sb   t3, 0(a2)
    addi t1, t1, 1
    addi a2, a2, 1
    addi t2, t2, -1
    bnez t2, .Lra_cloop
.Lra_ret:
    ret
    .size att_read_attr, .-att_read_attr

/* att_write_error(u8 *rsp, u32 eff_cap, u8 req_op, u16 handle, u8 err_code) -> u32 len */
    .balign 4
    .type att_write_error, @function
att_write_error:
    li   t0, 5
    bltu a1, t0, .Lawe_zero
    li   t1, ATT_OP_ERROR_RSP
    sb   t1, 0(a0)
    sb   a2, 1(a0)
    sb   a3, 2(a0)
    srli t1, a3, 8
    sb   t1, 3(a0)
    sb   a4, 4(a0)
    li   a0, 5
    ret
.Lawe_zero:
    li   a0, 0
    ret
    .size att_write_error, .-att_write_error

/* ============================================================================
 * Public API:
 *   u32 mc_ble_handle_att(BleHost *h, const u8 *req, u32 req_len,
 *                         u8 *rsp, u32 rsp_cap) -> u32 rsp_len
 * ============================================================================ */
    .section .text.mc_ble_handle_att, "ax", @progbits
    .globl mc_ble_handle_att
    .balign 4
    .type mc_ble_handle_att, @function
mc_ble_handle_att:
    /* Stack layout (112 bytes):
     *   0..23   : val_buf[24]
     *   24..39  : uuid_buf[16]
     *   40..43  : local scratch
     *   44..111 : saved ra, s0..s11
     */
    beqz a2, .Latt_ret0
    addi sp, sp, -112
    sw   ra, 108(sp)
    sw   s0, 104(sp)
    sw   s1, 100(sp)
    sw   s2,  96(sp)
    sw   s3,  92(sp)
    sw   s4,  88(sp)
    sw   s5,  84(sp)
    sw   s6,  80(sp)
    sw   s7,  76(sp)
    sw   s8,  72(sp)
    sw   s9,  68(sp)
    sw   s10, 64(sp)
    sw   s11, 60(sp)

    mv   s0, a0                 /* h */
    mv   s1, a1                 /* req */
    mv   s2, a2                 /* req_len */
    mv   s3, a3                 /* rsp */
    /* eff_cap = min(h->mtu, rsp_cap) */
    lhu  s4, BLE_OFF_MTU(s0)
    bleu s4, a4, .Latt_cap_ok
    mv   s4, a4
.Latt_cap_ok:
    lbu  s5, 0(s1)              /* opcode */

    /* Dispatch opcode */
    li   t0, ATT_OP_EXCHANGE_MTU_REQ
    beq  s5, t0, .Latt_mtu
    li   t0, ATT_OP_FIND_INFO_REQ
    beq  s5, t0, .Latt_find_info
    li   t0, ATT_OP_FIND_BY_TV_REQ
    beq  s5, t0, .Latt_find_by_tv
    li   t0, ATT_OP_READ_BY_TYPE_REQ
    beq  s5, t0, .Latt_read_by_type
    li   t0, ATT_OP_READ_REQ
    beq  s5, t0, .Latt_read_req
    li   t0, ATT_OP_READ_BLOB_REQ
    beq  s5, t0, .Latt_read_blob
    li   t0, ATT_OP_READ_BY_GROUP_REQ
    beq  s5, t0, .Latt_read_by_group
    li   t0, ATT_OP_WRITE_REQ
    beq  s5, t0, .Latt_write
    li   t0, ATT_OP_WRITE_CMD
    beq  s5, t0, .Latt_write

    /* Commands (bit 6 set): never answered */
    andi t0, s5, 0x40
    bnez t0, .Latt_none

    /* Response / confirmation opcodes: silently ignore */
    li   t0, 0x1E
    beq  s5, t0, .Latt_none
    andi t0, s5, 1
    beqz t0, .Latt_unsupported
    li   t0, 0x19
    bleu s5, t0, .Latt_none

.Latt_unsupported:
    li   a3, 0
    li   a4, ATT_ERR_REQ_NOT_SUPP
    j    .Latt_send_err

/* --- EXCHANGE_MTU_REQ (0x02) --- */
.Latt_mtu:
    li   t0, 3
    bne  s2, t0, .Latt_err_inv_pdu0
    lbu  t0, 1(s1)
    lbu  t1, 2(s1)
    slli t1, t1, 8
    or   t0, t0, t1             /* client_mtu */
    li   t1, ATT_MTU_DEFAULT
    bgeu t0, t1, .Lmtu_min_ok
    mv   t0, t1
.Lmtu_min_ok:
    li   t1, ATT_MTU_MAX
    bleu t0, t1, .Lmtu_max_ok
    mv   t0, t1
.Lmtu_max_ok:
    sh   t0, BLE_OFF_MTU(s0)
    /* Reply [0x03, 251, 0] if rsp_cap >= 3 */
    li   t0, 3
    bltu s4, t0, .Latt_none
    li   t1, ATT_OP_EXCHANGE_MTU_RSP
    sb   t1, 0(s3)
    li   t1, ATT_MTU_MAX
    sb   t1, 1(s3)
    sb   zero, 2(s3)
    li   a0, 3
    j    .Latt_done

/* --- FIND_INFORMATION_REQ (0x04) --- */
.Latt_find_info:
    li   t0, 5
    bne  s2, t0, .Latt_err_inv_pdu0
    lbu  s6, 1(s1)
    lbu  t0, 2(s1)
    slli t0, t0, 8
    or   s6, s6, t0             /* start */
    lbu  s7, 3(s1)
    lbu  t0, 4(s1)
    slli t0, t0, 8
    or   s7, s7, t0             /* end */
    beqz s6, .Latt_err_inv_hdl_s6
    bgtu s6, s7, .Latt_err_inv_hdl_s6

    li   t0, ATT_LAST_HANDLE
    bleu s7, t0, .Lfi_end_ok
    mv   s7, t0
.Lfi_end_ok:
    li   s8, 0                  /* first uuid_len (0 = none) */
    li   s9, 2                  /* out_pos = 2 */
    mv   s10, s6                /* cur handle */
.Lfi_loop:
    bgtu s10, s7, .Lfi_finish
    mv   a0, s10
    addi a1, sp, 24
    call att_handle_uuid
    beqz a0, .Lfi_finish
    bnez s8, .Lfi_chk_fmt
    mv   s8, a0                 /* set format len */
.Lfi_chk_fmt:
    bne  a0, s8, .Lfi_finish
    /* check s9 + 2 + s8 <= eff_cap */
    addi t0, s9, 2
    add  t0, t0, s8
    bgtu t0, s4, .Lfi_finish
    /* append handle LE + uuid */
    add  t1, s3, s9
    sb   s10, 0(t1)
    srli t2, s10, 8
    sb   t2, 1(t1)
    addi a0, t1, 2
    addi a1, sp, 24
    mv   a2, s8
    call ble_copy
    addi s9, s9, 2
    add  s9, s9, s8
    addi s10, s10, 1
    j    .Lfi_loop

.Lfi_finish:
    beqz s8, .Latt_err_not_found_s6
    li   t0, 2
    beq  s9, t0, .Latt_none
    li   t0, ATT_OP_FIND_INFO_RSP
    sb   t0, 0(s3)
    li   t0, 2
    li   t1, 1                  /* format 1 = 16-bit */
    beq  s8, t0, .Lfi_fmt
    li   t1, 2                  /* format 2 = 128-bit */
.Lfi_fmt:
    sb   t1, 1(s3)
    mv   a0, s9
    j    .Latt_done

/* --- FIND_BY_TYPE_VALUE_REQ (0x06) --- */
.Latt_find_by_tv:
    li   t0, 7
    bltu s2, t0, .Latt_err_inv_pdu0
    lbu  s6, 1(s1)
    lbu  t0, 2(s1)
    slli t0, t0, 8
    or   s6, s6, t0             /* start */
    lbu  s7, 3(s1)
    lbu  t0, 4(s1)
    slli t0, t0, 8
    or   s7, s7, t0             /* end */
    beqz s6, .Latt_err_inv_hdl_s6
    bgtu s6, s7, .Latt_err_inv_hdl_s6

    li   t0, ATT_LAST_HANDLE
    bleu s7, t0, .Lfbtv_end_ok
    mv   s7, t0
.Lfbtv_end_ok:
    li   s9, 1                  /* out_pos = 1 */
    mv   s10, s6                /* cur handle */
    addi s11, s2, -7            /* target value len */
.Lfbtv_loop:
    bgtu s10, s7, .Lfbtv_finish
    mv   a0, s10
    addi a1, sp, 24
    call att_handle_uuid
    li   t0, 2
    bne  a0, t0, .Lfbtv_next
    /* compare 2-byte uuid at req+5..6 with sp+24..25 */
    addi a0, s1, 5
    addi a1, sp, 24
    li   a2, 2
    call ble_ct_eq
    beqz a0, .Lfbtv_next
    /* read value and compare with req+7.. */
    mv   a0, s0
    mv   a1, s10
    mv   a2, sp
    call att_read_attr
    bltz a0, .Lfbtv_next
    bne  a0, s11, .Lfbtv_next
    mv   a0, sp
    addi a1, s1, 7
    mv   a2, s11
    call ble_ct_eq
    beqz a0, .Lfbtv_next
    /* check room for 4 bytes */
    addi t0, s9, 4
    bgtu t0, s4, .Lfbtv_next
    mv   a0, s10
    call att_group_end
    add  t1, s3, s9
    sb   s10, 0(t1)
    srli t2, s10, 8
    sb   t2, 1(t1)
    sb   a0, 2(t1)
    srli t2, a0, 8
    sb   t2, 3(t1)
    addi s9, s9, 4
.Lfbtv_next:
    addi s10, s10, 1
    j    .Lfbtv_loop

.Lfbtv_finish:
    li   t0, 1
    beq  s9, t0, .Latt_err_not_found_s6
    li   t0, ATT_OP_FIND_BY_TV_RSP
    sb   t0, 0(s3)
    mv   a0, s9
    j    .Latt_done

/* --- READ_BY_GROUP_TYPE_REQ (0x10) --- */
.Latt_read_by_group:
    li   t0, 5
    bltu s2, t0, .Latt_err_inv_pdu0
    lbu  s6, 1(s1)
    lbu  t0, 2(s1)
    slli t0, t0, 8
    or   s6, s6, t0             /* start */
    lbu  s7, 3(s1)
    lbu  t0, 4(s1)
    slli t0, t0, 8
    or   s7, s7, t0             /* end */
    beqz s6, .Latt_err_inv_hdl_s6
    bgtu s6, s7, .Latt_err_inv_hdl_s6

    /* Validate UUID length == 2 or 16 */
    addi t0, s2, -5
    li   t1, 2
    beq  t0, t1, .Lrbg_chk_uuid
    li   t1, 16
    beq  t0, t1, .Lrbg_unsupp
    mv   a3, s6
    li   a4, ATT_ERR_INVALID_PDU
    j    .Latt_send_err
.Lrbg_chk_uuid:
    lbu  t0, 5(s1)
    lbu  t1, 6(s1)
    bnez t0, .Lrbg_unsupp
    li   t2, 0x28
    bne  t1, t2, .Lrbg_unsupp

    /* Iterate services {1, 6, 7} */
    la   s8, ble_services_tbl
    li   s9, 2                  /* out_pos = 2 */
    li   s10, 0                 /* elem_val_len (0 = none yet) */
    li   s11, 3                 /* 3 services */
.Lrbg_loop:
    beqz s11, .Lrbg_finish
    lhu  a1, 0(s8)              /* svc handle */
    lhu  a2, 2(s8)              /* group end */
    addi s8, s8, 4
    addi s11, s11, -1

    bltu a1, s6, .Lrbg_loop
    bgtu a1, s7, .Lrbg_loop

    /* Save handle, group_end around att_read_attr */
    sh   a1, 40(sp)
    sh   a2, 42(sp)
    mv   a0, s0
    /* a1 already = handle */
    mv   a2, sp
    call att_read_attr          /* a0 = val_len (2 or 16) */

    bnez s10, .Lrbg_same_sz
    mv   s10, a0
.Lrbg_same_sz:
    bne  a0, s10, .Lrbg_finish
    /* Check s9 + 4 + s10 <= eff_cap */
    addi t0, s9, 4
    add  t0, t0, s10
    bgtu t0, s4, .Lrbg_finish

    lhu  t1, 40(sp)             /* svc handle */
    lhu  t2, 42(sp)             /* group end */
    add  t3, s3, s9
    sb   t1, 0(t3)
    srli t4, t1, 8
    sb   t4, 1(t3)
    sb   t2, 2(t3)
    srli t4, t2, 8
    sb   t4, 3(t3)
    addi a0, t3, 4
    mv   a1, sp
    mv   a2, s10
    call ble_copy
    addi s9, s9, 4
    add  s9, s9, s10
    j    .Lrbg_loop

.Lrbg_finish:
    beqz s10, .Latt_err_not_found_s6
    li   t0, 2
    beq  s9, t0, .Latt_none
    li   t0, ATT_OP_READ_BY_GROUP_RSP
    sb   t0, 0(s3)
    addi t0, s10, 4
    sb   t0, 1(s3)
    mv   a0, s9
    j    .Latt_done

.Lrbg_unsupp:
    mv   a3, s6
    li   a4, ATT_ERR_UNSUPP_GROUP
    j    .Latt_send_err

/* --- READ_BY_TYPE_REQ (0x08) --- */
.Latt_read_by_type:
    li   t0, 5
    bltu s2, t0, .Latt_err_inv_pdu0
    lbu  s6, 1(s1)
    lbu  t0, 2(s1)
    slli t0, t0, 8
    or   s6, s6, t0             /* start */
    lbu  s7, 3(s1)
    lbu  t0, 4(s1)
    slli t0, t0, 8
    or   s7, s7, t0             /* end */
    beqz s6, .Latt_err_inv_hdl_s6
    bgtu s6, s7, .Latt_err_inv_hdl_s6

    /* req_uuid_len = req_len - 5; must be 2 or 16 */
    addi s11, s2, -5
    li   t0, 2
    beq  s11, t0, .Lrbt_ulen_ok
    li   t0, 16
    beq  s11, t0, .Lrbt_ulen_ok
    mv   a3, s6
    li   a4, ATT_ERR_INVALID_PDU
    j    .Latt_send_err
.Lrbt_ulen_ok:
    li   t0, ATT_LAST_HANDLE
    bleu s7, t0, .Lrbt_end_ok
    mv   s7, t0
.Lrbt_end_ok:
    li   s8, -1                 /* first_val_len (-1 = none yet) */
    li   s9, 2                  /* out_pos = 2 */
    mv   s10, s6                /* cur handle */
.Lrbt_loop:
    bgtu s10, s7, .Lrbt_finish
    mv   a0, s10
    addi a1, sp, 24
    call att_handle_uuid
    bne  a0, s11, .Lrbt_next
    addi a0, s1, 5
    addi a1, sp, 24
    mv   a2, s11
    call ble_ct_eq
    beqz a0, .Lrbt_next

    /* Matched UUID: read attribute */
    mv   a0, s0
    mv   a1, s10
    mv   a2, sp
    call att_read_attr
    bgez a0, .Lrbt_read_ok
    /* Error on read */
    bltz s8, .Lrbt_first_err    /* if first match, propagate error */
    j    .Lrbt_finish           /* else stop here */
.Lrbt_first_err:
    neg  a4, a0
    mv   a3, s10
    j    .Latt_send_err

.Lrbt_read_ok:
    bgez s8, .Lrbt_subseq
    /* First matching entry: kept = min(val_len, eff_cap - 4, 253) */
    mv   s8, a0                 /* record full val_len */
    addi t0, s4, -4
    bltz t0, .Latt_none
    mv   t1, a0
    bleu t1, t0, .Lrbt_k1
    mv   t1, t0
.Lrbt_k1:
    li   t2, 253
    bleu t1, t2, .Lrbt_k2
    mv   t1, t2
.Lrbt_k2:
    addi t2, t1, 2
    sb   t2, 1(s3)              /* length field = 2 + kept */
    sb   s10, 2(s3)
    srli t2, s10, 8
    sb   t2, 3(s3)
    addi a0, s3, 4
    mv   a1, sp
    mv   a2, t1
    sw   t1, 40(sp)
    call ble_copy
    lw   t1, 40(sp)
    addi s9, t1, 4
    j    .Lrbt_next

.Lrbt_subseq:
    /* Must have same full length AND fit wholly within eff_cap */
    bne  a0, s8, .Lrbt_finish
    addi t0, s9, 2
    add  t0, t0, s8
    bgtu t0, s4, .Lrbt_finish
    add  t1, s3, s9
    sb   s10, 0(t1)
    srli t2, s10, 8
    sb   t2, 1(t1)
    addi a0, t1, 2
    mv   a1, sp
    mv   a2, s8
    call ble_copy
    addi s9, s9, 2
    add  s9, s9, s8

.Lrbt_next:
    addi s10, s10, 1
    j    .Lrbt_loop

.Lrbt_finish:
    bltz s8, .Latt_err_not_found_s6
    li   t0, ATT_OP_READ_BY_TYPE_RSP
    sb   t0, 0(s3)
    mv   a0, s9
    j    .Latt_done

/* --- READ_REQ (0x0A) & READ_BLOB_REQ (0x0C) --- */
.Latt_read_req:
    li   t0, 3
    bne  s2, t0, .Latt_err_inv_pdu0
    li   s7, 0                  /* offset = 0 */
    j    .Latt_read_common
.Latt_read_blob:
    li   t0, 5
    bne  s2, t0, .Latt_err_inv_pdu0
    lbu  s7, 3(s1)
    lbu  t0, 4(s1)
    slli t0, t0, 8
    or   s7, s7, t0             /* offset */
.Latt_read_common:
    lbu  s6, 1(s1)
    lbu  t0, 2(s1)
    slli t0, t0, 8
    or   s6, s6, t0             /* handle */
    mv   a0, s0
    mv   a1, s6
    mv   a2, sp
    call att_read_attr
    bgez a0, .Lrc_ok
    neg  a4, a0
    mv   a3, s6
    j    .Latt_send_err
.Lrc_ok:
    bgtu s7, a0, .Lrc_inv_off
    sub  s8, a0, s7             /* rem = val_len - offset */
    addi t0, s4, -1             /* max copy = eff_cap - 1 */
    bltz t0, .Latt_none
    bleu s8, t0, .Lrc_len_ok
    mv   s8, t0
.Lrc_len_ok:
    addi t0, s5, 1              /* rsp_op = req_op + 1 (0x0B or 0x0D) */
    sb   t0, 0(s3)
    addi a0, s3, 1
    add  a1, sp, s7
    mv   a2, s8
    call ble_copy
    addi a0, s8, 1
    j    .Latt_done
.Lrc_inv_off:
    mv   a3, s6
    li   a4, ATT_ERR_INVALID_OFFSET
    j    .Latt_send_err

/* --- WRITE_REQ (0x12) & WRITE_CMD (0x52) --- */
.Latt_write:
    li   t0, 3
    bltu s2, t0, .Lwr_inv_pdu
    lbu  s6, 1(s1)
    lbu  t0, 2(s1)
    slli t0, t0, 8
    or   s6, s6, t0             /* handle */
    addi s7, s2, -3             /* val_len */
    addi s8, s1, 3              /* val_ptr */

    li   t0, 9
    beq  s6, t0, .Lwr_rx
    li   t0, 12
    beq  s6, t0, .Lwr_cccd
    beqz s6, .Lwr_inv_hdl
    li   t0, ATT_LAST_HANDLE
    bgtu s6, t0, .Lwr_inv_hdl
    li   a4, ATT_ERR_WRITE_NOT_PERM
    j    .Lwr_err

.Lwr_rx:
    lbu  t0, BLE_OFF_AUTH(s0)
    beqz t0, .Lwr_unauth
    li   t0, COMP_MAX_FRAME_SIZE
    bgtu s7, t0, .Lwr_inv_len
    addi a0, s0, BLE_OFF_RX_BUF
    mv   a1, s8
    mv   a2, s7
    call ble_copy
    sw   s7, BLE_OFF_RX_LEN(s0)
    j    .Lwr_ok

.Lwr_cccd:
    lbu  t0, BLE_OFF_AUTH(s0)
    beqz t0, .Lwr_unauth
    li   t0, 2
    bne  s7, t0, .Lwr_inv_len
    lbu  t0, 0(s8)
    lbu  t1, 1(s8)
    slli t1, t1, 8
    or   t0, t0, t1
    sh   t0, BLE_OFF_CCCD(s0)
    j    .Lwr_ok

.Lwr_ok:
    /* WRITE_CMD (0x52) never replies; WRITE_REQ (0x12) replies [0x13] */
    andi t0, s5, 0x40
    bnez t0, .Latt_none
    beqz s4, .Latt_none
    li   t0, ATT_OP_WRITE_RSP
    sb   t0, 0(s3)
    li   a0, 1
    j    .Latt_done

.Lwr_unauth:
    mv   a0, s0
    call att_refusal
    mv   a4, a0
    j    .Lwr_err
.Lwr_inv_len:
    li   a4, ATT_ERR_INVALID_LEN
    j    .Lwr_err
.Lwr_inv_hdl:
    li   a4, ATT_ERR_INVALID_HANDLE
    j    .Lwr_err
.Lwr_inv_pdu:
    li   s6, 0
    li   a4, ATT_ERR_INVALID_PDU
.Lwr_err:
    andi t0, s5, 0x40
    bnez t0, .Latt_none         /* commands NEVER get error response */
    mv   a3, s6
    j    .Latt_send_err

/* --- Shared Error Response Paths --- */
.Latt_err_inv_pdu0:
    li   a3, 0
    li   a4, ATT_ERR_INVALID_PDU
    j    .Latt_send_err
.Latt_err_inv_hdl_s6:
    mv   a3, s6
    li   a4, ATT_ERR_INVALID_HANDLE
    j    .Latt_send_err
.Latt_err_not_found_s6:
    mv   a3, s6
    li   a4, ATT_ERR_ATTR_NOT_FOUND
.Latt_send_err:
    mv   a0, s3
    mv   a1, s4
    mv   a2, s5
    /* a3 = handle, a4 = err_code */
    call att_write_error
    j    .Latt_done

.Latt_none:
    li   a0, 0
.Latt_done:
    lw   s11, 60(sp)
    lw   s10, 64(sp)
    lw   s9,  68(sp)
    lw   s8,  72(sp)
    lw   s7,  76(sp)
    lw   s6,  80(sp)
    lw   s5,  84(sp)
    lw   s4,  88(sp)
    lw   s3,  92(sp)
    lw   s2,  96(sp)
    lw   s1, 100(sp)
    lw   s0, 104(sp)
    lw   ra, 108(sp)
    addi sp, sp, 112
    ret
.Latt_ret0:
    li   a0, 0
    ret
    .size mc_ble_handle_att, .-mc_ble_handle_att

/* ============================================================================
 * Public API:
 *   u32 mc_ble_build_notify(const BleHost *h, const u8 *data, u32 len,
 *                           u8 *out, u32 cap) -> u32 out_len
 * Builds ATT Handle Value Notification (0x1B) for NUS TX (handle 11) if
 * link is authenticated and TX CCCD bit 0 is set.
 * ============================================================================ */
    .section .text.mc_ble_build_notify, "ax", @progbits
    .globl mc_ble_build_notify
    .balign 4
    .type mc_ble_build_notify, @function
mc_ble_build_notify:
    lbu  t0, BLE_OFF_AUTH(a0)
    beqz t0, .Lbn_zero
    lhu  t0, BLE_OFF_CCCD(a0)
    andi t0, t0, 1
    beqz t0, .Lbn_zero

    lhu  t0, BLE_OFF_MTU(a0)
    bleu t0, a4, .Lbn_cap_ok
    mv   t0, a4
.Lbn_cap_ok:
    li   t1, 3
    bltu t0, t1, .Lbn_zero
    addi t0, t0, -3             /* max payload */
    bleu a2, t0, .Lbn_len_ok
    mv   a2, t0
.Lbn_len_ok:
    li   t1, ATT_OP_HANDLE_VALUE_NTF
    sb   t1, 0(a3)
    li   t1, 11                 /* TX handle */
    sb   t1, 1(a3)
    sb   zero, 2(a3)
    addi t2, a3, 3
    mv   t3, a2
.Lbn_copy:
    beqz t3, .Lbn_done
    lbu  t4, 0(a1)
    sb   t4, 0(t2)
    addi a1, a1, 1
    addi t2, t2, 1
    addi t3, t3, -1
    j    .Lbn_copy
.Lbn_done:
    addi a0, a2, 3
    ret
.Lbn_zero:
    li   a0, 0
    ret
    .size mc_ble_build_notify, .-mc_ble_build_notify

/* ============================================================================
 * Public API:
 *   u32 mc_ble_add_bond(BleHost *h, u8 addr_type, const u8 *addr6_air,
 *                       const u8 *ltk16, const u8 *irk16) -> u32 slot_idx
 * 4-slot LRU bond table (BLE_MAX_BONDS = 4). Replaces same peer or evicts slot 0.
 * ============================================================================ */
