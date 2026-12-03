/* ============================================================================
 * MeshCore Pure ARM Thumb-2 — Packet Wire Codec, Hash & Seen Duplicate Filter
 * ============================================================================ */
    .syntax unified
    .thumb
    .include "meshcore_consts.inc"

    .text

/* ----------------------------------------------------------------------------
 * u32 mc_packet_parse(const u8 *raw, u32 raw_len, Packet *pkt)
 * Returns 1 on success, 0 on invalid/truncated packet.
 * ---------------------------------------------------------------------------- */
    .global mc_packet_parse
    .type mc_packet_parse, %function
    .thumb_func
mc_packet_parse:
    push    {r4-r10, lr}
    /* r4=raw, r5=raw_len, r6=pkt */
    mov     r4, r0
    mov     r5, r1
    mov     r6, r2

    /* Zero fixed metadata header (bytes 0..11) */
    movs    r0, #0
    str     r0, [r6, #0]
    str     r0, [r6, #4]
    str     r0, [r6, #8]

    /* Need at least header(1) + path_len(1) */
    cmp     r5, #2
    blo     .Lparse_err

    /* header = raw[0], i = 1 */
    ldrb    r7, [r4, #0]
    strb    r7, [r6, #PKT_OFF_HEADER]
    movs    r8, #1                  /* r8 = offset i */

    /* Check payload_ver == 0 (MC_PAYLOAD_VER_1) */
    lsrs    r0, r7, #MC_PH_VER_SHIFT
    ands    r0, r0, #MC_PH_VER_MASK
    cmp     r0, #MC_PAYLOAD_VER_1
    bhi     .Lparse_err

    /* Check has_transport_codes: route == 0 (TRANSPORT_FLOOD) or 3 (TRANSPORT_DIRECT) */
    and     r0, r7, #MC_PH_ROUTE_MASK
    cmp     r0, #MC_ROUTE_TRANSPORT_FLOOD
    beq     .Lparse_tc
    cmp     r0, #MC_ROUTE_TRANSPORT_DIRECT
    bne     .Lparse_after_tc

.Lparse_tc:
    /* Need i + 4 + 1 (at least path_len byte after 4-byte transport codes) */
    add     r0, r8, #5
    cmp     r5, r0
    blo     .Lparse_err

    /* Read tc0 (LE16) */
    ldrb    r0, [r4, r8]
    add     r1, r8, #1
    ldrb    r1, [r4, r1]
    orr     r0, r0, r1, lsl #8
    strh    r0, [r6, #PKT_OFF_TC0]

    /* Read tc1 (LE16) */
    add     r1, r8, #2
    ldrb    r0, [r4, r1]
    add     r1, r8, #3
    ldrb    r1, [r4, r1]
    orr     r0, r0, r1, lsl #8
    strh    r0, [r6, #PKT_OFF_TC1]

    add     r8, r8, #4

.Lparse_after_tc:
    cmp     r8, r5
    bhs     .Lparse_err

    /* path_len = raw[i++] */
    ldrb    r9, [r4, r8]
    add     r8, r8, #1
    strb    r9, [r6, #PKT_OFF_PATH_LEN]

    /* hash_size_m1 = path_len >> 6; reject 3 (4-byte hash reserved) */
    lsrs    r0, r9, #6
    cmp     r0, #3
    beq     .Lparse_err

    adds    r0, r0, #1              /* hash_size (1..3) */
    and     r1, r9, #MC_PATH_HASH_COUNT_MASK
    mul     r10, r0, r1             /* r10 = path_bytes */

    cmp     r10, #MC_MAX_PATH_SIZE
    bhi     .Lparse_err

    add     r0, r8, r10
    cmp     r0, r5
    bhi     .Lparse_err

    /* Copy path[0..path_bytes-1] */
    add     r0, r6, #PKT_OFF_PATH
    add     r1, r4, r8
    mov     r2, r10
    cbz     r2, .Lparse_path_done
.Lparse_path_loop:
    ldrb    r3, [r1], #1
    strb    r3, [r0], #1
    subs    r2, r2, #1
    bne     .Lparse_path_loop
.Lparse_path_done:
    add     r8, r8, r10

    /* payload_len = raw_len - i */
    sub     r10, r5, r8
    cmp     r10, #MC_MAX_PACKET_PAYLOAD
    bhi     .Lparse_err
    strh    r10, [r6, #PKT_OFF_PAYLOAD_LEN]

    /* Copy payload[0..payload_len-1] */
    add     r0, r6, #PKT_OFF_PAYLOAD
    add     r1, r4, r8
    mov     r2, r10
    cbz     r2, .Lparse_ok
.Lparse_pay_loop:
    ldrb    r3, [r1], #1
    strb    r3, [r0], #1
    subs    r2, r2, #1
    bne     .Lparse_pay_loop

.Lparse_ok:
    movs    r0, #1
    pop     {r4-r10, pc}

.Lparse_err:
    movs    r0, #0
    pop     {r4-r10, pc}
    .size mc_packet_parse, . - mc_packet_parse


/* ----------------------------------------------------------------------------
 * i32 mc_packet_encode(const Packet *pkt, u8 *raw255)
 * Returns encoded byte length, or -1 if invalid or > 255 bytes.
 * ---------------------------------------------------------------------------- */
    .global mc_packet_encode
    .type mc_packet_encode, %function
    .thumb_func
mc_packet_encode:
    push    {r4-r10, lr}
    mov     r4, r0                  /* r4 = pkt */
    mov     r5, r1                  /* r5 = raw255 */

    ldrb    r6, [r4, #PKT_OFF_PATH_LEN]
    lsrs    r0, r6, #6
    cmp     r0, #3
    beq     .Lenc_err
    adds    r0, r0, #1              /* hash_size */
    and     r1, r6, #MC_PATH_HASH_COUNT_MASK
    mul     r7, r0, r1              /* r7 = path_bytes */
    cmp     r7, #MC_MAX_PATH_SIZE
    bhi     .Lenc_err

    ldrh    r8, [r4, #PKT_OFF_PAYLOAD_LEN]
    cmp     r8, #MC_MAX_PACKET_PAYLOAD
    bhi     .Lenc_err

    /* Write header */
    ldrb    r9, [r4, #PKT_OFF_HEADER]
    strb    r9, [r5, #0]
    movs    r10, #1                 /* r10 = out index i */

    /* Check transport codes */
    and     r0, r9, #MC_PH_ROUTE_MASK
    cmp     r0, #MC_ROUTE_TRANSPORT_FLOOD
    beq     .Lenc_tc
    cmp     r0, #MC_ROUTE_TRANSPORT_DIRECT
    bne     .Lenc_after_tc

.Lenc_tc:
    ldrh    r0, [r4, #PKT_OFF_TC0]
    strb    r0, [r5, r10]
    add     r10, r10, #1
    lsrs    r0, r0, #8
    strb    r0, [r5, r10]
    add     r10, r10, #1

    ldrh    r0, [r4, #PKT_OFF_TC1]
    strb    r0, [r5, r10]
    add     r10, r10, #1
    lsrs    r0, r0, #8
    strb    r0, [r5, r10]
    add     r10, r10, #1

.Lenc_after_tc:
    /* Write path_len */
    strb    r6, [r5, r10]
    add     r10, r10, #1

    /* Check total length <= MC_MAX_TRANS_UNIT (255) */
    add     r0, r10, r7
    add     r0, r0, r8
    cmp     r0, #MC_MAX_TRANS_UNIT
    bhi     .Lenc_err

    /* Copy path */
    add     r0, r5, r10
    add     r1, r4, #PKT_OFF_PATH
    mov     r2, r7
    cbz     r2, .Lenc_path_done
.Lenc_path_loop:
    ldrb    r3, [r1], #1
    strb    r3, [r0], #1
    subs    r2, r2, #1
    bne     .Lenc_path_loop
.Lenc_path_done:
    add     r10, r10, r7

    /* Copy payload */
    add     r0, r5, r10
    add     r1, r4, #PKT_OFF_PAYLOAD
    mov     r2, r8
    cbz     r2, .Lenc_pay_done
.Lenc_pay_loop:
    ldrb    r3, [r1], #1
    strb    r3, [r0], #1
    subs    r2, r2, #1
    bne     .Lenc_pay_loop
.Lenc_pay_done:
    add     r0, r10, r8
    pop     {r4-r10, pc}

.Lenc_err:
    mov     r0, #-1
    pop     {r4-r10, pc}
    .size mc_packet_encode, . - mc_packet_encode


/* ----------------------------------------------------------------------------
 * void mc_packet_hash(const Packet *pkt, u8 *hash8)
 * SHA-256([payload_type] || (if TRACE: [path_len, 0]) || payload)[0..8]
 * ---------------------------------------------------------------------------- */
    .global mc_packet_hash
    .type mc_packet_hash, %function
    .thumb_func
mc_packet_hash:
    push    {r4-r7, lr}
    /* Allocate 228 bytes on stack (keep 8-byte alignment: 5*4=20 + 228 = 248 -> 248 % 8 == 0!)
     * [sp + 0..191]   = hash input buffer (max 1 + 2 + 184 = 187 bytes)
     * [sp + 192..223] = digest32
     */
    sub     sp, sp, #228
    mov     r4, r0                  /* r4 = pkt */
    mov     r5, r1                  /* r5 = hash8 */

    /* payload_type = (pkt->header >> 2) & 0x0F */
    ldrb    r6, [r4, #PKT_OFF_HEADER]
    lsrs    r6, r6, #MC_PH_TYPE_SHIFT
    ands    r6, r6, #MC_PH_TYPE_MASK

    mov     r0, sp
    strb    r6, [r0], #1
    movs    r7, #1                  /* r7 = input len */

    cmp     r6, #MC_PT_TRACE
    bne     .Lhash_copy_pay

    /* TRACE: append u16 LE path_len ([path_len, 0]) */
    ldrb    r1, [r4, #PKT_OFF_PATH_LEN]
    strb    r1, [r0], #1
    movs    r1, #0
    strb    r1, [r0], #1
    adds    r7, r7, #2

.Lhash_copy_pay:
    ldrh    r2, [r4, #PKT_OFF_PAYLOAD_LEN]
    cmp     r2, #MC_MAX_PACKET_PAYLOAD
    it      hi
    movhi   r2, #MC_MAX_PACKET_PAYLOAD
    add     r7, r7, r2

    add     r1, r4, #PKT_OFF_PAYLOAD
    cbz     r2, .Lhash_run
.Lhash_cpy_loop:
    ldrb    r3, [r1], #1
    strb    r3, [r0], #1
    subs    r2, r2, #1
    bne     .Lhash_cpy_loop

.Lhash_run:
    mov     r0, sp                  /* data */
    mov     r1, r7                  /* len */
    add     r2, sp, #192            /* out32 */
    bl      mc_sha256

    /* Copy first 8 bytes (MC_MAX_HASH_SIZE) to hash8 */
    add     r1, sp, #192
    movs    r2, #MC_MAX_HASH_SIZE
.Lhash_out_loop:
    ldrb    r3, [r1], #1
    strb    r3, [r5], #1
    subs    r2, r2, #1
    bne     .Lhash_out_loop

    add     sp, sp, #228
    pop     {r4-r7, pc}
    .size mc_packet_hash, . - mc_packet_hash


/* ----------------------------------------------------------------------------
 * u32 mc_seen_check_add(SeenTable *tbl, const u8 *hash8)
 * Returns 1 if already seen, 0 if newly inserted into ring buffer.
 * ---------------------------------------------------------------------------- */
    .global mc_seen_check_add
    .type mc_seen_check_add, %function
    .thumb_func
mc_seen_check_add:
    push    {r4-r7, lr}
    /* r0=tbl, r1=hash8 */
    ldr     r2, [r0, #SEEN_OFF_COUNT]
    cmp     r2, #SEEN_CAPACITY
    it      hi
    movhi   r2, #SEEN_CAPACITY

    add     r3, r0, #SEEN_OFF_ENTRIES
    movs    r4, #0                  /* entry index */

.Lseen_scan:
    cmp     r4, r2
    bhs     .Lseen_add

    /* Compare 8 bytes at r3 with r1 */
    movs    r5, #0
.Lseen_cmp:
    ldrb    r6, [r3, r5]
    ldrb    r7, [r1, r5]
    cmp     r6, r7
    bne     .Lseen_next
    adds    r5, r5, #1
    cmp     r5, #MC_MAX_HASH_SIZE
    blo     .Lseen_cmp

    /* Found match! */
    movs    r0, #1
    pop     {r4-r7, pc}

.Lseen_next:
    adds    r3, r3, #MC_MAX_HASH_SIZE
    adds    r4, r4, #1
    b       .Lseen_scan

.Lseen_add:
    /* Insert at entries[head * 8] */
    ldr     r4, [r0, #SEEN_OFF_HEAD]
    and     r4, r4, #(SEEN_CAPACITY - 1)
    add     r3, r0, #SEEN_OFF_ENTRIES
    add     r3, r3, r4, lsl #3

    movs    r5, #0
.Lseen_copy:
    ldrb    r6, [r1, r5]
    strb    r6, [r3, r5]
    adds    r5, r5, #1
    cmp     r5, #MC_MAX_HASH_SIZE
    blo     .Lseen_copy

    /* head = (head + 1) & 127 */
    adds    r4, r4, #1
    and     r4, r4, #(SEEN_CAPACITY - 1)
    str     r4, [r0, #SEEN_OFF_HEAD]

    /* if count < 128: count++ */
    cmp     r2, #SEEN_CAPACITY
    bhs     .Lseen_done
    adds    r2, r2, #1
    str     r2, [r0, #SEEN_OFF_COUNT]

.Lseen_done:
    movs    r0, #0
    pop     {r4-r7, pc}
    .size mc_seen_check_add, . - mc_seen_check_add
