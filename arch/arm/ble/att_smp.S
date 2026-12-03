/* ============================================================================
 * MeshCore Pure Assembly — ARM Cortex-M4F (Thumb-2) BLE ATT/GATT & SMP Host
 * Port of firmware/ble/src/{att.rs, smp.rs, lib.rs} + fw-core/src/links.rs
 *
 * - Fixed GATT table (handles 1..12): GAP (0x1800), GATT (0x1801),
 *   Nordic UART Service (6E400001-B5A3-F393-E0A9-E50E24DCCA9E, RX=9, TX=11, CCCD=12)
 * - LESC Passkey Pairing (PAIRING_REQ/RSP, P-256 PUBLIC_KEY, 20-round CONFIRM/RANDOM
 *   via f4, DHKEY_CHECK via f5/f6, IDENTITY_INFO & IDENTITY_ADDR_INFO)
 * - 4-slot Bond Table with IRK RPA resolution (mc_ble_match_rpa / mc_ble_find_bond)
 * - Exponential lockout backoff after 3 failed pairings: 60s -> 120s -> ... -> 3600s
 *
 * Struct BleHost (768 bytes, 4-byte aligned):
 *   +0    u8[6]   local_addr       (on-air LE)
 *   +6    u8      local_addr_type  (1 = random)
 *   +7    u8      peer_addr_type   (0 = public, 1 = random)
 *   +8    u8[6]   peer_addr        (on-air LE)
 *   +14   u16     mtu              (default 23, max 251)
 *   +16   u16     cccd             (bit 0 = TX notify enabled)
 *   +18   u8      authenticated    (0/1)
 *   +19   u8      keyed            (0/1: bonded peer not yet encrypted)
 *   +20   u32     passkey          (0..999999)
 *   +24   u8[24]  device_name      (NUL-terminated, max 22 bytes)
 *   +48   u8[16]  local_irk        (on-air LE)
 *   +64   u16     rx_len           (bytes received on NUS RX handle 9)
 *   +66   u8      write_pending
 *   +67   u8      smp_stage        (0=Idle,1=PubKey,2=Confirm,3=Random,4=Check,6=IdInfo,7=IdAddr)
 *   +68   u8      smp_round        (0..19)
 *   +69   u8      smp_fail_count
 *   +70   u8      smp_bonded_flag
 *   +71   u8      bond_count       (0..4)
 *   +72   u32     lockout_until_ms
 *   +76   u32     prng_state
 *   +80   u8[6]   smp_req
 *   +86   u8[6]   smp_rsp
 *   +92   u8[32]  smp_priv         (BE)
 *   +124  u8[64]  smp_pub          (BE X||Y)
 *   +188  u8[32]  smp_peer_x       (BE)
 *   +220  u8[32]  smp_dhkey        (BE)
 *   +252  u8[16]  smp_confirm      (BE)
 *   +268  u8[16]  smp_peer_nonce   (BE)
 *   +284  u8[16]  smp_nonce        (BE)
 *   +300  u8[16]  smp_ltk          (on-air LE)
 *   +316  u8[16]  smp_mackey       (BE)
 *   +332  u8[16]  smp_peer_irk     (on-air LE)
 *   +348  u8      smp_peer_id_kind
 *   +349  u8[6]   smp_peer_id_addr (on-air LE)
 *   +355  u8      smp_last_bond_idx (0..3 or 0xFF)
 *   +356  BleBond[4] bonds         (4 * 44 = 176 bytes)
 *   +532  u8[180] rx_buf
 *   +712  u8[56]  _reserved
 *
 * Exports:
 *   void mc_ble_init(BleHost *h, const u8 *addr6, u32 passkey)
 *   u32  mc_ble_handle_att(BleHost *h, const u8 *req, u32 req_len, u8 *rsp, u32 rsp_cap)
 *   u32  mc_ble_handle_smp(BleHost *h, u32 now_ms, const u8 *req, u32 req_len, u8 *rsp, u32 rsp_cap)
 *   i32  mc_ble_match_rpa(const BleHost *h, const u8 *addr6_air)
 *   i32  mc_ble_find_bond(const BleHost *h, u8 addr_type, const u8 *addr6_air)
 *   u32  mc_ble_build_notify(const BleHost *h, const u8 *data, u32 len, u8 *out, u32 out_cap)
 * ============================================================================ */

    .syntax unified
    .cpu cortex-m4
    .thumb
    .include "meshcore_consts.inc"

/* --- BleHost Struct Offsets --- */
.equ BLE_OFF_LOCAL_ADDR,        0
.equ BLE_OFF_LOCAL_ADDR_TYPE,   6
.equ BLE_OFF_PEER_ADDR_TYPE,    7
.equ BLE_OFF_PEER_ADDR,         8
.equ BLE_OFF_MTU,               14
.equ BLE_OFF_CCCD,              16
.equ BLE_OFF_AUTHENTICATED,     18
.equ BLE_OFF_KEYED,             19
.equ BLE_OFF_PASSKEY,           20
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
.equ BLE_BOND_STRIDE,           44
.equ BLE_OFF_RX_BUF,            532
.equ BLE_HOST_SIZE,             768

/* --- BleBond Slot Offsets (44B) --- */
.equ BOND_OFF_VALID,            0
.equ BOND_OFF_ADDR_TYPE,        1
.equ BOND_OFF_ADDR,             2
.equ BOND_OFF_LTK,              8
.equ BOND_OFF_IRK,              24
.equ BOND_OFF_AUTHENTICATED,    40
.equ BOND_OFF_BONDED,           41

/* --- Additional ATT Constants --- */
.equ ATT_MTU_DEFAULT,           23
.equ ATT_MTU_MAX,               251
.equ ATT_HANDLE_NAME,           3
.equ ATT_HANDLE_RX,             9
.equ ATT_HANDLE_TX,             11
.equ ATT_HANDLE_CCCD,           12
.equ ATT_HANDLE_LAST,           12

.equ ATT_OP_FIND_BY_TYPE_REQ,   0x06
.equ ATT_OP_FIND_BY_TYPE_RSP,   0x07
.equ ATT_OP_READ_BLOB_REQ,      0x0C
.equ ATT_OP_READ_BLOB_RSP,      0x0D

