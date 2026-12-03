/* ============================================================================
 * MeshCore Pure ARM Thumb-2 — Power-Fail-Safe NOR Storage, Upstream LittleFS v1
 *                             Migrator, Crash Log (E01..E08) & Noise Floor
 * Port of meshcore-rs firmware/fw-core/src/{storage.rs, storage/lend.rs,
 *                                           upstream_lfs.rs, crash.rs, noise.rs}
 * ============================================================================ */
    .syntax unified
    .thumb
    .include "meshcore_consts.inc"

    /* FlashOps vtable (24 bytes, 4-byte aligned):
     *   +0  u32 (*read)(void *ctx, u32 addr, u8 *out, u32 len)         -> 0=ok
     *   +4  u32 (*write)(void *ctx, u32 addr, const u8 *data, u32 len) -> 0=ok
     *   +8  u32 (*erase)(void *ctx, u32 addr, u32 len)                 -> 0=ok
     *   +12 void *ctx
     *   +16 u32 base
     *   +20 u32 size
     */
    .equ FL_OFF_READ,           0
    .equ FL_OFF_WRITE,          4
    .equ FL_OFF_ERASE,          8
    .equ FL_OFF_CTX,            12
    .equ FL_OFF_BASE,           16
    .equ FL_OFF_SIZE,           20

    /* LogState (32 bytes, 4-byte aligned) */
    .equ LS_OFF_HEAD,           0
    .equ LS_OFF_SEQ,            4
    .equ LS_OFF_LATEST_S,       8
    .equ LS_OFF_LATEST_E,       12
    .equ LS_OFF_COMMIT_S,       16
    .equ LS_OFF_COMMIT_E,       20
    .equ LS_OFF_INIT,           24

    .equ SFS_SECTOR,            4096
    .equ SFS_HEADER,            16
    .equ SFS_BLOB_MAGIC,        0x5352434D  /* "MCRS" LE */
    .equ SFS_LOG_MAGIC,         0x474C434D  /* "MCLG" LE */

    /* LittleFS v1 constants */
    .equ LFS_TYPE_REG,          0x11
    .equ LFS_TYPE_SUPERBLOCK,   0x2E

    /* CrashRecord (32 bytes, 4-byte aligned) */
    .equ CR_MAGIC_VAL,          0x43525348  /* "CRSH" */
    .equ CR_OFF_MAGIC,          0
    .equ CR_OFF_CODE,           4
    .equ CR_OFF_PC,             8
    .equ CR_OFF_LR,             12
    .equ CR_OFF_CFSR,           16
    .equ CR_OFF_EXTRA,          20
    .equ CR_OFF_RELEASE,        24

    /* NoiseFloor (16 bytes, 4-byte aligned) */
    .equ NF_OFF_FLOOR,          0
    .equ NF_OFF_SAMPLES,        2
    .equ NF_OFF_SUM,            4
    .equ NF_OFF_STATE,          8           /* 0=uninit/open, 1=closed, 2=reopen */
    .equ NF_OFF_REJECTED,       12
    .equ NF_BATCH_SAMPLES,      64
    .equ NF_THRESHOLD_DB,       14

    .bss
    .align 2
    .global g_crash_record
g_crash_record: .space 32

    .text

/* ============================================================================
 * Local helpers: IEEE CRC-32 (non-global to avoid colliding with ota/inflate.S)
 * and LittleFS v1 CRC-32
 * ============================================================================ */

/* u32 _sfs_crc32_update(u32 crc, const u8 *buf, u32 len) -> updated crc */
    .type _sfs_crc32_update, %function
    .thumb_func
_sfs_crc32_update:
    push    {r4-r5, lr}
    ldr     r4, =0xEDB88320
1:
    cbz     r2, 3f
    ldrb    r3, [r1], #1
    eor     r0, r0, r3
    movs    r5, #8
2:
    lsrs    r0, r0, #1
    it      cs
    eorcs   r0, r0, r4
    subs    r5, r5, #1
    bne     2b
    subs    r2, r2, #1
    b       1b
3:
    pop     {r4-r5, pc}

/* u32 _sfs_crc32(const u8 *buf, u32 len) */
    .type _sfs_crc32, %function
    .thumb_func
_sfs_crc32:
    push    {lr}
    mov     r2, r1
    mov     r1, r0
    mvn     r0, #0                  /* 0xFFFFFFFF */
    bl      _sfs_crc32_update
    mvn     r0, r0                  /* ~crc */
    pop     {pc}

/* u32 _sfs_flash_crc32(const FlashOps *fl, u32 addr, u32 len, u32 *out_crc) -> 0=ok, 1=read_err */
    .type _sfs_flash_crc32, %function
    .thumb_func
_sfs_flash_crc32:
    push    {r4-r9, lr}             /* 28 bytes */
    sub     sp, sp, #68             /* sp+0..63: 64B chunk buf; 28+68=96 (8B aligned) */
    mov     r4, r0                  /* fl */
    mov     r5, r1                  /* addr */
    mov     r6, r2                  /* rem */
    mov     r7, r3                  /* out_crc */
    mvn     r8, #0                  /* crc = 0xFFFFFFFF */

