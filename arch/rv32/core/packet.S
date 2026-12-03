/* ============================================================================
 * MeshCore Pure Assembly (RV32IMAC) — Packet Wire Format, Hash & SeenTable
 * Implements:
 *   mc_packet_parse(const u8 *raw, u32 raw_len, Packet *pkt) -> u32 (1=ok,0=err)
 *   mc_packet_encode(const Packet *pkt, u8 *raw255) -> i32 len_or_neg1
 *   mc_packet_hash(const Packet *pkt, u8 *hash8)
 *   mc_seen_check_add(SeenTable *tbl, const u8 *hash8) -> u32 (1=dup,0=new)
 * ============================================================================ */

.include "meshcore_consts.inc"

/* ----------------------------------------------------------------------------
 * u32 mc_packet_parse(const u8 *raw, u32 raw_len, Packet *pkt)
 *   a0 = raw, a1 = raw_len, a2 = pkt
 *   Returns 1 on valid packet, 0 on error.
 * ---------------------------------------------------------------------------- */
.section .text.mc_packet_parse, "ax", @progbits
.balign 4
.globl mc_packet_parse
.type mc_packet_parse, @function
mc_packet_parse:
    /* Quick bounds check: need at least header + path_len (2 bytes) */
    li      t0, 2
    bltu    a1, t0, .Lparse_err
    beqz    a0, .Lparse_err
    beqz    a2, .Lparse_err

    /* Zero Packet struct (264 bytes = 66 words) */
    mv      t0, a2
    addi    t1, a2, PKT_STRUCT_SIZE
.Lparse_zero:
    sw      zero, 0(t0)
    addi    t0, t0, 4
    bltu    t0, t1, .Lparse_zero

    /* Read header byte at raw[0] */
    lbu     t2, 0(a0)
    sb      t2, PKT_OFF_HEADER(a2)
    li      t3, 1                       /* i = 1 */

    /* Validate payload version <= MC_PAYLOAD_VER_1 (0) */
    srli    t0, t2, MC_PH_VER_SHIFT
    andi    t0, t0, MC_PH_VER_MASK
    bnez    t0, .Lparse_err

    /* Check if route has transport codes (route == 0 or route == 3) */
    andi    t0, t2, MC_PH_ROUTE_MASK
    beqz    t0, .Lparse_has_tc
    li      t1, MC_ROUTE_TRANSPORT_DIRECT
    bne     t0, t1, .Lparse_no_tc

.Lparse_has_tc:
    /* Need i + 4 <= raw_len */
    addi    t0, t3, 4
    bgtu    t0, a1, .Lparse_err
    add     t4, a0, t3
    /* tc0 = raw[i] | (raw[i+1] << 8) */
    lbu     t0, 0(t4)
    lbu     t1, 1(t4)
    slli    t1, t1, 8
    or      t0, t0, t1
    sh      t0, PKT_OFF_TC0(a2)
    /* tc1 = raw[i+2] | (raw[i+3] << 8) */
    lbu     t0, 2(t4)
    lbu     t1, 3(t4)
    slli    t1, t1, 8
    or      t0, t0, t1
    sh      t0, PKT_OFF_TC1(a2)
    addi    t3, t3, 4

.Lparse_no_tc:
    /* Need i < raw_len for path_len byte */
    bgeu    t3, a1, .Lparse_err
    add     t4, a0, t3
    lbu     t5, 0(t4)                   /* t5 = path_len */
    sb      t5, PKT_OFF_PATH_LEN(a2)
    addi    t3, t3, 1

    /* Validate hash mode: (path_len >> 6) == 3 is reserved (hash_size == 4) */
    srli    t0, t5, 6
    li      t1, 3
    beq     t0, t1, .Lparse_err
    addi    t0, t0, 1                   /* hash_size = 1..3 */
    andi    t1, t5, MC_PATH_HASH_COUNT_MASK
    mul     t6, t0, t1                  /* t6 = path_bytes */

    /* Check path_bytes <= MC_MAX_PATH_SIZE and i + path_bytes <= raw_len */
    li      t0, MC_MAX_PATH_SIZE
    bgtu    t6, t0, .Lparse_err
    add     t0, t3, t6
    bgtu    t0, a1, .Lparse_err

    /* Copy path_bytes from raw + i to pkt->path */
    beqz    t6, .Lparse_path_done
    add     t4, a0, t3
    addi    t5, a2, PKT_OFF_PATH
    mv      t0, t6
.Lparse_copy_path:
    lbu     t1, 0(t4)
    sb      t1, 0(t5)
    addi    t4, t4, 1
    addi    t5, t5, 1
    addi    t0, t0, -1
    bnez    t0, .Lparse_copy_path
    add     t3, t3, t6

.Lparse_path_done:
    /* Remaining bytes are payload */
    sub     t6, a1, t3                  /* payload_len = raw_len - i */
    li      t0, MC_MAX_PACKET_PAYLOAD
    bgtu    t6, t0, .Lparse_err
    sh      t6, PKT_OFF_PAYLOAD_LEN(a2)

    beqz    t6, .Lparse_ok
    add     t4, a0, t3
    addi    t5, a2, PKT_OFF_PAYLOAD
    mv      t0, t6
