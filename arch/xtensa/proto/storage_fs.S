/* ============================================================================
 * MeshCore Pure Xtensa LX7 Assembly — Power-Fail-Safe Storage, LittleFS v1
 * Upstream Migrator, Crash Log (E01..E08) & Noise Floor Tracker
 * Port of firmware/fw-core/src/{storage.rs, storage/lend.rs, upstream_lfs.rs,
 * crash.rs, noise.rs}.
 * Windowed ABI, dc232b + ESP32-S3 compatible (ZERO muluh/mulsh/quou/remu!).
 * ============================================================================ */

#undef BOARD_HELTEC_V4
#undef BOARD_HELTEC_V3
#undef BOARD_HELTEC_PAPER
#undef BOARD_T3S3
#include "meshcore_consts.inc"

/* FlashOps vtable (16 bytes):
 *   +0  u32 (*read)(void *ctx, u32 addr, u8 *dst, u32 len) -> 1=ok, 0=err
 *   +4  u32 (*write)(void *ctx, u32 addr, const u8 *src, u32 len) -> 1=ok, 0=err
 *   +8  u32 (*erase)(void *ctx, u32 addr, u32 len) -> 1=ok, 0=err
 *   +12 void *ctx
 */
.equ FOPS_READ,                 0
.equ FOPS_WRITE,                4
.equ FOPS_ERASE,                8
.equ FOPS_CTX,                  12

.equ ST_SECTOR,                 4096
.equ ST_HEADER,                 16
.equ ST_MAGIC_PAIR,             0x5352434D      /* "MCRS" */
.equ ST_MAGIC_LOG,              0x474C434D      /* "MCLG" */

/* LogState layout (32 bytes):
 *   +0  u32 start_addr
 *   +4  u32 end_addr
 *   +8  u32 head_addr
 *   +12 u32 next_seq
 *   +16 u32 latest_start
 *   +20 u32 latest_end
 *   +24 u32 pending_commit_addr
 *   +28 u32 pending_commit_end
 */
.equ LOG_OFF_START,             0
.equ LOG_OFF_END,               4
.equ LOG_OFF_HEAD,              8
.equ LOG_OFF_SEQ,               12
.equ LOG_OFF_LSTART,            16
.equ LOG_OFF_LEND,              20
.equ LOG_OFF_PADDR,             24
.equ LOG_OFF_PEND,              28

/* CrashRecord layout (24 bytes):
 *   +0  u32 magic (0x43525348 = "CRSH")
 *   +4  u32 code  (1..8 -> E01..E08)
 *   +8  u32 pc
 *   +12 u32 lr
 *   +16 u32 extra
 *   +20 u32 release
 */
.equ CRASH_MAGIC,               0x43525348
.equ CRASH_OFF_MAGIC,           0
.equ CRASH_OFF_CODE,            4
.equ CRASH_OFF_PC,              8
.equ CRASH_OFF_LR,              12
.equ CRASH_OFF_EXTRA,           16
.equ CRASH_OFF_REL,             20

/* NoiseFloorState layout (16 bytes):
 *   +0  i32 floor
 *   +4  u32 samples
 *   +8  i32 sum
 *   +12 u32 state (bit 0 = closed, bits 16..31 = burst_count)
 */
.equ NF_OFF_FLOOR,              0
.equ NF_OFF_SAMPLES,            4
.equ NF_OFF_SUM,                8
.equ NF_OFF_STATE,              12

.equ LFS_TYPE_REG,              0x11
.equ LFS_TYPE_SUPERBLOCK,       0x2E

    .section .rodata
    .align 4
.Llfs_rtable:
    .word 0x00000000, 0x1DB71064, 0x3B6E20C8, 0x26D930AC
    .word 0x76DC4190, 0x6B6B51F4, 0x4DB26158, 0x5005713C
    .word 0xEDB88320, 0xF00F9344, 0xD6D6A3E8, 0xCB61B38C
    .word 0x9B64C2B0, 0x86D3D2D4, 0xA00AE278, 0xBDBDF21C

.Llfs_magic:        .ascii "littlefs"
.Llfs_main_id:      .ascii "_main.id"
.Lrescue_magic:     .ascii "MCRS-LNT"
.Lzero8:            .byte 0,0,0,0, 0,0,0,0

.Lcr_pfx:           .asciz "last reset: E0"
.Lcr_none:          .asciz "last reset: none"
.Lcr_oom:           .asciz " oom="
.Lcr_pc:            .asciz " pc="
.Lcr_lr:            .asciz " lr="
.Lcr_ex:            .asciz " ex="
.Lcr_info:          .asciz " info="
.Lcr_rel:           .asciz " r"
.Lhex_lo:           .ascii "0123456789abcdef"

    .text

/* ============================================================================
 * Internal Helpers: CRC-32 & Flash Wrappers
 * ============================================================================ */

/* Local IEEE 802.3 CRC-32: u32 st_crc32_update(u32 crc, const u8 *buf, u32 len) */
    .align 4
    .type st_crc32_update, @function
st_crc32_update:
    entry   sp, 16
    movi    a8, 0xEDB88320
.Lcu_byte:
    beqz    a4, .Lcu_done
    l8ui    a9, a3, 0
    xor     a2, a2, a9
    movi    a10, 8
.Lcu_bit:
    bbci    a2, 0, .Lcu_nopoly
    srli    a2, a2, 1
    xor     a2, a2, a8
    j       .Lcu_bnext
.Lcu_nopoly:
    srli    a2, a2, 1
.Lcu_bnext:
    addi    a10, a10, -1
    bnez    a10, .Lcu_bit
    addi    a3, a3, 1
    addi    a4, a4, -1
    j       .Lcu_byte
.Lcu_done:
    retw.n
    .size st_crc32_update, .-st_crc32_update

/* Local u32 st_crc32(const u8 *buf, u32 len) */
    .align 4
    .type st_crc32, @function
st_crc32:
    entry   sp, 32
    movi    a10, -1                 /* 0xFFFFFFFF */
    mov     a11, a2
    mov     a12, a3
    call8   st_crc32_update
    movi    a8, -1
    xor     a2, a10, a8
    retw.n
    .size st_crc32, .-st_crc32

/* Local flash_crc32(const FlashOps *ops, u32 addr, u32 len) -> (a2=crc, a3=ok) */
    .align 4
    .type st_flash_crc32, @function
st_flash_crc32:
    entry   sp, 112
    /* sp[0..63] = 64B chunk buffer */
    movi    a5, -1                  /* crc = 0xFFFFFFFF */
    mov     a6, a3                  /* cur_addr */
    mov     a7, a4                  /* rem */
.Lsfc_loop:
    beqz    a7, .Lsfc_ok
    mov     a4, a7
    movi    a8, 64
    bgeu    a8, a4, .Lsfc_n_ok
    mov     a4, a8
.Lsfc_n_ok:
    /* Round read len up to 4 bytes */
    addi    a13, a4, 3
    movi    a8, -4
    and     a13, a13, a8
    l32i    a9, a2, FOPS_READ
    l32i    a10, a2, FOPS_CTX
    mov     a11, a6
    mov     a12, sp
    callx8  a9
    beqz    a10, .Lsfc_err

    mov     a10, a5
    mov     a11, sp
    mov     a12, a4
    call8   st_crc32_update
    mov     a5, a10
    add     a6, a6, a4
    sub     a7, a7, a4
    j       .Lsfc_loop

.Lsfc_ok:
    movi    a8, -1
    xor     a2, a5, a8
    movi    a3, 1
    retw.n
.Lsfc_err:
    movi    a2, 0
    movi    a3, 0
    retw.n
    .size st_flash_crc32, .-st_flash_crc32

/* Local flash_write_padded(const FlashOps *ops, u32 addr, const u8 *data, u32 len) -> 1=ok, 0=err
 * Writes in 64-byte word-aligned chunks, 0xFF-padding only the final word (nWRITE <= 1!). */
    .align 4
    .type st_write_padded, @function
st_write_padded:
    entry   sp, 112
    /* a2=ops, a3=addr, a4=data, a5=len */
.Lswp_loop:
    beqz    a5, .Lswp_ok
    mov     a6, a5
    movi    a8, 64
    bgeu    a8, a6, .Lswp_n_ok
    mov     a6, a8