.equ ATT_ERR_INVALID_HANDLE,    0x01
.equ ATT_ERR_READ_NOT_PERM,     0x02
.equ ATT_ERR_WRITE_NOT_PERM,    0x03
.equ ATT_ERR_INVALID_PDU,       0x04
.equ ATT_ERR_INSUFF_AUTH,       0x05
.equ ATT_ERR_REQ_NOT_SUPP,      0x06
.equ ATT_ERR_INVALID_OFFSET,    0x07
.equ ATT_ERR_ATTR_NOT_FOUND,    0x0A
.equ ATT_ERR_INVALID_VAL_LEN,   0x0D
.equ ATT_ERR_INSUFF_ENC,        0x0F
.equ ATT_ERR_UNSUPP_GROUP_TYPE, 0x10

/* --- Additional SMP Constants --- */
.equ SMP_OP_IDENTITY_INFO,      0x08
.equ SMP_OP_IDENTITY_ADDR_INFO, 0x09
.equ SMP_OP_KEYPRESS_NTF,       0x0E

.equ SMP_ERR_OOB_NOT_AVAIL,     0x02
.equ SMP_ERR_AUTH_REQ,          0x03
.equ SMP_ERR_CONFIRM_FAILED,    0x04
.equ SMP_ERR_ENC_KEY_SIZE,      0x06
.equ SMP_ERR_CMD_NOT_SUPP,      0x07
.equ SMP_ERR_UNSPECIFIED,       0x08
.equ SMP_ERR_REPEATED_ATTEMPTS, 0x09
.equ SMP_ERR_INVALID_PARAMS,    0x0A
.equ SMP_ERR_DHKEY_CHECK_FAIL,  0x0B

.equ SMP_STAGE_IDLE,            0
.equ SMP_STAGE_PUBKEY,          1
.equ SMP_STAGE_CONFIRM,         2
.equ SMP_STAGE_RANDOM,          3
.equ SMP_STAGE_CHECK,           4
.equ SMP_STAGE_ID_INFO,         6
.equ SMP_STAGE_ID_ADDR,         7

/* ============================================================================
 * Read-Only UUIDs & Defaults
 * ============================================================================ */
    .section .rodata.ble_att_smp, "a", %progbits
    .balign 4

/* Nordic UART Service UUIDs (on-air little-endian) */
.Luuid_nus_svc:
    .byte 0x9E,0xCA,0xDC,0x24,0x0E,0xE5,0xA9,0xE0,0x93,0xF3,0xA3,0xB5,0x01,0x00,0x40,0x6E
.Luuid_nus_rx:
    .byte 0x9E,0xCA,0xDC,0x24,0x0E,0xE5,0xA9,0xE0,0x93,0xF3,0xA3,0xB5,0x02,0x00,0x40,0x6E
.Luuid_nus_tx:
    .byte 0x9E,0xCA,0xDC,0x24,0x0E,0xE5,0xA9,0xE0,0x93,0xF3,0xA3,0xB5,0x03,0x00,0x40,0x6E

.Lble_default_name:
    .asciz "MeshCore-ASM"

/* ============================================================================
 * Internal Utilities
 * ============================================================================ */
    .section .text.ble_att_smp_internal, "ax", %progbits

/* att_memcpy(u8 *dst, const u8 *src, u32 len) -> r0 = dst + len */
    .thumb_func
    .type att_memcpy, %function
att_memcpy:
    cmp     r2, #0
    beq     .Lamcp_done
.Lamcp_loop:
    ldrb    r12, [r1], #1
    strb    r12, [r0], #1
    subs    r2, r2, #1
    bne     .Lamcp_loop
.Lamcp_done:
    bx      lr
    .size att_memcpy, .-att_memcpy

/* att_flip_copy(u8 *dst, const u8 *src, u32 len) — reverses len bytes */
    .thumb_func
    .type att_flip_copy, %function
att_flip_copy:
    cmp     r2, #0
    beq     .Lafcp_done
    adds    r1, r1, r2
