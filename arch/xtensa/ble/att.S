/* ============================================================================
 * MeshCore Pure Assembly — Xtensa LX7 (ESP32-S3, Windowed ABI)
 * BLE ATT/GATT Server (Nordic UART Service) + SMP LESC Passkey Pairing
 *   + 4-Slot Bond Table with IRK RPA Resolution + Exponential Lockout Backoff
 *
 * Compatible with BOTH qemu-xtensa-static (-cpu dc232b) AND ESP32-S3 silicon.
 * ZERO muluh/mulsh/quou/remu instructions!
 *
 * Public API:
 *   void mc_ble_init(BleHost *h, const u8 *addr6, u32 passkey)
 *   void mc_ble_set_peer_addr(BleHost *h, u8 kind, const u8 *addr6_air)
 *   u32  mc_ble_handle_att(BleHost *h, const u8 *req, u32 req_len,
 *                          u8 *rsp, u32 rsp_cap)
 *   u32  mc_ble_build_notify(const BleHost *h, const u8 *data, u32 len,
 *                            u8 *out, u32 out_cap)
 *   i32  mc_ble_match_rpa(const BleHost *h, const u8 *addr6_air)
 *   void mc_ble_bond_store(BleHost *h, u8 kind, const u8 *addr6_air,
 *                          const u8 *ltk16, const u8 *irk16)
 *   u32  mc_ble_handle_smp(BleHost *h, u32 now_ms, const u8 *req, u32 req_len,
 *                          u8 *rsp, u32 rsp_cap)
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

.Lble_default_name:
    .ascii "ommesh-fw"
    .equ BLE_DEFAULT_NAME_LEN, . - .Lble_default_name

/* Nordic UART Service UUIDs (128-bit LE air order: 6E400001/2/3-B5A3-F393-E0A9-E50E24DCCA9E) */
.Lnus_svc_uuid:
    .byte 0x9E, 0xCA, 0xDC, 0x24, 0x0E, 0xE5, 0xA9, 0xE0
    .byte 0x93, 0xF3, 0xA3, 0xB5, 0x01, 0x00, 0x40, 0x6E
.Lnus_rx_uuid:
    .byte 0x9E, 0xCA, 0xDC, 0x24, 0x0E, 0xE5, 0xA9, 0xE0
    .byte 0x93, 0xF3, 0xA3, 0xB5, 0x02, 0x00, 0x40, 0x6E
.Lnus_tx_uuid:
    .byte 0x9E, 0xCA, 0xDC, 0x24, 0x0E, 0xE5, 0xA9, 0xE0
    .byte 0x93, 0xF3, 0xA3, 0xB5, 0x03, 0x00, 0x40, 0x6E

.Lgap_svc_uuid:
    .byte 0x00, 0x18
.Lgatt_svc_uuid:
    .byte 0x01, 0x18

/* Static characteristic declaration values */
.Lchar_name_val:
    .byte 0x02, 0x03, 0x00, 0x00, 0x2A
.Lchar_app_val:
    .byte 0x02, 0x05, 0x00, 0x01, 0x2A
.Lchar_rx_val:
    .byte 0x0C, 0x09, 0x00
    .byte 0x9E, 0xCA, 0xDC, 0x24, 0x0E, 0xE5, 0xA9, 0xE0
    .byte 0x93, 0xF3, 0xA3, 0xB5, 0x02, 0x00, 0x40, 0x6E
.Lchar_tx_val:
    .byte 0x12, 0x0B, 0x00
    .byte 0x9E, 0xCA, 0xDC, 0x24, 0x0E, 0xE5, 0xA9, 0xE0
    .byte 0x93, 0xF3, 0xA3, 0xB5, 0x03, 0x00, 0x40, 0x6E

.Lzero16:
    .fill 16, 1, 0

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
 * INTERNAL HELPERS
 * ============================================================================ */

/* void mc_ble_as_memcpy(u8 *dst=a2, const u8 *src=a3, u32 len=a4) */
    .align 4
    .global mc_ble_as_memcpy
    .type mc_ble_as_memcpy, @function
mc_ble_as_memcpy:
    entry   sp, 32
.Las_mc_loop:
    beqz    a4, .Las_mc_done
    l8ui    a5, a3, 0
    s8i     a5, a2, 0
    addi    a2, a2, 1
    addi    a3, a3, 1
    addi    a4, a4, -1
    j       .Las_mc_loop
.Las_mc_done:
    retw.n

/* void mc_ble_as_rev_copy(u8 *dst=a2, const u8 *src=a3, u32 len=a4)
 * Copies len bytes in reverse order. dst must not overlap src. */
    .align 4
    .global mc_ble_as_rev_copy
    .type mc_ble_as_rev_copy, @function
mc_ble_as_rev_copy:
    entry   sp, 32
    beqz    a4, .Las_rc_done
    add     a3, a3, a4
    addi    a3, a3, -1
.Las_rc_loop:
    l8ui    a5, a3, 0
    s8i     a5, a2, 0
    addi    a2, a2, 1
    addi    a3, a3, -1
    addi    a4, a4, -1
    bnez    a4, .Las_rc_loop
.Las_rc_done:
    retw.n

/* u32 mc_ble_as_memeq(const u8 *a=a2, const u8 *b=a3, u32 len=a4) -> 1 eq, 0 neq */
    .align 4
    .global mc_ble_as_memeq
    .type mc_ble_as_memeq, @function
mc_ble_as_memeq:
    entry   sp, 32
    movi    a5, 0
.Las_eq_loop:
    beqz    a4, .Las_eq_done
    l8ui    a6, a2, 0
    l8ui    a7, a3, 0
    xor     a6, a6, a7
    or      a5, a5, a6
    addi    a2, a2, 1
    addi    a3, a3, 1
    addi    a4, a4, -1
    j       .Las_eq_loop
.Las_eq_done:
    neg     a6, a5
    or      a5, a5, a6
    srli    a5, a5, 31
    movi    a2, 1
    sub     a2, a2, a5
    retw.n

/* void mc_ble_as_rand_bytes(BleHost *h=a2, u8 *dst=a3, u32 len=a4)
 * Xorshift32 PRNG seeded in mc_ble_init. */
    .align 4
    .global mc_ble_as_rand_bytes
    .type mc_ble_as_rand_bytes, @function
mc_ble_as_rand_bytes:
    entry   sp, 32
    l32i    a5, a2, BLE_OFF_PRNG
    bnez    a5, .Las_rb_loop
    movi    a5, 0x2545F491
.Las_rb_loop:
    beqz    a4, .Las_rb_done
    slli    a6, a5, 13
    xor     a5, a5, a6
    srli    a6, a5, 17
    xor     a5, a5, a6
    slli    a6, a5, 5
    xor     a5, a5, a6
    srli    a6, a5, 8
    s8i     a6, a3, 0
    addi    a3, a3, 1
    addi    a4, a4, -1
    j       .Las_rb_loop