.Lfc_loop:
    cbz     r6, .Lfc_done
    mov     r9, r6
    cmp     r9, #64
    it      hi
    movhi   r9, #64                 /* n = min(rem, 64) */
    adds    r3, r9, #3
    bic     r3, r3, #3              /* word-aligned read len */
    ldr     r0, [r4, #FL_OFF_CTX]
    mov     r1, r5
    mov     r2, sp
    ldr     r12, [r4, #FL_OFF_READ]
    blx     r12
    cbnz    r0, .Lfc_err

    mov     r0, r8
    mov     r1, sp
    mov     r2, r9
    bl      _sfs_crc32_update
    mov     r8, r0

    add     r5, r5, r9
    subs    r6, r6, r9
    b       .Lfc_loop

.Lfc_done:
    mvn     r8, r8
    str     r8, [r7, #0]
    movs    r0, #0
    add     sp, sp, #68
    pop     {r4-r9, pc}

.Lfc_err:
    movs    r0, #1
    add     sp, sp, #68
    pop     {r4-r9, pc}

/* u32 _sfs_write_chunked(const FlashOps *fl, u32 addr, const u8 *data, u32 len) -> 0=ok, 1=err
 * Word-aligns tail with 0xFF padding so NOR flash never touches unwritten bits.
 */
    .type _sfs_write_chunked, %function
    .thumb_func
_sfs_write_chunked:
    push    {r4-r8, lr}             /* 24 bytes */
    sub     sp, sp, #64             /* sp+0..63: 64B word-aligned bounce; 88B total (8B aligned) */
    mov     r4, r0                  /* fl */
    mov     r5, r1                  /* addr */
    mov     r6, r2                  /* data */
    mov     r7, r3                  /* rem */

.Lwc_loop:
    cbz     r7, .Lwc_ok
    mov     r8, r7
    cmp     r8, #64
    it      hi
    movhi   r8, #64

    /* Copy r8 bytes to sp, pad to 4B boundary with 0xFF */
    movs    r0, #0
1:
    ldrb    r1, [r6, r0]
    strb    r1, [sp, r0]
    adds    r0, r0, #1
    cmp     r0, r8
    blo     1b
    adds    r3, r8, #3
    bic     r3, r3, #3
    movs    r1, #0xFF
2:
    cmp     r0, r3
    bhs     3f
    strb    r1, [sp, r0]
    adds    r0, r0, #1
    b       2b
3:
    ldr     r0, [r4, #FL_OFF_CTX]
    mov     r1, r5
    mov     r2, sp
    /* r3 = aligned len */
    ldr     r12, [r4, #FL_OFF_WRITE]
    blx     r12
    cbnz    r0, .Lwc_err

    add     r5, r5, r8
    add     r6, r6, r8
    subs    r7, r7, r8
    b       .Lwc_loop

.Lwc_ok:
    movs    r0, #0
    add     sp, sp, #64
    pop     {r4-r8, pc}
.Lwc_err:
    movs    r0, #1
    add     sp, sp, #64
    pop     {r4-r8, pc}

/* Helper: read LE32 from [r0 + r1] -> r0 */
    .type _sfs_u32_le, %function
    .thumb_func
_sfs_u32_le:
    adds    r0, r0, r1
    ldrb    r1, [r0, #0]
    ldrb    r2, [r0, #1]; orr r1, r1, r2, lsl #8
    ldrb    r2, [r0, #2]; orr r1, r1, r2, lsl #16
    ldrb    r2, [r0, #3]; orr r0, r1, r2, lsl #24
    bx      lr

/* Helper: ceil_sector(r0) -> (r0 + 4095) & ~4095 */
    .type _sfs_ceil_sec, %function
    .thumb_func
_sfs_ceil_sec:
    movw    r1, #4095
    adds    r0, r0, r1
    bic     r0, r0, r1
    bx      lr


/* ============================================================================
 * 1. Power-Fail-Safe Ring Log: mc_log_append_safe & mc_log_read_latest
 *    Enforces #54/#55/#51 (LOG_MAGIC last, protect latest, ambiguous commit),
 *    #26/#33 (nWRITE <= 2, skip torn headers), never wipes on read error!
 * ============================================================================ */

/* Internal scan: u32 _log_scan_init(const FlashOps *fl, LogState *st) -> 0=ok, 1=read_err
 * Scans [base..base+size) for all valid LOG_MAGIC records, sets head/seq/latest.
 */
    .type _log_scan_init, %function
    .thumb_func
_log_scan_init:
    push    {r4-r11, lr}            /* 36 bytes */
    sub     sp, sp, #28             /* sp+0..15: hdr16, sp+16: crc_calc, sp+20: best_head_end, sp+24: best_head_seq; 64B (8B aligned) */
    mov     r4, r0                  /* fl */
    mov     r5, r1                  /* st */

    ldr     r6, [r4, #FL_OFF_BASE]  /* addr = start */
    ldr     r7, [r4, #FL_OFF_SIZE]
    add     r7, r6, r7              /* end */

    movs    r8, #0                  /* best_valid_seq */
    movs    r9, #0                  /* best_valid_start */
    movs    r10, #0                 /* best_valid_end */
    str     r6, [sp, #20]           /* best_head_end = start */
    movs    r0, #0
    str     r0, [sp, #24]           /* best_head_seq = 0 */

.Lls_loop:
    adds    r0, r6, #SFS_HEADER
    cmp     r0, r7
    bhi     .Lls_done

    /* Read 16-byte header at addr */
    ldr     r0, [r4, #FL_OFF_CTX]
    mov     r1, r6
    mov     r2, sp
    movs    r3, #SFS_HEADER
    ldr     r12, [r4, #FL_OFF_READ]
    blx     r12
    cmp     r0, #0
    bne     .Lls_read_err           /* NEVER mistake read error for empty/corrupt! */

    ldr     r0, [sp, #0]            /* magic */
    ldr     r1, =SFS_LOG_MAGIC
    cmp     r0, r1
    bne     .Lls_next_sector

    ldr     r11, [sp, #8]           /* data len */
    /* total = (16 + len + 3) & ~3; check overflow & bounds */
    ldr     r0, [r4, #FL_OFF_SIZE]
    cmp     r11, r0
    bhs     .Lls_next_sector
    adds    r2, r11, #(SFS_HEADER + 3)
    bic     r2, r2, #3              /* total */
    add     r3, r6, r2              /* rec_end */
    cmp     r3, r7
    bhi     .Lls_next_sector

    /* Track highest seq seen (even if CRC bad) for head placement */
    ldr     r0, [sp, #4]            /* seq */
    ldr     r1, [sp, #24]           /* best_head_seq */
    cmp     r0, r1
    bls     .Lls_chk_crc
    str     r0, [sp, #24]
    str     r3, [sp, #20]           /* best_head_end = rec_end */

.Lls_chk_crc:
    /* Save rec_end (r3) and seq (r0) across CRC check */
    push    {r0, r3}
    mov     r0, r4                  /* fl */
    adds    r1, r6, #SFS_HEADER     /* data_addr */
    mov     r2, r11                 /* len */
    add     r3, sp, #(16 + 8)       /* &crc_calc (shifted by 8 from push) */
    bl      _sfs_flash_crc32
    pop     {r1, r3}                /* r1=seq, r3=rec_end */
    cbnz    r0, .Lls_read_err

    ldr     r0, [sp, #16]           /* crc_calc */
    ldr     r2, [sp, #12]           /* hdr.crc */
    cmp     r0, r2
    bne     .Lls_advance
    /* Valid intact record! Keep newest seq */
    cmp     r1, r8
    bls     .Lls_advance
    mov     r8, r1                  /* best_valid_seq */
    mov     r9, r6                  /* best_valid_start */
    mov     r10, r3                 /* best_valid_end */

.Lls_advance:
    mov     r6, r3                  /* addr = rec_end */
    b       .Lls_loop

.Lls_next_sector:
    /* Advance to next 4 KiB sector boundary */
    movw    r0, #4095
    bic     r6, r6, r0
    add     r6, r6, #SFS_SECTOR
    b       .Lls_loop

.Lls_done:
    ldr     r0, [sp, #20]
    str     r0, [r5, #LS_OFF_HEAD]
    ldr     r0, [sp, #24]
    adds    r0, r0, #1
    str     r0, [r5, #LS_OFF_SEQ]
    str     r9, [r5, #LS_OFF_LATEST_S]
    str     r10, [r5, #LS_OFF_LATEST_E]
    movs    r0, #1
    str     r0, [r5, #LS_OFF_INIT]
    movs    r0, #0
    add     sp, sp, #28
    pop     {r4-r11, pc}

.Lls_read_err:
    movs    r0, #1
    add     sp, sp, #28
    pop     {r4-r11, pc}


/* u32 mc_log_append_safe(const FlashOps *fl, LogState *st, const u8 *data, u32 len)
 * Returns 1 on success, 0 on error (never corrupting or wiping existing snapshot!).
 */
    .global mc_log_append_safe
    .type mc_log_append_safe, %function
    .thumb_func
mc_log_append_safe:
    push    {r4-r11, lr}            /* 36 bytes */
    sub     sp, sp, #28             /* sp+0..15: hdr16, sp+16: total, sp+20: seq, sp+24: end; 64B (8B aligned) */
    mov     r4, r0                  /* fl */
    mov     r5, r1                  /* st */
    mov     r6, r2                  /* data */
    mov     r7, r3                  /* len */

    /* 1. Resolve any pending ambiguous commit (#51) */
    ldr     r0, [r5, #LS_OFF_COMMIT_S]
    cbz     r0, .Lla_init_chk
    ldr     r0, [r4, #FL_OFF_CTX]
    ldr     r1, [r5, #LS_OFF_COMMIT_S]
    mov     r2, sp
    movs    r3, #4
    ldr     r12, [r4, #FL_OFF_READ]
    blx     r12
    cmp     r0, #0
    bne     .Lla_fail               /* cannot verify commit -> block appends! */
    ldr     r0, [sp, #0]
    ldr     r1, =SFS_LOG_MAGIC
    cmp     r0, r1
    bne     1f
    ldr     r0, [r5, #LS_OFF_COMMIT_S]
    ldr     r1, [r5, #LS_OFF_COMMIT_E]
    str     r0, [r5, #LS_OFF_LATEST_S]
    str     r1, [r5, #LS_OFF_LATEST_E]
1:
    movs    r0, #0
    str     r0, [r5, #LS_OFF_COMMIT_S]
    str     r0, [r5, #LS_OFF_COMMIT_E]

.Lla_init_chk:
    ldr     r0, [r5, #LS_OFF_INIT]
    cbnz    r0, .Lla_have_state
    mov     r0, r4
    mov     r1, r5
    bl      _log_scan_init
    cmp     r0, #0
    bne     .Lla_fail               /* read error -> refuse to wipe! */

.Lla_have_state:
    ldr     r8, [r4, #FL_OFF_BASE]  /* start */
    ldr     r9, [r4, #FL_OFF_SIZE]  /* size */
    add     r0, r8, r9
    str     r0, [sp, #24]           /* end */

    /* total = (16 + len + 3) & ~3; must satisfy total <= size / 2 */
    adds    r10, r7, #(SFS_HEADER + 3)
    bic     r10, r10, #3            /* r10 = total */
    lsrs    r1, r9, #1
    cmp     r10, r1
    bhi     .Lla_fail
    str     r10, [sp, #16]

    ldr     r11, [r5, #LS_OFF_HEAD] /* addr */
    ldr     r0, [r5, #LS_OFF_SEQ]
    str     r0, [sp, #20]           /* seq */

    /* If total > size / 3, keep large records sector-aligned */
    movs    r1, #3
    udiv    r1, r9, r1
    cmp     r10, r1
    bls     2f
    mov     r0, r11
    bl      _sfs_ceil_sec
    mov     r11, r0
2:
    /* Wrap if addr + total > end */
    add     r0, r11, r10
    ldr     r1, [sp, #24]
    cmp     r0, r1
    it      hi
    movhi   r11, r8

    /* #26/#33: If mid-sector, verify header words are all 0xFF (never double-program torn hdr!) */
    movw    r0, #4095
    tst     r11, r0
    beq     .Lla_chk_overlap
    ldr     r0, [r4, #FL_OFF_CTX]
    mov     r1, r11
    mov     r2, sp
    movs    r3, #SFS_HEADER
    ldr     r12, [r4, #FL_OFF_READ]
    blx     r12
    cmp     r0, #0
    bne     .Lla_fail
    /* Check all 16 bytes == 0xFF */
    movs    r0, #0
3:
    ldrb    r1, [sp, r0]
    cmp     r1, #0xFF
    bne     .Lla_torn_skip
    adds    r0, r0, #1
    cmp     r0, #SFS_HEADER
    blo     3b
    b       .Lla_chk_overlap
.Lla_torn_skip:
    mov     r0, r11
    bl      _sfs_ceil_sec
    mov     r11, r0
    add     r0, r11, r10
    ldr     r1, [sp, #24]
    cmp     r0, r1
    it      hi
    movhi   r11, r8

.Lla_chk_overlap:
    /* #55: Never overwrite or erase any sector holding latest complete snapshot! */
    ldr     r2, [r5, #LS_OFF_LATEST_S]
    ldr     r3, [r5, #LS_OFF_LATEST_E]
    cmp     r2, r3
    beq     .Lla_erase              /* no previous snapshot */

    /* safe(at): at + total <= end && (at >= latest_end || ceil_sec(at + total) <= latest_start) */
    cmp     r11, r3
    bhs     .Lla_erase
    add     r0, r11, r10
    bl      _sfs_ceil_sec
    cmp     r0, r2
    bls     .Lla_erase

    /* Overlaps! Try candidate 1: ceil_sec(latest_end), then candidate 2: start */
    mov     r0, r3
    bl      _sfs_ceil_sec
    add     r1, r0, r10
    ldr     r12, [sp, #24]
    cmp     r1, r12
    bls     .Lla_use_cand
    /* Try candidate 2: start (must satisfy ceil_sec(start + total) <= latest_start) */
    add     r0, r8, r10
    bl      _sfs_ceil_sec
    cmp     r0, r2
    bhi     .Lla_fail
    mov     r0, r8
.Lla_use_cand:
    mov     r11, r0

.Lla_erase:
    /* Erase every sector the new record enters from its start */
    movw    r0, #4095
    tst     r11, r0
    beq     4f
    mov     r0, r11
    bl      _sfs_ceil_sec
    mov     r9, r0
    b       5f
4:
    mov     r9, r11
5:
    add     r0, r11, r10            /* rec_end */
    cmp     r9, r0
    bhs     .Lla_write_body
    ldr     r0, [r4, #FL_OFF_CTX]
    mov     r1, r9
    movw    r2, #SFS_SECTOR
    ldr     r12, [r4, #FL_OFF_ERASE]
    blx     r12
    cbnz    r0, .Lla_fail
    add     r9, r9, #SFS_SECTOR
    b       5b

.Lla_write_body:
    /* Build 16-byte header at sp+0: [LOG_MAGIC, seq, len, crc32(data)] */
    mov     r0, r6
    mov     r1, r7
    bl      _sfs_crc32
    ldr     r1, =SFS_LOG_MAGIC
    str     r1, [sp, #0]
    ldr     r1, [sp, #20]
    str     r1, [sp, #4]
    str     r7, [sp, #8]
    str     r0, [sp, #12]

    /* #54/#26/#33: Write hdr[4..15] FIRST (nWRITE=1), then body at +16 (nWRITE=1),
     * and commit LOG_MAGIC at +0 LAST (nWRITE=1, never modifying previously written word)! */
    mov     r0, r4
    adds    r1, r11, #4
    add     r2, sp, #4
    movs    r3, #12
    bl      _sfs_write_chunked
    cbnz    r0, .Lla_body_err

    mov     r0, r4
    adds    r1, r11, #SFS_HEADER
    mov     r2, r6
    mov     r3, r7
    bl      _sfs_write_chunked
    cbnz    r0, .Lla_body_err

    /* Commit LOG_MAGIC LAST! */
    mov     r0, r4
    mov     r1, r11
    mov     r2, sp
    movs    r3, #4
    bl      _sfs_write_chunked
    cbnz    r0, .Lla_commit_err

    /* Fully committed! Update latest & head */
    add     r0, r11, r10
    str     r11, [r5, #LS_OFF_LATEST_S]
    str     r0, [r5, #LS_OFF_LATEST_E]
    str     r0, [r5, #LS_OFF_HEAD]
    ldr     r1, [sp, #20]
    adds    r1, r1, #1
    str     r1, [r5, #LS_OFF_SEQ]
    movs    r0, #1
    add     sp, sp, #28
    pop     {r4-r11, pc}

.Lla_commit_err:
    /* #51: Ambiguous commit — protect [addr, addr+total) until verified on next read */
    add     r0, r11, r10
    str     r11, [r5, #LS_OFF_COMMIT_S]
    str     r0, [r5, #LS_OFF_COMMIT_E]
.Lla_body_err:
    /* Advance head past torn area to next sector boundary */
    add     r0, r11, r10
    bl      _sfs_ceil_sec
    str     r0, [r5, #LS_OFF_HEAD]
    ldr     r1, [sp, #20]
    adds    r1, r1, #1
    str     r1, [r5, #LS_OFF_SEQ]
.Lla_fail:
    movs    r0, #0
    add     sp, sp, #28
    pop     {r4-r11, pc}
    .size mc_log_append_safe, . - mc_log_append_safe


/* i32 mc_log_read_latest(const FlashOps *fl, u8 *out, u32 out_cap)
 * Scans log region and reads the newest valid CRC-verified snapshot into out.
 * Returns length (>=0) on success, or -1 if absent/corrupt/read_error.
 */
    .global mc_log_read_latest
    .type mc_log_read_latest, %function
    .thumb_func
mc_log_read_latest:
    push    {r4-r7, lr}             /* 20 bytes */
    sub     sp, sp, #52             /* sp+0..31: LogState, sp+32..47: hdr16; 72B (8B aligned) */
    mov     r4, r0                  /* fl */
    mov     r5, r1                  /* out */
    mov     r6, r2                  /* out_cap */

    /* Zero temporary LogState */
    movs    r0, #0
    movs    r1, #0
1:
    str     r0, [sp, r1]
    adds    r1, r1, #4
    cmp     r1, #32
    blo     1b

    mov     r0, r4
    mov     r1, sp
    bl      _log_scan_init
    cbnz    r0, .Llrl_err

    ldr     r7, [sp, #LS_OFF_LATEST_S]
    ldr     r1, [sp, #LS_OFF_LATEST_E]
    cmp     r7, r1
    beq     .Llrl_err               /* empty */

    /* Read header at latest_start to get exact data len */
    ldr     r0, [r4, #FL_OFF_CTX]
    mov     r1, r7
    add     r2, sp, #32
    movs    r3, #SFS_HEADER
    ldr     r12, [r4, #FL_OFF_READ]
    blx     r12
    cbnz    r0, .Llrl_err

    ldr     r0, [sp, #40]           /* data len */
    cmp     r0, r6
    bhi     .Llrl_err
    mov     r6, r0

    /* Read data payload */
    cbz     r6, .Llrl_ok
    ldr     r0, [r4, #FL_OFF_CTX]
    adds    r1, r7, #SFS_HEADER
    mov     r2, r5
    mov     r3, r6
    ldr     r12, [r4, #FL_OFF_READ]
    blx     r12
    cbnz    r0, .Llrl_err

.Llrl_ok:
    mov     r0, r6
    add     sp, sp, #52
    pop     {r4-r7, pc}
.Llrl_err:
    mov     r0, #-1
    add     sp, sp, #52
    pop     {r4-r7, pc}
    .size mc_log_read_latest, . - mc_log_read_latest


/* ============================================================================
 * 2. Power-Fail-Safe Double-Sector Blob Storage (#59) & Rescue Retire (#61/#62)
 * ============================================================================ */

/* Internal: read/validate single blob slot
 * u32 _pair_read_slot(const FlashOps *fl, u32 addr, u32 *out_seq)
 * Returns: 2 = valid (sets *out_seq), 1 = absent/corrupt, 0 = I/O READ ERROR (#59!)
 */
    .type _pair_read_slot, %function
    .thumb_func
_pair_read_slot:
    push    {r4-r7, lr}             /* 20 bytes */
    sub     sp, sp, #28             /* sp+0..15: hdr16, sp+16: crc; 48B (8B aligned) */
    mov     r4, r0                  /* fl */
    mov     r5, r1                  /* addr */
    mov     r6, r2                  /* out_seq */

    ldr     r0, [r4, #FL_OFF_CTX]
    mov     r1, r5
    mov     r2, sp
    movs    r3, #SFS_HEADER
    ldr     r12, [r4, #FL_OFF_READ]
    blx     r12
    cbnz    r0, .Lprs_io_err

    ldr     r0, [sp, #0]
    ldr     r1, =SFS_BLOB_MAGIC
    cmp     r0, r1
    bne     .Lprs_absent

    ldr     r7, [sp, #8]            /* len */
    movw    r1, #(SFS_SECTOR - SFS_HEADER)
    cmp     r7, r1
    bhi     .Lprs_absent

    mov     r0, r4
    adds    r1, r5, #SFS_HEADER
    mov     r2, r7
    add     r3, sp, #16
    bl      _sfs_flash_crc32
    cbnz    r0, .Lprs_io_err

    ldr     r0, [sp, #16]           /* calc crc */
    ldr     r1, [sp, #12]           /* hdr crc */
    cmp     r0, r1
    bne     .Lprs_absent

    ldr     r0, [sp, #4]            /* seq */
    str     r0, [r6, #0]
    movs    r0, #2                  /* VALID */
    add     sp, sp, #28
    pop     {r4-r7, pc}

.Lprs_absent:
    movs    r0, #1                  /* ABSENT/CORRUPT */
    add     sp, sp, #28
    pop     {r4-r7, pc}

.Lprs_io_err:
    movs    r0, #0                  /* I/O READ ERROR */
    add     sp, sp, #28
    pop     {r4-r7, pc}


/* u32 mc_storage_save_pair_safe(const FlashOps *fl, u32 sec0, u32 sec1, const u8 *data, u32 len)
 * Args: r0=fl, r1=sec0, r2=sec1, r3=data, [sp+0]=len
 * Phase 2 #59: NEVER erases either slot if peer sector returns a read error!
 * Writes data first, hdr[4..15] second, MAGIC last (nWRITE <= 1 per word).
 * Returns 1 on success, 0 on error.
 */
    .global mc_storage_save_pair_safe
    .type mc_storage_save_pair_safe, %function
    .thumb_func
mc_storage_save_pair_safe:
    push    {r4-r10, lr}            /* 32 bytes -> len at [sp, #32] */
    sub     sp, sp, #32             /* sp+0..15: hdr16, sp+16: seq0, sp+20: seq1; 64B (8B aligned) */
    mov     r4, r0                  /* fl */
    mov     r5, r1                  /* sec0 */
    mov     r6, r2                  /* sec1 */
    mov     r7, r3                  /* data */
    ldr     r8, [sp, #64]           /* len (32 + 32) */

    movw    r0, #(SFS_SECTOR - SFS_HEADER)
    cmp     r8, r0
    bhi     .Lsp_fail

    /* Probe BOTH sectors; abort immediately on ANY read error (#59)! */
    mov     r0, r4
    mov     r1, r5
    add     r2, sp, #16
    bl      _pair_read_slot
    cmp     r0, #0
    beq     .Lsp_fail               /* sec0 read error -> DO NOT erase sec1! */
    mov     r9, r0                  /* r9 = status0 (1 or 2) */

    mov     r0, r4
    mov     r1, r6
    add     r2, sp, #20
    bl      _pair_read_slot
    cmp     r0, #0
    beq     .Lsp_fail               /* sec1 read error -> DO NOT erase sec0! */
    mov     r10, r0                 /* r10 = status1 (1 or 2) */

    /* Choose target sector (inactive slot) & next seq */
    cmp     r9, #2
    bne     .Lsp_chk_s1_only
    cmp     r10, #2
    bne     .Lsp_cur_is_0
    /* Both valid: higher seq is active */
    ldr     r0, [sp, #16]           /* seq0 */
    ldr     r1, [sp, #20]           /* seq1 */
    cmp     r1, r0
    bhi     .Lsp_cur_is_1
.Lsp_cur_is_0:
    /* Active = sec0 -> write sec1 */
    ldr     r9, [sp, #16]
    adds    r9, r9, #1              /* next_seq */
    mov     r10, r6                 /* target = sec1 */
    b       .Lsp_write
.Lsp_chk_s1_only:
    cmp     r10, #2
    bne     .Lsp_both_empty
.Lsp_cur_is_1:
    /* Active = sec1 -> write sec0 */
    ldr     r9, [sp, #20]
    adds    r9, r9, #1              /* next_seq */
    mov     r10, r5                 /* target = sec0 */
    b       .Lsp_write
.Lsp_both_empty:
    movs    r9, #1                  /* next_seq = 1 */
    mov     r10, r5                 /* target = sec0 */

.Lsp_write:
    /* Erase target sector */
    ldr     r0, [r4, #FL_OFF_CTX]
    mov     r1, r10
    movw    r2, #SFS_SECTOR
    ldr     r12, [r4, #FL_OFF_ERASE]
    blx     r12
    cbnz    r0, .Lsp_fail

    /* Build header: [MAGIC, next_seq, len, crc32(data)] */
    mov     r0, r7
    mov     r1, r8
    bl      _sfs_crc32
    ldr     r1, =SFS_BLOB_MAGIC
    str     r1, [sp, #0]
    str     r9, [sp, #4]
    str     r8, [sp, #8]
    str     r0, [sp, #12]

    /* Data first (+16), metadata second (+4), MAGIC last (+0) */
    mov     r0, r4
    adds    r1, r10, #SFS_HEADER
    mov     r2, r7
    mov     r3, r8
    bl      _sfs_write_chunked
    cbnz    r0, .Lsp_fail

    mov     r0, r4
    adds    r1, r10, #4
    add     r2, sp, #4
    movs    r3, #12
    bl      _sfs_write_chunked
    cbnz    r0, .Lsp_fail

    mov     r0, r4
    mov     r1, r10
    mov     r2, sp
    movs    r3, #4
    bl      _sfs_write_chunked
    cbnz    r0, .Lsp_fail

    movs    r0, #1
    add     sp, sp, #32
    pop     {r4-r10, pc}

.Lsp_fail:
    movs    r0, #0
    add     sp, sp, #32
    pop     {r4-r10, pc}
    .size mc_storage_save_pair_safe, . - mc_storage_save_pair_safe


/* i32 mc_storage_load_pair_safe(const FlashOps *fl, u32 sec0, u32 sec1, u8 *out, u32 out_cap)
 * Args: r0=fl, r1=sec0, r2=sec1, r3=out, [sp+0]=out_cap
 * Probes both sectors with _pair_read_slot, chooses valid slot with highest seq,
 * reads data into out, and returns exact byte length (>=0), or -1 if absent/error.
 */
    .global mc_storage_load_pair_safe
    .type mc_storage_load_pair_safe, %function
    .thumb_func
mc_storage_load_pair_safe:
    push    {r4-r10, lr}            /* 32 bytes -> out_cap at [sp + 32 + 24 = 56] */
    sub     sp, sp, #24             /* sp+0..15: hdr16, sp+16: seq0, sp+20: seq1; 56B (8B aligned) */
    mov     r4, r0                  /* fl */
    mov     r5, r1                  /* sec0 */
    mov     r6, r2                  /* sec1 */
    mov     r7, r3                  /* out */
    ldr     r8, [sp, #56]           /* out_cap */

    mov     r0, r4
    mov     r1, r5
    add     r2, sp, #16
    bl      _pair_read_slot
    mov     r9, r0                  /* status0 */

    mov     r0, r4
    mov     r1, r6
    add     r2, sp, #20
    bl      _pair_read_slot
    mov     r10, r0                 /* status1 */

    cmp     r9, #2
    bne     .Llp_chk_s1
    cmp     r10, #2
    bne     .Llp_use_s0
    ldr     r0, [sp, #16]
    ldr     r1, [sp, #20]
    cmp     r1, r0
    bhi     .Llp_use_s1
.Llp_use_s0:
    mov     r9, r5
    b       .Llp_read
.Llp_chk_s1:
    cmp     r10, #2
    bne     .Llp_fail
.Llp_use_s1:
    mov     r9, r6

.Llp_read:
    ldr     r0, [r4, #FL_OFF_CTX]
    mov     r1, r9
    mov     r2, sp
    movs    r3, #SFS_HEADER
    ldr     r12, [r4, #FL_OFF_READ]
    blx     r12
    cbnz    r0, .Llp_fail

    ldr     r6, [sp, #8]            /* data len */
    cmp     r6, r8
    bhi     .Llp_fail
    cbz     r6, .Llp_ok

    ldr     r0, [r4, #FL_OFF_CTX]
    adds    r1, r9, #SFS_HEADER
    mov     r2, r7
    mov     r3, r6
    ldr     r12, [r4, #FL_OFF_READ]
    blx     r12
    cbnz    r0, .Llp_fail

.Llp_ok:
    mov     r0, r6
    add     sp, sp, #24
    pop     {r4-r10, pc}
.Llp_fail:
    mov     r0, #-1
    add     sp, sp, #24
    pop     {r4-r10, pc}
    .size mc_storage_load_pair_safe, . - mc_storage_load_pair_safe


/* i32 mc_log_find_latest_addr(const FlashOps *fl, u32 *out_data_addr)
 * Scans log region [base..base+size) for newest valid CRC-verified MCLG snapshot,
 * writes payload flash address (latest_start + 16) to *out_data_addr, and returns
 * payload byte length (>=0), or -1 if absent/error.
 */
    .global mc_log_find_latest_addr
    .type mc_log_find_latest_addr, %function
    .thumb_func
mc_log_find_latest_addr:
    push    {r4-r6, lr}             /* 16 bytes */
    sub     sp, sp, #48             /* sp+0..31: LogState, sp+32..47: hdr16; 64B (8B aligned) */
    mov     r4, r0                  /* fl */
    mov     r5, r1                  /* out_data_addr */

    movs    r0, #0
    movs    r1, #0
1:  str     r0, [sp, r1]; adds r1, r1, #4; cmp r1, #32; blo 1b

    mov     r0, r4
    mov     r1, sp
    bl      _log_scan_init
    cbnz    r0, .Llfa_err

    ldr     r6, [sp, #LS_OFF_LATEST_S]
    ldr     r1, [sp, #LS_OFF_LATEST_E]
    cmp     r6, r1
    beq     .Llfa_err

    ldr     r0, [r4, #FL_OFF_CTX]
    mov     r1, r6
    add     r2, sp, #32
    movs    r3, #SFS_HEADER
    ldr     r12, [r4, #FL_OFF_READ]
    blx     r12
    cbnz    r0, .Llfa_err

    adds    r0, r6, #SFS_HEADER
    str     r0, [r5, #0]
    ldr     r0, [sp, #40]           /* data len */
    add     sp, sp, #48
    pop     {r4-r6, pc}
.Llfa_err:
    mov     r0, #-1
    add     sp, sp, #48
    pop     {r4-r6, pc}
    .size mc_log_find_latest_addr, . - mc_log_find_latest_addr


/* u32 mc_storage_retire_rescue_safe(const FlashOps *fl, u32 rescue_addr)
 * Phase 2 #61/#62: Retires lend/take_back rescue area by zeroing its 8-byte
 * "MCRS-LNT" magic in place (NEVER erasing the live rescue sector!).
 * Returns 1 if retired (magic cleared), 0 if rescue still active or unreadable.
 */
    .global mc_storage_retire_rescue_safe
    .type mc_storage_retire_rescue_safe, %function
    .thumb_func
mc_storage_retire_rescue_safe:
    push    {r4-r5, lr}             /* 12 bytes */
    sub     sp, sp, #12             /* sp+0..7: zeros / readback; 24B (8B aligned) */
    mov     r4, r0                  /* fl */
    mov     r5, r1                  /* rescue_addr */

    movs    r0, #0
    str     r0, [sp, #0]
    str     r0, [sp, #4]

    ldr     r0, [r4, #FL_OFF_CTX]
    mov     r1, r5
    mov     r2, sp
    movs    r3, #8
    ldr     r12, [r4, #FL_OFF_WRITE]
    blx     r12
    cbz     r0, .Lrr_ok

    /* Write returned error: read back header to resolve whether magic changed (#62) */
    ldr     r0, [r4, #FL_OFF_CTX]
    mov     r1, r5
    mov     r2, sp
    movs    r3, #8
    ldr     r12, [r4, #FL_OFF_READ]
    blx     r12
    cbnz    r0, .Lrr_fail           /* unreadable -> stay conservative */

    /* Compare against "MCRS-LNT"; if unchanged, rescue is still active */
    ldr     r0, =.Ls_rescue_magic
    movs    r1, #0
1:
    ldrb    r2, [sp, r1]
    ldrb    r3, [r0, r1]
    cmp     r2, r3
    bne     .Lrr_ok                 /* any magic bit cleared -> home selected! */
    adds    r1, r1, #1
    cmp     r1, #8
    blo     1b

.Lrr_fail:
    movs    r0, #0
    add     sp, sp, #12
    pop     {r4-r5, pc}
.Lrr_ok:
    movs    r0, #1
    add     sp, sp, #12
    pop     {r4-r5, pc}
    .size mc_storage_retire_rescue_safe, . - mc_storage_retire_rescue_safe


/* ============================================================================
 * 3. Read-Only LittleFS v1 Upstream Migrator (upstream_lfs.rs, dev.23)
 * ============================================================================ */

/* Local LittleFS v1 CRC-32 (no final inversion; valid dir block yields 0) */
    .type _lfs_crc, %function
    .thumb_func
_lfs_crc:
    push    {r4-r5, lr}
    /* r0=crc, r1=buf, r2=len */
    ldr     r4, =0xEDB88320
1:
    cbz     r2, 3f
    ldrb    r3, [r1], #1
    eor     r0, r0, r3
    movs    r5, #8
2:
    lsrs    r0, r0, #1
    it      cs
    eorcs   r0, r0, r4
    subs    r5, r5, #1
    bne     2b
    subs    r2, r2, #1
    b       1b
3:
    pop     {r4-r5, pc}

/* Local LittleFS fetch_dir:
 * _lfs_fetch_dir(flash, block_size, block_count, blk0, blk1, out_info[4 words]) -> 1=ok, 0=none
 * out_info: [0]=block_ptr, [1]=size, [2]=tail0, [3]=tail1 (bit31 of raw_size -> in out_info[1] bit31!)
 */
    .type _lfs_fetch_dir, %function
    .thumb_func
_lfs_fetch_dir:
    push    {r4-r11, lr}            /* 36 bytes -> [sp+36]=blk1, [sp+40]=out_info */
    sub     sp, sp, #12             /* sp+0: blk0, sp+4: blk1, sp+8: found; 48B (8B aligned) */
    mov     r4, r0                  /* flash */
    mov     r5, r1                  /* block_size */
    mov     r6, r2                  /* block_count */
    str     r3, [sp, #0]            /* blk0 */
    ldr     r0, [sp, #48]           /* blk1 */
    str     r0, [sp, #4]
    ldr     r7, [sp, #52]           /* out_info */

    movs    r8, #0                  /* best_rev */
    movs    r0, #0
    str     r0, [sp, #8]            /* found = 0 */
    movs    r9, #0                  /* loop i = 0..1 */

.Llfd_loop:
    cmp     r9, #2
    bhs     .Llfd_done
    ldr     r10, [sp, r9, lsl #2]   /* block idx */
    cmp     r10, r6
    bhs     .Llfd_next

    /* block_ptr = flash + idx * block_size */
    mla     r11, r10, r5, r4
    /* rev = u32_le(0), raw_size = u32_le(4) */
    mov     r0, r11; movs r1, #4; bl _sfs_u32_le
    mov     r10, r0                 /* r10 = raw_size */
    bic     r2, r10, #0x80000000    /* size = raw_size & 0x7FFFFFFF */
    cmp     r2, #20
    blo     .Llfd_next
    cmp     r2, r5
    bhi     .Llfd_next

    /* Verify LittleFS CRC over block[0..size] == 0 */
    mvn     r0, #0                  /* 0xFFFFFFFF */
    mov     r1, r11
    bl      _lfs_crc
    cbnz    r0, .Llfd_next

    /* Valid CRC! Check revision if we already found one */
    mov     r0, r11; movs r1, #0; bl _sfs_u32_le /* r0 = rev */
    ldr     r1, [sp, #8]
    cbz     r1, .Llfd_take
    subs    r2, r0, r8              /* signed comparison: rev.wrapping_sub(best_rev) as i32 < 0 */
    blt     .Llfd_next

.Llfd_take:
    mov     r8, r0                  /* best_rev */
    movs    r1, #1
    str     r1, [sp, #8]
    str     r11, [r7, #0]           /* block_ptr */
    str     r10, [r7, #4]           /* raw_size (incl. tail bit 31) */
    mov     r0, r11; movs r1, #8;  bl _sfs_u32_le; str r0, [r7, #8]
    mov     r0, r11; movs r1, #12; bl _sfs_u32_le; str r0, [r7, #12]

.Llfd_next:
    adds    r9, r9, #1
    b       .Llfd_loop

.Llfd_done:
    ldr     r0, [sp, #8]
    add     sp, sp, #12
    pop     {r4-r11, pc}


/* u32 mc_lfs_read_upstream_key(const u8 *flash, u32 flash_len, u8 *out_pub32, u8 *out_prv64)
 * Read-only LittleFS v1 scanner extracting & validating "/_main.id" ([pub32 || prv64]).
 * Returns 1 if valid LittleFS v1 + valid Ed25519 keypair found, else 0.
 */
    .global mc_lfs_read_upstream_key
    .type mc_lfs_read_upstream_key, %function
    .thumb_func
mc_lfs_read_upstream_key:
    push    {r4-r11, lr}            /* 36 bytes */
    /* Stack layout (228 bytes -> 36+228=264, 8B aligned):
     *   [sp + 0..7]     arg slots for _lfs_fetch_dir
     *   [sp + 8..23]    dir_info (4 words: ptr, raw_size, tail0, tail1)
     *   [sp + 24..31]   pair[2] (root/current dir pair)
     *   [sp + 32..95]   ctz_blocks[16] (16 words)
     *   [sp + 96..191]  file_buf (96B: pub32 + prv64)
     *   [sp + 192..223] derived_pub (32B)
     *   [sp + 224..227] flash_len
     */
    sub     sp, sp, #228
    mov     r4, r0                  /* flash */
    str     r1, [sp, #224]          /* flash_len */
    mov     r5, r2                  /* out_pub32 */
    mov     r6, r3                  /* out_prv64 */

    /* Default block_size=128, need >= 4 blocks (512B) */
    lsrs    r8, r1, #7              /* block_count = flash_len / 128 */
    cmp     r8, #4
    blo     .Llfs_fail
    movs    r7, #128                /* block_size = 128 */

    /* Fetch superblock from dir pair [0, 1] */
    movs    r0, #1;         str r0, [sp, #0]
    add     r0, sp, #8;     str r0, [sp, #4]
    mov     r0, r4
    mov     r1, r7
    mov     r2, r8
    movs    r3, #0
    bl      _lfs_fetch_dir
    cmp     r0, #0
    beq     .Llfs_fail

    ldr     r9, [sp, #8]            /* sb_ptr */
    ldr     r0, [sp, #12]           /* raw_size */
    bic     r0, r0, #0x80000000
    cmp     r0, #(16 + 32 + 4)
    blo     .Llfs_fail

    /* Superblock entry at sb_ptr + 16:
     * +0 type(0x2E), +4 root0, +8 root1, +12 blk_sz, +16 blk_cnt, +20 ver, +24 "littlefs" */
    adds    r9, r9, #16
    ldrb    r0, [r9, #0]
    and     r0, r0, #0x7F
    cmp     r0, #LFS_TYPE_SUPERBLOCK
    bne     .Llfs_fail

    /* Check "littlefs" magic at r9 + 24 */
    ldr     r1, =.Ls_lfs_magic
    movs    r2, #0
1:
    adds    r3, r2, #24
    ldrb    r0, [r9, r3]
    ldrb    r3, [r1, r2]
    cmp     r0, r3
    bne     .Llfs_fail
    adds    r2, r2, #1
    cmp     r2, #8
    blo     1b

    /* Read version (major == 1), block_size (64..4096, pow2), block_count (>= 4) */
    mov     r0, r9; movs r1, #20; bl _sfs_u32_le
    lsrs    r0, r0, #16
    cmp     r0, #1
    bne     .Llfs_fail

    mov     r0, r9; movs r1, #12; bl _sfs_u32_le; mov r7, r0 /* block_size */
    cmp     r7, #64;  blo .Llfs_fail
    movw    r1, #4096
    cmp     r7, r1;   bhi .Llfs_fail
    subs    r1, r7, #1
    tst     r7, r1
    bne     .Llfs_fail              /* must be power of two */

    mov     r0, r9; movs r1, #16; bl _sfs_u32_le; mov r8, r0 /* block_count */
    cmp     r8, #4;   blo .Llfs_fail
    umull   r0, r1, r7, r8
    cmp     r1, #0
    bne     .Llfs_fail
    ldr     r2, [sp, #224]          /* flash_len */
    cmp     r0, r2
    bhi     .Llfs_fail

    /* Root pair -> sp+24, sp+28 */
    mov     r0, r9; movs r1, #4; bl _sfs_u32_le; str r0, [sp, #24]
    mov     r0, r9; movs r1, #8; bl _sfs_u32_le; str r0, [sp, #28]

    /* Walk root directory chain looking for regular file "_main.id" */
    mov     r10, r8                 /* max loop = block_count */
.Llfs_dir_loop:
    cmp     r10, #0
    beq     .Llfs_fail
    subs    r10, r10, #1

    ldr     r0, [sp, #28]; str r0, [sp, #0] /* pair[1] */
    add     r0, sp, #8;    str r0, [sp, #4] /* dir_info */
    mov     r0, r4
    mov     r1, r7
    mov     r2, r8
    ldr     r3, [sp, #24]           /* pair[0] */
    bl      _lfs_fetch_dir
    cmp     r0, #0
    beq     .Llfs_fail

    ldr     r9, [sp, #8]            /* dir data ptr */
    ldr     r11, [sp, #12]          /* raw_size */
    bic     r0, r11, #0x80000000
    subs    r0, r0, #4              /* limit = size - 4 */
    movs    r1, #16                 /* off = 16 */

.Llfs_ent_loop:
    adds    r2, r1, #12
    cmp     r2, r0
    bhi     .Llfs_dir_tail

    ldrb    r2, [r9, r1]            /* etype */
    adds    r3, r1, #1; ldrb r3, [r9, r3] /* elen */
    push    {r0, r1}
    adds    r0, r1, #2; ldrb r0, [r9, r0] /* alen */
    adds    r1, r1, #3; ldrb r1, [r9, r1] /* nlen */
    adds    r3, r3, r0              /* elen + alen */
    adds    r12, r3, r1             /* elen + alen + nlen */
    adds    r12, r12, #4            /* entry_size */
    pop     {r0, r1}                /* r0=limit, r1=off */
    cmp     r12, #12
    blo     .Llfs_dir_tail
    add     r3, r1, r12
    cmp     r3, r0
    bhi     .Llfs_dir_tail

    /* Check etype == LFS_TYPE_REG and nlen == 8 and name == "_main.id" */
    and     r2, r2, #0x7F
    cmp     r2, #LFS_TYPE_REG
    bne     .Llfs_ent_next
    adds    r2, r1, #3
    ldrb    r2, [r9, r2]            /* nlen */
    cmp     r2, #8
    bne     .Llfs_ent_next

    /* name_start = off + entry_size - 8 */
    add     r2, r1, r12
    subs    r2, r2, #8
    add     r2, r9, r2              /* ename ptr */
    ldr     r3, =.Ls_lfs_main_id
    push    {r0, r1}
    movs    r0, #0
2:
    ldrb    r1, [r2, r0]
    ldrb    r11, [r3, r0]
    cmp     r1, r11
    bne     3f
    adds    r0, r0, #1
    cmp     r0, #8
    blo     2b
    /* MATCHED "_main.id"! */
    pop     {r0, r1}
    b       .Llfs_found_file
3:
    pop     {r0, r1}
    ldr     r11, [sp, #12]          /* restore raw_size */

.Llfs_ent_next:
    add     r1, r1, r12
    b       .Llfs_ent_loop

.Llfs_dir_tail:
    ldr     r11, [sp, #12]
    tst     r11, #0x80000000
    beq     .Llfs_fail
    ldr     r0, [sp, #16]; str r0, [sp, #24]
    ldr     r0, [sp, #20]; str r0, [sp, #28]
    b       .Llfs_dir_loop

.Llfs_found_file:
    /* head = u32_le(r9, off + 4), fsize = u32_le(r9, off + 8) */
    mov     r0, r9; adds r1, r1, #4; push {r1}; bl _sfs_u32_le; mov r10, r0 /* head */
    pop     {r1};   mov r0, r9; adds r1, r1, #4; bl _sfs_u32_le; mov r11, r0 /* fsize */

    /* Need at least 96 bytes ([pub32 || prv64]) */
    cmp     r11, #96
    blo     .Llfs_fail
    /* Read first 96 bytes from CTZ chain (compute max_idx for offset 95) */
    /* b = block_size - 8; i = (fsize - 1) / b */
    subs    r2, r7, #8              /* b = block_size - 8 */
    subs    r3, r11, #1             /* off = fsize - 1 */
    udiv    r0, r3, r2              /* i = off / b */
    cbz     r0, .Llfs_ctz_have_max
    /* popcount(i - 1) */
    subs    r1, r0, #1
    movs    r0, #0
4:
    cbz     r1, 5f
    subs    r12, r1, #1
    ands    r1, r1, r12
    adds    r0, r0, #1
    b       4b
5:
    adds    r0, r0, #2
    lsls    r0, r0, #2              /* 4 * (popcount(i-1) + 2) */
    subs    r0, r3, r0
    udiv    r0, r0, r2              /* max_idx */
.Llfs_ctz_have_max:
    cmp     r0, #16
    bhs     .Llfs_fail
    cmp     r0, r8
    bhs     .Llfs_fail
    mov     r9, r0                  /* r9 = max_idx */

    /* Walk backwards from head (r10) -> ctz_blocks[0..max_idx] at sp+32 */
    mov     r1, r9                  /* k = max_idx down to 0 */
    add     r2, sp, #32
.Llfs_ctz_walk:
    cmp     r10, r8
    bhs     .Llfs_fail
    str     r10, [r2, r1, lsl #2]
    cbz     r1, .Llfs_ctz_read
    mla     r0, r10, r7, r4         /* block ptr */
    push    {r1, r2}
    movs    r1, #0
    bl      _sfs_u32_le
    mov     r10, r0                 /* prev block = ptr[0] */
    pop     {r1, r2}
    subs    r1, r1, #1
    b       .Llfs_ctz_walk

.Llfs_ctz_read:
    /* Copy first 96 bytes from ctz_blocks[0..max_idx] -> file_buf at sp+96 */
    add     r10, sp, #96            /* dst */
    movs    r11, #96                /* left */
    movs    r1, #0                  /* k = 0 */
.Llfs_ctz_copy_blk:
    cmp     r11, #0
    beq     .Llfs_verify_key
    cmp     r1, r9
    bhi     .Llfs_fail
    add     r2, sp, #32
    ldr     r0, [r2, r1, lsl #2]    /* block idx */
    mla     r0, r0, r7, r4          /* blk_ptr */
    /* skip = (k == 0) ? 0 : 4 * (ctz(k) + 1) */
    movs    r2, #0
    cbz     r1, 6f
    rbit    r2, r1
    clz     r2, r2
    adds    r2, r2, #1
    lsls    r2, r2, #2
6:
    cmp     r2, r7
    bhs     .Llfs_fail
    subs    r3, r7, r2              /* avail in block */
    cmp     r3, r11
    it      hi
    movhi   r3, r11                 /* take = min(avail, left) */
    add     r0, r0, r2
7:
    ldrb    r12, [r0], #1
    strb    r12, [r10], #1
    subs    r11, r11, #1
    subs    r3, r3, #1
    bne     7b
    adds    r1, r1, #1
    b       .Llfs_ctz_copy_blk

.Llfs_verify_key:
    /* file_buf[0..31] = pub32, file_buf[32..95] = prv64; verify derive_pub(prv64) == pub32 */
    add     r0, sp, #(96 + 32)      /* prv64 */
    add     r1, sp, #192            /* derived_pub */
    bl      mc_ed25519_derive_pub

    add     r0, sp, #96             /* file pub32 */
    add     r1, sp, #192            /* derived_pub */
    movs    r2, #0
8:
    ldrb    r3, [r0, r2]
    ldrb    r12, [r1, r2]
    cmp     r3, r12
    bne     .Llfs_fail
    adds    r2, r2, #1
    cmp     r2, #MC_PUB_KEY_SIZE
    blo     8b

    /* Copy pub32 and prv64 to caller outputs */
    cbz     r5, 9f
    add     r0, sp, #96
    movs    r2, #0
81:
    ldrb    r3, [r0, r2]; strb r3, [r5, r2]
    adds    r2, r2, #1; cmp r2, #MC_PUB_KEY_SIZE; blo 81b
9:
    cbz     r6, 10f
    add     r0, sp, #(96 + 32)
    movs    r2, #0
91:
    ldrb    r3, [r0, r2]; strb r3, [r6, r2]
    adds    r2, r2, #1; cmp r2, #MC_PRV_KEY_SIZE; blo 91b
10:
    movs    r0, #1
    add     sp, sp, #228
    pop     {r4-r11, pc}

.Llfs_fail:
    movs    r0, #0
    add     sp, sp, #228
    pop     {r4-r11, pc}
    .size mc_lfs_read_upstream_key, . - mc_lfs_read_upstream_key


/* ============================================================================
 * 4. Crash Log Record & Format (crash.rs: E01..E08)
 * ============================================================================ */

/* void mc_crash_record(CrashRecord *rec, u32 code, u32 pc, u32 lr,
 *                      u32 cfsr, u32 extra, u32 release)
 * Args: r0=rec(NULL->g_crash_record), r1=code(1..8), r2=pc, r3=lr,
 *       [sp+0]=cfsr, [sp+4]=extra, [sp+8]=release
 */
    .global mc_crash_record
    .type mc_crash_record, %function
    .thumb_func
mc_crash_record:
    push    {r4-r6, lr}             /* 16 bytes -> stack args at +16, +20, +24 */
    cmp     r0, #0
    it      eq
    ldreq   r0, =g_crash_record
    ldr     r4, [sp, #16]           /* cfsr */
    ldr     r5, [sp, #20]           /* extra */
    ldr     r6, [sp, #24]           /* release */

    ldr     r12, =CR_MAGIC_VAL
    str     r12, [r0, #CR_OFF_MAGIC]
    str     r1,  [r0, #CR_OFF_CODE]
    str     r2,  [r0, #CR_OFF_PC]
    str     r3,  [r0, #CR_OFF_LR]
    str     r4,  [r0, #CR_OFF_CFSR]
    str     r5,  [r0, #CR_OFF_EXTRA]
    str     r6,  [r0, #CR_OFF_RELEASE]
    pop     {r4-r6, pc}
    .size mc_crash_record, . - mc_crash_record


/* Local crash formatting helpers on (r8=out, r9=pos, r10=cap) */
    .type _cr_putc, %function
    .thumb_func
_cr_putc:
    cmp     r9, r10
    bhs     1f
    strb    r0, [r8, r9]
    add     r9, r9, #1
1:
    bx      lr

    .type _cr_puts, %function
    .thumb_func
_cr_puts:
    push    {r4, lr}
    mov     r4, r0
1:
    ldrb    r0, [r4], #1
    cbz     r0, 2f
    bl      _cr_putc
    b       1b
2:
    pop     {r4, pc}

    .type _cr_put_hex8, %function
    .thumb_func
_cr_put_hex8:
    push    {r4-r6, lr}
    mov     r4, r0
    movs    r5, #28
    ldr     r6, =.Ls_cr_hex
1:
    lsr     r0, r4, r5
    and     r0, r0, #15
    ldrb    r0, [r6, r0]
    bl      _cr_putc
    subs    r5, r5, #4
    bge     1b
    pop     {r4-r6, pc}

    .type _cr_put_hex_min, %function
    .thumb_func
_cr_put_hex_min:
    push    {r4-r7, lr}
    mov     r4, r0
    ldr     r6, =.Ls_cr_hex
    cbnz    r4, 1f
    movs    r0, #'0'
    bl      _cr_putc
    pop     {r4-r7, pc}
1:
    movs    r5, #28
    movs    r7, #0                  /* started */
2:
    lsr     r0, r4, r5
    and     r0, r0, #15
    cbnz    r7, 3f
    cbz     r0, 4f
    movs    r7, #1
3:
    ldrb    r0, [r6, r0]
    bl      _cr_putc
4:
    subs    r5, r5, #4
    bge     2b
    pop     {r4-r7, pc}

    .type _cr_put_u32, %function
    .thumb_func
_cr_put_u32:
    push    {r4-r6, lr}
    sub     sp, sp, #16
    mov     r4, sp
    movs    r5, #0
    movs    r6, #10
    cbnz    r0, 1f
    movs    r0, #'0'
    bl      _cr_putc
    b       3f
1:
    udiv    r1, r0, r6
    mls     r2, r1, r6, r0
    adds    r2, r2, #'0'
    strb    r2, [r4, r5]
    adds    r5, r5, #1
    mov     r0, r1
    cmp     r0, #0
    bne     1b
2:
    subs    r5, r5, #1
    ldrb    r0, [r4, r5]
    bl      _cr_putc
    cmp     r5, #0
    bne     2b
3:
    add     sp, sp, #16
    pop     {r4-r6, pc}


/* u32 mc_crash_format(const CrashRecord *rec, u8 *out, u32 out_cap) -> formatted len
 * Exact match to firmware/fw-core/src/crash.rs E01..E08!
 */
    .global mc_crash_format
    .type mc_crash_format, %function
    .thumb_func
mc_crash_format:
    push    {r4-r10, lr}
    cmp     r0, #0
    it      eq
    ldreq   r0, =g_crash_record
    mov     r4, r0                  /* rec */
    mov     r8, r1                  /* out */
    movs    r9, #0                  /* pos */
    mov     r10, r2                 /* cap */

    ldr     r0, [r4, #CR_OFF_MAGIC]
    ldr     r1, =CR_MAGIC_VAL
    cmp     r0, r1
    bne     .Lcf_empty

    ldr     r5, [r4, #CR_OFF_CODE]
    cmp     r5, #1
    blo     .Lcf_empty
    cmp     r5, #8
    bhi     .Lcf_empty

    /* Write "E0<code_digit>" */
    movs    r0, #'E'; bl _cr_putc
    movs    r0, #'0'; bl _cr_putc
    adds    r0, r5, #'0'; bl _cr_putc

    cmp     r5, #8
    beq     .Lcf_e08
    cmp     r5, #2
    bne     .Lcf_pc_lr

    /* E02: " oom=<dec>" */
    ldr     r0, =.Ls_cr_oom; bl _cr_puts
    ldr     r0, [r4, #CR_OFF_EXTRA]; bl _cr_put_u32

.Lcf_pc_lr:
    ldr     r0, =.Ls_cr_pc; bl _cr_puts
    ldr     r0, [r4, #CR_OFF_PC]; bl _cr_put_hex8
    ldr     r0, =.Ls_cr_lr; bl _cr_puts
    ldr     r0, [r4, #CR_OFF_LR]; bl _cr_put_hex8

    /* Optional detail tag for E03, E04, E06, E07 */
    cmp     r5, #3
    beq     .Lcf_e03
    cmp     r5, #4
    beq     .Lcf_e04
    cmp     r5, #6
    beq     .Lcf_e06
    cmp     r5, #7
    beq     .Lcf_e07
    b       .Lcf_rel

.Lcf_e03:
    ldr     r0, [r4, #CR_OFF_CFSR]
    tst     r0, #0x80
    beq     .Lcf_e06
    ldr     r0, =.Ls_cr_mm; bl _cr_puts
    ldr     r0, [r4, #CR_OFF_EXTRA]; bl _cr_put_hex8
    b       .Lcf_rel

.Lcf_e04:
    ldr     r0, [r4, #CR_OFF_CFSR]
    tst     r0, #0x8000
    beq     .Lcf_e06
    ldr     r0, =.Ls_cr_bf; bl _cr_puts
    ldr     r0, [r4, #CR_OFF_EXTRA]; bl _cr_put_hex8
    b       .Lcf_rel

.Lcf_e06:
    ldr     r0, =.Ls_cr_cf; bl _cr_puts
    ldr     r0, [r4, #CR_OFF_CFSR]; bl _cr_put_hex8
    b       .Lcf_rel

.Lcf_e07:
    ldr     r0, =.Ls_cr_hf; bl _cr_puts
    ldr     r0, [r4, #CR_OFF_EXTRA]; bl _cr_put_hex8
    b       .Lcf_rel

.Lcf_e08:
    /* E08 sd=0x<hex> pc=<8hex> info=0x<hex> */
    ldr     r0, =.Ls_cr_sd; bl _cr_puts
    ldr     r0, [r4, #CR_OFF_CFSR]; bl _cr_put_hex_min
    ldr     r0, =.Ls_cr_pc; bl _cr_puts
    ldr     r0, [r4, #CR_OFF_PC]; bl _cr_put_hex8
    ldr     r0, =.Ls_cr_info; bl _cr_puts
    ldr     r0, [r4, #CR_OFF_EXTRA]; bl _cr_put_hex_min

.Lcf_rel:
    ldr     r6, [r4, #CR_OFF_RELEASE]
    cbz     r6, .Lcf_done
    movs    r0, #' '; bl _cr_putc
    movs    r0, #'r'; bl _cr_putc
    mov     r0, r6;   bl _cr_put_u32

.Lcf_done:
    cmp     r9, r10
    bhs     1f
    movs    r0, #0
    strb    r0, [r8, r9]
1:
    mov     r0, r9
    pop     {r4-r10, pc}

.Lcf_empty:
    movs    r0, #0
    pop     {r4-r10, pc}
    .size mc_crash_format, . - mc_crash_format


/* ============================================================================
 * 5. Noise Floor Tracker (noise.rs)
 * u32 mc_noise_floor_update(NoiseFloor *nf, i16 rssi_dbm) -> 1 if batch finished, 0 else
 * ============================================================================ */
    .global mc_noise_floor_update
    .type mc_noise_floor_update, %function
    .thumb_func
mc_noise_floor_update:
    push    {r4-r5, lr}
    sxth    r1, r1                  /* sign-extend i16 rssi_dbm */
    ldr     r2, [r0, #NF_OFF_STATE] /* 0=open, 1=closed, 2=reopen */
    cmp     r2, #1
    bne     .Lnf_accept

    /* Closed: reject spikes >= floor + 14 dB */
    ldrsh   r3, [r0, #NF_OFF_FLOOR]
    adds    r3, r3, #NF_THRESHOLD_DB
    cmp     r1, r3
    blt     .Lnf_accept

    /* Spike rejected; if 64+ spikes in a burst -> reopen to recover stuck-low floor! */
    ldr     r4, [r0, #NF_OFF_REJECTED]
    adds    r4, r4, #1
    cmp     r4, #NF_BATCH_SAMPLES
    blo     .Lnf_rej_store
    movs    r4, #2                  /* reopen */
    str     r4, [r0, #NF_OFF_STATE]
    movs    r4, #0
    strh    r4, [r0, #NF_OFF_SAMPLES]
    str     r4, [r0, #NF_OFF_SUM]
    str     r4, [r0, #NF_OFF_REJECTED]
    movs    r0, #0
    pop     {r4-r5, pc}

.Lnf_rej_store:
    str     r4, [r0, #NF_OFF_REJECTED]
    movs    r0, #0
    pop     {r4-r5, pc}

.Lnf_accept:
    ldr     r3, [r0, #NF_OFF_SUM]
    adds    r3, r3, r1
    str     r3, [r0, #NF_OFF_SUM]
    ldrh    r4, [r0, #NF_OFF_SAMPLES]
    adds    r4, r4, #1
    cmp     r4, #NF_BATCH_SAMPLES
    bhs     .Lnf_batch_done
    strh    r4, [r0, #NF_OFF_SAMPLES]
    movs    r0, #0
    pop     {r4-r5, pc}

.Lnf_batch_done:
    /* Reset batch accumulators */
    movs    r4, #0
    strh    r4, [r0, #NF_OFF_SAMPLES]
    str     r4, [r0, #NF_OFF_SUM]
    str     r4, [r0, #NF_OFF_REJECTED]

    /* All zeros (silent radio) -> do NOT zero floor! */
    cbz     r3, .Lnf_silent

    /* avg = signed_div(sum, 64), clamped >= -120 dBm */
    movs    r5, #NF_BATCH_SAMPLES
    sdiv    r3, r3, r5
    mvn     r5, #119                /* -120 */
    cmp     r3, r5
    it      lt
    movlt   r3, r5
    strh    r3, [r0, #NF_OFF_FLOOR]
    movs    r4, #1                  /* closed */
    str     r4, [r0, #NF_OFF_STATE]
    movs    r0, #1
    pop     {r4-r5, pc}

.Lnf_silent:
    movs    r0, #0
    pop     {r4-r5, pc}
    .size mc_noise_floor_update, . - mc_noise_floor_update


    .section .rodata
.Ls_rescue_magic:   .ascii "MCRS-LNT"
.Ls_lfs_magic:      .ascii "littlefs"
.Ls_lfs_main_id:    .ascii "_main.id"
.Ls_cr_hex:         .ascii "0123456789abcdef"
.Ls_cr_oom:         .asciz " oom="
.Ls_cr_pc:          .asciz " pc="
.Ls_cr_lr:          .asciz " lr="
.Ls_cr_mm:          .asciz " mm="
.Ls_cr_bf:          .asciz " bf="
.Ls_cr_cf:          .asciz " cf="
.Ls_cr_hf:          .asciz " hf="
.Ls_cr_sd:          .asciz " sd=0x"
.Ls_cr_info:        .asciz " info=0x"