.Lswp_n_ok:
    /* Copy a6 bytes to sp[0..] */
    mov     a8, a4
    mov     a9, sp
    mov     a10, a6
.Lswp_cp:
    l8ui    a11, a8, 0
    s8i     a11, a9, 0
    addi    a8, a8, 1
    addi    a9, a9, 1
    addi    a10, a10, -1
    bnez    a10, .Lswp_cp

    /* Pad up to 4-byte multiple with 0xFF */
    addi    a7, a6, 3
    movi    a10, -4
    and     a7, a7, a10             /* aligned_n */
    mov     a10, a6
    movi    a11, 0xFF
.Lswp_pad:
    bgeu    a10, a7, .Lswp_wr
    add     a12, sp, a10
    s8i     a11, a12, 0
    addi    a10, a10, 1
    j       .Lswp_pad

.Lswp_wr:
    l32i    a9, a2, FOPS_WRITE
    l32i    a10, a2, FOPS_CTX
    mov     a11, a3
    mov     a12, sp
    mov     a13, a7
    callx8  a9
    beqz    a10, .Lswp_err

    add     a3, a3, a7
    add     a4, a4, a6
    sub     a5, a5, a6
    j       .Lswp_loop

.Lswp_ok:
    movi    a2, 1
    retw.n
.Lswp_err:
    movi    a2, 0
    retw.n
    .size st_write_padded, .-st_write_padded


/* ============================================================================
 * 1. POWER-FAIL-SAFE RING LOG (mc_log_append_safe, mc_log_read_latest)
 *    - Writes [seq, len, crc] + body FIRST, commits LOG_MAGIC LAST (#54/#55/#51)
 *    - Enforces nWRITE <= 2 (skips non-0xFF uncommitted headers #26/#33)
 *    - Never wipes or overwrites active snapshot on read error!
 * ============================================================================ */

/* Internal: scan ring log [start..end] to locate latest intact record & next head.
 *   a2 = ops, a3 = st -> returns 1=ok, 0=read_error (refuse to wipe!)
 *   Stack frame (80B): [0..15] hdr, [16..35] best_seq/best_addr/best_end/max_seq/max_end. */
    .align 4
    .type log_scan_init, @function
log_scan_init:
    entry   sp, 80

    l32i    a4, a3, LOG_OFF_START   /* addr */
    l32i    a5, a3, LOG_OFF_END     /* end */
    movi    a8, 0
    s32i    a8, sp, 16              /* best_valid_seq */
    s32i    a8, sp, 20              /* best_valid_start */
    s32i    a8, sp, 24              /* best_valid_end */
    s32i    a8, sp, 28              /* max_hdr_seq */
    s32i    a4, sp, 32              /* max_hdr_end = start */

.Llsi_loop:
    addi    a8, a4, ST_HEADER
    bltu    a5, a8, .Llsi_done

    /* Read 16-byte header */
    l32i    a9, a2, FOPS_READ
    l32i    a10, a2, FOPS_CTX
    mov     a11, a4
    mov     a12, sp
    movi    a13, ST_HEADER
    callx8  a9
    beqz    a10, .Llsi_read_err     /* FIX #55: read error -> abort, do NOT wipe! */

    l32i    a8, sp, 0               /* magic */
    movi    a9, ST_MAGIC_LOG
    bne     a8, a9, .Llsi_next_sec

    l32i    a6, sp, 8               /* rec_len */
    addi    a7, a6, ST_HEADER + 3
    movi    a8, -4
    and     a7, a7, a8              /* total = align4(16 + len) */
    add     a8, a4, a7              /* rec_end */
    bltu    a8, a4, .Llsi_next_sec  /* overflow check */
    bltu    a5, a8, .Llsi_next_sec  /* exceeds end */

    /* Track newest header (even if corrupt) for append head */
    l32i    a9, sp, 4               /* seq */
    l32i    a10, sp, 28             /* max_hdr_seq */
    bgeu    a10, a9, .Llsi_chk_crc
    s32i    a9, sp, 28
    s32i    a8, sp, 32

.Llsi_chk_crc:
    /* Verify body CRC-32 */
    mov     a10, a2
    addi    a11, a4, ST_HEADER
    mov     a12, a6                 /* rec_len */
    call8   st_flash_crc32          /* a10=crc, a11=ok */
    beqz    a11, .Llsi_read_err
    l32i    a9, sp, 12              /* stored crc */
    bne     a10, a9, .Llsi_adv

    l32i    a9, sp, 4               /* seq */
    l32i    a10, sp, 16             /* best_valid_seq */
    bgeu    a10, a9, .Llsi_adv
    s32i    a9, sp, 16
    s32i    a4, sp, 20
    add     a8, a4, a7
    s32i    a8, sp, 24

.Llsi_adv:
    add     a4, a4, a7
    j       .Llsi_loop

.Llsi_next_sec:
    /* Advance to next 4096-byte sector boundary */
    movi    a8, -ST_SECTOR
    and     a4, a4, a8
    movi    a8, ST_SECTOR
    add     a4, a4, a8
    j       .Llsi_loop

.Llsi_done:
    l32i    a8, sp, 20              /* best_valid_start */
    s32i    a8, a3, LOG_OFF_LSTART
    l32i    a8, sp, 24              /* best_valid_end */
    s32i    a8, a3, LOG_OFF_LEND
    l32i    a8, sp, 32              /* max_hdr_end */
    s32i    a8, a3, LOG_OFF_HEAD
    l32i    a8, sp, 28              /* max_hdr_seq */
    addi    a8, a8, 1
    s32i    a8, a3, LOG_OFF_SEQ
    movi    a2, 1
    retw.n

.Llsi_read_err:
    movi    a2, 0
    retw.n
    .size log_scan_init, .-log_scan_init


/* ----------------------------------------------------------------------------
 * u32 mc_log_append_safe(const FlashOps *ops, LogState *st,
 *                        const u8 *data, u32 len)
 *   a2 = ops, a3 = st, a4 = data, a5 = len
 *   Returns 1 on committed append, 0 on error (preserving previous snapshot).
 *   Stack frame (80B): [0..15] hdr/tmp, [16..31] locals, [48..79] save.
 * ---------------------------------------------------------------------------- */
    .align 4
    .global mc_log_append_safe
    .type mc_log_append_safe, @function
mc_log_append_safe:
    entry   sp, 80

    /* 1. FIX #51: Resolve any ambiguous prior LOG_MAGIC commit before appending */
    l32i    a8, a3, LOG_OFF_PADDR
    beqz    a8, .Lla_chk_init
    l32i    a9, a2, FOPS_READ
    l32i    a10, a2, FOPS_CTX
    mov     a11, a8
    mov     a12, sp
    movi    a13, 4
    callx8  a9
    beqz    a10, .Lla_fail          /* unreadable commit -> refuse to proceed! */
    l32i    a8, sp, 0
    movi    a9, ST_MAGIC_LOG
    bne     a8, a9, .Lla_clr_pend
    l32i    a8, a3, LOG_OFF_PADDR
    l32i    a9, a3, LOG_OFF_PEND
    s32i    a8, a3, LOG_OFF_LSTART
    s32i    a9, a3, LOG_OFF_LEND
.Lla_clr_pend:
    movi    a8, 0
    s32i    a8, a3, LOG_OFF_PADDR

.Lla_chk_init:
    /* 2. Scan log on first use (refuse to wipe on read error!) */
    l32i    a8, a3, LOG_OFF_HEAD
    bnez    a8, .Lla_size_chk
    mov     a10, a2
    mov     a11, a3
    call8   log_scan_init
    beqz    a10, .Lla_fail

.Lla_size_chk:
    l32i    a6, a3, LOG_OFF_START
    l32i    a7, a3, LOG_OFF_END
    sub     a8, a7, a6              /* log_size */
    /* total = align4(16 + len) */
    addi    a9, a5, ST_HEADER + 3
    movi    a10, -4
    and     a9, a9, a10             /* a9 = total */
    s32i    a9, sp, 16              /* [sp+16] = total */

    srli    a10, a8, 1              /* log_size / 2 */
    bltu    a10, a9, .Lla_fail      /* record > half log -> cannot protect old! */

    /* Candidate addr = st->head_addr */
    l32i    a11, a3, LOG_OFF_HEAD
    /* If total > log_size / 3, sector-align addr */
    mov     a10, a8
    movi    a12, 3
    s32i    a11, sp, 20
    mov     a11, a12
    call8   xt_udiv32               /* a10 = log_size / 3 */
    l32i    a11, sp, 20             /* restore addr */
    l32i    a9, sp, 16              /* restore total */
    bgeu    a10, a9, .Lla_wrap1
    addi    a11, a11, ST_SECTOR - 1
    movi    a12, -ST_SECTOR
    and     a11, a11, a12