.Las_rb_done:
    s32i    a5, a2, BLE_OFF_PRNG
    retw.n

/* ============================================================================
 * HOST INITIALIZATION & PEER/BOND MANAGEMENT
 * ============================================================================ */

/* ----------------------------------------------------------------------------
 * void mc_ble_init(BleHost *h, const u8 *addr6, u32 passkey)
 *   a2 = h, a3 = addr6 (6B air order), a4 = passkey (0..999999)
 * ---------------------------------------------------------------------------- */
    .global mc_ble_init
    .align 4
    .type mc_ble_init, @function
mc_ble_init:
    entry   sp, 32

    /* Zero entire BleHost struct (640B = 160 words) */
    mov     a5, a2
    movi    a6, 0
    movi    a7, BLE_HOST_SIZE / 4
.Linit_zero:
    s32i    a6, a5, 0
    addi    a5, a5, 4
    addi    a7, a7, -1
    bnez    a7, .Linit_zero

    /* Copy local_addr[0..5] */
    mov     a10, a2
    mov     a11, a3
    movi    a12, 6
    call8   mc_ble_as_memcpy

    /* local_addr_type = 1 (static random), peer_addr_type = 1 */
    movi    a8, 1
    s8i     a8, a2, BLE_OFF_LOCAL_TYPE
    s8i     a8, a2, BLE_OFF_PEER_TYPE

    /* Default MTU = 23 */
    movi    a8, ATT_MTU_DEFAULT
    s16i    a8, a2, BLE_OFF_MTU

    /* Store passkey */
    s32i    a4, a2, BLE_OFF_PASSKEY

    /* Seed PRNG deterministically from addr6 + passkey */
    l8ui    a8, a3, 0
    l8ui    a9, a3, 1
    slli    a9, a9, 8
    or      a8, a8, a9
    l8ui    a9, a3, 2
    slli    a9, a9, 16
    or      a8, a8, a9
    l8ui    a9, a3, 3
    slli    a9, a9, 24
    or      a8, a8, a9
    movi    a9, 0x2545F491
    xor     a8, a8, a9
    xor     a8, a8, a4
    bnez    a8, .Linit_seed_ok
    movi    a8, 0x9E3779B9
.Linit_seed_ok:
    s32i    a8, a2, BLE_OFF_PRNG

    /* Default Device Name = "ommesh-fw" (9B) */
    movi    a8, BLE_DEFAULT_NAME_LEN
    s8i     a8, a2, BLE_OFF_NAME_LEN
    addi    a10, a2, BLE_OFF_NAME
    movi    a11, .Lble_default_name
    movi    a12, BLE_DEFAULT_NAME_LEN
    call8   mc_ble_as_memcpy

    retw.n
    .size mc_ble_init, .-mc_ble_init

/* ----------------------------------------------------------------------------
 * i32 mc_ble_match_rpa(const BleHost *h, const u8 *addr6_air)
 *   a2 = h, a3 = addr6_air (6B)
 *   Checks all valid bond slots (0..3) by direct address match OR RPA resolution
 *   via mc_ble_rpa_resolves(bond.irk, addr6_air).
 *   Returns bond index 0..3 on match, or -1 if none matched.
 * ---------------------------------------------------------------------------- */
    .global mc_ble_match_rpa
    .align 4
    .type mc_ble_match_rpa, @function
mc_ble_match_rpa:
    entry   sp, 32

    movi    a4, 0                   /* slot index 0..3 */
    ADD_OFF a5, a2, BLE_OFF_BONDS   /* slot ptr */
    movi    a6, BLE_MAX_BONDS

.Lmrpa_loop:
    bgeu    a4, a6, .Lmrpa_none
    l8ui    a8, a5, BLE_BOND_VALID
    beqz    a8, .Lmrpa_next

    /* 1. Direct 6-byte address match */
    addi    a10, a5, BLE_BOND_ADDR
    mov     a11, a3
    movi    a12, 6
    call8   mc_ble_as_memeq
    bnez    a10, .Lmrpa_found

    /* 2. Check if slot.irk is non-zero; if so, try mc_ble_rpa_resolves */
    addi    a10, a5, BLE_BOND_IRK
    movi    a11, .Lzero16
    movi    a12, 16
    call8   mc_ble_as_memeq
    bnez    a10, .Lmrpa_next        /* irk is all-zero -> skip */

    addi    a10, a5, BLE_BOND_IRK
    mov     a11, a3
    call8   mc_ble_rpa_resolves
    bnez    a10, .Lmrpa_found

.Lmrpa_next:
    addi    a5, a5, BLE_BOND_STRIDE
    addi    a4, a4, 1
    j       .Lmrpa_loop

.Lmrpa_found:
    mov     a2, a4
    retw.n

.Lmrpa_none:
    movi    a2, -1
    retw.n
    .size mc_ble_match_rpa, .-mc_ble_match_rpa

/* ----------------------------------------------------------------------------
 * void mc_ble_set_peer_addr(BleHost *h, u8 kind, const u8 *addr6_air)
 *   a2 = h, a3 = kind (0=public, 1=random), a4 = addr6_air (6B)
 *   Sets connected peer address and checks bond table to set h->keyed.
 * ---------------------------------------------------------------------------- */
    .global mc_ble_set_peer_addr
    .align 4
    .type mc_ble_set_peer_addr, @function
mc_ble_set_peer_addr:
    entry   sp, 32

    extui   a3, a3, 0, 1
    s8i     a3, a2, BLE_OFF_PEER_TYPE
    addi    a10, a2, BLE_OFF_PEER_ADDR
    mov     a11, a4
    movi    a12, 6
    call8   mc_ble_as_memcpy

    /* Check bond match */
    mov     a10, a2
    mov     a11, a4
    call8   mc_ble_match_rpa
    movi    a8, 0
    bltz    a10, .Lspa_not_keyed
    movi    a8, 1
.Lspa_not_keyed:
    s8i     a8, a2, BLE_OFF_KEYED
    retw.n
    .size mc_ble_set_peer_addr, .-mc_ble_set_peer_addr

/* ----------------------------------------------------------------------------
 * void mc_ble_bond_store(BleHost *h, u8 kind, const u8 *addr6_air,
 *                        const u8 *ltk16, const u8 *irk16)
 *   a2 = h, a3 = kind, a4 = addr6_air, a5 = ltk16, a6 = irk16
 *   Updates matching peer slot in place (by addr, non-zero IRK, or LTK);
 *   otherwise appends, evicting oldest slot 0 when full (4 bonds max).
 * ---------------------------------------------------------------------------- */
    .global mc_ble_bond_store
    .align 4
    .type mc_ble_bond_store, @function