.Lparse_copy_payload:
    lbu     t1, 0(t4)
    sb      t1, 0(t5)
    addi    t4, t4, 1
    addi    t5, t5, 1
    addi    t0, t0, -1
    bnez    t0, .Lparse_copy_payload

.Lparse_ok:
    li      a0, 1
    ret

.Lparse_err:
    li      a0, 0
    ret
.size mc_packet_parse, .-mc_packet_parse

/* ----------------------------------------------------------------------------
 * i32 mc_packet_encode(const Packet *pkt, u8 *raw255)
 *   a0 = pkt, a1 = raw255
 *   Returns total wire length (0..255) or -1 on invalid/overflow.
 * ---------------------------------------------------------------------------- */
.section .text.mc_packet_encode, "ax", @progbits
.balign 4
.globl mc_packet_encode
.type mc_packet_encode, @function
mc_packet_encode:
    beqz    a0, .Lenc_err
    beqz    a1, .Lenc_err

    /* Validate path_len */
    lbu     t5, PKT_OFF_PATH_LEN(a0)
    srli    t0, t5, 6
    li      t1, 3
    beq     t0, t1, .Lenc_err
    addi    t0, t0, 1                   /* hash_size = 1..3 */
    andi    t1, t5, MC_PATH_HASH_COUNT_MASK
    mul     t6, t0, t1                  /* t6 = path_bytes */
    li      t0, MC_MAX_PATH_SIZE
    bgtu    t6, t0, .Lenc_err

    /* Validate payload_len */
    lhu     a2, PKT_OFF_PAYLOAD_LEN(a0)
    li      t0, MC_MAX_PACKET_PAYLOAD
    bgtu    a2, t0, .Lenc_err

    /* Write header */
    lbu     t2, PKT_OFF_HEADER(a0)
    sb      t2, 0(a1)
    li      t3, 1                       /* i = 1 */

    /* Transport codes? */
    andi    t0, t2, MC_PH_ROUTE_MASK
    beqz    t0, .Lenc_tc
    li      t1, MC_ROUTE_TRANSPORT_DIRECT
    bne     t0, t1, .Lenc_no_tc

.Lenc_tc:
    lhu     t0, PKT_OFF_TC0(a0)
    sb      t0, 1(a1)
    srli    t0, t0, 8
    sb      t0, 2(a1)
    lhu     t0, PKT_OFF_TC1(a0)
    sb      t0, 3(a1)
    srli    t0, t0, 8
    sb      t0, 4(a1)
    li      t3, 5

.Lenc_no_tc:
    /* Write path_len */
    add     t4, a1, t3
    sb      t5, 0(t4)
    addi    t3, t3, 1

    /* Total length check <= MC_MAX_TRANS_UNIT (255) */
    add     t0, t3, t6
    add     t0, t0, a2
    li      t1, MC_MAX_TRANS_UNIT
    bgtu    t0, t1, .Lenc_err

    /* Copy path */
    beqz    t6, .Lenc_path_done
    addi    t4, a0, PKT_OFF_PATH
    add     t5, a1, t3
    mv      t0, t6
.Lenc_copy_path:
    lbu     t1, 0(t4)
    sb      t1, 0(t5)
    addi    t4, t4, 1
    addi    t5, t5, 1
    addi    t0, t0, -1
    bnez    t0, .Lenc_copy_path
    add     t3, t3, t6

.Lenc_path_done:
    /* Copy payload */
    beqz    a2, .Lenc_done
    addi    t4, a0, PKT_OFF_PAYLOAD
    add     t5, a1, t3
    mv      t0, a2
.Lenc_copy_payload:
    lbu     t1, 0(t4)
    sb      t1, 0(t5)
    addi    t4, t4, 1
    addi    t5, t5, 1
    addi    t0, t0, -1
    bnez    t0, .Lenc_copy_payload
    add     t3, t3, a2

.Lenc_done:
    mv      a0, t3
    ret

.Lenc_err:
    li      a0, -1
    ret
.size mc_packet_encode, .-mc_packet_encode

/* ----------------------------------------------------------------------------
 * void mc_packet_hash(const Packet *pkt, u8 *hash8)
 *   a0 = pkt, a1 = hash8
 *   SHA-256([payload_type] || (if TRACE: [path_len, 0]) || payload)[0..8]
 * ---------------------------------------------------------------------------- */