.Lafcp_loop:
    ldrb    r12, [r1, #-1]!
    strb    r12, [r0], #1
    subs    r2, r2, #1
    bne     .Lafcp_loop
.Lafcp_done:
    bx      lr
    .size att_flip_copy, .-att_flip_copy

/* att_ct_memeq(const u8 *a, const u8 *b, u32 len) -> r0 (1=eq, 0=diff) */
    .thumb_func
    .type att_ct_memeq, %function
att_ct_memeq:
    push    {r4, lr}
    movs    r3, #0
.Lameq_loop:
    cmp     r2, #0
    beq     .Lameq_done
    ldrb    r4, [r0], #1
    ldrb    r12, [r1], #1
    eor     r4, r4, r12
    orr     r3, r3, r4
    subs    r2, r2, #1
    b       .Lameq_loop
.Lameq_done:
    clz     r0, r3
    lsrs    r0, r0, #5
    pop     {r4, pc}
    .size att_ct_memeq, .-att_ct_memeq

/* ble_prng_bytes(BleHost *h, u8 *dst, u32 len) — xorshift32 byte stream */
    .thumb_func
    .type ble_prng_bytes, %function
ble_prng_bytes:
    push    {r4, lr}
    ldr     r3, [r0, #BLE_OFF_PRNG_STATE]
    cmp     r3, #0
    bne     .Lprng_loop
    ldr     r3, =0x2545F491
.Lprng_loop:
    cmp     r2, #0
    beq     .Lprng_done
    eor     r3, r3, r3, lsl #13
    eor     r3, r3, r3, lsr #17
    eor     r3, r3, r3, lsl #5
    lsr     r4, r3, #16
    strb    r4, [r1], #1
    subs    r2, r2, #1
    b       .Lprng_loop
.Lprng_done:
    str     r3, [r0, #BLE_OFF_PRNG_STATE]
    pop     {r4, pc}
    .size ble_prng_bytes, .-ble_prng_bytes

/* ============================================================================
 * void mc_ble_init(BleHost *h, const u8 *addr6, u32 passkey)
 *   r0 = BleHost *, r1 = addr6 (6B LE), r2 = passkey (0..999999)
 * ============================================================================ */
    .section .text.mc_ble_init, "ax", %progbits
    .global mc_ble_init
    .thumb_func
    .type mc_ble_init, %function
mc_ble_init:
    push    {r4-r6, lr}
    mov     r4, r0                  /* h */
    mov     r5, r1                  /* addr6 */
    mov     r6, r2                  /* passkey */

    /* Zero entire BleHost struct (768 bytes = 192 words) */
    movs    r0, #0
    mov     r1, r4
    movs    r2, #(BLE_HOST_SIZE / 4)
.Linit_zero:
    str     r0, [r1], #4
    subs    r2, r2, #1
    bne     .Linit_zero

    /* Copy local_addr (6B) */
    mov     r0, r4
    mov     r1, r5
    movs    r2, #6
    bl      att_memcpy

    /* Default address types: random (1) */
    movs    r0, #1
    strb    r0, [r4, #BLE_OFF_LOCAL_ADDR_TYPE]
    strb    r0, [r4, #BLE_OFF_PEER_ADDR_TYPE]

    /* Default MTU = 23 */
    movs    r0, #ATT_MTU_DEFAULT
    strh    r0, [r4, #BLE_OFF_MTU]

    /* Passkey (cap mod 1,000,000 if > 999999) */
    ldr     r1, =1000000
    cmp     r6, r1
    blo     .Linit_pk_ok
    udiv    r2, r6, r1
    mls     r6, r2, r1, r6
.Linit_pk_ok:
    str     r6, [r4, #BLE_OFF_PASSKEY]

    /* Default device name "MeshCore-ASM" */
    add     r0, r4, #BLE_OFF_NAME
    ldr     r1, =.Lble_default_name
    movs    r2, #13
    bl      att_memcpy

    /* Mark last bond idx = 0xFF (none) */
    movs    r0, #0xFF
    strb    r0, [r4, #BLE_OFF_SMP_LAST_BOND_IDX]

    /* Seed PRNG deterministically from addr6 + passkey + constant */
    ldrb    r0, [r5, #0]
    ldrb    r1, [r5, #1]
    ldrb    r2, [r5, #2]
    ldrb    r3, [r5, #3]
    orr     r0, r0, r1, lsl #8
    orr     r0, r0, r2, lsl #16
    orr     r0, r0, r3, lsl #24
    ldrb    r1, [r5, #4]
    ldrb    r2, [r5, #5]
    orr     r1, r1, r2, lsl #8
    eor     r0, r0, r1, lsl #11
    eor     r0, r0, r6
    ldr     r1, =0x2545F491
    eor     r0, r0, r1
    cmp     r0, #0
    bne     .Linit_seed_ok
    mov     r0, r1
.Linit_seed_ok:
    str     r0, [r4, #BLE_OFF_PRNG_STATE]

    /* Generate non-zero default local IRK */
    mov     r0, r4
    add     r1, r4, #BLE_OFF_LOCAL_IRK
    movs    r2, #16
    bl      ble_prng_bytes

    pop     {r4-r6, pc}
    .size mc_ble_init, .-mc_ble_init

/* ============================================================================
 * ATT Internal Helpers
 * ============================================================================ */
    .section .text.ble_att_helpers, "ax", %progbits

/* att_write_err(u8 *rsp, u32 rsp_cap, u32 req_op, u32 handle, u32 err_code) -> r0 (5 or 0) */
    .thumb_func
    .type att_write_err, %function
att_write_err:
    cmp     r1, #5
    blo     .Laerr_none
    movs    r12, #ATT_OP_ERROR_RSP
    strb    r12, [r0, #0]
    strb    r2, [r0, #1]
    strb    r3, [r0, #2]
    lsr     r12, r3, #8
    strb    r12, [r0, #3]
    ldr     r12, [sp, #0]           /* 5th arg: err_code */
    strb    r12, [r0, #4]
    movs    r0, #5
    bx      lr
.Laerr_none:
    movs    r0, #0
    bx      lr
    .size att_write_err, .-att_write_err

/* att_attr_uuid(u32 handle, u8 *out16) -> r0 = uuid_len (2, 16, or 0) */
    .thumb_func
    .type att_attr_uuid, %function
att_attr_uuid:
    cmp     r0, #1
    beq     .Lu_2800
    cmp     r0, #6
    beq     .Lu_2800
    cmp     r0, #7
    beq     .Lu_2800
    cmp     r0, #2
    beq     .Lu_2803
    cmp     r0, #4
    beq     .Lu_2803
    cmp     r0, #8
    beq     .Lu_2803
    cmp     r0, #10
    beq     .Lu_2803
    cmp     r0, #3
    beq     .Lu_2a00
    cmp     r0, #5
    beq     .Lu_2a01
    cmp     r0, #9
    beq     .Lu_rx
    cmp     r0, #11
    beq     .Lu_tx
    cmp     r0, #12
    beq     .Lu_2902
    movs    r0, #0
    bx      lr
.Lu_2800:
    movs    r2, #0x00; strb r2, [r1, #0]
    movs    r2, #0x28; strb r2, [r1, #1]
    movs    r0, #2; bx lr
.Lu_2803:
    movs    r2, #0x03; strb r2, [r1, #0]
    movs    r2, #0x28; strb r2, [r1, #1]
    movs    r0, #2; bx lr
.Lu_2a00:
    movs    r2, #0x00; strb r2, [r1, #0]
    movs    r2, #0x2A; strb r2, [r1, #1]
    movs    r0, #2; bx lr
.Lu_2a01:
    movs    r2, #0x01; strb r2, [r1, #0]
    movs    r2, #0x2A; strb r2, [r1, #1]
    movs    r0, #2; bx lr
.Lu_2902:
    movs    r2, #0x02; strb r2, [r1, #0]
    movs    r2, #0x29; strb r2, [r1, #1]
    movs    r0, #2; bx lr
.Lu_rx:
    push    {r4, lr}
    mov     r0, r1
    ldr     r1, =.Luuid_nus_rx
    movs    r2, #16
    bl      att_memcpy
    movs    r0, #16
    pop     {r4, pc}
.Lu_tx:
    push    {r4, lr}
    mov     r0, r1
    ldr     r1, =.Luuid_nus_tx
    movs    r2, #16
    bl      att_memcpy
    movs    r0, #16
    pop     {r4, pc}
    .size att_attr_uuid, .-att_attr_uuid

/* att_group_end(u32 handle) -> r0 */
    .thumb_func
    .type att_group_end, %function
att_group_end:
    cmp     r0, #1
    it      eq
    moveq   r0, #5
    cmp     r0, #7
    it      eq
    movweq  r0, #0xFFFF
    bx      lr
    .size att_group_end, .-att_group_end

/* att_read_attr(BleHost *h, u32 handle, u8 *buf24, u32 *out_err) -> i32 len or -1 */
    .thumb_func
    .type att_read_attr, %function
att_read_attr:
    push    {r4-r5, lr}
    mov     r4, r0                  /* h */
    mov     r5, r2                  /* buf */

    cmp     r1, #1
    beq     .Lr_h1
    cmp     r1, #2
    beq     .Lr_h2
    cmp     r1, #3
    beq     .Lr_h3
    cmp     r1, #4
    beq     .Lr_h4
    cmp     r1, #5
    beq     .Lr_h5
    cmp     r1, #6
    beq     .Lr_h6
    cmp     r1, #7
    beq     .Lr_h7
    cmp     r1, #8
    beq     .Lr_h8
    cmp     r1, #9
    beq     .Lr_h9
    cmp     r1, #10
    beq     .Lr_h10
    cmp     r1, #11
    beq     .Lr_h11
    cmp     r1, #12
    beq     .Lr_h12

    movs    r0, #ATT_ERR_INVALID_HANDLE
    str     r0, [r3]
    mov     r0, #-1
    pop     {r4-r5, pc}

.Lr_h1: /* GAP Primary Service 0x1800 */
    movs    r0, #0x00; strb r0, [r5, #0]
    movs    r0, #0x18; strb r0, [r5, #1]
    movs    r0, #2; pop {r4-r5, pc}

.Lr_h2: /* Char Decl: Read(0x02), handle=3, UUID=0x2A00 */
    movs    r0, #0x02; strb r0, [r5, #0]
    movs    r0, #0x03; strb r0, [r5, #1]
    movs    r0, #0x00; strb r0, [r5, #2]
    movs    r0, #0x00; strb r0, [r5, #3]
    movs    r0, #0x2A; strb r0, [r5, #4]
    movs    r0, #5; pop {r4-r5, pc}

.Lr_h3: /* Device Name (max 22 bytes) */
    add     r1, r4, #BLE_OFF_NAME
    movs    r0, #0
.Lr_name_loop:
    cmp     r0, #22
    beq     .Lr_name_done
    ldrb    r2, [r1, r0]
    cmp     r2, #0
    beq     .Lr_name_done
    strb    r2, [r5, r0]
    adds    r0, r0, #1
    b       .Lr_name_loop
.Lr_name_done:
    pop     {r4-r5, pc}

.Lr_h4: /* Char Decl: Read(0x02), handle=5, UUID=0x2A01 */
    movs    r0, #0x02; strb r0, [r5, #0]
    movs    r0, #0x05; strb r0, [r5, #1]
    movs    r0, #0x00; strb r0, [r5, #2]
    movs    r0, #0x01; strb r0, [r5, #3]
    movs    r0, #0x2A; strb r0, [r5, #4]
    movs    r0, #5; pop {r4-r5, pc}

.Lr_h5: /* Appearance = 0x0000 */
    movs    r0, #0x00; strb r0, [r5, #0]
    strb    r0, [r5, #1]
    movs    r0, #2; pop {r4-r5, pc}

.Lr_h6: /* GATT Primary Service 0x1801 */
    movs    r0, #0x01; strb r0, [r5, #0]
    movs    r0, #0x18; strb r0, [r5, #1]
    movs    r0, #2; pop {r4-r5, pc}

.Lr_h7: /* Nordic UART Service 128-bit UUID */
    mov     r0, r5
    ldr     r1, =.Luuid_nus_svc
    movs    r2, #16
    bl      att_memcpy
    movs    r0, #16; pop {r4-r5, pc}

.Lr_h8: /* NUS RX Char Decl: Write|WriteNoRsp(0x0C), handle=9, RX UUID */
    movs    r0, #0x0C; strb r0, [r5, #0]
    movs    r0, #0x09; strb r0, [r5, #1]
    movs    r0, #0x00; strb r0, [r5, #2]
    adds    r0, r5, #3
    ldr     r1, =.Luuid_nus_rx
    movs    r2, #16
    bl      att_memcpy
    movs    r0, #19; pop {r4-r5, pc}

.Lr_h9: /* NUS RX value: write-only */
    movs    r0, #ATT_ERR_READ_NOT_PERM
    str     r0, [r3]
    mov     r0, #-1
    pop     {r4-r5, pc}

.Lr_h10: /* NUS TX Char Decl: Read|Notify(0x12), handle=11, TX UUID */
    movs    r0, #0x12; strb r0, [r5, #0]
    movs    r0, #0x0B; strb r0, [r5, #1]
    movs    r0, #0x00; strb r0, [r5, #2]
    adds    r0, r5, #3
    ldr     r1, =.Luuid_nus_tx
    movs    r2, #16
    bl      att_memcpy
    movs    r0, #19; pop {r4-r5, pc}

.Lr_h11: /* NUS TX value: authenticated read -> empty; else refusal */
    ldrb    r0, [r4, #BLE_OFF_AUTHENTICATED]
    cmp     r0, #0
    bne     .Lr_h11_ok
    ldrb    r1, [r4, #BLE_OFF_KEYED]
    cmp     r1, #0
    ite     ne
    movne   r0, #ATT_ERR_INSUFF_ENC
    moveq   r0, #ATT_ERR_INSUFF_AUTH
    str     r0, [r3]
    mov     r0, #-1
    pop     {r4-r5, pc}
.Lr_h11_ok:
    movs    r0, #0
    pop     {r4-r5, pc}

.Lr_h12: /* CCCD */
    ldrh    r0, [r4, #BLE_OFF_CCCD]
    strb    r0, [r5, #0]
    lsr     r0, r0, #8
    strb    r0, [r5, #1]
    movs    r0, #2
    pop     {r4-r5, pc}
    .size att_read_attr, .-att_read_attr

/* ============================================================================
 * u32 mc_ble_handle_att(BleHost *h, const u8 *req, u32 req_len,
 *                       u8 *rsp, u32 rsp_cap) -> rsp_len
 *   r0=h, r1=req, r2=req_len, r3=rsp, [sp+0]=rsp_cap
 * ============================================================================ */
    .section .text.mc_ble_handle_att, "ax", %progbits
    .global mc_ble_handle_att
    .thumb_func
    .type mc_ble_handle_att, %function
mc_ble_handle_att:
    push    {r4-r11, lr}            /* 36 bytes -> incoming rsp_cap at [sp+36] */
    /* Local stack (68 bytes -> 36+68=104, 8B aligned):
     *   [sp+0..3]   outgoing stack arg (5th arg for att_write_err)
     *   [sp+4..7]   err_code scratch
     *   [sp+8..23]  uuid_buf[16]
     *   [sp+24..47] val_buf[24]
     *   [sp+48..51] req_uuid_ptr / end_handle
     *   [sp+52..55] req_uuid_len / first_size
     *   [sp+56..59] out_len
     *   [sp+60..63] eff_mtu = min(h->mtu, rsp_cap)
     *   [sp+64..67] start_handle
     *   [sp+104]    incoming rsp_cap */
    sub     sp, sp, #68

    mov     r4, r0                  /* h */
    mov     r5, r1                  /* req */
    mov     r6, r2                  /* req_len */
    mov     r7, r3                  /* rsp */
    ldr     r8, [sp, #104]          /* rsp_cap */

    cmp     r6, #0
    beq     .Latt_ret0

    /* eff_mtu = min(h->mtu, rsp_cap) */
    ldrh    r0, [r4, #BLE_OFF_MTU]
    cmp     r0, r8
    it      hi
    movhi   r0, r8
    str     r0, [sp, #60]

    ldrb    r9, [r5, #0]            /* opcode */

    /* Dispatch opcode */
    cmp     r9, #ATT_OP_EXCHANGE_MTU_REQ
    beq     .Latt_mtu
    cmp     r9, #ATT_OP_FIND_INFO_REQ
    beq     .Latt_find_info
    cmp     r9, #ATT_OP_FIND_BY_TYPE_REQ
    beq     .Latt_find_by_type
    cmp     r9, #ATT_OP_READ_BY_TYPE_REQ
    beq     .Latt_read_by_type
    cmp     r9, #ATT_OP_READ_REQ
    beq     .Latt_read
    cmp     r9, #ATT_OP_READ_BLOB_REQ
    beq     .Latt_read
    cmp     r9, #ATT_OP_READ_BY_GROUP_REQ
    beq     .Latt_read_group
    cmp     r9, #ATT_OP_WRITE_REQ
    beq     .Latt_write
    cmp     r9, #ATT_OP_WRITE_CMD
    beq     .Latt_write

    /* Command bit (0x40): never answered */
    tst     r9, #0x40
    bne     .Latt_ret0

    /* Response / confirmation opcodes: ignore silently */
    cmp     r9, #0x1E
    beq     .Latt_ret0
    cmp     r9, #0x19
    bhi     .Latt_unsupp
    tst     r9, #1                  /* odd opcodes 0x01..0x19 are responses */
    bne     .Latt_ret0

.Latt_unsupp:
    movs    r3, #0
    movs    r0, #ATT_ERR_REQ_NOT_SUPP
    b       .Latt_send_err

/* --- EXCHANGE_MTU_REQ (0x02): [0x02, mtu_lo, mtu_hi] --- */
.Latt_mtu:
    cmp     r6, #3
    bne     .Latt_inv_pdu0
    ldrb    r0, [r5, #1]
    ldrb    r1, [r5, #2]
    orr     r0, r0, r1, lsl #8
    cmp     r0, #ATT_MTU_DEFAULT
    it      lo
    movlo   r0, #ATT_MTU_DEFAULT
    cmp     r0, #ATT_MTU_MAX
    it      hi
    movhi   r0, #ATT_MTU_MAX
    strh    r0, [r4, #BLE_OFF_MTU]

    cmp     r8, #3
    blo     .Latt_ret0
    movs    r0, #ATT_OP_EXCHANGE_MTU_RSP
    strb    r0, [r7, #0]
    movs    r0, #ATT_MTU_MAX
    strb    r0, [r7, #1]
    movs    r0, #0
    strb    r0, [r7, #2]
    movs    r0, #3
    b       .Latt_exit

/* --- FIND_INFO_REQ (0x04): [0x04, start_lo, start_hi, end_lo, end_hi] --- */
.Latt_find_info:
    cmp     r6, #5
    bne     .Latt_inv_pdu0
    ldrb    r10, [r5, #1]; ldrb r0, [r5, #2]; orr r10, r10, r0, lsl #8  /* start */
    ldrb    r11, [r5, #3]; ldrb r0, [r5, #4]; orr r11, r11, r0, lsl #8  /* end */
    str     r10, [sp, #64]
    cmp     r10, #0
    beq     .Latt_inv_handle_r10
    cmp     r10, r11
    bhi     .Latt_inv_handle_r10

    cmp     r11, #ATT_HANDLE_LAST
    it      hi
    movhi   r11, #ATT_HANDLE_LAST

    movs    r0, #0
    str     r0, [sp, #52]           /* first_fmt_len = 0 */
    movs    r0, #2
    str     r0, [sp, #56]           /* out_len = 2 */

.Lfi_loop:
    cmp     r10, r11
    bhi     .Lfi_done
    mov     r0, r10
    add     r1, sp, #8
    bl      att_attr_uuid           /* r0 = uuid_len (2 or 16) */
    cmp     r0, #0
    beq     .Lfi_done
    ldr     r1, [sp, #52]           /* first_len */
    cmp     r1, #0
    bne     .Lfi_chk_fmt
    /* Check room for first entry: 2 + 2 + uuid_len <= eff_mtu */
    ldr     r2, [sp, #60]
    adds    r3, r0, #4
    cmp     r3, r2
    bhi     .Lfi_done
    str     r0, [sp, #52]
    mov     r1, r0
.Lfi_chk_fmt:
    cmp     r0, r1
    bne     .Lfi_done
    ldr     r2, [sp, #56]           /* out_len */
    adds    r3, r2, #2
    adds    r3, r3, r0
    ldr     r12, [sp, #60]          /* eff_mtu */
    cmp     r3, r12
    bhi     .Lfi_done

    /* Append handle(2) + uuid(r0) */
    strb    r10, [r7, r2]
    adds    r2, r2, #1
    lsr     r12, r10, #8
    strb    r12, [r7, r2]
    adds    r2, r2, #1

    mov     r3, r0                  /* uuid_len */
    adds    r0, r7, r2
    add     r1, sp, #8
    mov     r2, r3
    bl      att_memcpy

    ldr     r2, [sp, #56]
    adds    r2, r2, #2
    adds    r2, r2, r3
    str     r2, [sp, #56]

    adds    r10, r10, #1
    b       .Lfi_loop

.Lfi_done:
    ldr     r1, [sp, #52]
    cmp     r1, #0
    beq     .Latt_not_found_start
    movs    r0, #ATT_OP_FIND_INFO_RSP
    strb    r0, [r7, #0]
    cmp     r1, #2
    ite     eq
    moveq   r0, #1                  /* format 1 = 16-bit UUIDs */
    movne   r0, #2                  /* format 2 = 128-bit UUIDs */
    strb    r0, [r7, #1]
    ldr     r0, [sp, #56]
    b       .Latt_exit

/* --- FIND_BY_TYPE_VALUE_REQ (0x06): [0x06, start(2), end(2), uuid16(2), val...] --- */
.Latt_find_by_type:
    cmp     r6, #5
    blo     .Latt_inv_pdu0
    ldrb    r10, [r5, #1]; ldrb r0, [r5, #2]; orr r10, r10, r0, lsl #8
    ldrb    r11, [r5, #3]; ldrb r0, [r5, #4]; orr r11, r11, r0, lsl #8
    str     r10, [sp, #64]
    cmp     r10, #0
    beq     .Latt_inv_handle_r10
    cmp     r10, r11
    bhi     .Latt_inv_handle_r10
    cmp     r6, #7
    blo     .Latt_inv_pdu_start

    cmp     r11, #ATT_HANDLE_LAST
    it      hi
    movhi   r11, #ATT_HANDLE_LAST

    movs    r0, #ATT_OP_FIND_BY_TYPE_RSP
    strb    r0, [r7, #0]
    movs    r0, #1
    str     r0, [sp, #56]           /* out_len = 1 */

.Lfbt_loop:
    cmp     r10, r11
    bhi     .Lfbt_done
    mov     r0, r10
    add     r1, sp, #8
    bl      att_attr_uuid
    cmp     r0, #2
    bne     .Lfbt_next
    /* Compare 16-bit UUID against req[5..6] */
    ldrb    r0, [sp, #8]
    ldrb    r1, [r5, #5]
    cmp     r0, r1
    bne     .Lfbt_next
    ldrb    r0, [sp, #9]
    ldrb    r1, [r5, #6]
    cmp     r0, r1
    bne     .Lfbt_next

    /* Read attribute value and compare with req[7..req_len] */
    mov     r0, r4
    mov     r1, r10
    add     r2, sp, #24
    add     r3, sp, #4
    bl      att_read_attr
    cmp     r0, #0
    blt     .Lfbt_next
    subs    r1, r6, #7              /* expected value len */
    cmp     r0, r1
    bne     .Lfbt_next
    mov     r2, r0
    add     r0, sp, #24
    adds    r1, r5, #7
    bl      att_ct_memeq
    cmp     r0, #0
    beq     .Lfbt_next

    /* Append handle(2) + group_end(2) if room <= eff_mtu */
    ldr     r2, [sp, #56]
    adds    r3, r2, #4
    ldr     r12, [sp, #60]
    cmp     r3, r12
    bhi     .Lfbt_next
    strb    r10, [r7, r2]
    lsr     r0, r10, #8
    adds    r1, r2, #1
    strb    r0, [r7, r1]
    mov     r0, r10
    bl      att_group_end
    ldr     r2, [sp, #56]
    adds    r1, r2, #2
    strb    r0, [r7, r1]
    lsr     r0, r0, #8
    adds    r1, r2, #3
    strb    r0, [r7, r1]
    adds    r2, r2, #4
    str     r2, [sp, #56]

.Lfbt_next:
    adds    r10, r10, #1
    b       .Lfbt_loop

.Lfbt_done:
    ldr     r0, [sp, #56]
    cmp     r0, #1
    beq     .Latt_not_found_start
    b       .Latt_exit

/* --- READ_BY_TYPE_REQ (0x08): [0x08, start(2), end(2), uuid(2 or 16)] --- */
.Latt_read_by_type:
    cmp     r6, #5
    blo     .Latt_inv_pdu0
    ldrb    r10, [r5, #1]; ldrb r0, [r5, #2]; orr r10, r10, r0, lsl #8
    ldrb    r11, [r5, #3]; ldrb r0, [r5, #4]; orr r11, r11, r0, lsl #8
    str     r10, [sp, #64]
    cmp     r10, #0
    beq     .Latt_inv_handle_r10
    cmp     r10, r11
    bhi     .Latt_inv_handle_r10

    subs    r0, r6, #5              /* req uuid len */
    cmp     r0, #2
    beq     .Lrbt_ulen_ok
    cmp     r0, #16
    bne     .Latt_inv_pdu_start
.Lrbt_ulen_ok:
    str     r0, [sp, #48]           /* req_uuid_len */

    cmp     r11, #ATT_HANDLE_LAST
    it      hi
    movhi   r11, #ATT_HANDLE_LAST

    mov     r0, #-1
    str     r0, [sp, #52]           /* first_val_len = -1 (none yet) */
    movs    r0, #2
    str     r0, [sp, #56]           /* out_len = 2 */

.Lrbt_loop:
    cmp     r10, r11
    bhi     .Lrbt_done
    mov     r0, r10
    add     r1, sp, #8
    bl      att_attr_uuid
    ldr     r1, [sp, #48]
    cmp     r0, r1
    bne     .Lrbt_next

    /* Compare UUID */
    mov     r2, r0
    add     r0, sp, #8
    adds    r1, r5, #5
    bl      att_ct_memeq
    cmp     r0, #0
    beq     .Lrbt_next

    /* Read attribute value */
    mov     r0, r4
    mov     r1, r10
    add     r2, sp, #24
    add     r3, sp, #4
    bl      att_read_attr
    cmp     r0, #0
    bge     .Lrbt_got_val

    /* Read error: if first match, return error; else stop */
    ldr     r1, [sp, #52]
    cmn     r1, #1
    bne     .Lrbt_done
    mov     r3, r10
    ldr     r0, [sp, #4]
    b       .Latt_send_err

.Lrbt_got_val:
    /* r0 = val_len */
    ldr     r1, [sp, #52]
    cmn     r1, #1
    bne     .Lrbt_subsequent

    /* First match: kept = min(val_len, eff_mtu - 4, 253) */
    ldr     r2, [sp, #60]           /* eff_mtu */
    cmp     r2, #4
    blo     .Latt_ret0
    subs    r2, r2, #4
    mov     r3, r0                  /* kept = val_len */
    cmp     r3, r2
    it      hi
    movhi   r3, r2
    cmp     r3, #253
    it      hi
    movhi   r3, #253

    str     r0, [sp, #52]           /* remember full val_len */
    movs    r1, #ATT_OP_READ_BY_TYPE_RSP
    strb    r1, [r7, #0]
    adds    r1, r3, #2
    strb    r1, [r7, #1]            /* pair_len = 2 + kept */

    strb    r10, [r7, #2]
    lsr     r1, r10, #8
    strb    r1, [r7, #3]
    adds    r0, r7, #4
    add     r1, sp, #24
    mov     r2, r3
    bl      att_memcpy
    adds    r2, r3, #4
    str     r2, [sp, #56]
    b       .Lrbt_next

.Lrbt_subsequent:
    /* Subsequent match: must have same val_len and fit whole in eff_mtu */
    cmp     r0, r1
    bne     .Lrbt_done
    ldr     r2, [sp, #56]
    adds    r3, r2, #2
    adds    r3, r3, r0
    ldr     r12, [sp, #60]
    cmp     r3, r12
    bhi     .Lrbt_done

    mov     r3, r0                  /* val_len */
    strb    r10, [r7, r2]
    adds    r2, r2, #1
    lsr     r12, r10, #8
    strb    r12, [r7, r2]
    adds    r2, r2, #1
    adds    r0, r7, r2
    add     r1, sp, #24
    mov     r2, r3
    bl      att_memcpy

    ldr     r2, [sp, #56]
    adds    r2, r2, #2
    adds    r2, r2, r3
    str     r2, [sp, #56]

.Lrbt_next:
    adds    r10, r10, #1
    b       .Lrbt_loop

.Lrbt_done:
    ldr     r1, [sp, #52]
    cmn     r1, #1
    beq     .Latt_not_found_start
    ldr     r0, [sp, #56]
    b       .Latt_exit

/* --- READ_REQ (0x0A) & READ_BLOB_REQ (0x0C) --- */
.Latt_read:
    cmp     r9, #ATT_OP_READ_REQ
    bne     .Latt_read_blob
    cmp     r6, #3
    bne     .Latt_inv_pdu0
    movs    r11, #0                 /* offset = 0 */
    b       .Latt_read_do
.Latt_read_blob:
    cmp     r6, #5
    bne     .Latt_inv_pdu0
    ldrb    r11, [r5, #3]; ldrb r0, [r5, #4]; orr r11, r11, r0, lsl #8
.Latt_read_do:
    ldrb    r10, [r5, #1]; ldrb r0, [r5, #2]; orr r10, r10, r0, lsl #8  /* handle */
    mov     r0, r4
    mov     r1, r10
    add     r2, sp, #24
    add     r3, sp, #4
    bl      att_read_attr
    cmp     r0, #0
    bge     .Latt_read_ok
    mov     r3, r10
    ldr     r0, [sp, #4]
    b       .Latt_send_err
.Latt_read_ok:
    /* Check offset <= val_len */
    cmp     r11, r0
    bls     .Latt_read_copy
    mov     r3, r10
    movs    r0, #ATT_ERR_INVALID_OFFSET
    b       .Latt_send_err
.Latt_read_copy:
    subs    r2, r0, r11             /* rem = val_len - offset */
    ldr     r1, [sp, #60]           /* eff_mtu */
    cmp     r1, #0
    beq     .Latt_ret0
    subs    r1, r1, #1              /* max payload */
    cmp     r2, r1
    it      hi
    movhi   r2, r1
    adds    r0, r9, #1              /* 0x0B or 0x0D */
    strb    r0, [r7, #0]
    mov     r10, r2                 /* save copied len */
    adds    r0, r7, #1
    add     r1, sp, #24
    adds    r1, r1, r11
    bl      att_memcpy
    adds    r0, r10, #1
    b       .Latt_exit

/* --- READ_BY_GROUP_TYPE_REQ (0x10): [0x10, start(2), end(2), uuid(2 or 16)] --- */
.Latt_read_group:
    cmp     r6, #5
    blo     .Latt_inv_pdu0
    ldrb    r10, [r5, #1]; ldrb r0, [r5, #2]; orr r10, r10, r0, lsl #8
    ldrb    r11, [r5, #3]; ldrb r0, [r5, #4]; orr r11, r11, r0, lsl #8
    str     r10, [sp, #64]
    cmp     r10, #0
    beq     .Latt_inv_handle_r10
    cmp     r10, r11
    bhi     .Latt_inv_handle_r10

    subs    r0, r6, #5
    cmp     r0, #2
    beq     .Lrg_chk_2800
    cmp     r0, #16
    bne     .Latt_inv_pdu_start
    /* 16-byte UUID is never 0x2800 */
    mov     r3, r10
    movs    r0, #ATT_ERR_UNSUPP_GROUP_TYPE
    b       .Latt_send_err
.Lrg_chk_2800:
    ldrb    r0, [r5, #5]
    ldrb    r1, [r5, #6]
    orr     r0, r0, r1, lsl #8
    movw    r1, #0x2800
    cmp     r0, r1
    beq     .Lrg_ok
    mov     r3, r10
    movs    r0, #ATT_ERR_UNSUPP_GROUP_TYPE
    b       .Latt_send_err
.Lrg_ok:
    movs    r0, #0
    str     r0, [sp, #52]           /* first_vlen = 0 */
    movs    r0, #2
    str     r0, [sp, #56]           /* out_len = 2 */

    /* Iterate the 3 primary service handles: 1, 6, 7 */
    movs    r0, #1
    str     r0, [sp, #48]           /* svc_idx = 0->1, 1->6, 2->7 */
    movs    r6, #0
.Lrg_loop:
    cmp     r6, #3
    beq     .Lrg_done
    cmp     r6, #0
    it      eq
    moveq   r0, #1
    cmp     r6, #1
    it      eq
    moveq   r0, #6
    cmp     r6, #2
    it      eq
    moveq   r0, #7
    str     r0, [sp, #48]           /* cur_handle */

    cmp     r0, r10                 /* cur < start ? */
    blo     .Lrg_next
    cmp     r0, r11                 /* cur > end ? */
    bhi     .Lrg_next

    /* Read service UUID value */
    mov     r1, r0
    mov     r0, r4
    add     r2, sp, #24
    add     r3, sp, #4
    bl      att_read_attr           /* r0 = vlen (2 or 16) */

    ldr     r1, [sp, #52]           /* first_vlen */
    cmp     r1, #0
    bne     .Lrg_chk_len
    ldr     r2, [sp, #60]           /* eff_mtu */
    adds    r3, r0, #6
    cmp     r3, r2
    bhi     .Lrg_done
    str     r0, [sp, #52]
    movs    r2, #ATT_OP_READ_BY_GROUP_RSP
    strb    r2, [r7, #0]
    adds    r2, r0, #4
    strb    r2, [r7, #1]
    mov     r1, r0
.Lrg_chk_len:
    cmp     r0, r1
    bne     .Lrg_done
    ldr     r2, [sp, #56]
    adds    r3, r2, #4
    adds    r3, r3, r0
    ldr     r12, [sp, #60]
    cmp     r3, r12
    bhi     .Lrg_done

    mov     r3, r0                  /* vlen */
    ldr     r0, [sp, #48]           /* cur_handle */
    strb    r0, [r7, r2]
    lsr     r1, r0, #8
    adds    r12, r2, #1
    strb    r1, [r7, r12]
    bl      att_group_end
    ldr     r2, [sp, #56]
    adds    r12, r2, #2
    strb    r0, [r7, r12]
    lsr     r1, r0, #8
    adds    r12, r2, #3
    strb    r1, [r7, r12]

    adds    r0, r7, r2
    adds    r0, r0, #4
    add     r1, sp, #24
    mov     r2, r3
    bl      att_memcpy

    ldr     r2, [sp, #56]
    adds    r2, r2, #4
    adds    r2, r2, r3
    str     r2, [sp, #56]

.Lrg_next:
    adds    r6, r6, #1
    b       .Lrg_loop

.Lrg_done:
    ldr     r1, [sp, #52]
    cmp     r1, #0
    beq     .Latt_not_found_start
    ldr     r0, [sp, #56]
    b       .Latt_exit

/* --- WRITE_REQ (0x12) & WRITE_CMD (0x52): [op, handle(2), value...] --- */
.Latt_write:
    cmp     r6, #3
    blo     .Latt_write_inv_pdu
    ldrb    r10, [r5, #1]; ldrb r0, [r5, #2]; orr r10, r10, r0, lsl #8  /* handle */
    subs    r11, r6, #3             /* val_len */

    cmp     r10, #ATT_HANDLE_RX
    beq     .Lw_rx
    cmp     r10, #ATT_HANDLE_CCCD
    beq     .Lw_cccd
    cmp     r10, #1
    blo     .Lw_inv_handle
    cmp     r10, #ATT_HANDLE_LAST
    bhi     .Lw_inv_handle
    movs    r0, #ATT_ERR_WRITE_NOT_PERM
    b       .Lw_err

.Lw_inv_handle:
    movs    r0, #ATT_ERR_INVALID_HANDLE
    b       .Lw_err

.Latt_write_inv_pdu:
    tst     r9, #0x40
    bne     .Latt_ret0
    b       .Latt_inv_pdu0

.Lw_rx:
    ldrb    r0, [r4, #BLE_OFF_AUTHENTICATED]
    cmp     r0, #0
    bne     .Lw_rx_auth
    b       .Lw_refusal
.Lw_rx_auth:
    cmp     r11, #COMP_MAX_FRAME_SIZE
    bhi     .Lw_bad_len
    strh    r11, [r4, #BLE_OFF_RX_LEN]
    add     r0, r4, #BLE_OFF_RX_BUF
    adds    r1, r5, #3
    mov     r2, r11
    bl      att_memcpy
    b       .Lw_ok

.Lw_cccd:
    ldrb    r0, [r4, #BLE_OFF_AUTHENTICATED]
    cmp     r0, #0
    bne     .Lw_cccd_auth
    b       .Lw_refusal
.Lw_cccd_auth:
    cmp     r11, #2
    bne     .Lw_bad_len
    ldrb    r0, [r5, #3]
    ldrb    r1, [r5, #4]
    orr     r0, r0, r1, lsl #8
    strh    r0, [r4, #BLE_OFF_CCCD]
    b       .Lw_ok

.Lw_refusal:
    ldrb    r1, [r4, #BLE_OFF_KEYED]
    cmp     r1, #0
    ite     ne
    movne   r0, #ATT_ERR_INSUFF_ENC
    moveq   r0, #ATT_ERR_INSUFF_AUTH
    b       .Lw_err

.Lw_bad_len:
    movs    r0, #ATT_ERR_INVALID_VAL_LEN
.Lw_err:
    tst     r9, #0x40               /* WRITE_CMD (0x52) is NEVER answered */
    bne     .Latt_ret0
    mov     r3, r10
    b       .Latt_send_err

.Lw_ok:
    tst     r9, #0x40               /* WRITE_CMD: no response */
    bne     .Latt_ret0
    cmp     r8, #0
    beq     .Latt_ret0
    movs    r0, #ATT_OP_WRITE_RSP
    strb    r0, [r7, #0]
    movs    r0, #1
    b       .Latt_exit

/* --- Common ATT Error Paths --- */
.Latt_inv_pdu0:
    movs    r3, #0
    movs    r0, #ATT_ERR_INVALID_PDU
    b       .Latt_send_err

.Latt_inv_pdu_start:
    ldr     r3, [sp, #64]
    movs    r0, #ATT_ERR_INVALID_PDU
    b       .Latt_send_err

.Latt_inv_handle_r10:
    mov     r3, r10
    movs    r0, #ATT_ERR_INVALID_HANDLE
    b       .Latt_send_err

.Latt_not_found_start:
    ldr     r3, [sp, #64]
    movs    r0, #ATT_ERR_ATTR_NOT_FOUND

.Latt_send_err:
    str     r0, [sp, #0]            /* 5th arg = err_code */
    mov     r0, r7                  /* rsp */
    mov     r1, r8                  /* rsp_cap */
    mov     r2, r9                  /* req_op */
    /* r3 = handle */
    bl      att_write_err
    b       .Latt_exit

.Latt_ret0:
    movs    r0, #0

.Latt_exit:
    add     sp, sp, #68
    pop     {r4-r11, pc}
    .size mc_ble_handle_att, .-mc_ble_handle_att

/* ============================================================================
 * u32 mc_ble_build_notify(const BleHost *h, const u8 *data, u32 len,
 *                         u8 *out, u32 out_cap) -> out_len
 *   Builds ATT Handle Value Notification (0x1B) on TX handle 11 if
 *   authenticated && (cccd & 1).
 * ============================================================================ */
    .section .text.mc_ble_build_notify, "ax", %progbits
    .global mc_ble_build_notify
    .thumb_func
    .type mc_ble_build_notify, %function
mc_ble_build_notify:
    push    {r4-r6, lr}
    ldrb    r4, [r0, #BLE_OFF_AUTHENTICATED]
    cmp     r4, #0
    beq     .Lntf_ret0
    ldrh    r4, [r0, #BLE_OFF_CCCD]
    tst     r4, #1
    beq     .Lntf_ret0

    ldr     r5, [sp, #16]           /* out_cap */
    ldrh    r4, [r0, #BLE_OFF_MTU]
    cmp     r4, r5
    it      hi
    movhi   r4, r5
    cmp     r4, #3
    blo     .Lntf_ret0
    subs    r4, r4, #3              /* max data bytes */
    cmp     r2, r4
    it      hi
    movhi   r2, r4

    movs    r0, #ATT_OP_HANDLE_VALUE_NTF
    strb    r0, [r3, #0]
    movs    r0, #ATT_HANDLE_TX
    strb    r0, [r3, #1]
    movs    r0, #0
    strb    r0, [r3, #2]

    mov     r4, r2                  /* save len */
    adds    r0, r3, #3
    /* r1 = data, r2 = len */
    bl      att_memcpy
    adds    r0, r4, #3
    pop     {r4-r6, pc}

.Lntf_ret0:
    movs    r0, #0
    pop     {r4-r6, pc}
    .size mc_ble_build_notify, .-mc_ble_build_notify

/* ============================================================================
 * Bond Table & RPA Resolution
 * ============================================================================ */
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