mc_ble_bond_store:
    entry   sp, 64

    /* Save args across search; use a7 for slot ptr, sp+0 for loop idx, sp+4 for is_irk_zero */
    mov     a10, a6
    movi    a11, .Lzero16
    movi    a12, 16
    call8   mc_ble_as_memeq
    s32i    a10, sp, 4              /* 1 if incoming irk is all zero */

    ADD_OFF a7, a2, BLE_OFF_BONDS
    movi    a8, 0
    s32i    a8, sp, 0

.Lbs_search:
    l32i    a8, sp, 0
    movi    a9, BLE_MAX_BONDS
    bgeu    a8, a9, .Lbs_not_found
    l8ui    a9, a7, BLE_BOND_VALID
    beqz    a9, .Lbs_write_slot     /* first empty slot! */

    /* Match 1: same kind && addr */
    l8ui    a9, a7, BLE_BOND_KIND
    bne     a9, a3, .Lbs_chk_irk
    addi    a10, a7, BLE_BOND_ADDR
    mov     a11, a4
    movi    a12, 6
    call8   mc_ble_as_memeq
    bnez    a10, .Lbs_write_slot

.Lbs_chk_irk:
    /* Match 2: non-zero incoming IRK == slot.irk */
    l32i    a9, sp, 4
    bnez    a9, .Lbs_chk_ltk
    addi    a10, a7, BLE_BOND_IRK
    mov     a11, a6
    movi    a12, 16
    call8   mc_ble_as_memeq
    bnez    a10, .Lbs_write_slot

.Lbs_chk_ltk:
    /* Match 3: same LTK (updates freshly paired bond with ID_INFO/ID_ADDR) */
    addi    a10, a7, BLE_BOND_LTK
    mov     a11, a5
    movi    a12, 16
    call8   mc_ble_as_memeq
    bnez    a10, .Lbs_write_slot

    addi    a7, a7, BLE_BOND_STRIDE
    l32i    a8, sp, 0
    addi    a8, a8, 1
    s32i    a8, sp, 0
    j       .Lbs_search

.Lbs_not_found:
    /* Table full (4 bonds): evict oldest slot 0 (shift slots 1..3 -> 0..2) */
    ADD_OFF a10, a2, BLE_OFF_BONDS
    ADD_OFF a11, a2, BLE_OFF_BONDS + BLE_BOND_STRIDE
    movi    a12, (BLE_MAX_BONDS - 1) * BLE_BOND_STRIDE
    call8   mc_ble_as_memcpy

    ADD_OFF a7, a2, BLE_OFF_BONDS + (BLE_MAX_BONDS - 1) * BLE_BOND_STRIDE

.Lbs_write_slot:
    l8ui    a8, a7, BLE_BOND_VALID
    bnez    a8, .Lbs_overwrite
    /* New slot occupied: increment bond_count (capped at BLE_MAX_BONDS) */
    l8ui    a8, a2, BLE_OFF_BOND_COUNT
    movi    a9, BLE_MAX_BONDS
    bgeu    a8, a9, .Lbs_overwrite
    addi    a8, a8, 1
    s8i     a8, a2, BLE_OFF_BOND_COUNT

.Lbs_overwrite:
    movi    a8, 1
    s8i     a8, a7, BLE_BOND_VALID
    extui   a8, a3, 0, 1
    s8i     a8, a7, BLE_BOND_KIND
    movi    a8, 3                   /* authenticated | bonded */
    s32i    a8, a7, BLE_BOND_FLAGS

    addi    a10, a7, BLE_BOND_ADDR
    mov     a11, a4
    movi    a12, 6
    call8   mc_ble_as_memcpy

    addi    a10, a7, BLE_BOND_LTK
    mov     a11, a5
    movi    a12, 16
    call8   mc_ble_as_memcpy

    addi    a10, a7, BLE_BOND_IRK
    mov     a11, a6
    movi    a12, 16
    call8   mc_ble_as_memcpy

    retw.n
    .size mc_ble_bond_store, .-mc_ble_bond_store

/* ============================================================================
 * ATT / GATT SERVER (GAP, GATT, Nordic UART Service 6E400001-...)
 * ============================================================================ */

/* u32 .Latt_handle_uuid(u32 handle=a2, u8 *out_uuid=a3) -> 0, 2, or 16 */
    .align 4
.Latt_handle_uuid:
    entry   sp, 32

    beqi    a2, 1, .Lhu_prim
    beqi    a2, 6, .Lhu_prim
    beqi    a2, 7, .Lhu_prim
    beqi    a2, 2, .Lhu_char
    beqi    a2, 4, .Lhu_char
    beqi    a2, 8, .Lhu_char
    beqi    a2, 10, .Lhu_char
    beqi    a2, 3, .Lhu_name
    beqi    a2, 5, .Lhu_app
    movi    a8, 9
    beq     a2, a8, .Lhu_rx
    movi    a8, 11
    beq     a2, a8, .Lhu_tx
    beqi    a2, 12, .Lhu_cccd
    movi    a2, 0
    retw.n

.Lhu_prim:
    movi    a8, 0x00
    s8i     a8, a3, 0
    movi    a8, 0x28
    s8i     a8, a3, 1
    movi    a2, 2
    retw.n

.Lhu_char:
    movi    a8, 0x03
    s8i     a8, a3, 0
    movi    a8, 0x28
    s8i     a8, a3, 1
    movi    a2, 2
    retw.n

.Lhu_name:
    movi    a8, 0x00
    s8i     a8, a3, 0
    movi    a8, 0x2A
    s8i     a8, a3, 1
    movi    a2, 2
    retw.n

.Lhu_app:
    movi    a8, 0x01
    s8i     a8, a3, 0
    movi    a8, 0x2A
    s8i     a8, a3, 1
    movi    a2, 2
    retw.n

.Lhu_cccd:
    movi    a8, 0x02
    s8i     a8, a3, 0
    movi    a8, 0x29
    s8i     a8, a3, 1
    movi    a2, 2
    retw.n

.Lhu_rx:
    mov     a10, a3
    movi    a11, .Lnus_rx_uuid
    movi    a12, 16
    call8   mc_ble_as_memcpy
    movi    a2, 16
    retw.n

.Lhu_tx:
    mov     a10, a3
    movi    a11, .Lnus_tx_uuid
    movi    a12, 16
    call8   mc_ble_as_memcpy
    movi    a2, 16
    retw.n

/* i32 .Latt_read_attr(const BleHost *h=a2, u32 handle=a3, u8 *out=a4)
 * Returns >= 0 value length, or negative ATT error code (-0x01..-0x0F). */
    .align 4
