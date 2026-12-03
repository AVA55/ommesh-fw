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
.equ BLE_OFF_LOCAL_ADDR,        0       /* u8[6] air order */
.equ BLE_OFF_LOCAL_TYPE,        6       /* u8 (1 = static random) */
.equ BLE_OFF_PEER_TYPE,         7       /* u8 (0 = public, 1 = random) */
.equ BLE_OFF_PEER_ADDR,         8       /* u8[6] air order */
.equ BLE_OFF_AUTH,              14      /* u8 (0/1) */
.equ BLE_OFF_KEYED,             15      /* u8 (0/1: bonded peer not yet encrypted) */
.equ BLE_OFF_MTU,               16      /* u16 (default 23, max 251) */
.equ BLE_OFF_CCCD,              18      /* u16 (bit 0 = notify enabled) */
.equ BLE_OFF_PASSKEY,           20      /* u32 (0..999999) */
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
.equ BLE_BOND_STRIDE,           44
.equ BLE_BOND_VALID,            0
.equ BLE_BOND_KIND,             1
.equ BLE_BOND_ADDR,             2
.equ BLE_BOND_LTK,              8
.equ BLE_BOND_IRK,              24
.equ BLE_BOND_FLAGS,            40
.equ BLE_HOST_SIZE,             640

/* --- ATT Constants --- */
.equ ATT_MTU_DEFAULT,           23
.equ ATT_MTU_MAX,               251
.equ ATT_OP_READ_BLOB_REQ,      0x0C
.equ ATT_ERR_INVALID_HANDLE,    0x01
.equ ATT_ERR_READ_NOT_PERM,     0x02
.equ ATT_ERR_WRITE_NOT_PERM,    0x03
.equ ATT_ERR_INVALID_PDU,       0x04
.equ ATT_ERR_INSUFF_AUTH,       0x05
.equ ATT_ERR_REQ_NOT_SUPP,      0x06
.equ ATT_ERR_INVALID_OFFSET,    0x07
.equ ATT_ERR_ATTR_NOT_FOUND,    0x0A
.equ ATT_ERR_INVALID_LEN,       0x0D
.equ ATT_ERR_INSUFF_ENC,        0x0F
.equ ATT_ERR_UNSUPP_GROUP,      0x10

/* --- SMP Constants --- */
.equ SMP_OP_ID_INFO,            0x08
.equ SMP_OP_ID_ADDR,            0x09
.equ SMP_OP_KEYPRESS,           0x0E
.equ SMP_ERR_OOB_UNAVAIL,       0x02
.equ SMP_ERR_AUTH_REQ,          0x03
.equ SMP_ERR_CONFIRM_FAIL,      0x04
.equ SMP_ERR_ENC_KEY_SIZE,      0x06
.equ SMP_ERR_CMD_NOT_SUPP,      0x07
.equ SMP_ERR_UNSPECIFIED,       0x08
.equ SMP_ERR_REPEATED_ATTEMPTS, 0x09
.equ SMP_ERR_INVALID_PARAMS,    0x0A
.equ SMP_ERR_DHKEY_FAIL,        0x0B

.equ SMP_STAGE_IDLE,            0
.equ SMP_STAGE_PUBKEY,          1
.equ SMP_STAGE_CONFIRM,         2
.equ SMP_STAGE_RANDOM,          3
.equ SMP_STAGE_DHKEY,           4
.equ SMP_STAGE_ID_INFO,         5
.equ SMP_STAGE_ID_ADDR,         6

    .section .rodata
    .align 4

.Lble_default_name:
    .ascii "MeshCore-ASM"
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

/* void .Las_memcpy(u8 *dst=a2, const u8 *src=a3, u32 len=a4) */
    .align 4
.Las_memcpy:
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

/* void .Las_rev_copy(u8 *dst=a2, const u8 *src=a3, u32 len=a4)
 * Copies len bytes in reverse order. dst must not overlap src. */
    .align 4
.Las_rev_copy:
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

/* u32 .Las_memeq(const u8 *a=a2, const u8 *b=a3, u32 len=a4) -> 1 eq, 0 neq */
    .align 4
.Las_memeq:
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

/* void .Las_rand_bytes(BleHost *h=a2, u8 *dst=a3, u32 len=a4)
 * Xorshift32 PRNG seeded in mc_ble_init. */
    .align 4
.Las_rand_bytes:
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
    call8   .Las_memcpy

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

    /* Default Device Name = "MeshCore-ASM" (12B) */
    movi    a8, BLE_DEFAULT_NAME_LEN
    s8i     a8, a2, BLE_OFF_NAME_LEN
    addi    a10, a2, BLE_OFF_NAME
    movi    a11, .Lble_default_name
    movi    a12, BLE_DEFAULT_NAME_LEN
    call8   .Las_memcpy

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
    call8   .Las_memeq
    bnez    a10, .Lmrpa_found

    /* 2. Check if slot.irk is non-zero; if so, try mc_ble_rpa_resolves */
    addi    a10, a5, BLE_BOND_IRK
    movi    a11, .Lzero16
    movi    a12, 16
    call8   .Las_memeq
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
    call8   .Las_memcpy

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
    call8   .Las_memeq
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
    call8   .Las_memeq
    bnez    a10, .Lbs_write_slot