.Lla_wrap1:
    add     a12, a11, a9
    bgeu    a7, a12, .Lla_chk_ff
    mov     a11, a6                 /* wrap to start */

.Lla_chk_ff:
    /* FIX #26/#33: If not sector-aligned, verify next 16B are erased (0xFF) so nWRITE <= 1 */
    extui   a12, a11, 0, 12
    beqz    a12, .Lla_chk_overlap
    s32i    a11, sp, 20
    l32i    a9, a2, FOPS_READ
    l32i    a10, a2, FOPS_CTX
    /* a11 = addr */
    mov     a12, sp
    movi    a13, ST_HEADER
    callx8  a9
    beqz    a10, .Lla_fail          /* read error -> refuse! */
    l32i    a11, sp, 20
    l32i    a9, sp, 16              /* total */

    movi    a10, 0
    movi    a12, 0xFF
.Lla_ff_scan:
    add     a13, sp, a10
    l8ui    a14, a13, 0
    bne     a14, a12, .Lla_skip_dirty
    addi    a10, a10, 1
    movi    a14, ST_HEADER
    bltu    a10, a14, .Lla_ff_scan
    j       .Lla_chk_overlap

.Lla_skip_dirty:
    addi    a11, a11, ST_SECTOR - 1
    movi    a12, -ST_SECTOR
    and     a11, a11, a12
    add     a12, a11, a9
    bgeu    a7, a12, .Lla_chk_overlap
    mov     a11, a6

.Lla_chk_overlap:
    /* FIX #54: Never overlap or erase sectors containing latest_start..latest_end */
    l32i    a12, a3, LOG_OFF_LSTART
    l32i    a13, a3, LOG_OFF_LEND
    beqz    a13, .Lla_erase         /* no prior valid record */

    /* Safe if (addr >= latest_end) OR (align_up_sector(addr + total) <= latest_start) */
    bgeu    a11, a13, .Lla_erase
    add     a14, a11, a9
    addi    a14, a14, ST_SECTOR - 1
    movi    a15, -ST_SECTOR
    and     a14, a14, a15
    bgeu    a12, a14, .Lla_erase

    /* Try align_up_sector(latest_end) */
    addi    a11, a13, ST_SECTOR - 1
    movi    a15, -ST_SECTOR
    and     a11, a11, a15
    add     a14, a11, a9
    bgeu    a7, a14, .Lla_erase

    /* Try start */
    mov     a11, a6
    add     a14, a11, a9
    addi    a14, a14, ST_SECTOR - 1
    movi    a15, -ST_SECTOR
    and     a14, a14, a15
    bltu    a12, a14, .Lla_fail     /* cannot fit without overwriting latest! */

.Lla_erase:
    s32i    a11, sp, 20             /* [sp+20] = chosen write addr */
    /* Erase every sector from first entered boundary up to addr + total */
    mov     a6, a11
    extui   a8, a6, 0, 12
    beqz    a8, .Lla_er_loop
    addi    a6, a6, ST_SECTOR - 1
    movi    a8, -ST_SECTOR
    and     a6, a6, a8
.Lla_er_loop:
    l32i    a11, sp, 20
    l32i    a9, sp, 16
    add     a7, a11, a9             /* write_end */
    bgeu    a6, a7, .Lla_write_data
    l32i    a9, a2, FOPS_ERASE
    l32i    a10, a2, FOPS_CTX
    mov     a11, a6
    movi    a12, ST_SECTOR
    callx8  a9
    beqz    a10, .Lla_fail
    movi    a8, ST_SECTOR
    add     a6, a6, a8
    j       .Lla_er_loop

.Lla_write_data:
    /* Compute CRC-32 of data[0..len] */
    mov     a10, a4
    mov     a11, a5
    call8   st_crc32
    mov     a6, a10                 /* a6 = crc32 */

    /* Build header in sp[0..15]: [LOG_MAGIC, seq, len, crc] */
    movi    a8, ST_MAGIC_LOG
    s32i    a8, sp, 0
    l32i    a8, a3, LOG_OFF_SEQ
    bnez    a8, .Lla_seq_ok
    movi    a8, 1
.Lla_seq_ok:
    s32i    a8, sp, 4               /* seq */
    s32i    a5, sp, 8               /* len */
    s32i    a6, sp, 12              /* crc */

    /* Step A: Write hdr[4..15] (seq, len, crc) at addr + 4 FIRST */
    l32i    a7, sp, 20              /* addr */
    l32i    a9, a2, FOPS_WRITE
    l32i    a10, a2, FOPS_CTX
    addi    a11, a7, 4
    addi    a12, sp, 4
    movi    a13, 12
    callx8  a9
    beqz    a10, .Lla_wr_abort

    /* Step B: Write body data at addr + 16 SECOND */
    mov     a10, a2
    addi    a11, a7, ST_HEADER
    mov     a12, a4
    mov     a13, a5
    call8   st_write_padded
    beqz    a10, .Lla_wr_abort

    /* Step C: Commit LOG_MAGIC (4B) at addr + 0 LAST! (#54/#55) */
    l32i    a9, a2, FOPS_WRITE
    l32i    a10, a2, FOPS_CTX
    mov     a11, a7
    mov     a12, sp
    movi    a13, 4
    callx8  a9
    beqz    a10, .Lla_commit_err

    /* Committed! Update latest, head, seq */
    l32i    a8, sp, 16              /* total */
    add     a9, a7, a8              /* end */
    s32i    a7, a3, LOG_OFF_LSTART
    s32i    a9, a3, LOG_OFF_LEND
    s32i    a9, a3, LOG_OFF_HEAD
    l32i    a8, sp, 4
    addi    a8, a8, 1
    s32i    a8, a3, LOG_OFF_SEQ
    movi    a2, 1
    retw.n

.Lla_commit_err:
    /* FIX #51: Magic write errored -> record pending_commit so next append verifies! */
    l32i    a8, sp, 16
    add     a9, a7, a8
    s32i    a7, a3, LOG_OFF_PADDR
    s32i    a9, a3, LOG_OFF_PEND

.Lla_wr_abort:
    /* Advance head to next sector boundary past torn record */
    l32i    a8, sp, 16
    add     a9, a7, a8
    addi    a9, a9, ST_SECTOR - 1
    movi    a10, -ST_SECTOR
    and     a9, a9, a10
    s32i    a9, a3, LOG_OFF_HEAD
    l32i    a8, sp, 4
    addi    a8, a8, 1
    s32i    a8, a3, LOG_OFF_SEQ
.Lla_fail:
    movi    a2, 0
    retw.n
    .size mc_log_append_safe, .-mc_log_append_safe


/* ----------------------------------------------------------------------------
 * i32 mc_log_read_latest(const FlashOps *ops, u32 start_addr, u32 end_addr,
 *                        u8 *out, u32 out_cap)
 *   Returns payload length (>=0) of newest valid record, or -1 if none/error.
 * ---------------------------------------------------------------------------- */
    .align 4
    .global mc_log_read_latest
    .type mc_log_read_latest, @function
mc_log_read_latest:
    entry   sp, 96
    /* sp[0..31] = temp LogState, sp[32..47] = hdr */
    s32i    a3, sp, LOG_OFF_START
    s32i    a4, sp, LOG_OFF_END
    movi    a8, 0
    s32i    a8, sp, LOG_OFF_HEAD
    s32i    a8, sp, LOG_OFF_SEQ
    s32i    a8, sp, LOG_OFF_LSTART
    s32i    a8, sp, LOG_OFF_LEND
    s32i    a8, sp, LOG_OFF_PADDR
    s32i    a8, sp, LOG_OFF_PEND

    mov     a10, a2
    mov     a11, sp
    call8   log_scan_init
    beqz    a10, .Llrl_err

    l32i    a7, sp, LOG_OFF_LSTART
    l32i    a8, sp, LOG_OFF_LEND
    beqz    a8, .Llrl_err

    /* Read header to get exact unaligned length */
    l32i    a9, a2, FOPS_READ
    l32i    a10, a2, FOPS_CTX
    mov     a11, a7
    addi    a12, sp, 32
    movi    a13, ST_HEADER
    callx8  a9
    beqz    a10, .Llrl_err

    l32i    a4, sp, 40              /* len */
    bltu    a6, a4, .Llrl_err
    beqz    a4, .Llrl_ret

    /* Read data into out (a5) */
    l32i    a9, a2, FOPS_READ
    l32i    a10, a2, FOPS_CTX
    addi    a11, a7, ST_HEADER
    mov     a12, a5
    mov     a13, a4
    callx8  a9
    beqz    a10, .Llrl_err