.Latt_read_attr:
    entry   sp, 32

    beqi    a3, 1, .Lra_gap
    beqi    a3, 2, .Lra_cname
    beqi    a3, 3, .Lra_name
    beqi    a3, 4, .Lra_capp
    beqi    a3, 5, .Lra_app
    beqi    a3, 6, .Lra_gatt
    beqi    a3, 7, .Lra_nus
    beqi    a3, 8, .Lra_crx
    movi    a8, 9
    beq     a3, a8, .Lra_rx_err
    beqi    a3, 10, .Lra_ctx
    movi    a8, 11
    beq     a3, a8, .Lra_tx
    beqi    a3, 12, .Lra_cccd
    movi    a2, -ATT_ERR_INVALID_HANDLE
    retw.n

.Lra_gap:
    movi    a8, 0x00
    s8i     a8, a4, 0
    movi    a8, 0x18
    s8i     a8, a4, 1
    movi    a2, 2
    retw.n

.Lra_cname:
    mov     a10, a4
    movi    a11, .Lchar_name_val
    movi    a12, 5
    call8   mc_ble_as_memcpy
    movi    a2, 5
    retw.n

.Lra_name:
    l8ui    a5, a2, BLE_OFF_NAME_LEN
    mov     a10, a4
    addi    a11, a2, BLE_OFF_NAME
    mov     a12, a5
    call8   mc_ble_as_memcpy
    mov     a2, a5
    retw.n

.Lra_capp:
    mov     a10, a4
    movi    a11, .Lchar_app_val
    movi    a12, 5
    call8   mc_ble_as_memcpy
    movi    a2, 5
    retw.n

.Lra_app:
    movi    a8, 0
    s8i     a8, a4, 0
    s8i     a8, a4, 1
    movi    a2, 2
    retw.n

.Lra_gatt:
    movi    a8, 0x01
    s8i     a8, a4, 0
    movi    a8, 0x18
    s8i     a8, a4, 1
    movi    a2, 2
    retw.n

.Lra_nus:
    mov     a10, a4
    movi    a11, .Lnus_svc_uuid
    movi    a12, 16
    call8   mc_ble_as_memcpy
    movi    a2, 16
    retw.n

.Lra_crx:
    mov     a10, a4
    movi    a11, .Lchar_rx_val
    movi    a12, 19
    call8   mc_ble_as_memcpy
    movi    a2, 19
    retw.n

.Lra_rx_err:
    movi    a2, -ATT_ERR_READ_NOT_PERM
    retw.n

.Lra_ctx:
    mov     a10, a4
    movi    a11, .Lchar_tx_val
    movi    a12, 19
    call8   mc_ble_as_memcpy
    movi    a2, 19
    retw.n

.Lra_tx:
    l8ui    a8, a2, BLE_OFF_AUTH
    beqz    a8, .Lra_tx_refuse
    movi    a2, 0                   /* empty value when authenticated */
    retw.n
.Lra_tx_refuse:
    l8ui    a8, a2, BLE_OFF_KEYED
    beqz    a8, .Lra_tx_noauth
    movi    a2, -ATT_ERR_INSUFF_ENC
    retw.n
.Lra_tx_noauth:
    movi    a2, -ATT_ERR_INSUFF_AUTH
    retw.n

.Lra_cccd:
    l16ui   a8, a2, BLE_OFF_CCCD
    s8i     a8, a4, 0
    srli    a8, a8, 8
    s8i     a8, a4, 1
    movi    a2, 2
    retw.n

/* ----------------------------------------------------------------------------
 * u32 mc_ble_handle_att(BleHost *h, const u8 *req, u32 req_len,
 *                       u8 *rsp, u32 rsp_cap)
 *   a2 = h, a3 = req, a4 = req_len, a5 = rsp, a6 = rsp_cap
 *   Returns response PDU length (0 if no reply).
 * Locals (80B):
 *   sp+0  : tmp_uuid[16]
 *   sp+16 : tmp_val[24]
 *   sp+40 : eff_mtu (u32)
 *   sp+44 : start_h (u32)
 *   sp+48 : end_h (u32)
 *   sp+52 : rsp_pos (u32)
 *   sp+56 : cur_h (u32)
 *   sp+60 : first_sz (i32)
 *   sp+64 : opcode (u32)
 * Frame: 80 + 32 = 112.
 * ---------------------------------------------------------------------------- */
    .global mc_ble_handle_att
    .align 4
    .type mc_ble_handle_att, @function
mc_ble_handle_att:
    entry   sp, 112

    beqz    a4, .Latt_silent

    /* eff_mtu = min(h->mtu, rsp_cap) */
    l16ui   a7, a2, BLE_OFF_MTU
    bltu    a7, a6, .Latt_mtu_ok
    mov     a7, a6
.Latt_mtu_ok:
    s32i    a7, sp, 40              /* eff_mtu */

    l8ui    a7, a3, 0               /* opcode */
    s32i    a7, sp, 64

    beqi    a7, ATT_OP_EXCHANGE_MTU_REQ, .Latt_mtu
    beqi    a7, ATT_OP_FIND_BY_TYPE_REQ, .Latt_find_type
    beqi    a7, ATT_OP_READ_BY_GROUP_REQ, .Latt_rbg
    beqi    a7, ATT_OP_READ_BY_TYPE_REQ, .Latt_rbt
    beqi    a7, ATT_OP_FIND_INFO_REQ, .Latt_find_info
    beqi    a7, ATT_OP_READ_REQ, .Latt_read
    beqi    a7, ATT_OP_READ_BLOB_REQ, .Latt_read_blob
    movi    a8, ATT_OP_WRITE_REQ
    beq     a7, a8, .Latt_write
    movi    a8, ATT_OP_WRITE_CMD
    beq     a7, a8, .Latt_write

    /* Unknown opcode: silent if command (bit 6 set), else REQUEST_NOT_SUPPORTED */
    bbsi    a7, 6, .Latt_silent
    movi    a8, 0
    movi    a9, ATT_ERR_REQ_NOT_SUPP
    j       .Latt_send_err

/* --- EXCHANGE_MTU_REQ (0x02) --- */
.Latt_mtu:
    movi    a8, 3
    beq     a4, a8, .Latt_mtu_len_ok
    movi    a8, 0
    movi    a9, ATT_ERR_INVALID_PDU
    j       .Latt_send_err
.Latt_mtu_len_ok:
    l8ui    a8, a3, 1
    l8ui    a9, a3, 2
    slli    a9, a9, 8
    or      a8, a8, a9              /* client_mtu */
    movi    a9, ATT_MTU_DEFAULT
    bgeu    a8, a9, .Latt_mtu_min_ok
    mov     a8, a9
.Latt_mtu_min_ok:
    movi    a9, ATT_MTU_MAX
    bltu    a8, a9, .Latt_mtu_max_ok
    mov     a8, a9