.Lbs_chk_irk:
    /* Match 2: non-zero incoming IRK == slot.irk */
    l32i    a9, sp, 4
    bnez    a9, .Lbs_chk_ltk
    addi    a10, a7, BLE_BOND_IRK
    mov     a11, a6
    movi    a12, 16
    call8   .Las_memeq
    bnez    a10, .Lbs_write_slot

.Lbs_chk_ltk:
    /* Match 3: same LTK (updates freshly paired bond with ID_INFO/ID_ADDR) */
    addi    a10, a7, BLE_BOND_LTK
    mov     a11, a5
    movi    a12, 16
    call8   .Las_memeq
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
    call8   .Las_memcpy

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
    call8   .Las_memcpy

    addi    a10, a7, BLE_BOND_LTK
    mov     a11, a5
    movi    a12, 16
    call8   .Las_memcpy

    addi    a10, a7, BLE_BOND_IRK
    mov     a11, a6
    movi    a12, 16
    call8   .Las_memcpy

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
    call8   .Las_memcpy
    movi    a2, 16
    retw.n

.Lhu_tx:
    mov     a10, a3
    movi    a11, .Lnus_tx_uuid
    movi    a12, 16
    call8   .Las_memcpy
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
    call8   .Las_memcpy
    movi    a2, 5
    retw.n

.Lra_name:
    l8ui    a5, a2, BLE_OFF_NAME_LEN
    mov     a10, a4
    addi    a11, a2, BLE_OFF_NAME
    mov     a12, a5
    call8   .Las_memcpy
    mov     a2, a5
    retw.n

.Lra_capp:
    mov     a10, a4
    movi    a11, .Lchar_app_val
    movi    a12, 5
    call8   .Las_memcpy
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
    call8   .Las_memcpy
    movi    a2, 16
    retw.n

.Lra_crx:
    mov     a10, a4
    movi    a11, .Lchar_rx_val
    movi    a12, 19
    call8   .Las_memcpy
    movi    a2, 19
    retw.n

.Lra_rx_err:
    movi    a2, -ATT_ERR_READ_NOT_PERM
    retw.n

.Lra_ctx:
    mov     a10, a4
    movi    a11, .Lchar_tx_val
    movi    a12, 19
    call8   .Las_memcpy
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
    call8   .Las_memcpy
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
    call8   .Las_memeq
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
    call8   .Las_memcpy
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
    call8   .Las_memcpy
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
    call8   .Las_memcpy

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
    call8   .Las_memcpy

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
    call8   .Las_memcpy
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
    call8   .Las_memcpy

    addi    a2, a4, 3
    retw.n

.Lntf_zero:
    movi    a2, 0
    retw.n
    .size mc_ble_build_notify, .-mc_ble_build_notify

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
    call8   .Las_rev_copy

    LEA_SP_AS a10, 32
    addi    a11, a4, 33
    movi    a12, 32
    call8   .Las_rev_copy

    /* Generate valid ephemeral P-256 keypair (priv in sp+64, pub_be in sp+96) */
.Lspk_gen:
    mov     a10, a2
    LEA_SP_AS a11, 64
    movi    a12, 32
    call8   .Las_rand_bytes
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
    call8   .Las_memcpy

    ADD_OFF a10, a2, BLE_OFF_LOCAL_PUB_X
    LEA_SP_AS a11, 96
    movi    a12, 32
    call8   .Las_memcpy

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
    call8   .Las_rev_copy

    addi    a10, a5, 33
    LEA_SP_AS a11, 128
    movi    a12, 32
    call8   .Las_rev_copy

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
    call8   .Las_rev_copy

    /* Generate local_nonce (16B) */
    mov     a10, a2
    ADD_OFF a11, a2, BLE_OFF_LOCAL_NONCE
    movi    a12, 16
    call8   .Las_rand_bytes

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
    call8   .Las_rev_copy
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
    call8   .Las_rev_copy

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
    call8   .Las_memeq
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
    call8   .Las_rev_copy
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
    call8   .Las_rev_copy

    /* a2_spec = [local_type, flip6(local_addr)] at sp+24 */
    l8ui    a8, a2, BLE_OFF_LOCAL_TYPE
    s8i     a8, sp, 24
    LEA_SP_AS a10, 25
    mov     a11, a2
    movi    a12, 6
    call8   .Las_rev_copy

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
    call8   .Las_rev_copy

    /* Constant-time compare expected_ea == given_ea */
    LEA_SP_AS a10, 84
    LEA_SP_AS a11, 100
    movi    a12, 16
    call8   .Las_memeq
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
    call8   .Las_rev_copy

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
    call8   .Las_rev_copy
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
    call8   .Las_memcpy

    /* Build smp_rsp[0..5] = [0x00, 0x00, 0x0D, 16, init_keys&2, resp_keys&2] */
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
    l8ui    a8, a4, 6
    and     a8, a8, a9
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
    call8   .Las_memcpy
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
    call8   .Las_memcpy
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