.Llrl_ret:
    mov     a2, a4
    retw.n
.Llrl_err:
    movi    a2, -1
    retw.n
    .size mc_log_read_latest, .-mc_log_read_latest


/* ============================================================================
 * 2. TWO-SECTOR POWER-FAIL-SAFE PAIR STORAGE (#59/#61/#62)
 * ============================================================================ */

/* Internal: read & validate one pair slot at addr (a2=ops, a3=addr)
 *   Returns: a2 = status (1=valid, 0=empty/corrupt, -1=read_err!), a3 = seq, a4 = len */
    .align 4
    .type st_read_pair_slot, @function
st_read_pair_slot:
    entry   sp, 64
    l32i    a9, a2, FOPS_READ
    l32i    a10, a2, FOPS_CTX
    mov     a11, a3
    mov     a12, sp
    movi    a13, ST_HEADER
    callx8  a9
    beqz    a10, .Lsrps_io_err

    l32i    a8, sp, 0               /* magic */
    movi    a9, ST_MAGIC_PAIR
    bne     a8, a9, .Lsrps_empty

    l32i    a5, sp, 4               /* seq */
    l32i    a6, sp, 8               /* len */
    l32i    a7, sp, 12              /* crc */
    movi    a8, ST_SECTOR - ST_HEADER
    bltu    a8, a6, .Lsrps_empty

    mov     a10, a2
    addi    a11, a3, ST_HEADER
    mov     a12, a6
    call8   st_flash_crc32          /* a10=crc, a11=ok */
    beqz    a11, .Lsrps_io_err
    bne     a10, a7, .Lsrps_empty

    movi    a2, 1
    mov     a3, a5
    mov     a4, a6
    retw.n

.Lsrps_empty:
    movi    a2, 0
    movi    a3, 0
    movi    a4, 0
    retw.n
.Lsrps_io_err:
    movi    a2, -1
    movi    a3, 0
    movi    a4, 0
    retw.n
    .size st_read_pair_slot, .-st_read_pair_slot


/* ----------------------------------------------------------------------------
 * u32 mc_storage_save_pair_safe(const FlashOps *ops, u32 addr0, u32 addr1,
 *                               const u8 *data, u32 len)
 *   a2=ops, a3=addr0, a4=addr1, a5=data, a6=len
 *   FIX #59: Aborts WITHOUT erasing active slot if EITHER sector fails to read!
 *   Commits body + metadata FIRST, ST_MAGIC_PAIR LAST! Returns 1=ok, 0=err.
 * ---------------------------------------------------------------------------- */
    .align 4
    .global mc_storage_save_pair_safe
    .type mc_storage_save_pair_safe, @function
mc_storage_save_pair_safe:
    entry   sp, 80

    movi    a8, ST_SECTOR - ST_HEADER
    bltu    a8, a6, .Lssp_fail

    /* Read BOTH slots; if EITHER returns -1 (I/O read error), ABORT (#59)! */
    mov     a10, a2
    mov     a11, a3
    call8   st_read_pair_slot       /* a10=st0, a11=seq0 */
    bltz    a10, .Lssp_fail
    s32i    a10, sp, 16             /* st0 */
    s32i    a11, sp, 20             /* seq0 */

    mov     a10, a2
    mov     a11, a4
    call8   st_read_pair_slot       /* a10=st1, a11=seq1 */
    bltz    a10, .Lssp_fail
    s32i    a10, sp, 24             /* st1 */
    s32i    a11, sp, 28             /* seq1 */

    /* Choose active slot -> target is the OTHER slot! */
    l32i    a8, sp, 16              /* st0 */
    l32i    a9, sp, 24              /* st1 */
    l32i    a10, sp, 20             /* seq0 */
    l32i    a11, sp, 28             /* seq1 */

    beqz    a8, .Lssp_0_inv
    beqz    a9, .Lssp_act0
    /* Both valid: pick newest using signed wrapping diff (seq1 - seq0) > 0 */
    sub     a12, a11, a10
    bgei    a12, 1, .Lssp_act1
.Lssp_act0:
    /* Active is slot 0 -> write to addr1, new_seq = seq0 + 1 */
    mov     a7, a4
    addi    a8, a10, 1
    j       .Lssp_do_write

.Lssp_0_inv:
    beqz    a9, .Lssp_none
.Lssp_act1:
    /* Active is slot 1 -> write to addr0, new_seq = seq1 + 1 */
    mov     a7, a3
    addi    a8, a11, 1
    j       .Lssp_do_write

.Lssp_none:
    /* Neither valid -> write to addr0, seq = 1 */
    mov     a7, a3
    movi    a8, 1

.Lssp_do_write:
    s32i    a8, sp, 4               /* hdr.seq */
    s32i    a6, sp, 8               /* hdr.len */

    /* Compute CRC-32 */
    mov     a10, a5
    mov     a11, a6
    call8   st_crc32
    s32i    a10, sp, 12             /* hdr.crc */
    movi    a8, ST_MAGIC_PAIR
    s32i    a8, sp, 0               /* hdr.magic */

    /* Erase target sector ONLY */
    l32i    a9, a2, FOPS_ERASE
    l32i    a10, a2, FOPS_CTX
    mov     a11, a7
    movi    a12, ST_SECTOR
    callx8  a9
    beqz    a10, .Lssp_fail

    /* Write body FIRST at target + 16 */
    mov     a10, a2
    addi    a11, a7, ST_HEADER
    mov     a12, a5
    mov     a13, a6
    call8   st_write_padded
    beqz    a10, .Lssp_fail

    /* Write [seq, len, crc] at target + 4 SECOND */
    l32i    a9, a2, FOPS_WRITE
    l32i    a10, a2, FOPS_CTX
    addi    a11, a7, 4
    addi    a12, sp, 4
    movi    a13, 12
    callx8  a9
    beqz    a10, .Lssp_fail

    /* Write MAGIC at target + 0 LAST! */
    l32i    a9, a2, FOPS_WRITE
    l32i    a10, a2, FOPS_CTX
    mov     a11, a7
    mov     a12, sp
    movi    a13, 4
    callx8  a9
    beqz    a10, .Lssp_fail

    movi    a2, 1
    retw.n
.Lssp_fail:
    movi    a2, 0
    retw.n
    .size mc_storage_save_pair_safe, .-mc_storage_save_pair_safe


/* ----------------------------------------------------------------------------
 * i32 mc_storage_load_pair_safe(const FlashOps *ops, u32 addr0, u32 addr1,
 *                               u8 *out, u32 out_cap)
 *   Returns loaded byte length (>=0) from newest intact slot, or -1 if none.
 * ---------------------------------------------------------------------------- */
    .align 4
    .global mc_storage_load_pair_safe
    .type mc_storage_load_pair_safe, @function
mc_storage_load_pair_safe:
    entry   sp, 64
    mov     a10, a2
    mov     a11, a3
    call8   st_read_pair_slot       /* a10=st0, a11=seq0, a12=len0 */
    s32i    a10, sp, 0
    s32i    a11, sp, 4
    s32i    a12, sp, 8

    mov     a10, a2
    mov     a11, a4
    call8   st_read_pair_slot       /* a10=st1, a11=seq1, a12=len1 */
    s32i    a10, sp, 12
    s32i    a11, sp, 16
    s32i    a12, sp, 20

    l32i    a8, sp, 0               /* st0 */
    l32i    a9, sp, 12              /* st1 */
    movi    a10, 1
    bne     a8, a10, .Lslp_chk1
    bne     a9, a10, .Lslp_use0
    l32i    a11, sp, 4              /* seq0 */
    l32i    a12, sp, 16             /* seq1 */
    sub     a12, a12, a11
    bgei    a12, 1, .Lslp_use1