.Latt_mtu_max_ok:
    s16i    a8, a2, BLE_OFF_MTU
    movi    a8, 3
    bltu    a6, a8, .Latt_silent
    movi    a8, ATT_OP_EXCHANGE_MTU_RSP
    s8i     a8, a5, 0
    movi    a8, ATT_MTU_MAX
    s8i     a8, a5, 1
    movi    a8, 0
    s8i     a8, a5, 2
    movi    a2, 3
    retw.n

/* --- FIND_BY_TYPE_VALUE_REQ (0x06) --- */
.Latt_find_type:
    movi    a8, 7
    bgeu    a4, a8, .Latt_fbt_hdr
    movi    a8, 0
    movi    a9, ATT_ERR_INVALID_PDU
    j       .Latt_send_err
.Latt_fbt_hdr:
    l8ui    a8, a3, 1
    l8ui    a9, a3, 2
    slli    a9, a9, 8
    or      a8, a8, a9              /* start */
    l8ui    a9, a3, 3
    l8ui    a10, a3, 4
    slli    a10, a10, 8
    or      a9, a9, a10             /* end */
    beqz    a8, .Latt_fbt_badh
    bltu    a9, a8, .Latt_fbt_badh
    s32i    a8, sp, 44              /* start */
    s32i    a9, sp, 48              /* end */
    /* Only Primary Service (0x2800) attribute type can match */
    l8ui    a10, a3, 5
    bnez    a10, .Latt_fbt_nf
    l8ui    a10, a3, 6
    movi    a11, 0x28
    bne     a10, a11, .Latt_fbt_nf
    addi    a10, a4, -7             /* val_len */
    beqi    a10, 2, .Latt_fbt_u16
    movi    a11, 16
    beq     a10, a11, .Latt_fbt_u128
    j       .Latt_fbt_nf
.Latt_fbt_badh:
    movi    a9, ATT_ERR_INVALID_HANDLE
    j       .Latt_send_err
.Latt_fbt_u16:
    l8ui    a10, a3, 7
    l8ui    a11, a3, 8
    movi    a12, 0x18
    bne     a11, a12, .Latt_fbt_nf
    beqi    a10, 0x00, .Latt_fbt_gap
    beqi    a10, 0x01, .Latt_fbt_gatt
    j       .Latt_fbt_nf
.Latt_fbt_gap:
    /* Service 1: handle=1, end=5 */
    movi    a10, 1
    bltu    a10, a8, .Latt_fbt_nf
    bltu    a9, a10, .Latt_fbt_nf
    movi    a11, 5
    j       .Latt_fbt_emit
.Latt_fbt_gatt:
    /* Service 6: handle=6, end=6 */
    movi    a10, 6
    bltu    a10, a8, .Latt_fbt_nf
    bltu    a9, a10, .Latt_fbt_nf
    movi    a11, 6
    j       .Latt_fbt_emit
.Latt_fbt_u128:
    /* Service 7: handle=7, end=0xFFFF, UUID=NUS */
    movi    a10, 7
    bltu    a10, a8, .Latt_fbt_nf
    bltu    a9, a10, .Latt_fbt_nf
    addi    a10, a3, 7
    movi    a11, .Lnus_svc_uuid
    movi    a12, 16
    call8   mc_ble_as_memeq
    beqz    a10, .Latt_fbt_nf
    movi    a10, 7
    movi    a11, 0xFFFF
.Latt_fbt_emit:
    l32i    a12, sp, 40             /* eff_mtu */
    bltui   a12, 5, .Latt_silent
    movi    a12, ATT_OP_FIND_BY_TYPE_RSP
    s8i     a12, a5, 0
    s8i     a10, a5, 1
    srli    a12, a10, 8
    s8i     a12, a5, 2
    s8i     a11, a5, 3
    srli    a12, a11, 8
    s8i     a12, a5, 4
    movi    a2, 5
    retw.n
.Latt_fbt_nf:
    l32i    a8, sp, 44
    movi    a9, ATT_ERR_ATTR_NOT_FOUND
    j       .Latt_send_err

/* --- READ_BY_GROUP_TYPE_REQ (0x10) --- */
.Latt_rbg:
    movi    a8, 5
    bgeu    a4, a8, .Latt_rbg_hdr
    movi    a8, 0
    movi    a9, ATT_ERR_INVALID_PDU
    j       .Latt_send_err
.Latt_rbg_hdr:
    l8ui    a8, a3, 1
    l8ui    a9, a3, 2
    slli    a9, a9, 8
    or      a8, a8, a9              /* start */
    l8ui    a9, a3, 3
    l8ui    a10, a3, 4
    slli    a10, a10, 8
    or      a9, a9, a10             /* end */
    beqz    a8, .Latt_rbg_badh
    bltu    a9, a8, .Latt_rbg_badh
    s32i    a8, sp, 44              /* start */
    s32i    a9, sp, 48              /* end */

    /* UUID len must be 2 (req_len==7) or 16 (req_len==21) */
    addi    a10, a4, -5
    beqi    a10, 2, .Latt_rbg_chk_uuid
    beqi    a10, 16, .Latt_rbg_unsupp
    movi    a9, ATT_ERR_INVALID_PDU
    j       .Latt_send_err
.Latt_rbg_badh:
    movi    a9, ATT_ERR_INVALID_HANDLE
    j       .Latt_send_err
.Latt_rbg_chk_uuid:
    l8ui    a10, a3, 5
    bnez    a10, .Latt_rbg_unsupp
    l8ui    a10, a3, 6
    movi    a11, 0x28
    beq     a10, a11, .Latt_rbg_scan
.Latt_rbg_unsupp:
    l32i    a8, sp, 44
    movi    a9, ATT_ERR_UNSUPP_GROUP
    j       .Latt_send_err

.Latt_rbg_scan:
    l32i    a7, sp, 40              /* eff_mtu */
    movi    a8, 2
    bltu    a7, a8, .Latt_silent
    movi    a8, ATT_OP_READ_BY_GROUP_RSP
    s8i     a8, a5, 0
    movi    a8, 2
    s32i    a8, sp, 52              /* rsp_pos = 2 */
    movi    a8, 0
    s32i    a8, sp, 60              /* first_vlen = 0 */

    /* Service 1: handle=1, end=5, UUID=0x1800 (2B) */
    l32i    a8, sp, 44              /* start */
    l32i    a9, sp, 48              /* end */
    movi    a10, 1
    bltu    a10, a8, .Latt_rbg_s6
    bltu    a9, a10, .Latt_rbg_s6
    l32i    a11, sp, 52             /* rsp_pos */
    addi    a12, a11, 6
    l32i    a13, sp, 40
    bltu    a13, a12, .Latt_rbg_done
    movi    a12, 2
    s32i    a12, sp, 60
    movi    a12, 6
    s8i     a12, a5, 1
    add     a12, a5, a11
    movi    a13, 1
    s8i     a13, a12, 0
    movi    a13, 0
    s8i     a13, a12, 1
    movi    a13, 5
    s8i     a13, a12, 2
    movi    a13, 0
    s8i     a13, a12, 3
    movi    a13, 0x00
    s8i     a13, a12, 4
    movi    a13, 0x18
    s8i     a13, a12, 5
    addi    a11, a11, 6
    s32i    a11, sp, 52

