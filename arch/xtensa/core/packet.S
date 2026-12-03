/* ============================================================================
 * MeshCore Pure Xtensa LX7 Assembly — Packet Wire Codec, Hash & Seen Table
 * Windowed ABI, dc232b + ESP32-S3 compatible (no muluh/mulsh/quou/remu).
 * ============================================================================ */

#undef BOARD_HELTEC_V4
#undef BOARD_HELTEC_V3
#undef BOARD_HELTEC_PAPER
#undef BOARD_T3S3
#include "meshcore_consts.inc"

    .text

/* ----------------------------------------------------------------------------
 * u32 mc_packet_parse(const u8 *raw, u32 raw_len, Packet *pkt)
 *   a2 = raw, a3 = raw_len, a4 = pkt
 *   Returns 1 on success, 0 on invalid/truncated frame.
 * ---------------------------------------------------------------------------- */
    .align 4
    .global mc_packet_parse
    .type mc_packet_parse, @function
mc_packet_parse:
    entry   sp, 16

    /* Zero entire Packet struct (264 bytes = 66 u32s) */
    mov     a8, a4
    movi    a9, 0
    movi    a10, PKT_STRUCT_SIZE
.Lparse_zero:
    s32i    a9, a8, 0
    addi    a8, a8, 4
    addi    a10, a10, -4
    bnez    a10, .Lparse_zero

    /* Need at least 2 bytes: header + path_len */
    movi    a8, 2
    bltu    a3, a8, .Lparse_err

    /* Read header */
    l8ui    a5, a2, 0
    s8i     a5, a4, PKT_OFF_HEADER

    /* Check payload version: (header >> 6) & 3 <= MC_PAYLOAD_VER_1 (0) */
    extui   a8, a5, MC_PH_VER_SHIFT, 2
    bnez    a8, .Lparse_err

    movi    a6, 1                   /* i = 1 */

    /* Check if route has 4-byte transport codes (route == 0 or 3) */
    extui   a8, a5, 0, 2
    beqz    a8, .Lparse_tc
    movi    a9, MC_ROUTE_TRANSPORT_DIRECT
    bne     a8, a9, .Lparse_no_tc

.Lparse_tc:
    /* Need i + 4 + 1 <= raw_len (4B transport codes + 1B path_len) */
    addi    a9, a6, 5
    bltu    a3, a9, .Lparse_err

    add     a10, a2, a6
    l8ui    a8, a10, 0
    l8ui    a9, a10, 1
    slli    a9, a9, 8
    or      a8, a8, a9
    s16i    a8, a4, PKT_OFF_TC0

    l8ui    a8, a10, 2
    l8ui    a9, a10, 3
    slli    a9, a9, 8
    or      a8, a8, a9
    s16i    a8, a4, PKT_OFF_TC1

    addi    a6, a6, 4

.Lparse_no_tc:
    /* Need i < raw_len for path_len */
    bgeu    a6, a3, .Lparse_err
    add     a10, a2, a6
    l8ui    a7, a10, 0              /* a7 = path_len */
    s8i     a7, a4, PKT_OFF_PATH_LEN
    addi    a6, a6, 1

    /* Validate path_len: mode = path_len >> 6; reject mode == 3 (hash_size == 4) */
    extui   a8, a7, 6, 2
    movi    a9, 3
    beq     a8, a9, .Lparse_err

    addi    a8, a8, 1               /* hash_size = 1..3 */
    extui   a9, a7, 0, 6            /* hash_count = path_len & 0x3F */
    mull    a10, a8, a9             /* a10 = path_bytes */

    /* Check path_bytes <= MC_MAX_PATH_SIZE (64) and i + path_bytes <= raw_len */
    movi    a11, MC_MAX_PATH_SIZE
    bltu    a11, a10, .Lparse_err
    add     a11, a6, a10
    bltu    a3, a11, .Lparse_err

    /* Copy path bytes */
    beqz    a10, .Lparse_path_done
    add     a11, a2, a6             /* src = raw + i */
    addi    a12, a4, PKT_OFF_PATH   /* dst = pkt + PKT_OFF_PATH */
    mov     a13, a10
.Lparse_cp_path:
    l8ui    a14, a11, 0
    s8i     a14, a12, 0
    addi    a11, a11, 1
    addi    a12, a12, 1
    addi    a13, a13, -1
    bnez    a13, .Lparse_cp_path
    add     a6, a6, a10

.Lparse_path_done:
    /* Remaining bytes = payload_len */
    sub     a10, a3, a6
    movi    a11, MC_MAX_PACKET_PAYLOAD
    bltu    a11, a10, .Lparse_err
    s16i    a10, a4, PKT_OFF_PAYLOAD_LEN

    beqz    a10, .Lparse_ok
    add     a11, a2, a6             /* src = raw + i */
    addi    a12, a4, PKT_OFF_PAYLOAD