.Lslp_use0:
    mov     a7, a3
    l32i    a4, sp, 8               /* len0 */
    j       .Lslp_read
.Lslp_chk1:
    bne     a9, a10, .Lslp_err
.Lslp_use1:
    mov     a7, a4
    l32i    a4, sp, 20              /* len1 */

.Lslp_read:
    bltu    a6, a4, .Lslp_err
    beqz    a4, .Lslp_ok
    l32i    a9, a2, FOPS_READ
    l32i    a10, a2, FOPS_CTX
    addi    a11, a7, ST_HEADER
    mov     a12, a5
    mov     a13, a4
    callx8  a9
    beqz    a10, .Lslp_err
.Lslp_ok:
    mov     a2, a4
    retw.n
.Lslp_err:
    movi    a2, -1
    retw.n
    .size mc_storage_load_pair_safe, .-mc_storage_load_pair_safe


/* ----------------------------------------------------------------------------
 * u32 mc_storage_rescue_retire(const FlashOps *ops, u32 rescue_addr)
 *   FIX #61/#62: In lend/take_back, retires rescue area by zeroing the 8-byte
 *   "MCRS-LNT" magic in place (NO sector erase of live rescue records!).
 *   Returns 1 if magic is cleared, 0 if still active or unreadable.
 * ---------------------------------------------------------------------------- */
    .align 4
    .global mc_storage_rescue_retire
    .type mc_storage_rescue_retire, @function
mc_storage_rescue_retire:
    entry   sp, 48

    /* Write 8 zero bytes at rescue_addr (clears bits 1->0, NO erase!) */
    l32i    a9, a2, FOPS_WRITE
    l32i    a10, a2, FOPS_CTX
    mov     a11, a3
    movi    a12, .Lzero8
    movi    a13, 8
    callx8  a9
    bnez    a10, .Lsrr_ok

    /* Write reported error: read back to see if any magic bit changed (#62) */
    l32i    a9, a2, FOPS_READ
    l32i    a10, a2, FOPS_CTX
    mov     a11, a3
    mov     a12, sp
    movi    a13, 8
    callx8  a9
    beqz    a10, .Lsrr_fail         /* unreadable -> conservative fail */

    /* Compare sp[0..7] with "MCRS-LNT" */
    movi    a8, .Lrescue_magic
    movi    a9, 0
.Lsrr_cmp:
    add     a10, sp, a9
    add     a11, a8, a9
    l8ui    a12, a10, 0
    l8ui    a13, a11, 0
    bne     a12, a13, .Lsrr_ok      /* magic bit changed -> home selected! */
    addi    a9, a9, 1
    movi    a10, 8
    bltu    a9, a10, .Lsrr_cmp

.Lsrr_fail:
    movi    a2, 0
    retw.n
.Lsrr_ok:
    movi    a2, 1
    retw.n
    .size mc_storage_rescue_retire, .-mc_storage_rescue_retire


/* ============================================================================
 * 3. READ-ONLY LITTLEFS V1 UPSTREAM KEY SCANNER (upstream_lfs.rs, dev.23)
 * ============================================================================ */

/* Internal: LittleFS v1 CRC-32 (nibble table, no final inversion!) */
    .align 4
    .type lfs_crc32, @function
lfs_crc32:
    /* a2 = crc, a3 = data, a4 = len -> returns crc */
    entry   sp, 16
    movi    a5, .Llfs_rtable
.Llfc_loop:
    beqz    a4, .Llfc_done
    l8ui    a8, a3, 0
    xor     a9, a2, a8
    extui   a9, a9, 0, 4
    addx4   a9, a9, a5
    l32i    a9, a9, 0
    srli    a2, a2, 4
    xor     a2, a2, a9

    srli    a8, a8, 4
    xor     a9, a2, a8
    extui   a9, a9, 0, 4
    addx4   a9, a9, a5
    l32i    a9, a9, 0
    srli    a2, a2, 4
    xor     a2, a2, a9

    addi    a3, a3, 1
    addi    a4, a4, -1
    j       .Llfc_loop
.Llfc_done:
    retw.n
    .size lfs_crc32, .-lfs_crc32

/* Internal: read u32 LE from unaligned ptr a2 */
    .align 4
    .type lfs_u32_le, @function
lfs_u32_le:
    entry   sp, 16
    l8ui    a8, a2, 0
    l8ui    a9, a2, 1
    slli    a9, a9, 8
    or      a8, a8, a9
    l8ui    a9, a2, 2
    slli    a9, a9, 16
    or      a8, a8, a9
    l8ui    a9, a2, 3
    slli    a9, a9, 24
    or      a2, a8, a9
    retw.n
    .size lfs_u32_le, .-lfs_u32_le

/* Internal: fetch newest valid LittleFS v1 dir block from pair (b0, b1).
 *   a2=flash, a3=block_size, a4=block_count, a5=b0, a6=b1
 *   Returns a2 = dir_block_ptr (or 0 if invalid), a3 = dir_size (raw with bit31 tail flag). */
    .align 4
    .type lfs_fetch_dir, @function
lfs_fetch_dir:
    entry   sp, 48
    movi    a7, 0                   /* best_ptr = 0 */
    s32i    a7, sp, 0               /* best_rev = 0 */
    s32i    a7, sp, 4               /* best_raw_size = 0 */
    s32i    a5, sp, 8               /* pair[0] */
    s32i    a6, sp, 12              /* pair[1] */
    movi    a5, 0                   /* idx = 0..1 */

.Llfd_loop:
    movi    a8, 2
    bgeu    a5, a8, .Llfd_ret
    slli    a8, a5, 2
    add     a8, sp, a8
    l32i    a8, a8, 8               /* blk_idx */
    bgeu    a8, a4, .Llfd_next
    mull    a9, a8, a3              /* off = blk_idx * block_size */
    add     a6, a2, a9              /* a6 = blk ptr */

    /* Read rev (+0) and raw_size (+4) */
    mov     a10, a6
    call8   lfs_u32_le
    s32i    a10, sp, 16             /* rev */
    addi    a10, a6, 4
    call8   lfs_u32_le
    mov     a8, a10                 /* raw_size */
    slli    a9, a8, 1
    srli    a9, a9, 1               /* size = raw_size & 0x7FFFFFFF */
    movi    a10, 20
    bltu    a9, a10, .Llfd_next
    bltu    a3, a9, .Llfd_next      /* size > block_size */

    /* Verify lfs_crc32(0xFFFFFFFF, blk, size) == 0 */
    s32i    a8, sp, 20              /* save raw_size */
    movi    a10, -1
    mov     a11, a6
    mov     a12, a9
    call8   lfs_crc32
    bnez    a10, .Llfd_next

    l32i    a8, sp, 16              /* rev */
    beqz    a7, .Llfd_take
    l32i    a9, sp, 0               /* best_rev */
    sub     a10, a8, a9
    bltz    a10, .Llfd_next         /* older rev */
.Llfd_take:
    mov     a7, a6
    s32i    a8, sp, 0               /* best_rev */
    l32i    a8, sp, 20
    s32i    a8, sp, 4               /* best_raw_size */

.Llfd_next:
    addi    a5, a5, 1
    j       .Llfd_loop

.Llfd_ret:
    mov     a2, a7
    l32i    a3, sp, 4
    retw.n
    .size lfs_fetch_dir, .-lfs_fetch_dir


/* ----------------------------------------------------------------------------
 * u32 mc_lfs_read_upstream_key(const u8 *flash, u32 flash_len,
 *                              u8 *out_pub32, u8 *out_prv64)
 *   a2=flash, a3=flash_len, a4=out_pub32, a5=out_prv64
 *   Read-only LittleFS v1 scanner locating `/_main.id` ([pub32 || prv64]),
 *   reading its CTZ chain, and verifying Ed25519 pub == derive_pub(prv).
 *   Returns 1 if found & valid, 0 otherwise.
 *   Stack frame (320B):
 *     [0..127]   ctz_blocks[32] (u32 array)
 *     [128..223] id_buf[96] (32B pub + 64B prv)
 *     [224..255] derived_pub[32]
 *     [256..287] locals (block_size, block_count, pair0, pair1, dir_ptr, dir_raw, steps)
 *     [288..319] save area
 * ---------------------------------------------------------------------------- */
    .align 4
    .global mc_lfs_read_upstream_key
    .type mc_lfs_read_upstream_key, @function