.Latt_rbg_s6:
    /* Service 6: handle=6, end=6, UUID=0x1801 (2B) */
    l32i    a8, sp, 44
    l32i    a9, sp, 48
    movi    a10, 6
    bltu    a10, a8, .Latt_rbg_s7
    bltu    a9, a10, .Latt_rbg_s7
    l32i    a11, sp, 52
    addi    a12, a11, 6
    l32i    a13, sp, 40
    bltu    a13, a12, .Latt_rbg_done
    movi    a12, 2
    s32i    a12, sp, 60
    movi    a12, 6
    s8i     a12, a5, 1
    add     a12, a5, a11
    movi    a13, 6
    s8i     a13, a12, 0
    movi    a13, 0
    s8i     a13, a12, 1
    movi    a13, 6
    s8i     a13, a12, 2
    movi    a13, 0
    s8i     a13, a12, 3
    movi    a13, 0x01
    s8i     a13, a12, 4
    movi    a13, 0x18
    s8i     a13, a12, 5
    addi    a11, a11, 6
    s32i    a11, sp, 52

.Latt_rbg_s7:
    /* Service 7: handle=7, end=0xFFFF, UUID=NUS (16B) */
    l32i    a8, sp, 44
    l32i    a9, sp, 48
    movi    a10, 7
    bltu    a10, a8, .Latt_rbg_done
    bltu    a9, a10, .Latt_rbg_done
    /* Only add 16B UUID if no 2B UUID was already placed in this response */
    l32i    a10, sp, 60
    bnez    a10, .Latt_rbg_done
    l32i    a11, sp, 52
    addi    a12, a11, 20
    l32i    a13, sp, 40
    bltu    a13, a12, .Latt_rbg_done
    movi    a12, 16
    s32i    a12, sp, 60
    movi    a12, 20
    s8i     a12, a5, 1
    add     a12, a5, a11
    movi    a13, 7
    s8i     a13, a12, 0
    movi    a13, 0
    s8i     a13, a12, 1
    movi    a13, 0xFF
    s8i     a13, a12, 2
    s8i     a13, a12, 3
    addi    a10, a12, 4
    movi    a11, .Lnus_svc_uuid
    movi    a12, 16
    call8   mc_ble_as_memcpy
    l32i    a11, sp, 52
    addi    a11, a11, 20
    s32i    a11, sp, 52

.Latt_rbg_done:
    l32i    a8, sp, 60
    bnez    a8, .Latt_rbg_ok
    l32i    a8, sp, 44
    movi    a9, ATT_ERR_ATTR_NOT_FOUND
    j       .Latt_send_err
.Latt_rbg_ok:
    l32i    a2, sp, 52
    retw.n

/* --- READ_BY_TYPE_REQ (0x08) --- */
.Latt_rbt:
    movi    a8, 5
    bgeu    a4, a8, .Latt_rbt_hdr
    movi    a8, 0
    movi    a9, ATT_ERR_INVALID_PDU
    j       .Latt_send_err
.Latt_rbt_hdr:
    l8ui    a8, a3, 1
    l8ui    a9, a3, 2
    slli    a9, a9, 8
    or      a8, a8, a9              /* start */
    l8ui    a9, a3, 3
    l8ui    a10, a3, 4
    slli    a10, a10, 8
    or      a9, a9, a10             /* end */
    beqz    a8, .Latt_rbt_badh
    bltu    a9, a8, .Latt_rbt_badh
    s32i    a8, sp, 44              /* start */
    movi    a10, 12
    bltu    a9, a10, .Latt_rbt_end_ok
    mov     a9, a10
.Latt_rbt_end_ok:
    s32i    a9, sp, 48              /* min(end, 12) */

    addi    a10, a4, -5             /* req_ulen */
    beqi    a10, 2, .Latt_rbt_init
    beqi    a10, 16, .Latt_rbt_init
    movi    a9, ATT_ERR_INVALID_PDU
    j       .Latt_send_err
.Latt_rbt_badh:
    movi    a9, ATT_ERR_INVALID_HANDLE
    j       .Latt_send_err

.Latt_rbt_init:
    movi    a8, ATT_OP_READ_BY_TYPE_RSP
    s8i     a8, a5, 0
    movi    a8, 2
    s32i    a8, sp, 52              /* rsp_pos = 2 */
    movi    a8, -1
    s32i    a8, sp, 60              /* first_vlen = -1 (none found) */
    l32i    a8, sp, 44
    s32i    a8, sp, 56              /* cur_h = start */

.Latt_rbt_loop:
    l32i    a8, sp, 56              /* cur_h */
    l32i    a9, sp, 48              /* end */
    bltu    a9, a8, .Latt_rbt_done

    mov     a10, a8
    LEA_SP_AS a11, 0
    call8   .Latt_handle_uuid
    addi    a9, a4, -5              /* req_ulen */
    bne     a10, a9, .Latt_rbt_next

    LEA_SP_AS a10, 0
    addi    a11, a3, 5
    mov     a12, a9
    call8   mc_ble_as_memeq
    beqz    a10, .Latt_rbt_next

    /* Matched UUID! Read attribute value into sp+16 */
    mov     a10, a2
    l32i    a11, sp, 56
    LEA_SP_AS a12, 16
    call8   .Latt_read_attr
    bgez    a10, .Latt_rbt_val_ok

    /* Read error: if first match, return error; else finish with prior entries */
    l32i    a8, sp, 60
    bgez    a8, .Latt_rbt_done
    l32i    a8, sp, 56
    neg     a9, a10
    j       .Latt_send_err

.Latt_rbt_val_ok:
    mov     a7, a10                 /* vlen (preserved across call8!) */
    l32i    a8, sp, 60              /* first_vlen */
    bgez    a8, .Latt_rbt_subseq

    /* First entry: kept = min(vlen, eff_mtu - 4) */
    l32i    a9, sp, 40              /* eff_mtu */
    movi    a10, 4
    bltu    a9, a10, .Latt_rbt_done
    addi    a9, a9, -4              /* max_val */
    s32i    a7, sp, 60              /* first_vlen = vlen */
    bltu    a7, a9, .Latt_rbt_k_ok
    mov     a7, a9                  /* kept = min(vlen, eff_mtu - 4) */