.Lparse_cp_pay:
    l8ui    a14, a11, 0
    s8i     a14, a12, 0
    addi    a11, a11, 1
    addi    a12, a12, 1
    addi    a10, a10, -1
    bnez    a10, .Lparse_cp_pay

.Lparse_ok:
    movi    a2, 1
    retw.n

.Lparse_err:
    movi    a2, 0
    retw.n
    .size mc_packet_parse, .-mc_packet_parse


/* ----------------------------------------------------------------------------
 * i32 mc_packet_encode(const Packet *pkt, u8 *raw255)
 *   a2 = pkt, a3 = raw255
 *   Returns encoded byte length, or -1 if invalid / > 255 bytes.
 * ---------------------------------------------------------------------------- */
    .align 4
    .global mc_packet_encode
    .type mc_packet_encode, @function
mc_packet_encode:
    entry   sp, 16

    /* Validate path_len */
    l8ui    a4, a2, PKT_OFF_PATH_LEN
    extui   a8, a4, 6, 2
    movi    a9, 3
    beq     a8, a9, .Lenc_err
    addi    a8, a8, 1               /* hash_size = 1..3 */
    extui   a9, a4, 0, 6            /* hash_count */
    mull    a5, a8, a9              /* a5 = path_bytes */
    movi    a9, MC_MAX_PATH_SIZE
    bltu    a9, a5, .Lenc_err

    /* Validate payload_len */
    l16ui   a6, a2, PKT_OFF_PAYLOAD_LEN
    movi    a9, MC_MAX_PACKET_PAYLOAD
    bltu    a9, a6, .Lenc_err

    /* Header and transport codes check */
    l8ui    a7, a2, PKT_OFF_HEADER
    extui   a8, a7, 0, 2
    movi    a9, 0                   /* tc_bytes = 0 */
    beqz    a8, .Lenc_has_tc
    movi    a10, MC_ROUTE_TRANSPORT_DIRECT
    bne     a8, a10, .Lenc_chk_mtu
.Lenc_has_tc:
    movi    a9, 4

.Lenc_chk_mtu:
    /* total = 2 + tc_bytes + path_bytes + payload_len <= 255 */
    addi    a10, a9, 2
    add     a10, a10, a5
    add     a10, a10, a6
    movi    a11, MC_MAX_TRANS_UNIT
    bltu    a11, a10, .Lenc_err

    /* Write header */
    mov     a11, a3                 /* out ptr */
    s8i     a7, a11, 0
    addi    a11, a11, 1

    /* Write optional transport codes (LE) */
    beqz    a9, .Lenc_write_plen
    l16ui   a12, a2, PKT_OFF_TC0
    s8i     a12, a11, 0
    extui   a13, a12, 8, 8
    s8i     a13, a11, 1
    l16ui   a12, a2, PKT_OFF_TC1
    s8i     a12, a11, 2
    extui   a13, a12, 8, 8
    s8i     a13, a11, 3
    addi    a11, a11, 4

.Lenc_write_plen:
    s8i     a4, a11, 0
    addi    a11, a11, 1

    /* Copy path bytes */
    beqz    a5, .Lenc_cp_pay_chk
    addi    a12, a2, PKT_OFF_PATH
    mov     a13, a5
.Lenc_cp_path:
    l8ui    a14, a12, 0
    s8i     a14, a11, 0
    addi    a12, a12, 1
    addi    a11, a11, 1
    addi    a13, a13, -1
    bnez    a13, .Lenc_cp_path

.Lenc_cp_pay_chk:
    beqz    a6, .Lenc_done
    addi    a12, a2, PKT_OFF_PAYLOAD
    mov     a13, a6
.Lenc_cp_pay:
    l8ui    a14, a12, 0
    s8i     a14, a11, 0
    addi    a12, a12, 1
    addi    a11, a11, 1
    addi    a13, a13, -1
    bnez    a13, .Lenc_cp_pay

.Lenc_done:
    sub     a2, a11, a3             /* total encoded bytes */
    retw.n

.Lenc_err:
    movi    a2, -1
    retw.n
    .size mc_packet_encode, .-mc_packet_encode


/* ----------------------------------------------------------------------------
 * void mc_packet_hash(const Packet *pkt, u8 *hash8)
 *   a2 = pkt, a3 = hash8
 *   SHA-256([payload_type] || (if TRACE: [path_len, 0]) || payload)[0..8]
 *   Stack frame: [0..191] hash_in (192B), [192..223] digest (32B), [224..255] save (32B)
 * ---------------------------------------------------------------------------- */
    .align 4
    .global mc_packet_hash
    .type mc_packet_hash, @function