mc_lfs_read_upstream_key:
    entry   sp, 320

    /* Need at least 4 * 128 = 512 bytes */
    movi    a8, 512
    bltu    a3, a8, .Llfs_fail

    /* Fetch superblock dir from [0, 1] with default block_size=128 */
    srli    a12, a3, 7              /* block_count = flash_len / 128 */
    mov     a10, a2
    movi    a11, 128
    movi    a13, 0
    movi    a14, 1
    call8   lfs_fetch_dir           /* a10=sb_ptr, a11=raw_size */
    beqz    a10, .Llfs_fail
    slli    a8, a11, 1
    srli    a8, a8, 1               /* sb_size */
    movi    a9, 52                  /* 16 + 32 + 4 */
    bltu    a8, a9, .Llfs_fail

    addi    a6, a10, 16             /* e = sb + 16 */
    l8ui    a8, a6, 0
    extui   a8, a8, 0, 7
    movi    a9, LFS_TYPE_SUPERBLOCK
    bne     a8, a9, .Llfs_fail

    /* Verify "littlefs" magic at e[24..31] */
    movi    a8, .Llfs_magic
    movi    a9, 0
.Llfs_mcmp:
    addi    a10, a6, 24
    add     a10, a10, a9
    add     a11, a8, a9
    l8ui    a12, a10, 0
    l8ui    a13, a11, 0
    bne     a12, a13, .Llfs_fail
    addi    a9, a9, 1
    movi    a10, 8
    bltu    a9, a10, .Llfs_mcmp

    /* Parse superblock fields: root[0..1], block_size, block_count, version */
    movi    a7, 256
    add     a7, sp, a7              /* a7 = &locals */
    addi    a10, a6, 4;  call8 lfs_u32_le; s32i a10, a7, 8    /* pair0 = root[0] */
    addi    a10, a6, 8;  call8 lfs_u32_le; s32i a10, a7, 12   /* pair1 = root[1] */
    addi    a10, a6, 12; call8 lfs_u32_le; s32i a10, a7, 0    /* block_size */
    addi    a10, a6, 16; call8 lfs_u32_le; s32i a10, a7, 4    /* block_count */
    addi    a10, a6, 20; call8 lfs_u32_le                      /* version */
    srli    a10, a10, 16
    movi    a8, 1
    bne     a10, a8, .Llfs_fail

    /* Validate block_size (power of 2 in 64..4096) and block_count >= 4 */
    l32i    a8, a7, 0               /* bs */
    movi    a9, 64
    bltu    a8, a9, .Llfs_fail
    movi    a9, 4096
    bltu    a9, a8, .Llfs_fail
    addi    a9, a8, -1
    and     a9, a8, a9
    bnez    a9, .Llfs_fail          /* not power of 2 */

    l32i    a9, a7, 4               /* bc */
    movi    a10, 4
    bltu    a9, a10, .Llfs_fail
    mull    a10, a8, a9
    bltu    a3, a10, .Llfs_fail     /* bs * bc > flash_len */

    /* Walk root directory chain looking for "_main.id" */
    s32i    a9, a7, 24              /* steps_left = block_count */
.Llfs_dir_loop:
    l32i    a8, a7, 24
    beqz    a8, .Llfs_fail
    addi    a8, a8, -1
    s32i    a8, a7, 24

    mov     a10, a2
    l32i    a11, a7, 0              /* bs */
    l32i    a12, a7, 4              /* bc */
    l32i    a13, a7, 8              /* pair0 */
    l32i    a14, a7, 12             /* pair1 */
    call8   lfs_fetch_dir           /* a10=dir_ptr, a11=raw_size */
    beqz    a10, .Llfs_fail
    s32i    a10, a7, 16             /* dir_ptr */
    s32i    a11, a7, 20             /* raw_size */

    mov     a6, a10                 /* dir_ptr */
    slli    a8, a11, 1
    srli    a8, a8, 1               /* dir_size */
    addi    a8, a8, -4              /* limit = dir_size - 4 */
    movi    a9, 16                  /* off = 16 */

.Llfs_ent_loop:
    addi    a10, a9, 12
    bltu    a8, a10, .Llfs_next_dir
    add     a10, a6, a9             /* entry ptr */
    l8ui    a11, a10, 0             /* etype */
    l8ui    a12, a10, 1             /* elen */
    l8ui    a13, a10, 2             /* alen */
    l8ui    a14, a10, 3             /* nlen */
    addi    a15, a12, 4
    add     a15, a15, a13
    add     a15, a15, a14           /* entry_size */
    movi    a3, 12
    bltu    a15, a3, .Llfs_next_dir
    add     a3, a9, a15
    bltu    a8, a3, .Llfs_next_dir

    /* Match (etype & 0x7F) == LFS_TYPE_REG && nlen == 8 && name == "_main.id" */
    extui   a11, a11, 0, 7
    movi    a3, LFS_TYPE_REG
    bne     a11, a3, .Llfs_ent_next
    movi    a3, 8
    bne     a14, a3, .Llfs_ent_next

    /* name_start = entry + 4 + elen + alen */
    addi    a11, a10, 4
    add     a11, a11, a12
    add     a11, a11, a13
    movi    a12, .Llfs_main_id
    movi    a13, 0
.Llfs_ncmp:
    add     a14, a11, a13
    add     a3, a12, a13
    l8ui    a14, a14, 0
    l8ui    a3, a3, 0
    bne     a14, a3, .Llfs_ent_next
    addi    a13, a13, 1
    movi    a14, 8
    bltu    a13, a14, .Llfs_ncmp

    /* Found "_main.id"! Extract head (+4) and file_size (+8) */
    s32i    a10, a7, 28             /* save entry ptr */
    addi    a10, a10, 4
    call8   lfs_u32_le
    mov     a6, a10                 /* a6 = ctz head block */
    l32i    a10, a7, 28
    addi    a10, a10, 8
    call8   lfs_u32_le              /* a10 = file_size */
    movi    a8, 96
    bltu    a10, a8, .Llfs_fail     /* must be >= 96 bytes (32 pub + 64 prv) */
    movi    a8, 2048
    bltu    a8, a10, .Llfs_fail
    s32i    a10, a7, 28             /* save file_size */

    /* Compute max_idx = ctz_index(block_size, file_size - 1):
     *   b = bs - 8; off = fsize - 1; i = off / b;
     *   if i == 0 -> max_idx = 0
     *   else -> max_idx = (off - 4 * (popcount(i - 1) + 2)) / b */
    l32i    a8, a7, 0               /* bs */
    addi    a11, a8, -8             /* b = bs - 8 */
    addi    a10, a10, -1            /* off = fsize - 1 */
    call8   xt_udiv32               /* a10 = i */
    movi    a8, 0                   /* max_idx = 0 */
    beqz    a10, .Llfs_ctz_walk
    /* popcount(i - 1) */
    addi    a9, a10, -1
    movi    a12, 0
.Llfs_pop:
    beqz    a9, .Llfs_pop_done
    addi    a13, a9, -1
    and     a9, a9, a13
    addi    a12, a12, 1
    j       .Llfs_pop
.Llfs_pop_done:
    addi    a12, a12, 2
    slli    a12, a12, 2             /* 4 * (popcount + 2) */
    l32i    a10, a7, 28
    addi    a10, a10, -1
    sub     a10, a10, a12
    l32i    a11, a7, 0
    addi    a11, a11, -8
    call8   xt_udiv32
    mov     a8, a10                 /* max_idx */

.Llfs_ctz_walk:
    movi    a9, 32
    bgeu    a8, a9, .Llfs_fail      /* cap 32 CTZ blocks */
    s32i    a8, a7, 16              /* save max_idx */

    /* Walk backwards from k = max_idx down to 0 storing block indices in sp[0..127]
     * Keep k in a6 (preserved across call8!), cur in a12. */
    mov     a12, a6                 /* cur = head */
    mov     a6, a8                  /* k = max_idx */