.Latt_rbt_k_ok:
    addi    a8, a7, 2
    s8i     a8, a5, 1               /* item length */
    l32i    a8, sp, 56              /* cur_h */
    s8i     a8, a5, 2
    srli    a8, a8, 8
    s8i     a8, a5, 3
    addi    a10, a5, 4
    LEA_SP_AS a11, 16
    mov     a12, a7
    call8   mc_ble_as_memcpy
    addi    a8, a7, 4
    s32i    a8, sp, 52              /* rsp_pos */
    j       .Latt_rbt_next

.Latt_rbt_subseq:
    bne     a7, a8, .Latt_rbt_done
    l32i    a9, sp, 52              /* rsp_pos */
    addi    a10, a9, 2
    add     a10, a10, a7
    l32i    a11, sp, 40             /* eff_mtu */
    bltu    a11, a10, .Latt_rbt_done
    add     a10, a5, a9
    l32i    a11, sp, 56             /* cur_h */
    s8i     a11, a10, 0
    srli    a11, a11, 8
    s8i     a11, a10, 1
    addi    a10, a10, 2
    LEA_SP_AS a11, 16
    mov     a12, a7
    call8   mc_ble_as_memcpy
    l32i    a9, sp, 52
    addi    a9, a9, 2
    add     a9, a9, a7
    s32i    a9, sp, 52

.Latt_rbt_next:
    l32i    a8, sp, 56
    addi    a8, a8, 1
    s32i    a8, sp, 56
    j       .Latt_rbt_loop

.Latt_rbt_done:
    l32i    a8, sp, 60
    bgez    a8, .Latt_rbt_ok
    l32i    a8, sp, 44
    movi    a9, ATT_ERR_ATTR_NOT_FOUND
    j       .Latt_send_err
.Latt_rbt_ok:
    l32i    a2, sp, 52
    retw.n

/* --- FIND_INFORMATION_REQ (0x04) --- */
.Latt_find_info:
    movi    a8, 5
    bgeu    a4, a8, .Latt_fi_hdr
    movi    a8, 0
    movi    a9, ATT_ERR_INVALID_PDU
    j       .Latt_send_err
.Latt_fi_hdr:
    l8ui    a8, a3, 1
    l8ui    a9, a3, 2
    slli    a9, a9, 8
    or      a8, a8, a9              /* start */
    l8ui    a9, a3, 3
    l8ui    a10, a3, 4
    slli    a10, a10, 8
    or      a9, a9, a10             /* end */
    beqz    a8, .Latt_fi_badh
    bltu    a9, a8, .Latt_fi_badh
    movi    a10, 5
    beq     a4, a10, .Latt_fi_init
    movi    a9, ATT_ERR_INVALID_PDU
    j       .Latt_send_err
.Latt_fi_badh:
    movi    a9, ATT_ERR_INVALID_HANDLE
    j       .Latt_send_err

.Latt_fi_init:
    s32i    a8, sp, 44              /* start */
    movi    a10, 12
    bltu    a9, a10, .Latt_fi_end_ok
    mov     a9, a10
.Latt_fi_end_ok:
    s32i    a9, sp, 48
    movi    a10, ATT_OP_FIND_INFO_RSP
    s8i     a10, a5, 0
    movi    a10, 2
    s32i    a10, sp, 52             /* rsp_pos */
    movi    a10, 0
    s32i    a10, sp, 60             /* fmt_ulen = 0 */
    s32i    a8, sp, 56              /* cur_h */

.Latt_fi_loop:
    l32i    a8, sp, 56
    l32i    a9, sp, 48
    bltu    a9, a8, .Latt_fi_done

    mov     a10, a8
    LEA_SP_AS a11, 0
    call8   .Latt_handle_uuid
    beqz    a10, .Latt_fi_done
    mov     a7, a10                 /* ulen */

    l32i    a8, sp, 60              /* fmt_ulen */
    bnez    a8, .Latt_fi_chk_fmt
    s32i    a7, sp, 60
    movi    a9, 1                   /* format 1 = 16-bit */
    beqi    a7, 2, .Latt_fi_set_fmt
    movi    a9, 2                   /* format 2 = 128-bit */
.Latt_fi_set_fmt:
    s8i     a9, a5, 1
    j       .Latt_fi_fit

.Latt_fi_chk_fmt:
    bne     a7, a8, .Latt_fi_done

.Latt_fi_fit:
    l32i    a9, sp, 52
    addi    a10, a9, 2
    add     a10, a10, a7
    l32i    a11, sp, 40             /* eff_mtu */
    bltu    a11, a10, .Latt_fi_done

    add     a10, a5, a9
    l32i    a11, sp, 56             /* cur_h */
    s8i     a11, a10, 0
    srli    a11, a11, 8
    s8i     a11, a10, 1
    addi    a10, a10, 2
    LEA_SP_AS a11, 0
    mov     a12, a7
    call8   mc_ble_as_memcpy

    l32i    a9, sp, 52
    addi    a9, a9, 2
    add     a9, a9, a7
    s32i    a9, sp, 52

    l32i    a8, sp, 56
    addi    a8, a8, 1
    s32i    a8, sp, 56
    j       .Latt_fi_loop

.Latt_fi_done:
    l32i    a8, sp, 60
    bnez    a8, .Latt_fi_ok
    l32i    a8, sp, 44
    movi    a9, ATT_ERR_ATTR_NOT_FOUND
    j       .Latt_send_err
.Latt_fi_ok:
    l32i    a2, sp, 52
    retw.n

/* --- READ_REQ (0x0A) & READ_BLOB_REQ (0x0C) --- */
.Latt_read:
    movi    a8, 3
    beq     a4, a8, .Latt_read_go0
    movi    a8, 0
    movi    a9, ATT_ERR_INVALID_PDU
    j       .Latt_send_err
.Latt_read_go0:
    movi    a7, 0                   /* offset = 0 */
    j       .Latt_read_common

.Latt_read_blob:
    movi    a8, 5
    beq     a4, a8, .Latt_rb_off
    movi    a8, 0
    movi    a9, ATT_ERR_INVALID_PDU
    j       .Latt_send_err
.Latt_rb_off:
    l8ui    a7, a3, 3
    l8ui    a8, a3, 4
    slli    a8, a8, 8
    or      a7, a7, a8              /* offset */

.Latt_read_common:
    l8ui    a8, a3, 1
    l8ui    a9, a3, 2
    slli    a9, a9, 8
    or      a8, a8, a9              /* handle */
    s32i    a8, sp, 44

    mov     a10, a2
    mov     a11, a8
    LEA_SP_AS a12, 16
    call8   .Latt_read_attr
    bgez    a10, .Latt_read_ok
    l32i    a8, sp, 44
    neg     a9, a10
    j       .Latt_send_err