.section .text.mc_packet_hash, "ax", @progbits
.balign 4
.globl mc_packet_hash
.type mc_packet_hash, @function
mc_packet_hash:
    /* Stack layout (176 bytes, 16-byte aligned):
     *   0..107:   SHA-256 ctx (108 bytes)
     *   108..139: digest32 (32 bytes)
     *   140..143: tmp header/path_len bytes
     *   160..175: saved ra, s0, s1, s2
     */
    addi    sp, sp, -176
    sw      ra, 160(sp)
    sw      s0, 164(sp)
    sw      s1, 168(sp)
    sw      s2, 172(sp)

    mv      s0, a0                      /* s0 = pkt */
    mv      s1, a1                      /* s1 = hash8 */

    /* mc_sha256_init(ctx) */
    mv      a0, sp
    call    mc_sha256_init

    /* payload_type = (pkt->header >> 2) & 0x0F */
    lbu     s2, PKT_OFF_HEADER(s0)
    srli    s2, s2, MC_PH_TYPE_SHIFT
    andi    s2, s2, MC_PH_TYPE_MASK
    sb      s2, 140(sp)

    /* If TRACE, hash [type, path_len, 0] (3 bytes); else hash [type] (1 byte) */
    li      t0, MC_PT_TRACE
    bne     s2, t0, .Lhash_not_trace
    lbu     t1, PKT_OFF_PATH_LEN(s0)
    sb      t1, 141(sp)
    sb      zero, 142(sp)
    mv      a0, sp
    addi    a1, sp, 140
    li      a2, 3
    call    mc_sha256_update
    j       .Lhash_payload

.Lhash_not_trace:
    mv      a0, sp
    addi    a1, sp, 140
    li      a2, 1
    call    mc_sha256_update

.Lhash_payload:
    lhu     a2, PKT_OFF_PAYLOAD_LEN(s0)
    beqz    a2, .Lhash_final
    mv      a0, sp
    addi    a1, s0, PKT_OFF_PAYLOAD
    call    mc_sha256_update

.Lhash_final:
    mv      a0, sp
    addi    a1, sp, 108
    call    mc_sha256_final

    /* Copy first 8 bytes of digest to hash8 (byte-wise for alignment safety) */
    addi    t0, sp, 108
    mv      t1, s1
    li      t2, MC_MAX_HASH_SIZE
.Lhash_copy:
    lbu     t3, 0(t0)
    sb      t3, 0(t1)
    addi    t0, t0, 1
    addi    t1, t1, 1
    addi    t2, t2, -1
    bnez    t2, .Lhash_copy

    lw      ra, 160(sp)
    lw      s0, 164(sp)
    lw      s1, 168(sp)
    lw      s2, 172(sp)
    addi    sp, sp, 176
    ret
.size mc_packet_hash, .-mc_packet_hash

/* ----------------------------------------------------------------------------
 * u32 mc_seen_check_add(SeenTable *tbl, const u8 *hash8)
 *   a0 = tbl, a1 = hash8
 *   Returns 1 if already seen, 0 if newly added to ring buffer.
 * ---------------------------------------------------------------------------- */
.section .text.mc_seen_check_add, "ax", @progbits
.balign 4
.globl mc_seen_check_add
.type mc_seen_check_add, @function
mc_seen_check_add:
    lw      t0, SEEN_OFF_COUNT(a0)
    li      t1, SEEN_CAPACITY
    bleu    t0, t1, .Lseen_cnt_ok
    mv      t0, t1
.Lseen_cnt_ok:
    beqz    t0, .Lseen_insert

    /* Scan entries[0 .. count-1] */
    addi    t2, a0, SEEN_OFF_ENTRIES
    li      t3, 0                       /* idx = 0 */
.Lseen_loop:
    /* Compare 8 bytes at t2[0..7] vs a1[0..7] */
    li      t4, 0
.Lseen_cmp:
    add     t5, t2, t4
    lbu     t5, 0(t5)
    add     t6, a1, t4
    lbu     t6, 0(t6)
    bne     t5, t6, .Lseen_next
    addi    t4, t4, 1
    li      t5, MC_MAX_HASH_SIZE
    bltu    t4, t5, .Lseen_cmp
    /* Match found! */
    li      a0, 1
    ret

.Lseen_next:
    addi    t2, t2, MC_MAX_HASH_SIZE
    addi    t3, t3, 1
    bltu    t3, t0, .Lseen_loop

.Lseen_insert:
    lw      t1, SEEN_OFF_HEAD(a0)
    andi    t1, t1, (SEEN_CAPACITY - 1) /* head % 128 */
    slli    t2, t1, 3                   /* head * 8 */
    addi    t3, a0, SEEN_OFF_ENTRIES
    add     t2, t3, t2                  /* dst = &entries[head] */

    li      t4, 0
.Lseen_copy:
    add     t5, a1, t4
    lbu     t5, 0(t5)
    add     t6, t2, t4
    sb      t5, 0(t6)
    addi    t4, t4, 1
    li      t5, MC_MAX_HASH_SIZE
    bltu    t4, t5, .Lseen_copy

    /* head = (head + 1) & 127 */
    addi    t1, t1, 1
    andi    t1, t1, (SEEN_CAPACITY - 1)
    sw      t1, SEEN_OFF_HEAD(a0)

    /* if count < 128: count++ */
    li      t2, SEEN_CAPACITY
    bgeu    t0, t2, .Lseen_new_ret
    addi    t0, t0, 1
    sw      t0, SEEN_OFF_COUNT(a0)

.Lseen_new_ret:
    li      a0, 0
    ret
.size mc_seen_check_add, .-mc_seen_check_add