mc_packet_hash:
    entry   sp, 256

    /* a2 = pkt, a3 = hash8 (both preserved across call8) */
    l8ui    a8, a2, PKT_OFF_HEADER
    extui   a8, a8, MC_PH_TYPE_SHIFT, 4   /* payload_type */
    s8i     a8, sp, 0
    movi    a9, 1                         /* buf_len = 1 */

    /* If TRACE (9), append [path_len, 0] */
    movi    a10, MC_PT_TRACE
    bne     a8, a10, .Lhash_pay
    l8ui    a10, a2, PKT_OFF_PATH_LEN
    s8i     a10, sp, 1
    movi    a10, 0
    s8i     a10, sp, 2
    movi    a9, 3

.Lhash_pay:
    l16ui   a10, a2, PKT_OFF_PAYLOAD_LEN
    movi    a11, MC_MAX_PACKET_PAYLOAD
    bgeu    a11, a10, .Lhash_pay_ok
    mov     a10, a11
.Lhash_pay_ok:
    beqz    a10, .Lhash_do_sha
    addi    a11, a2, PKT_OFF_PAYLOAD
    add     a12, sp, a9
    add     a9, a9, a10             /* total input len */
.Lhash_cp:
    l8ui    a13, a11, 0
    s8i     a13, a12, 0
    addi    a11, a11, 1
    addi    a12, a12, 1
    addi    a10, a10, -1
    bnez    a10, .Lhash_cp

.Lhash_do_sha:
    /* Call mc_sha256(sp, a9, sp + 192) */
    mov     a10, sp
    mov     a11, a9
    movi    a12, 192
    add     a12, sp, a12
    call8   mc_sha256

    /* Copy first 8 bytes of digest to hash8 (a3) */
    movi    a8, 192
    add     a8, sp, a8
    mov     a9, a3
    movi    a10, MC_MAX_HASH_SIZE
.Lhash_out:
    l8ui    a11, a8, 0
    s8i     a11, a9, 0
    addi    a8, a8, 1
    addi    a9, a9, 1
    addi    a10, a10, -1
    bnez    a10, .Lhash_out

    retw.n
    .size mc_packet_hash, .-mc_packet_hash


/* ----------------------------------------------------------------------------
 * u32 mc_seen_check_add(SeenTable *tbl, const u8 *hash8)
 *   a2 = tbl, a3 = hash8
 *   Returns 1 if already seen, 0 if newly inserted.
 * ---------------------------------------------------------------------------- */
    .align 4
    .global mc_seen_check_add
    .type mc_seen_check_add, @function
mc_seen_check_add:
    entry   sp, 16

    l32i    a4, a2, SEEN_OFF_COUNT
    movi    a8, SEEN_CAPACITY
    bgeu    a8, a4, .Lseen_cnt_ok
    mov     a4, a8
.Lseen_cnt_ok:
    beqz    a4, .Lseen_insert

    addi    a5, a2, SEEN_OFF_ENTRIES
    movi    a6, 0                   /* idx = 0 */

.Lseen_scan:
    /* Compare 8 bytes at a5 vs a3 */
    movi    a7, 0
.Lseen_cmp:
    add     a8, a5, a7
    add     a9, a3, a7
    l8ui    a10, a8, 0
    l8ui    a11, a9, 0
    bne     a10, a11, .Lseen_next
    addi    a7, a7, 1
    movi    a12, MC_MAX_HASH_SIZE
    bltu    a7, a12, .Lseen_cmp

    /* Found match! */
    movi    a2, 1
    retw.n

.Lseen_next:
    addi    a5, a5, MC_MAX_HASH_SIZE
    addi    a6, a6, 1
    bltu    a6, a4, .Lseen_scan

.Lseen_insert:
    l32i    a5, a2, SEEN_OFF_HEAD
    extui   a5, a5, 0, 7            /* head & 127 */
    slli    a6, a5, 3               /* head * 8 */
    addi    a7, a2, SEEN_OFF_ENTRIES
    add     a7, a7, a6

    movi    a8, 0
.Lseen_store:
    add     a9, a3, a8
    add     a10, a7, a8
    l8ui    a11, a9, 0
    s8i     a11, a10, 0
    addi    a8, a8, 1
    movi    a12, MC_MAX_HASH_SIZE
    bltu    a8, a12, .Lseen_store

    /* head = (head + 1) & 127 */
    addi    a5, a5, 1
    extui   a5, a5, 0, 7
    s32i    a5, a2, SEEN_OFF_HEAD

    /* if count < 128: count++ */
    movi    a8, SEEN_CAPACITY
    bgeu    a4, a8, .Lseen_ret_new
    addi    a4, a4, 1
    s32i    a4, a2, SEEN_OFF_COUNT

.Lseen_ret_new:
    movi    a2, 0
    retw.n
    .size mc_seen_check_add, .-mc_seen_check_add