.Llfs_bw:
    l32i    a13, a7, 4              /* bc */
    bgeu    a12, a13, .Llfs_fail
    slli    a14, a6, 2
    add     a14, sp, a14
    s32i    a12, a14, 0             /* blocks[k] = cur */
    beqz    a6, .Llfs_fw_init
    l32i    a13, a7, 0              /* bs */
    mull    a14, a12, a13
    add     a10, a2, a14            /* blk ptr */
    call8   lfs_u32_le              /* next = u32_le(blk, 0) */
    mov     a12, a10
    addi    a6, a6, -1
    j       .Llfs_bw

.Llfs_fw_init:
    /* Walk forwards k = 0..max_idx copying first 96 bytes into sp+128 */
    movi    a6, 0                   /* k */
    movi    a8, 128
    add     a8, sp, a8              /* dst = &id_buf[0] */
    movi    a9, 96                  /* bytes left to collect */
.Llfs_fw:
    beqz    a9, .Llfs_verify_id
    l32i    a10, a7, 16             /* max_idx */
    bltu    a10, a6, .Llfs_fail
    slli    a10, a6, 2
    add     a10, sp, a10
    l32i    a10, a10, 0             /* blk_idx */
    l32i    a11, a7, 0              /* bs */
    mull    a12, a10, a11
    add     a12, a2, a12            /* blk ptr */

    /* skip = (k == 0) ? 0 : 4 * (ctz(k) + 1) */
    movi    a13, 0
    beqz    a6, .Llfs_fw_cp_prep
    mov     a14, a6
    movi    a13, 1
.Llfs_tz:
    bbsi    a14, 0, .Llfs_tz_done
    srli    a14, a14, 1
    addi    a13, a13, 1
    j       .Llfs_tz
.Llfs_tz_done:
    slli    a13, a13, 2
.Llfs_fw_cp_prep:
    bgeu    a13, a11, .Llfs_fail
    sub     a14, a11, a13           /* payload_len in this block */
    add     a12, a12, a13           /* src = blk + skip */
    bgeu    a9, a14, .Llfs_take_ok
    mov     a14, a9                 /* take = min(left, payload_len) */
.Llfs_take_ok:
    sub     a9, a9, a14
.Llfs_fw_cp:
    beqz    a14, .Llfs_fw_next
    l8ui    a15, a12, 0
    s8i     a15, a8, 0
    addi    a12, a12, 1
    addi    a8, a8, 1
    addi    a14, a14, -1
    j       .Llfs_fw_cp
.Llfs_fw_next:
    addi    a6, a6, 1
    j       .Llfs_fw

.Llfs_verify_id:
    /* Verify derived_pub(id_buf+32) == id_buf[0..31] */
    movi    a10, 160
    add     a10, sp, a10            /* prv64 = sp + 128 + 32 */
    movi    a11, 224
    add     a11, sp, a11            /* derived_pub32 = sp + 224 */
    call8   mc_ed25519_derive_pub

    movi    a8, 128
    add     a8, sp, a8
    movi    a9, 224
    add     a9, sp, a9
    movi    a10, 0
.Llfs_pcmp:
    add     a11, a8, a10
    add     a12, a9, a10
    l8ui    a13, a11, 0
    l8ui    a14, a12, 0
    bne     a13, a14, .Llfs_fail
    addi    a10, a10, 1
    movi    a11, MC_PUB_KEY_SIZE
    bltu    a10, a11, .Llfs_pcmp

    /* Copy pub32 (a4) and prv64 (a5) out */
    beqz    a4, .Llfs_cp_prv
    movi    a10, 0
.Llfs_out_pub:
    add     a11, a8, a10
    add     a12, a4, a10
    l8ui    a13, a11, 0
    s8i     a13, a12, 0
    addi    a10, a10, 1
    movi    a11, MC_PUB_KEY_SIZE
    bltu    a10, a11, .Llfs_out_pub

.Llfs_cp_prv:
    beqz    a5, .Llfs_found
    addi    a8, a8, MC_PUB_KEY_SIZE
    movi    a10, 0
.Llfs_out_prv:
    add     a11, a8, a10
    add     a12, a5, a10
    l8ui    a13, a11, 0
    s8i     a13, a12, 0
    addi    a10, a10, 1
    movi    a11, MC_PRV_KEY_SIZE
    bltu    a10, a11, .Llfs_out_prv

.Llfs_found:
    movi    a2, 1
    retw.n

.Llfs_ent_next:
    add     a9, a9, a15
    j       .Llfs_ent_loop

.Llfs_next_dir:
    l32i    a8, a7, 20              /* raw_size */
    bbci    a8, 31, .Llfs_fail      /* no tail */
    l32i    a6, a7, 16              /* dir_ptr */
    addi    a10, a6, 8;  call8 lfs_u32_le; s32i a10, a7, 8
    addi    a10, a6, 12; call8 lfs_u32_le; s32i a10, a7, 12
    j       .Llfs_dir_loop

.Llfs_fail:
    movi    a2, 0
    retw.n
    .size mc_lfs_read_upstream_key, .-mc_lfs_read_upstream_key


/* ============================================================================
 * 4. CRASH LOG (mc_crash_record / mc_crash_format, E01..E08)
 * ============================================================================ */

/* ----------------------------------------------------------------------------
 * void mc_crash_record(CrashRecord *rec, u32 code, u32 pc, u32 lr,
 *                      u32 extra, u32 release)
 *   a2=rec, a3=code (1..8), a4=pc, a5=lr, a6=extra, a7=release
 * ---------------------------------------------------------------------------- */
    .align 4
    .global mc_crash_record
    .type mc_crash_record, @function
mc_crash_record:
    entry   sp, 16
    movi    a8, CRASH_MAGIC
    s32i    a8, a2, CRASH_OFF_MAGIC
    s32i    a3, a2, CRASH_OFF_CODE
    s32i    a4, a2, CRASH_OFF_PC
    s32i    a5, a2, CRASH_OFF_LR
    s32i    a6, a2, CRASH_OFF_EXTRA
    s32i    a7, a2, CRASH_OFF_REL
    retw.n
    .size mc_crash_record, .-mc_crash_record


/* Local crash formatting helpers */
    .align 4
    .type cr_put_cstr, @function
cr_put_cstr:
    entry   sp, 16
.Lcpc_l:
    l8ui    a8, a5, 0
    beqz    a8, .Lcpc_d
    bgeu    a4, a3, .Lcpc_d
    add     a9, a2, a4
    s8i     a8, a9, 0
    addi    a4, a4, 1
    addi    a5, a5, 1
    j       .Lcpc_l
.Lcpc_d:
    mov     a2, a4
    retw.n
    .size cr_put_cstr, .-cr_put_cstr

    .align 4
    .type cr_put_hex8, @function
cr_put_hex8:
    /* a2=out, a3=cap, a4=pos, a5=val32 -> new pos (8 lowercase hex chars) */
    entry   sp, 16
    movi    a6, .Lhex_lo
    movi    a7, 28
.Lcph_l:
    bgeu    a4, a3, .Lcph_d
    ssr     a7
    srl     a8, a5
    extui   a8, a8, 0, 4
    add     a8, a6, a8
    l8ui    a9, a8, 0
    add     a10, a2, a4
    s8i     a9, a10, 0
    addi    a4, a4, 1
    beqz    a7, .Lcph_d
    addi    a7, a7, -4
    j       .Lcph_l
.Lcph_d:
    mov     a2, a4
    retw.n
    .size cr_put_hex8, .-cr_put_hex8

    .align 4
    .type cr_put_u32, @function
cr_put_u32:
    entry   sp, 48
    movi    a6, 0
    bnez    a5, .Lcpu_l
    movi    a8, '0'
    s8i     a8, sp, 0
    movi    a6, 1
    j       .Lcpu_e
.Lcpu_l:
    beqz    a5, .Lcpu_e
    mov     a10, a5
    movi    a11, 10
    call8   xt_udiv32
    mov     a5, a10
    addi    a11, a11, '0'
    add     a8, sp, a6
    s8i     a11, a8, 0
    addi    a6, a6, 1
    j       .Lcpu_l
.Lcpu_e:
    beqz    a6, .Lcpu_d
    addi    a6, a6, -1
    bgeu    a4, a3, .Lcpu_d
    add     a8, sp, a6
    l8ui    a9, a8, 0
    add     a10, a2, a4
    s8i     a9, a10, 0
    addi    a4, a4, 1
    j       .Lcpu_e