.Latt_read_ok:
    /* Check offset <= vlen */
    bgeu    a10, a7, .Latt_read_slice
    l32i    a8, sp, 44
    movi    a9, ATT_ERR_INVALID_OFFSET
    j       .Latt_send_err

.Latt_read_slice:
    sub     a10, a10, a7            /* rem = vlen - offset */
    l32i    a8, sp, 40              /* eff_mtu */
    beqz    a8, .Latt_silent
    addi    a8, a8, -1              /* max payload = eff_mtu - 1 */
    bltu    a10, a8, .Latt_read_cnt_ok
    mov     a10, a8
.Latt_read_cnt_ok:
    s32i    a10, sp, 52             /* copy_len */
    l32i    a8, sp, 64              /* opcode */
    addi    a8, a8, 1               /* 0x0B or 0x0D */
    s8i     a8, a5, 0

    mov     a12, a10                /* len */
    addi    a10, a5, 1              /* dst */
    LEA_SP_AS a11, 16
    add     a11, a11, a7            /* src = tmp_val + offset */
    call8   mc_ble_as_memcpy

    l32i    a2, sp, 52
    addi    a2, a2, 1
    retw.n

/* --- WRITE_REQ (0x12) & WRITE_CMD (0x52) --- */
.Latt_write:
    movi    a8, 3
    bgeu    a4, a8, .Latt_wr_hdr
    movi    a8, 0
    movi    a9, ATT_ERR_INVALID_PDU
    j       .Latt_send_err
.Latt_wr_hdr:
    l8ui    a8, a3, 1
    l8ui    a9, a3, 2
    slli    a9, a9, 8
    or      a8, a8, a9              /* handle */
    addi    a7, a4, -3              /* val_len */

    movi    a9, 9
    beq     a8, a9, .Latt_wr_rx
    beqi    a8, 12, .Latt_wr_cccd
    beqz    a8, .Latt_wr_inv_h
    movi    a9, 12
    bltu    a9, a8, .Latt_wr_inv_h
    movi    a9, ATT_ERR_WRITE_NOT_PERM
    j       .Latt_send_err
.Latt_wr_inv_h:
    movi    a9, ATT_ERR_INVALID_HANDLE
    j       .Latt_send_err

.Latt_wr_rx:
    l8ui    a9, a2, BLE_OFF_AUTH
    beqz    a9, .Latt_wr_refuse
    movi    a9, COMP_MAX_FRAME_SIZE
    bltu    a9, a7, .Latt_wr_badlen
    s32i    a7, a2, BLE_OFF_RX_LEN
    ADD_OFF a10, a2, BLE_OFF_RX_BUF
    addi    a11, a3, 3
    mov     a12, a7
    call8   mc_ble_as_memcpy
    j       .Latt_wr_ok

.Latt_wr_cccd:
    l8ui    a9, a2, BLE_OFF_AUTH
    beqz    a9, .Latt_wr_refuse
    bnei    a7, 2, .Latt_wr_badlen
    l8ui    a9, a3, 3
    l8ui    a10, a3, 4
    slli    a10, a10, 8
    or      a9, a9, a10
    s16i    a9, a2, BLE_OFF_CCCD
    j       .Latt_wr_ok

.Latt_wr_refuse:
    l8ui    a9, a2, BLE_OFF_KEYED
    beqz    a9, .Latt_wr_noauth
    movi    a9, ATT_ERR_INSUFF_ENC
    j       .Latt_send_err
.Latt_wr_noauth:
    movi    a9, ATT_ERR_INSUFF_AUTH
    j       .Latt_send_err
.Latt_wr_badlen:
    movi    a9, ATT_ERR_INVALID_LEN
    j       .Latt_send_err

.Latt_wr_ok:
    l32i    a8, sp, 64              /* opcode */
    bbsi    a8, 6, .Latt_silent     /* WRITE_CMD: never reply */
    beqz    a6, .Latt_silent
    movi    a8, ATT_OP_WRITE_RSP
    s8i     a8, a5, 0
    movi    a2, 1
    retw.n

/* Error response: a8=handle, a9=err_code */
.Latt_send_err:
    l32i    a10, sp, 64             /* opcode */
    bbsi    a10, 6, .Latt_silent    /* commands never get error replies */
    movi    a11, 5
    bltu    a6, a11, .Latt_silent
    movi    a11, ATT_OP_ERROR_RSP
    s8i     a11, a5, 0
    s8i     a10, a5, 1
    s8i     a8, a5, 2
    srli    a8, a8, 8
    s8i     a8, a5, 3
    s8i     a9, a5, 4
    movi    a2, 5
    retw.n

.Latt_silent:
    movi    a2, 0
    retw.n
    .size mc_ble_handle_att, .-mc_ble_handle_att

/* ----------------------------------------------------------------------------
 * u32 mc_ble_build_notify(const BleHost *h, const u8 *data, u32 len,
 *                         u8 *out, u32 out_cap)
 *   a2 = h, a3 = data, a4 = len, a5 = out, a6 = out_cap
 *   Builds ATT Handle Value Notification (0x1B, handle 11) if authenticated
 *   and CCCD bit 0 is enabled. Returns PDU length or 0.
 * ---------------------------------------------------------------------------- */
    .global mc_ble_build_notify
    .align 4
    .type mc_ble_build_notify, @function
mc_ble_build_notify:
    entry   sp, 32

    l8ui    a8, a2, BLE_OFF_AUTH
    beqz    a8, .Lntf_zero
    l16ui   a8, a2, BLE_OFF_CCCD
    bbci    a8, 0, .Lntf_zero

    /* limit = min(h->mtu, out_cap) */
    l16ui   a8, a2, BLE_OFF_MTU
    bltu    a8, a6, .Lntf_lim_ok
    mov     a8, a6
.Lntf_lim_ok:
    movi    a9, 3
    bltu    a8, a9, .Lntf_zero
    addi    a8, a8, -3              /* max payload */
    bltu    a4, a8, .Lntf_len_ok
    mov     a4, a8
.Lntf_len_ok:
    movi    a8, ATT_OP_HANDLE_VALUE_NTF
    s8i     a8, a5, 0
    movi    a8, 11                  /* TX handle = 0x000B */
    s8i     a8, a5, 1
    movi    a8, 0
    s8i     a8, a5, 2

    addi    a10, a5, 3
    mov     a11, a3
    mov     a12, a4
    call8   mc_ble_as_memcpy

    addi    a2, a4, 3
    retw.n

.Lntf_zero:
    movi    a2, 0
    retw.n
    .size mc_ble_build_notify, .-mc_ble_build_notify