.Lcpu_d:
    mov     a2, a4
    retw.n
    .size cr_put_u32, .-cr_put_u32


/* ----------------------------------------------------------------------------
 * u32 mc_crash_format(const CrashRecord *rec, u8 *out, u32 out_cap)
 *   a2=rec, a3=out, a4=out_cap -> returns formatted byte length.
 *   Formats "last reset: E01..E08 ..." (or "last reset: none").
 * ---------------------------------------------------------------------------- */
    .align 4
    .global mc_crash_format
    .type mc_crash_format, @function
mc_crash_format:
    entry   sp, 32

    l32i    a8, a2, CRASH_OFF_MAGIC
    movi    a9, CRASH_MAGIC
    bne     a8, a9, .Lcfmt_none
    l32i    a5, a2, CRASH_OFF_CODE
    beqz    a5, .Lcfmt_none
    movi    a8, 8
    bltu    a8, a5, .Lcfmt_none

    /* "last reset: E0" */
    mov     a10, a3
    mov     a11, a4
    movi    a12, 0
    movi    a13, .Lcr_pfx
    call8   cr_put_cstr
    mov     a6, a10                 /* pos */

    /* Append digit '1'..'8' */
    bgeu    a6, a4, .Lcfmt_done
    addi    a8, a5, '0'
    add     a9, a3, a6
    s8i     a8, a9, 0
    addi    a6, a6, 1

    /* If E02 (OOM): append " oom=<dec>" before pc */
    movi    a8, 2
    bne     a5, a8, .Lcfmt_pc
    mov     a10, a3; mov a11, a4; mov a12, a6; movi a13, .Lcr_oom
    call8   cr_put_cstr
    mov     a12, a10
    mov     a10, a3; mov a11, a4; l32i a13, a2, CRASH_OFF_EXTRA
    call8   cr_put_u32
    mov     a6, a10

.Lcfmt_pc:
    /* " pc=<hex8>" */
    mov     a10, a3; mov a11, a4; mov a12, a6; movi a13, .Lcr_pc
    call8   cr_put_cstr
    mov     a12, a10
    mov     a10, a3; mov a11, a4; l32i a13, a2, CRASH_OFF_PC
    call8   cr_put_hex8
    mov     a6, a10

    /* For E08: " info=<hex8>", else " lr=<hex8>" + optional " ex=<hex8>" */
    movi    a8, 8
    beq     a5, a8, .Lcfmt_e08

    mov     a10, a3; mov a11, a4; mov a12, a6; movi a13, .Lcr_lr
    call8   cr_put_cstr
    mov     a12, a10
    mov     a10, a3; mov a11, a4; l32i a13, a2, CRASH_OFF_LR
    call8   cr_put_hex8
    mov     a6, a10

    /* Extra for E03..E07 when non-zero */
    movi    a8, 3
    bltu    a5, a8, .Lcfmt_rel
    l32i    a8, a2, CRASH_OFF_EXTRA
    beqz    a8, .Lcfmt_rel
    mov     a10, a3; mov a11, a4; mov a12, a6; movi a13, .Lcr_ex
    call8   cr_put_cstr
    mov     a12, a10
    mov     a10, a3; mov a11, a4; l32i a13, a2, CRASH_OFF_EXTRA
    call8   cr_put_hex8
    mov     a6, a10
    j       .Lcfmt_rel

.Lcfmt_e08:
    mov     a10, a3; mov a11, a4; mov a12, a6; movi a13, .Lcr_info
    call8   cr_put_cstr
    mov     a12, a10
    mov     a10, a3; mov a11, a4; l32i a13, a2, CRASH_OFF_EXTRA
    call8   cr_put_hex8
    mov     a6, a10

.Lcfmt_rel:
    l32i    a8, a2, CRASH_OFF_REL
    beqz    a8, .Lcfmt_done
    mov     a10, a3; mov a11, a4; mov a12, a6; movi a13, .Lcr_rel
    call8   cr_put_cstr
    mov     a12, a10
    mov     a10, a3; mov a11, a4; l32i a13, a2, CRASH_OFF_REL
    call8   cr_put_u32
    mov     a6, a10

.Lcfmt_done:
    bgeu    a6, a4, .Lcfmt_ret
    add     a8, a3, a6
    movi    a9, 0
    s8i     a9, a8, 0
.Lcfmt_ret:
    mov     a2, a6
    retw.n

.Lcfmt_none:
    mov     a10, a3; mov a11, a4; movi a12, 0; movi a13, .Lcr_none
    call8   cr_put_cstr
    mov     a6, a10
    j       .Lcfmt_done
    .size mc_crash_format, .-mc_crash_format


/* ============================================================================
 * 5. NOISE FLOOR TRACKER (noise.rs: 64-sample batch + +14 dB spike filter
 *    + stuck-low auto-recovery + silent-radio zero rejection)
 * ============================================================================ */

/* ----------------------------------------------------------------------------
 * u32 mc_noise_floor_update(NoiseFloorState *nf, i32 rssi_dbm)
 *   a2 = nf, a3 = rssi_dbm (signed dBm, e.g. -110)
 *   Returns 1 when a new 64-sample floor was computed, 0 otherwise.
 * ---------------------------------------------------------------------------- */
    .align 4
    .global mc_noise_floor_update
    .type mc_noise_floor_update, @function
mc_noise_floor_update:
    entry   sp, 16

    l32i    a4, a2, NF_OFF_STATE    /* bit 0 = closed, bits 16..31 = burst */
    extui   a5, a4, 0, 1            /* closed */
    srli    a6, a4, 16              /* burst_count */
    addi    a6, a6, 1

    beqz    a5, .Lnfu_accept        /* open -> accept all readings */
    /* Closed: reject if rssi >= floor + 14 */
    l32i    a8, a2, NF_OFF_FLOOR
    addi    a8, a8, 14
    blt     a3, a8, .Lnfu_accept

    /* Rejected spike! If burst_count >= 128, reopen floor (stuck-low recovery) */
    movi    a9, 128
    bltu    a6, a9, .Lnfu_store_burst
    movi    a8, 0
    s32i    a8, a2, NF_OFF_SAMPLES
    s32i    a8, a2, NF_OFF_SUM
    s32i    a8, a2, NF_OFF_STATE    /* open=true (closed=0), burst=0 */
    movi    a2, 0
    retw.n

.Lnfu_store_burst:
    slli    a6, a6, 16
    or      a6, a6, a5
    s32i    a6, a2, NF_OFF_STATE
    movi    a2, 0
    retw.n

.Lnfu_accept:
    l32i    a7, a2, NF_OFF_SAMPLES
    l32i    a8, a2, NF_OFF_SUM
    addi    a7, a7, 1
    add     a8, a8, a3
    movi    a9, 64
    bltu    a7, a9, .Lnfu_partial

    /* Batch of 64 complete! Reject all-zero (silent radio) */
    movi    a10, 0
    s32i    a10, a2, NF_OFF_SAMPLES
    s32i    a10, a2, NF_OFF_SUM
    beqz    a8, .Lnfu_silent

    /* avg = trunc(sum / 64): if sum < 0, (sum + 63) >> 6 else sum >> 6 */
    bgez    a8, .Lnfu_div
    addi    a8, a8, 63
.Lnfu_div:
    srai    a8, a8, 6
    movi    a9, -120
    bge     a8, a9, .Lnfu_clamp_ok
    mov     a8, a9
.Lnfu_clamp_ok:
    s32i    a8, a2, NF_OFF_FLOOR
    movi    a9, 1                   /* closed=1, burst=0 */
    s32i    a9, a2, NF_OFF_STATE
    movi    a2, 1
    retw.n

.Lnfu_silent:
    /* Keep existing floor & closed state, reset burst */
    s32i    a5, a2, NF_OFF_STATE
    movi    a2, 0
    retw.n

.Lnfu_partial:
    s32i    a7, a2, NF_OFF_SAMPLES
    s32i    a8, a2, NF_OFF_SUM
    slli    a6, a6, 16
    or      a6, a6, a5
    s32i    a6, a2, NF_OFF_STATE
    movi    a2, 0
    retw.n
    .size mc_noise_floor_update, .-mc_noise_floor_update
