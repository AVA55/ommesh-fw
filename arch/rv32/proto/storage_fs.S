/* ============================================================================
 * MeshCore Pure Assembly (RV32IMAC) — Power-Fail-Safe Flash Storage,
 * Read-Only Upstream LittleFS v1 Scanner, Crash Log (E01..E08) & Noise Floor
 * Exports:
 *   mc_log_append_safe(LogState *st, const FlashOps *ops,
 *                      const u8 *data, u32 len) -> u32 (1=ok, 0=err)
 *   mc_log_read_latest(LogState *st, const FlashOps *ops,
 *                      u8 *out, u32 out_cap) -> i32 len_or_neg
 *   mc_storage_save_pair_safe(const FlashOps *ops, u32 addr0, u32 addr1,
 *                             const u8 *data, u32 len) -> u32 (1=ok, 0=err)
 *   mc_storage_load_pair_safe(const FlashOps *ops, u32 addr0, u32 addr1,
 *                             u8 *out, u32 out_cap) -> i32 len_or_neg
 *   mc_storage_rescue_invalidate(const FlashOps *ops, u32 rescue_addr) -> u32
 *   mc_lfs_read_file(const u8 *flash, u32 flash_len, const u8 *name,
 *                    u32 name_len, u8 *out, u32 out_cap) -> i32 len_or_neg
 *   mc_lfs_read_upstream_key(const u8 *flash, u32 flash_len,
 *                            u8 *out_pub32, u8 *out_prv64) -> u32 (1=ok, 0=err)
 *   mc_crash_record(CrashLog *log, u32 code, u32 pc, u32 lr,
 *                   u32 detail, u32 release)
 *   mc_crash_format(const CrashLog *log, u8 *out, u32 out_cap) -> u32 len
 *   mc_noise_floor_update(NoiseFloorState *nf, i32 rssi_sample) -> i32 floor
 * ============================================================================ */

#ifdef BOARD_XIAO_C6
#undef BOARD_XIAO_C6
#endif
.include "meshcore_consts.inc"

.equ FLASH_SECTOR,              4096
.equ STO_HEADER_LEN,            16
.equ STO_MAGIC,                 0x5352434D      /* "MCRS" LE */
.equ STO_LOG_MAGIC,             0x474C434D      /* "MCLG" LE */
.equ CRASH_MAGIC,               0x43525348      /* "CRSH" LE */

/* FlashOps vtable (16 bytes):
 *   +0:  read(ctx, addr, buf, len) -> 0=ok
 *   +4:  write(ctx, addr, buf, len) -> 0=ok
 *   +8:  erase_sector(ctx, addr) -> 0=ok
 *   +12: ctx
 */
.equ FOPS_READ,                 0
.equ FOPS_WRITE,                4
.equ FOPS_ERASE,                8
.equ FOPS_CTX,                  12

/* LogState (32 bytes):
 *   +0:  start_addr
 *   +4:  end_addr
 *   +8:  head_addr      (0 = needs initial scan)
 *   +12: next_seq
 *   +16: latest_start   (0 = none)
 *   +20: latest_end
 *   +24: commit_addr    (non-zero = unresolved final LOG_MAGIC write)
 *   +28: commit_end
 */
.equ LOG_START,                 0
.equ LOG_END,                   4
.equ LOG_HEAD,                  8
.equ LOG_NEXT_SEQ,              12
.equ LOG_LATEST_START,          16
.equ LOG_LATEST_END,            20
.equ LOG_COMMIT_ADDR,           24
.equ LOG_COMMIT_END,            28

/* LittleFS v1 constants */
.equ LFS_TYPE_REG,              0x11
.equ LFS_TYPE_SUPERBLOCK,       0x2E

.section .rodata.storage_fs, "a", @progbits
.align 2
/* LittleFS v1 CRC-32 nibble lookup table (upstream_lfs.rs) */
.Llfs_rtable:
    .word 0x00000000, 0x1DB71064, 0x3B6E20C8, 0x26D930AC
    .word 0x76DC4190, 0x6B6B51F4, 0x4DB26158, 0x5005713C
    .word 0xEDB88320, 0xF00F9344, 0xD6D6A3E8, 0xCB61B38C
    .word 0x9B64C2B0, 0x86D3D2D4, 0xA00AE278, 0xBDBDF21C

.Llfs_magic_str:    .ascii "littlefs"
.Llfs_main_id:      .ascii "_main.id"
.Lcr_prefix:        .asciz "last reset: E0"
.Lcr_pc:            .asciz " pc="
.Lcr_lr:            .asciz " lr="
.Lcr_oom:           .asciz " oom="
.Lcr_mm:            .asciz " mm="
.Lcr_bf:            .asciz " bf="
.Lcr_cf:            .asciz " cf="
.Lcr_hf:            .asciz " hf="
.Lcr_sd:            .asciz " sd=0x"
.Lcr_rel:           .asciz " r"
.Lsto_hex_lo:       .ascii "0123456789abcdef"

/* ============================================================================
 * Internal helpers: IEEE CRC-32 & chunked flash read/write
 * ============================================================================ */
.section .text.storage_helpers, "ax", @progbits
.balign 4

/* u32 .Lsto_crc32_upd(u32 crc, const u8 *buf, u32 len) -> crc */
.Lsto_crc32_upd:
    li      t3, 0xEDB88320
.Lc32_byte:
    beqz    a2, .Lc32_done
    lbu     t0, 0(a1)
    xor     a0, a0, t0
    li      t1, 8
.Lc32_bit:
    andi    t2, a0, 1
    srli    a0, a0, 1
    beqz    t2, .Lc32_nb
    xor     a0, a0, t3
.Lc32_nb:
    addi    t1, t1, -1
    bnez    t1, .Lc32_bit
    addi    a1, a1, 1
    addi    a2, a2, -1
    j       .Lc32_byte
.Lc32_done:
    ret

/* u32 .Lsto_crc32(const u8 *buf, u32 len) -> final CRC-32 */
.Lsto_crc32:
    addi    sp, sp, -16
    sw      ra, 12(sp)
    mv      a2, a1
    mv      a1, a0
    li      a0, -1
    call    .Lsto_crc32_upd
    not     a0, a0
    lw      ra, 12(sp)
    addi    sp, sp, 16
    ret

/* u32 .Lsto_write_chunked(const FlashOps *ops, u32 addr, const u8 *data, u32 len) -> 1=ok, 0=err
 *   Pads final word with 0xFF (NOR erased state), writes in 64B word-aligned chunks. */
.Lsto_write_chunked:
    addi    sp, sp, -96
    sw      ra, 92(sp)
    sw      s0, 88(sp)
    sw      s1, 84(sp)
    sw      s2, 80(sp)
    sw      s3, 76(sp)

    mv      s0, a0                      /* ops */
    mv      s1, a1                      /* addr */
    mv      s2, a2                      /* data */
    mv      s3, a3                      /* remaining len */

.Lwc_loop:
    beqz    s3, .Lwc_ok
    mv      t0, s3
    li      t1, 64
    bleu    t0, t1, .Lwc_n_ok
    mv      t0, t1                      /* chunk n (1..64) */
.Lwc_n_ok:
    /* Copy n bytes into sp[0..n], pad to 4-byte multiple with 0xFF */
    li      t1, 0
.Lwc_cp:
    bgeu    t1, t0, .Lwc_pad
    add     t2, s2, t1
    lbu     t2, 0(t2)
    add     t3, sp, t1
    sb      t2, 0(t3)
    addi    t1, t1, 1
    j       .Lwc_cp
.Lwc_pad:
    addi    t4, t0, 3
    andi    t4, t4, -4                  /* aligned_n */
    li      t5, 0xFF
.Lwc_pad_lp:
    bgeu    t1, t4, .Lwc_call
    add     t3, sp, t1
    sb      t5, 0(t3)
    addi    t1, t1, 1
    j       .Lwc_pad_lp
.Lwc_call:
    /* Save t0, t4 in sp[64..71] */
    sw      t0, 64(sp)
    sw      t4, 68(sp)
    lw      a0, FOPS_CTX(s0)
    mv      a1, s1
    mv      a2, sp
    mv      a3, t4
    lw      t6, FOPS_WRITE(s0)
    jalr    ra, t6, 0
    bnez    a0, .Lwc_err
    lw      t0, 64(sp)
    lw      t4, 68(sp)
    add     s1, s1, t4
    add     s2, s2, t0
    sub     s3, s3, t0
    j       .Lwc_loop

.Lwc_ok:
    li      a0, 1
    j       .Lwc_ret
.Lwc_err:
    li      a0, 0
.Lwc_ret:
    lw      ra, 92(sp)
    lw      s0, 88(sp)
    lw      s1, 84(sp)
    lw      s2, 80(sp)
    lw      s3, 76(sp)
    addi    sp, sp, 96
    ret

/* u32 .Lsto_flash_crc32(const FlashOps *ops, u32 addr, u32 len, u32 *out_crc) -> 1=ok, 0=read_err */
.Lsto_flash_crc32:
    addi    sp, sp, -96
    sw      ra, 92(sp)
    sw      s0, 88(sp)
    sw      s1, 84(sp)
    sw      s2, 80(sp)
    sw      s3, 76(sp)
    sw      s4, 72(sp)

    mv      s0, a0                      /* ops */
    mv      s1, a1                      /* addr */
    mv      s2, a2                      /* remaining len */
    mv      s3, a3                      /* out_crc */
    li      s4, -1                      /* running crc */

.Lfc_loop:
    beqz    s2, .Lfc_done
    mv      t0, s2
    li      t1, 64
    bleu    t0, t1, .Lfc_n_ok
    mv      t0, t1
.Lfc_n_ok:
    addi    t2, t0, 3
    andi    t2, t2, -4                  /* aligned read len */
    sw      t0, 64(sp)
    sw      t2, 68(sp)
    lw      a0, FOPS_CTX(s0)
    mv      a1, s1
    mv      a2, sp
    mv      a3, t2
    lw      t6, FOPS_READ(s0)
    jalr    ra, t6, 0
    bnez    a0, .Lfc_err

    lw      t0, 64(sp)
    mv      a0, s4
    mv      a1, sp
    mv      a2, t0
    call    .Lsto_crc32_upd
    mv      s4, a0

    lw      t0, 64(sp)
    lw      t2, 68(sp)
    add     s1, s1, t2
    sub     s2, s2, t0
    j       .Lfc_loop

.Lfc_done:
    not     s4, s4
    sw      s4, 0(s3)
    li      a0, 1
    j       .Lfc_ret
.Lfc_err:
    li      a0, 0
.Lfc_ret:
    lw      ra, 92(sp)
    lw      s0, 88(sp)
    lw      s1, 84(sp)
    lw      s2, 80(sp)
    lw      s3, 76(sp)
    lw      s4, 72(sp)
    addi    sp, sp, 96
    ret

/* Internal: scan ring log to initialize head/next_seq/latest_start/latest_end.
 *   a0 = st, a1 = ops -> returns 1=ok, 0=read_error (NEVER wipes on read error!) */
.Llog_scan:
    addi    sp, sp, -80
    sw      ra, 76(sp)
    sw      s0, 72(sp)
    sw      s1, 68(sp)
    sw      s2, 64(sp)
    sw      s3, 60(sp)
    sw      s4, 56(sp)
    sw      s5, 52(sp)
    sw      s6, 48(sp)
    sw      s7, 44(sp)
    sw      s8, 40(sp)

    mv      s0, a0                      /* st */
    mv      s1, a1                      /* ops */
    lw      s2, LOG_START(s0)           /* cur addr */
    lw      s3, LOG_END(s0)             /* end */

    li      s4, 0                       /* best_good_seq */
    li      s5, 0                       /* best_good_addr */
    li      s6, 0                       /* best_good_end */
    li      s7, 0                       /* newest_any_seq */
    lw      s8, LOG_START(s0)           /* newest_any_end */

.Lls_loop:
    addi    t0, s2, STO_HEADER_LEN
    bgtu    t0, s3, .Lls_finish

    /* Read 16-byte header at s2 into sp[0..15] */
    lw      a0, FOPS_CTX(s1)
    mv      a1, s2
    mv      a2, sp
    li      a3, STO_HEADER_LEN
    lw      t6, FOPS_READ(s1)
    jalr    ra, t6, 0
    bnez    a0, .Lls_read_err           /* read error -> abort without wiping! */

    lw      t0, 0(sp)                   /* magic */
    li      t1, STO_LOG_MAGIC
    bne     t0, t1, .Lls_next_sector
    lw      t2, 8(sp)                   /* len */
    addi    t3, t2, (STO_HEADER_LEN + 3)
    andi    t3, t3, -4                  /* aligned total */
    add     t4, s2, t3                  /* rec_end */
    bltu    t4, s2, .Lls_next_sector    /* overflow guard */
    bgtu    t4, s3, .Lls_next_sector

    /* Valid-shaped header with LOG_MAGIC; track newest head */
    lw      t5, 4(sp)                   /* seq */
    sw      t4, 24(sp)                  /* save rec_end */
    sw      t5, 28(sp)                  /* save seq */
    sw      t2, 32(sp)                  /* save len */
    lw      t6, 12(sp)                  /* expected crc */
    sw      t6, 36(sp)

    bleu    t5, s7, .Lls_chk_crc
    mv      s7, t5
    mv      s8, t4

.Lls_chk_crc:
    /* Verify payload CRC-32 */
    mv      a0, s1
    addi    a1, s2, STO_HEADER_LEN
    lw      a2, 32(sp)
    addi    a3, sp, 16                  /* out_crc */
    call    .Lsto_flash_crc32
    beqz    a0, .Lls_read_err

    lw      t0, 16(sp)
    lw      t1, 36(sp)
    bne     t0, t1, .Lls_adv
    lw      t5, 28(sp)                  /* seq */
    bleu    t5, s4, .Lls_adv
    mv      s4, t5
    mv      s5, s2
    lw      s6, 24(sp)

.Lls_adv:
    lw      s2, 24(sp)
    j       .Lls_loop

.Lls_next_sector:
    /* Jump to next 4096-byte sector boundary */
    srli    s2, s2, 12
    addi    s2, s2, 1
    slli    s2, s2, 12
    j       .Lls_loop

.Lls_finish:
    sw      s8, LOG_HEAD(s0)
    addi    t0, s7, 1
    sw      t0, LOG_NEXT_SEQ(s0)
    sw      s5, LOG_LATEST_START(s0)
    sw      s6, LOG_LATEST_END(s0)
    li      a0, 1
    j       .Lls_ret

.Lls_read_err:
    li      a0, 0
.Lls_ret:
    lw      ra, 76(sp)
    lw      s0, 72(sp)
    lw      s1, 68(sp)
    lw      s2, 64(sp)
    lw      s3, 60(sp)
    lw      s4, 56(sp)
    lw      s5, 52(sp)
    lw      s6, 48(sp)
    lw      s7, 44(sp)
    lw      s8, 40(sp)
    addi    sp, sp, 80
    ret

/* Helper: check if candidate addr a0 with aligned total a1 is safe wrt
 * [good_start=a2, good_end=a3] and end=a4 -> returns 1=safe, 0=overlap */
.Llog_addr_safe:
    add     t0, a0, a1                  /* cand_end */
    bltu    t0, a0, .Las_no
    bgtu    t0, a4, .Las_no
    beqz    a2, .Las_yes                /* no good copy yet (or start==0 && end==0) */
    bgeu    a0, a3, .Las_yes            /* cand_start >= good_end */
    /* Or erase end align4096(cand_end) <= good_start */
    li      t1, (FLASH_SECTOR - 1)
    add     t1, t0, t1
    li      t2, -FLASH_SECTOR
    and     t1, t1, t2
    bleu    t1, a2, .Las_yes
.Las_no:
    li      a0, 0
    ret
.Las_yes:
    li      a0, 1
    ret

/* ============================================================================
 * 1. Power-Fail-Safe Ring Log: mc_log_append_safe & mc_log_read_latest
 *    FIX #54/#55/#51 (LOG_MAGIC last, torn header skip, commit ambiguity guard)
 *    FIX #26/#33 (nWRITE <= 2 per 32-bit word: strictly 1 write per word!)
 * ============================================================================ */
.section .text.mc_log_append_safe, "ax", @progbits
.balign 4
.globl mc_log_append_safe
.type mc_log_append_safe, @function
mc_log_append_safe:
    beqz    a0, .Lla_zero
    beqz    a1, .Lla_zero

    addi    sp, sp, -80
    sw      ra, 76(sp)
    sw      s0, 72(sp)
    sw      s1, 68(sp)
    sw      s2, 64(sp)
    sw      s3, 60(sp)
    sw      s4, 56(sp)
    sw      s5, 52(sp)
    sw      s6, 48(sp)
    sw      s7, 44(sp)

    mv      s0, a0                      /* st */
    mv      s1, a1                      /* ops */
    mv      s2, a2                      /* data */
    mv      s3, a3                      /* len */

    /* 1. Resolve any prior ambiguous commit (#54) */
    lw      t0, LOG_COMMIT_ADDR(s0)
    beqz    t0, .Lla_chk_init
    lw      a0, FOPS_CTX(s1)
    mv      a1, t0
    mv      a2, sp
    li      a3, 4
    lw      t6, FOPS_READ(s1)
    jalr    ra, t6, 0
    bnez    a0, .Lla_pop_err            /* still unreadable -> block appends! */
    lw      t1, 0(sp)
    li      t2, STO_LOG_MAGIC
    bne     t1, t2, .Lla_clr_com
    lw      t0, LOG_COMMIT_ADDR(s0)
    lw      t1, LOG_COMMIT_END(s0)
    sw      t0, LOG_LATEST_START(s0)
    sw      t1, LOG_LATEST_END(s0)
.Lla_clr_com:
    sw      zero, LOG_COMMIT_ADDR(s0)
    sw      zero, LOG_COMMIT_END(s0)

.Lla_chk_init:
    lw      t0, LOG_HEAD(s0)
    bnez    t0, .Lla_calc_addr
    mv      a0, s0
    mv      a1, s1
    call    .Llog_scan
    beqz    a0, .Lla_pop_err            /* read error during scan -> refuse to append! */

.Lla_calc_addr:
    lw      s4, LOG_HEAD(s0)            /* candidate addr */
    lw      s5, LOG_NEXT_SEQ(s0)        /* seq */
    bnez    s5, .Lla_seq_ok
    li      s5, 1
.Lla_seq_ok:
    /* total = align4(16 + len) */
    addi    s6, s3, (STO_HEADER_LEN + 3)
    andi    s6, s6, -4

    lw      t0, LOG_START(s0)
    lw      t1, LOG_END(s0)
    sub     t2, t1, t0                  /* ring size */
    srli    t3, t2, 1                   /* size / 2 */
    bgtu    s6, t3, .Lla_pop_err        /* must leave room for previous copy */

    /* If total > size / 3, keep sector-aligned */
    li      t3, 3
    divu    t3, t2, t3
    bleu    s6, t3, .Lla_chk_wrap
    li      t4, (FLASH_SECTOR - 1)
    add     s4, s4, t4
    li      t4, -FLASH_SECTOR
    and     s4, s4, t4

.Lla_chk_wrap:
    add     t3, s4, s6
    bleu    t3, t1, .Lla_chk_ff
    mv      s4, t0                      /* wrap to start */

.Lla_chk_ff:
    /* If addr not sector-aligned, verify header area is erased 0xFF (nWRITE<=2 #26/#33/#51) */
    slli    t3, s4, 20
    beqz    t3, .Lla_chk_safe
    lw      a0, FOPS_CTX(s1)
    mv      a1, s4
    mv      a2, sp
    li      a3, STO_HEADER_LEN
    lw      t6, FOPS_READ(s1)
    jalr    ra, t6, 0
    bnez    a0, .Lla_pop_err
    li      t3, 0
    li      t4, STO_HEADER_LEN
    li      t5, 0xFF
.Lla_ff_lp:
    add     t6, sp, t3
    lbu     t6, 0(t6)
    bne     t6, t5, .Lla_skip_torn
    addi    t3, t3, 1
    bltu    t3, t4, .Lla_ff_lp
    j       .Lla_chk_safe

.Lla_skip_torn:
    /* Torn/uncommitted bytes present -> jump to next sector boundary */
    li      t4, (FLASH_SECTOR - 1)
    add     s4, s4, t4
    li      t4, -FLASH_SECTOR
    and     s4, s4, t4
    lw      t1, LOG_END(s0)
    add     t3, s4, s6
    bleu    t3, t1, .Lla_chk_safe
    lw      s4, LOG_START(s0)

.Lla_chk_safe:
    /* Protect latest intact snapshot [latest_start, latest_end) */
    lw      t0, LOG_LATEST_END(s0)
    beqz    t0, .Lla_erase              /* no previous snapshot */
    mv      a0, s4
    mv      a1, s6
    lw      a2, LOG_LATEST_START(s0)
    lw      a3, LOG_LATEST_END(s0)
    lw      a4, LOG_END(s0)
    call    .Llog_addr_safe
    bnez    a0, .Lla_erase

    /* Try align4096(latest_end) */
    lw      t0, LOG_LATEST_END(s0)
    li      t1, (FLASH_SECTOR - 1)
    add     t0, t0, t1
    li      t1, -FLASH_SECTOR
    and     s7, t0, t1
    mv      a0, s7
    mv      a1, s6
    lw      a2, LOG_LATEST_START(s0)
    lw      a3, LOG_LATEST_END(s0)
    lw      a4, LOG_END(s0)
    call    .Llog_addr_safe
    beqz    a0, .Lla_try_start
    mv      s4, s7
    j       .Lla_erase

.Lla_try_start:
    lw      s7, LOG_START(s0)
    mv      a0, s7
    mv      a1, s6
    lw      a2, LOG_LATEST_START(s0)
    lw      a3, LOG_LATEST_END(s0)
    lw      a4, LOG_END(s0)
    call    .Llog_addr_safe
    beqz    a0, .Lla_pop_err
    mv      s4, s7

.Lla_erase:
    /* Erase every new sector entered from s4 to s4 + s6 */
    slli    t0, s4, 20
    mv      s7, s4
    beqz    t0, .Lla_er_lp
    li      t1, (FLASH_SECTOR - 1)
    add     s7, s4, t1
    li      t1, -FLASH_SECTOR
    and     s7, s7, t1
.Lla_er_lp:
    add     t0, s4, s6
    bgeu    s7, t0, .Lla_write
    lw      a0, FOPS_CTX(s1)
    mv      a1, s7
    lw      t6, FOPS_ERASE(s1)
    jalr    ra, t6, 0
    bnez    a0, .Lla_pop_err
    li      t1, FLASH_SECTOR
    add     s7, s7, t1
    j       .Lla_er_lp

.Lla_write:
    /* Build header in sp[0..15]: [LOG_MAGIC, seq, len, crc32] */
    mv      a0, s2
    mv      a1, s3
    call    .Lsto_crc32
    li      t0, STO_LOG_MAGIC
    sw      t0, 0(sp)
    sw      s5, 4(sp)
    sw      s3, 8(sp)
    sw      a0, 12(sp)

    /* STEP A (#54/#55): write metadata [seq, len, crc32] at addr+4 FIRST */
    mv      a0, s1
    addi    a1, s4, 4
    addi    a2, sp, 4
    li      a3, 12
    call    .Lsto_write_chunked
    beqz    a0, .Lla_write_fail_body

    /* STEP B: write body at addr+16 */
    mv      a0, s1
    addi    a1, s4, STO_HEADER_LEN
    mv      a2, s2
    mv      a3, s3
    call    .Lsto_write_chunked
    beqz    a0, .Lla_write_fail_body

    /* STEP C (#54/#55): commit LOG_MAGIC at addr+0 LAST! */
    mv      a0, s1
    mv      a1, s4
    mv      a2, sp
    li      a3, 4
    call    .Lsto_write_chunked
    beqz    a0, .Lla_commit_ambig

    /* Success! */
    add     t0, s4, s6
    sw      s4, LOG_LATEST_START(s0)
    sw      t0, LOG_LATEST_END(s0)
    sw      t0, LOG_HEAD(s0)
    addi    s5, s5, 1
    sw      s5, LOG_NEXT_SEQ(s0)
    li      a0, 1
    j       .Lla_ret

.Lla_commit_ambig:
    /* Final magic write returned err — protect this span until readback verifies */
    add     t0, s4, s6
    sw      s4, LOG_COMMIT_ADDR(s0)
    sw      t0, LOG_COMMIT_END(s0)
.Lla_write_fail_body:
    add     t0, s4, s6
    li      t1, (FLASH_SECTOR - 1)
    add     t0, t0, t1
    li      t1, -FLASH_SECTOR
    and     t0, t0, t1
    sw      t0, LOG_HEAD(s0)
    addi    s5, s5, 1
    sw      s5, LOG_NEXT_SEQ(s0)

.Lla_pop_err:
    li      a0, 0
.Lla_ret:
    lw      ra, 76(sp)
    lw      s0, 72(sp)
    lw      s1, 68(sp)
    lw      s2, 64(sp)
    lw      s3, 60(sp)
    lw      s4, 56(sp)
    lw      s5, 52(sp)
    lw      s6, 48(sp)
    lw      s7, 44(sp)
    addi    sp, sp, 80
    ret
.Lla_zero:
    li      a0, 0
    ret
.size mc_log_append_safe, .-mc_log_append_safe

/* i32 mc_log_read_latest(LogState *st, const FlashOps *ops, u8 *out, u32 out_cap) -> len or -1 */
.section .text.mc_log_read_latest, "ax", @progbits
.balign 4
.globl mc_log_read_latest
.type mc_log_read_latest, @function
mc_log_read_latest:
    beqz    a0, .Llrl_err
    beqz    a1, .Llrl_err
    beqz    a2, .Llrl_err

    addi    sp, sp, -48
    sw      ra, 44(sp)
    sw      s0, 40(sp)
    sw      s1, 36(sp)
    sw      s2, 32(sp)
    sw      s3, 28(sp)

    mv      s0, a0
    mv      s1, a1
    mv      s2, a2
    mv      s3, a3

    mv      a0, s0
    mv      a1, s1
    call    .Llog_scan
    beqz    a0, .Llrl_pop_err

    lw      t0, LOG_LATEST_END(s0)
    beqz    t0, .Llrl_pop_err
    lw      t1, LOG_LATEST_START(s0)
    /* Read 16B header at latest_start to get exact unpadded len */
    lw      a0, FOPS_CTX(s1)
    mv      a1, t1
    mv      a2, sp
    li      a3, STO_HEADER_LEN
    lw      t6, FOPS_READ(s1)
    jalr    ra, t6, 0
    bnez    a0, .Llrl_pop_err

    lw      t2, 8(sp)                   /* len */
    bgtu    t2, s3, .Llrl_pop_err
    sw      t2, 20(sp)

    /* Read aligned payload into out (read chunked if non-multiple of 4) */
    lw      t1, LOG_LATEST_START(s0)
    addi    t1, t1, STO_HEADER_LEN
    beqz    t2, .Llrl_ok
    lw      a0, FOPS_CTX(s1)
    mv      a1, t1
    mv      a2, s2
    mv      a3, t2
    lw      t6, FOPS_READ(s1)
    jalr    ra, t6, 0
    bnez    a0, .Llrl_pop_err

.Llrl_ok:
    lw      a0, 20(sp)
    j       .Llrl_ret
.Llrl_pop_err:
    li      a0, -1
.Llrl_ret:
    lw      ra, 44(sp)
    lw      s0, 40(sp)
    lw      s1, 36(sp)
    lw      s2, 32(sp)
    lw      s3, 28(sp)
    addi    sp, sp, 48
    ret
.Llrl_err:
    li      a0, -1
    ret
.size mc_log_read_latest, .-mc_log_read_latest

/* ============================================================================
 * 2. Power-Fail-Safe Double-Buffered Pair Storage (#59, #61/#62)
 * ============================================================================ */

/* Internal: inspect slot at addr (a0=ops, a1=addr, a2=*out_seq, a3=*out_len)
 *   Returns: 1 = valid record, 0 = empty/corrupt, -1 = flash read error (#59!) */
.section .text.mc_pair_inspect, "ax", @progbits
.balign 4
.type mc_pair_inspect, @function
mc_pair_inspect:
    addi    sp, sp, -48
    sw      ra, 44(sp)
    sw      s0, 40(sp)
    sw      s1, 36(sp)
    sw      s2, 32(sp)
    sw      s3, 28(sp)

    mv      s0, a0                      /* ops */
    mv      s1, a1                      /* addr */
    mv      s2, a2                      /* out_seq */
    mv      s3, a3                      /* out_len */

    lw      a0, FOPS_CTX(s0)
    mv      a1, s1
    mv      a2, sp                      /* hdr16 at sp[0..15] */
    li      a3, STO_HEADER_LEN
    lw      t6, FOPS_READ(s0)
    jalr    ra, t6, 0
    bnez    a0, .Lpi_rderr

    lw      t0, 0(sp)                   /* magic */
    li      t1, STO_MAGIC
    bne     t0, t1, .Lpi_empty
    lw      t2, 8(sp)                   /* len */
    li      t1, (FLASH_SECTOR - STO_HEADER_LEN)
    bgtu    t2, t1, .Lpi_empty

    /* Compute streaming CRC-32 of body */
    mv      a0, s0
    addi    a1, s1, STO_HEADER_LEN
    mv      a2, t2
    addi    a3, sp, 16                  /* out_crc */
    call    .Lsto_flash_crc32
    beqz    a0, .Lpi_rderr

    lw      t0, 16(sp)
    lw      t1, 12(sp)                  /* hdr crc */
    bne     t0, t1, .Lpi_empty

    lw      t0, 4(sp)                   /* seq */
    lw      t1, 8(sp)                   /* len */
    sw      t0, 0(s2)
    sw      t1, 0(s3)
    li      a0, 1
    j       .Lpi_ret
.Lpi_empty:
    li      a0, 0
    j       .Lpi_ret
.Lpi_rderr:
    li      a0, -1
.Lpi_ret:
    lw      ra, 44(sp)
    lw      s0, 40(sp)
    lw      s1, 36(sp)
    lw      s2, 32(sp)
    lw      s3, 28(sp)
    addi    sp, sp, 48
    ret
.size mc_pair_inspect, .-mc_pair_inspect

/* u32 mc_storage_save_pair_safe(const FlashOps *ops, u32 addr0, u32 addr1,
 *                               const u8 *data, u32 len) -> 1=ok, 0=err
 *   FIX #59: if EITHER sector has a read error, returns 0 WITHOUT erasing ANY sector! */
.section .text.mc_storage_save_pair_safe, "ax", @progbits
.balign 4
.globl mc_storage_save_pair_safe
.type mc_storage_save_pair_safe, @function
mc_storage_save_pair_safe:
    beqz    a0, .Lsps_zero
    li      t0, (FLASH_SECTOR - STO_HEADER_LEN)
    bgtu    a4, t0, .Lsps_zero

    addi    sp, sp, -80
    sw      ra, 76(sp)
    sw      s0, 72(sp)
    sw      s1, 68(sp)
    sw      s2, 64(sp)
    sw      s3, 60(sp)
    sw      s4, 56(sp)
    sw      s5, 52(sp)
    sw      s6, 48(sp)

    mv      s0, a0                      /* ops */
    mv      s1, a1                      /* addr0 */
    mv      s2, a2                      /* addr1 */
    mv      s3, a3                      /* data */
    mv      s4, a4                      /* len */

    /* Inspect slot 0 */
    mv      a0, s0
    mv      a1, s1
    addi    a2, sp, 16                  /* seq0 */
    addi    a3, sp, 20                  /* len0 */
    call    mc_pair_inspect
    bltz    a0, .Lsps_pop_err           /* FIX #59: read error -> NEVER erase! */
    mv      s5, a0                      /* valid0 (0/1) */

    /* Inspect slot 1 */
    mv      a0, s0
    mv      a1, s2
    addi    a2, sp, 24                  /* seq1 */
    addi    a3, sp, 28                  /* len1 */
    call    mc_pair_inspect
    bltz    a0, .Lsps_pop_err           /* FIX #59: read error -> NEVER erase! */
    mv      s6, a0                      /* valid1 (0/1) */

    /* Choose active slot and target sector */
    beqz    s5, .Lsps_chk1
    beqz    s6, .Lsps_use1              /* only 0 valid -> target = addr1 */
    /* Both valid: pick higher seq as active */
    lw      t0, 16(sp)                  /* seq0 */
    lw      t1, 24(sp)                  /* seq1 */
    bgtu    t1, t0, .Lsps_use0          /* slot 1 newer -> target = addr0 */
.Lsps_use1:
    mv      s5, s2                      /* target = addr1 */
    lw      s6, 16(sp)
    addi    s6, s6, 1                   /* new_seq = seq0 + 1 */
    j       .Lsps_commit
.Lsps_chk1:
    beqz    s6, .Lsps_neither
.Lsps_use0:
    mv      s5, s1                      /* target = addr0 */
    lw      s6, 24(sp)
    addi    s6, s6, 1                   /* new_seq = seq1 + 1 */
    j       .Lsps_commit
.Lsps_neither:
    mv      s5, s1                      /* target = addr0 */
    li      s6, 1                       /* seq = 1 */

.Lsps_commit:
    /* Erase target sector ONLY (active slot untouched!) */
    lw      a0, FOPS_CTX(s0)
    mv      a1, s5
    lw      t6, FOPS_ERASE(s0)
    jalr    ra, t6, 0
    bnez    a0, .Lsps_pop_err

    /* Write payload data at target + 16 FIRST */
    mv      a0, s0
    addi    a1, s5, STO_HEADER_LEN
    mv      a2, s3
    mv      a3, s4
    call    .Lsto_write_chunked
    beqz    a0, .Lsps_pop_err

    /* Prepare header [MAGIC, seq, len, crc32] */
    mv      a0, s3
    mv      a1, s4
    call    .Lsto_crc32
    li      t0, STO_MAGIC
    sw      t0, 0(sp)
    sw      s6, 4(sp)
    sw      s4, 8(sp)
    sw      a0, 12(sp)

    /* Write [seq, len, crc32] at target + 4, then MAGIC at target + 0 LAST */
    mv      a0, s0
    addi    a1, s5, 4
    addi    a2, sp, 4
    li      a3, 12
    call    .Lsto_write_chunked
    beqz    a0, .Lsps_pop_err

    mv      a0, s0
    mv      a1, s5
    mv      a2, sp
    li      a3, 4
    call    .Lsto_write_chunked
    j       .Lsps_ret

.Lsps_pop_err:
    li      a0, 0
.Lsps_ret:
    lw      ra, 76(sp)
    lw      s0, 72(sp)
    lw      s1, 68(sp)
    lw      s2, 64(sp)
    lw      s3, 60(sp)
    lw      s4, 56(sp)
    lw      s5, 52(sp)
    lw      s6, 48(sp)
    addi    sp, sp, 80
    ret
.Lsps_zero:
    li      a0, 0
    ret
.size mc_storage_save_pair_safe, .-mc_storage_save_pair_safe

/* i32 mc_storage_load_pair_safe(const FlashOps *ops, u32 addr0, u32 addr1,
 *                               u8 *out, u32 out_cap) -> len or -1 */
.section .text.mc_storage_load_pair_safe, "ax", @progbits
.balign 4
.globl mc_storage_load_pair_safe
.type mc_storage_load_pair_safe, @function
mc_storage_load_pair_safe:
    beqz    a0, .Llps_err
    beqz    a3, .Llps_err

    addi    sp, sp, -64
    sw      ra, 60(sp)
    sw      s0, 56(sp)
    sw      s1, 52(sp)
    sw      s2, 48(sp)
    sw      s3, 44(sp)
    sw      s4, 40(sp)
    sw      s5, 36(sp)

    mv      s0, a0
    mv      s1, a1
    mv      s2, a2
    mv      s3, a3
    mv      s4, a4

    mv      a0, s0
    mv      a1, s1
    addi    a2, sp, 0                   /* seq0 */
    addi    a3, sp, 4                   /* len0 */
    call    mc_pair_inspect
    li      t0, 1
    seqz    t1, a0
    bne     a0, t0, .Llps_v0_0
    li      s5, 1
    j       .Llps_chk1
.Llps_v0_0:
    li      s5, 0

.Llps_chk1:
    mv      a0, s0
    mv      a1, s2
    addi    a2, sp, 8                   /* seq1 */
    addi    a3, sp, 12                  /* len1 */
    call    mc_pair_inspect
    li      t0, 1
    beq     a0, t0, .Llps_v1_1
    li      t1, 0
    j       .Llps_pick
.Llps_v1_1:
    li      t1, 1

.Llps_pick:
    beqz    s5, .Llps_only1
    beqz    t1, .Llps_pick0
    lw      t2, 0(sp)
    lw      t3, 8(sp)
    bgtu    t3, t2, .Llps_pick1
.Llps_pick0:
    mv      t4, s1
    lw      t5, 4(sp)
    j       .Llps_read
.Llps_only1:
    beqz    t1, .Llps_pop_err
.Llps_pick1:
    mv      t4, s2
    lw      t5, 12(sp)

.Llps_read:
    bgtu    t5, s4, .Llps_pop_err
    sw      t5, 16(sp)
    beqz    t5, .Llps_done
    lw      a0, FOPS_CTX(s0)
    addi    a1, t4, STO_HEADER_LEN
    mv      a2, s3
    mv      a3, t5
    lw      t6, FOPS_READ(s0)
    jalr    ra, t6, 0
    bnez    a0, .Llps_pop_err
.Llps_done:
    lw      a0, 16(sp)
    j       .Llps_ret
.Llps_pop_err:
    li      a0, -1
.Llps_ret:
    lw      ra, 60(sp)
    lw      s0, 56(sp)
    lw      s1, 52(sp)
    lw      s2, 48(sp)
    lw      s3, 44(sp)
    lw      s4, 40(sp)
    lw      s5, 36(sp)
    addi    sp, sp, 64
    ret
.Llps_err:
    li      a0, -1
    ret
.size mc_storage_load_pair_safe, .-mc_storage_load_pair_safe

/* u32 mc_storage_rescue_invalidate(const FlashOps *ops, u32 rescue_addr) -> 1=ok, 0=err
 *   FIX #61/#62: zeroes 8-byte "MCRS-LNT" rescue header magic in place (nWRITE <= 2)
 *   instead of erasing the live sector! */
.section .text.mc_storage_rescue_invalidate, "ax", @progbits
.balign 4
.globl mc_storage_rescue_invalidate
.type mc_storage_rescue_invalidate, @function
mc_storage_rescue_invalidate:
    beqz    a0, .Lsri_err
    addi    sp, sp, -16
    sw      ra, 12(sp)
    sw      zero, 0(sp)
    sw      zero, 4(sp)
    lw      t6, FOPS_WRITE(a0)
    lw      a0, FOPS_CTX(a0)
    /* a1 = rescue_addr */
    mv      a2, sp
    li      a3, 8
    jalr    ra, t6, 0
    seqz    a0, a0
    lw      ra, 12(sp)
    addi    sp, sp, 16
    ret
.Lsri_err:
    li      a0, 0
    ret
.size mc_storage_rescue_invalidate, .-mc_storage_rescue_invalidate

/* ============================================================================
 * 3. Read-Only LittleFS v1 Scanner (upstream_lfs.rs, dev.23)
 * ============================================================================ */

/* Internal: u32 .Llfs_crc(u32 crc, const u8 *data, u32 len) -> crc */
.section .text.mc_lfs_helpers, "ax", @progbits
.balign 4
.Llfs_crc:
    la      t6, .Llfs_rtable
.Llc_lp:
    beqz    a2, .Llc_done
    lbu     t0, 0(a1)
    xor     t1, a0, t0
    andi    t1, t1, 0x0F
    slli    t1, t1, 2
    add     t1, t6, t1
    lw      t1, 0(t1)
    srli    a0, a0, 4
    xor     a0, a0, t1

    srli    t0, t0, 4
    xor     t1, a0, t0
    andi    t1, t1, 0x0F
    slli    t1, t1, 2
    add     t1, t6, t1
    lw      t1, 0(t1)
    srli    a0, a0, 4
    xor     a0, a0, t1

    addi    a1, a1, 1
    addi    a2, a2, -1
    j       .Llc_lp
.Llc_done:
    ret

/* Internal: read LE u32 at unaligned ptr a0 */
.Llfs_u32:
    lbu     t0, 0(a0)
    lbu     t1, 1(a0)
    lbu     t2, 2(a0)
    lbu     t3, 3(a0)
    slli    t1, t1, 8
    slli    t2, t2, 16
    slli    t3, t3, 24
    or      t0, t0, t1
    or      t2, t2, t3
    or      a0, t0, t2
    ret

/* Internal: count trailing zeros (a0 != 0) -> a0 */
.Llfs_ctz32:
    li      t0, 0
.Lctz_lp:
    andi    t1, a0, 1
    bnez    t1, .Lctz_done
    srli    a0, a0, 1
    addi    t0, t0, 1
    j       .Lctz_lp
.Lctz_done:
    mv      a0, t0
    ret

/* Internal: popcount (a0) -> a0 */
.Llfs_popcnt:
    li      t0, 0
.Lpop_lp:
    beqz    a0, .Lpop_done
    andi    t1, a0, 1
    add     t0, t0, t1
    srli    a0, a0, 1
    j       .Lpop_lp
.Lpop_done:
    mv      a0, t0
    ret

/* Internal: fetch best valid dir block from pair (a0=flash, a1=blk_sz, a2=blk_cnt,
 *   a3=b0, a4=b1, a5=*out_size, a6=*out_tail_pair[2]) -> ptr to dir block or 0
 *   Also sets bit 31 of *out_size if has_tail! */
.Llfs_fetch_dir:
    addi    sp, sp, -48
    sw      ra, 44(sp)
    sw      s0, 40(sp)
    sw      s1, 36(sp)
    sw      s2, 32(sp)
    sw      s3, 28(sp)
    sw      s4, 24(sp)
    sw      s5, 20(sp)
    sw      s6, 16(sp)

    mv      s0, a0                      /* flash */
    mv      s1, a1                      /* blk_sz */
    mv      s2, a2                      /* blk_cnt */
    sw      a3, 0(sp)                   /* pair[0] */
    sw      a4, 4(sp)                   /* pair[1] */
    mv      s3, a5                      /* out_raw_size */
    mv      s4, a6                      /* out_tail */

    li      s5, 0                       /* best_ptr (0 = none) */
    li      s6, 0                       /* best_rev */
    li      t5, 0                       /* idx = 0..1 */

.Lfd_loop:
    li      t0, 2
    bgeu    t5, t0, .Lfd_done
    slli    t0, t5, 2
    add     t0, sp, t0
    lw      t1, 0(t0)                   /* b */
    bgeu    t1, s2, .Lfd_next
    mul     t2, t1, s1
    add     t2, s0, t2                  /* data ptr */
    sw      t2, 8(sp)
    sw      t5, 12(sp)

    /* raw_size = u32_le(data + 4), size = raw_size & 0x7FFFFFFF */
    addi    a0, t2, 4
    call    .Llfs_u32
    mv      t3, a0                      /* raw_size */
    slli    t4, t3, 1
    srli    t4, t4, 1                   /* size */
    li      t0, 20
    bltu    t4, t0, .Lfd_next_ld
    bgtu    t4, s1, .Lfd_next_ld

    /* Check lfs_crc(0xFFFFFFFF, data[0..size]) == 0 */
    li      a0, -1
    lw      a1, 8(sp)
    mv      a2, t4
    call    .Llfs_crc
    bnez    a0, .Lfd_next_ld

    /* Compare rev with best_rev (signed wrap diff) */
    lw      a0, 8(sp)
    call    .Llfs_u32                   /* rev */
    beqz    s5, .Lfd_take
    sub     t0, a0, s6
    bltz    t0, .Lfd_next_ld

.Lfd_take:
    mv      s6, a0                      /* best_rev */
    lw      s5, 8(sp)                   /* best_ptr */
    addi    a0, s5, 4
    call    .Llfs_u32
    sw      a0, 0(s3)                   /* *out_raw_size */
    addi    a0, s5, 8
    call    .Llfs_u32
    sw      a0, 0(s4)                   /* tail[0] */
    addi    a0, s5, 12
    call    .Llfs_u32
    sw      a0, 4(s4)                   /* tail[1] */

.Lfd_next_ld:
    lw      t5, 12(sp)
.Lfd_next:
    addi    t5, t5, 1
    j       .Lfd_loop

.Lfd_done:
    mv      a0, s5
    lw      ra, 44(sp)
    lw      s0, 40(sp)
    lw      s1, 36(sp)
    lw      s2, 32(sp)
    lw      s3, 28(sp)
    lw      s4, 24(sp)
    lw      s5, 20(sp)
    lw      s6, 16(sp)
    addi    sp, sp, 48
    ret

/* i32 mc_lfs_read_file(const u8 *flash, u32 flash_len, const u8 *name,
 *                      u32 name_len, u8 *out, u32 out_cap) -> file_len or -1 */
.section .text.mc_lfs_read_file, "ax", @progbits
.balign 4
.globl mc_lfs_read_file
.type mc_lfs_read_file, @function
mc_lfs_read_file:
    beqz    a0, .Llrf_err
    beqz    a2, .Llrf_err
    beqz    a4, .Llrf_err
    li      t0, 512                     /* >= 4 * 128B blocks */
    bltu    a1, t0, .Llrf_err

    /* Strip leading '/' if present */
    beqz    a3, .Llrf_err
    lbu     t0, 0(a2)
    li      t1, '/'
    bne     t0, t1, .Llrf_go
    addi    a2, a2, 1
    addi    a3, a3, -1
    beqz    a3, .Llrf_err

.Llrf_go:
    /* Stack (320B):
     *   0..255:   ctz block chain u32[64] (supports files up to ~7.5 KB at 128B blocks)
     *   256..259: raw_size
     *   260..267: tail[2]
     *   268..271: out_ptr
     *   272..275: out_cap
     *   276..319: saved ra, s0..s9
     */
    addi    sp, sp, -320
    sw      ra, 316(sp)
    sw      s0, 312(sp)
    sw      s1, 308(sp)
    sw      s2, 304(sp)
    sw      s3, 300(sp)
    sw      s4, 296(sp)
    sw      s5, 292(sp)
    sw      s6, 288(sp)
    sw      s7, 284(sp)
    sw      s8, 280(sp)
    sw      s9, 276(sp)

    mv      s0, a0                      /* flash */
    mv      s1, a1                      /* flash_len */
    mv      s2, a2                      /* name */
    mv      s3, a3                      /* name_len */
    sw      a4, 268(sp)                 /* out */
    sw      a5, 272(sp)                 /* out_cap */

    /* 1. Mount superblock from blocks [0, 1] using default block_size=128 */
    li      s4, 128                     /* block_size */
    srli    s5, s1, 7                   /* block_count = flash_len / 128 */
    mv      a0, s0
    mv      a1, s4
    mv      a2, s5
    li      a3, 0
    li      a4, 1
    addi    a5, sp, 256
    addi    a6, sp, 260
    call    .Llfs_fetch_dir
    beqz    a0, .Llrf_pop_err
    mv      s6, a0                      /* sb_data */

    lw      t0, 256(sp)
    slli    t0, t0, 1
    srli    t0, t0, 1                   /* sb.size */
    li      t1, 52                      /* 16 + 32 + 4 */
    bltu    t0, t1, .Llrf_pop_err

    /* Check superblock entry at sb_data + 16 */
    addi    s6, s6, 16
    lbu     t0, 0(s6)
    andi    t0, t0, 0x7F
    li      t1, LFS_TYPE_SUPERBLOCK
    bne     t0, t1, .Llrf_pop_err

    /* Check magic "littlefs" at e[24..32] */
    la      t0, .Llfs_magic_str
    addi    t1, s6, 24
    li      t2, 8
.Llrf_mcmp:
    lbu     t3, 0(t0)
    lbu     t4, 0(t1)
    bne     t3, t4, .Llrf_pop_err
    addi    t0, t0, 1
    addi    t1, t1, 1
    addi    t2, t2, -1
    bnez    t2, .Llrf_mcmp

    /* Parse root[0..1], block_size, block_count, version */
    addi    a0, s6, 4
    call    .Llfs_u32
    mv      s7, a0                      /* root[0] */
    addi    a0, s6, 8
    call    .Llfs_u32
    mv      s8, a0                      /* root[1] */
    addi    a0, s6, 12
    call    .Llfs_u32
    mv      s4, a0                      /* block_size */
    addi    a0, s6, 16
    call    .Llfs_u32
    mv      s5, a0                      /* block_count */
    addi    a0, s6, 20
    call    .Llfs_u32                   /* version */
    srli    a0, a0, 16
    li      t0, 1
    bne     a0, t0, .Llrf_pop_err       /* version major must be 1 */

    /* Validate block_size power of 2 in [64, 4096], block_count >= 4, total <= flash_len */
    li      t0, 64
    bltu    s4, t0, .Llrf_pop_err
    li      t0, 4096
    bgtu    s4, t0, .Llrf_pop_err
    addi    t0, s4, -1
    and     t0, s4, t0
    bnez    t0, .Llrf_pop_err
    li      t0, 4
    bltu    s5, t0, .Llrf_pop_err
    mul     t0, s4, s5
    bgtu    t0, s1, .Llrf_pop_err

    /* 2. Walk root directory chain looking for target file */
    mv      s9, s5                      /* loop limit = block_count */
.Llrf_dir_lp:
    beqz    s9, .Llrf_pop_err
    addi    s9, s9, -1

    mv      a0, s0
    mv      a1, s4
    mv      a2, s5
    mv      a3, s7
    mv      a4, s8
    addi    a5, sp, 256
    addi    a6, sp, 260
    call    .Llfs_fetch_dir
    beqz    a0, .Llrf_pop_err
    mv      s6, a0                      /* dir data */

    lw      t0, 256(sp)
    slli    t1, t0, 1
    srli    t1, t1, 1                   /* dir.size */
    addi    t1, t1, -4                  /* limit = dir.size - 4 */
    li      t2, 16                      /* off = 16 */

.Llrf_ent_lp:
    addi    t3, t2, 12
    bgtu    t3, t1, .Llrf_next_dir
    add     t4, s6, t2                  /* entry ptr */
    lbu     t5, 0(t4)                   /* etype */
    lbu     t6, 1(t4)                   /* elen */
    lbu     a0, 2(t4)                   /* alen */
    lbu     a1, 3(t4)                   /* nlen */
    addi    a2, t6, 4
    add     a2, a2, a0
    add     a3, a2, a1                  /* entry_size = 4 + elen + alen + nlen */
    li      a4, 12
    bltu    a3, a4, .Llrf_next_dir
    add     a4, t2, a3
    bgtu    a4, t1, .Llrf_next_dir

    andi    t5, t5, 0x7F
    li      a4, LFS_TYPE_REG
    bne     t5, a4, .Llrf_ent_next
    bne     a1, s3, .Llrf_ent_next

    /* Compare filename at t4 + a2 vs s2 */
    add     a4, t4, a2
    li      a5, 0
.Llrf_ncmp:
    add     a6, a4, a5
    lbu     a6, 0(a6)
    add     a7, s2, a5
    lbu     a7, 0(a7)
    bne     a6, a7, .Llrf_ent_next
    addi    a5, a5, 1
    bltu    a5, s3, .Llrf_ncmp

    /* FOUND! head = u32_le(entry + 4), fsize = u32_le(entry + 8) */
    addi    a0, t4, 4
    call    .Llfs_u32
    mv      s7, a0                      /* head block */
    addi    a0, t4, 8
    call    .Llfs_u32
    mv      s8, a0                      /* file size */
    j       .Llrf_read_ctz

.Llrf_ent_next:
    add     t2, t2, a3
    j       .Llrf_ent_lp

.Llrf_next_dir:
    lw      t0, 256(sp)
    bgez    t0, .Llrf_pop_err           /* bit31 == 0 -> no tail */
    lw      s7, 260(sp)
    lw      s8, 264(sp)
    j       .Llrf_dir_lp

/* 3. Read CTZ skip-list (s7=head, s8=file_size) */
.Llrf_read_ctz:
    beqz    s8, .Llrf_zero_file
    lw      t0, 272(sp)                 /* out_cap */
    bgtu    s8, t0, .Llrf_pop_err
    bgtu    s8, s1, .Llrf_pop_err

    /* max_idx = ctz_index(block_size, file_size - 1) */
    addi    t0, s4, -8                  /* b = block_size - 8 */
    addi    t1, s8, -1                  /* off = size - 1 */
    divu    t2, t1, t0                  /* i = off / b */
    beqz    t2, .Llrf_idx_ok
    addi    a0, t2, -1
    call    .Llfs_popcnt                /* popcnt(i - 1) */
    addi    a0, a0, 2
    slli    a0, a0, 2                   /* 4 * (popcnt(i-1) + 2) */
    sub     t1, t1, a0
    divu    t2, t1, t0                  /* max_idx */
.Llrf_idx_ok:
    li      t0, 64
    bgeu    t2, t0, .Llrf_pop_err
    bgeu    t2, s5, .Llrf_pop_err
    mv      s9, t2                      /* max_idx */

    /* Walk backwards k = max_idx..0 storing block indices in sp[0..4*max_idx] */
    mv      t3, s9                      /* k */
    mv      t4, s7                      /* cur = head */
.Llrf_walk:
    bgeu    t4, s5, .Llrf_pop_err
    slli    t5, t3, 2
    add     t5, sp, t5
    sw      t4, 0(t5)
    beqz    t3, .Llrf_copy_ctz
    mul     t6, t4, s4
    add     a0, s0, t6                  /* ptr to block cur; word 0 = prev block */
    call    .Llfs_u32
    mv      t4, a0
    addi    t3, t3, -1
    j       .Llrf_walk

.Llrf_copy_ctz:
    /* Copy payload forward for k = 0..max_idx into out */
    lw      s2, 268(sp)                 /* out cursor */
    mv      s3, s8                      /* left = file_size */
    li      s6, 0                       /* k */
.Llrf_cp_blk:
    bgtu    s6, s9, .Llrf_ctz_done
    slli    t0, s6, 2
    add     t0, sp, t0
    lw      t1, 0(t0)                   /* block index */
    mul     t2, t1, s4
    add     t2, s0, t2                  /* blk ptr */

    li      t3, 0                       /* skip = 0 for k == 0 */
    beqz    s6, .Llrf_skip_ok
    mv      a0, s6
    call    .Llfs_ctz32
    addi    a0, a0, 1
    slli    t3, a0, 2                   /* skip = 4 * (ctz(k) + 1) */
.Llrf_skip_ok:
    bgeu    t3, s4, .Llrf_pop_err
    sub     t4, s4, t3                  /* payload bytes in this block */
    bleu    t4, s3, .Llrf_take_ok
    mv      t4, s3                      /* take = min(payload, left) */
.Llrf_take_ok:
    add     t5, t2, t3                  /* src */
    mv      t6, t4
.Llrf_cp_b:
    beqz    t6, .Llrf_blk_next
    lbu     a0, 0(t5)
    sb      a0, 0(s2)
    addi    t5, t5, 1
    addi    s2, s2, 1
    addi    t6, t6, -1
    j       .Llrf_cp_b
.Llrf_blk_next:
    sub     s3, s3, t4
    addi    s6, s6, 1
    j       .Llrf_cp_blk

.Llrf_ctz_done:
    bnez    s3, .Llrf_pop_err
    mv      a0, s8                      /* return file size */
    j       .Llrf_ret
.Llrf_zero_file:
    li      a0, 0
    j       .Llrf_ret
.Llrf_pop_err:
    li      a0, -1
.Llrf_ret:
    lw      ra, 316(sp)
    lw      s0, 312(sp)
    lw      s1, 308(sp)
    lw      s2, 304(sp)
    lw      s3, 300(sp)
    lw      s4, 296(sp)
    lw      s5, 292(sp)
    lw      s6, 288(sp)
    lw      s7, 284(sp)
    lw      s8, 280(sp)
    lw      s9, 276(sp)
    addi    sp, sp, 320
    ret
.Llrf_err:
    li      a0, -1
    ret
.size mc_lfs_read_file, .-mc_lfs_read_file

/* u32 mc_lfs_read_upstream_key(const u8 *flash, u32 flash_len,
 *                              u8 *out_pub32, u8 *out_prv64) -> 1=found & valid, 0=err */
.section .text.mc_lfs_read_upstream_key, "ax", @progbits
.balign 4
.globl mc_lfs_read_upstream_key
.type mc_lfs_read_upstream_key, @function
mc_lfs_read_upstream_key:
    beqz    a0, .Lluk_fail
    beqz    a2, .Lluk_fail
    beqz    a3, .Lluk_fail

    /* Stack (160B): 0..95 = _main.id raw (32 pub + 64 prv), 96..127 = derived pub32, 128..159 = saved */
    addi    sp, sp, -160
    sw      ra, 156(sp)
    sw      s0, 152(sp)
    sw      s1, 148(sp)

    mv      s0, a2                      /* out_pub32 */
    mv      s1, a3                      /* out_prv64 */

    la      a2, .Llfs_main_id
    li      a3, 8
    mv      a4, sp
    li      a5, 96
    call    mc_lfs_read_file
    li      t0, 96
    bne     a0, t0, .Lluk_pop_fail

    /* Verify prv64 derives pub32 cleanly via real Ed25519! */
    addi    a0, sp, 32                  /* prv64 */
    addi    a1, sp, 96                  /* check_pub32 */
    call    mc_ed25519_derive_pub

    li      t0, 0
    li      t1, 32
.Lluk_cmp:
    add     t2, sp, t0
    lbu     t2, 0(t2)
    addi    t3, sp, 96
    add     t3, t3, t0
    lbu     t3, 0(t3)
    bne     t2, t3, .Lluk_pop_fail
    addi    t0, t0, 1
    bltu    t0, t1, .Lluk_cmp

    /* Copy out_pub32 and out_prv64 */
    li      t0, 0
.Lluk_cp_pub:
    add     t2, sp, t0
    lbu     t2, 0(t2)
    add     t3, s0, t0
    sb      t2, 0(t3)
    addi    t0, t0, 1
    bltu    t0, t1, .Lluk_cp_pub

    li      t0, 0
    li      t1, 64
.Lluk_cp_prv:
    addi    t2, sp, 32
    add     t2, t2, t0
    lbu     t2, 0(t2)
    add     t3, s1, t0
    sb      t2, 0(t3)
    addi    t0, t0, 1
    bltu    t0, t1, .Lluk_cp_prv

    li      a0, 1
    j       .Lluk_ret
.Lluk_pop_fail:
    li      a0, 0
.Lluk_ret:
    lw      ra, 156(sp)
    lw      s0, 152(sp)
    lw      s1, 148(sp)
    addi    sp, sp, 160
    ret
.Lluk_fail:
    li      a0, 0
    ret
.size mc_lfs_read_upstream_key, .-mc_lfs_read_upstream_key

/* ============================================================================
 * 4. Crash Log Record & Format (E01..E08)
 *    CrashLog (24 bytes): +0 magic, +4 code(1..8), +8 pc, +12 lr, +16 detail, +20 release
 * ============================================================================ */
.section .text.mc_crash_record, "ax", @progbits
.balign 4
.globl mc_crash_record
.type mc_crash_record, @function
mc_crash_record:
    beqz    a0, .Lcr_ret
    li      t0, CRASH_MAGIC
    sw      t0, 0(a0)
    sb      a1, 4(a0)
    sb      zero, 5(a0)
    sh      zero, 6(a0)
    sw      a2, 8(a0)
    sw      a3, 12(a0)
    sw      a4, 16(a0)
    sw      a5, 20(a0)
.Lcr_ret:
    ret
.size mc_crash_record, .-mc_crash_record

/* u32 mc_crash_format(const CrashLog *log, u8 *out, u32 out_cap) -> formatted len */
.section .text.mc_crash_format, "ax", @progbits
.balign 4
.globl mc_crash_format
.type mc_crash_format, @function
mc_crash_format:
    beqz    a0, .Lcf_zero
    beqz    a1, .Lcf_zero
    beqz    a2, .Lcf_zero

    lw      t0, 0(a0)
    li      t1, CRASH_MAGIC
    bne     t0, t1, .Lcf_zero
    lbu     t0, 4(a0)
    li      t1, 1
    bltu    t0, t1, .Lcf_zero
    li      t1, 8
    bgtu    t0, t1, .Lcf_zero

    addi    sp, sp, -32
    sw      ra, 28(sp)
    sw      s0, 24(sp)
    sw      s1, 20(sp)
    sw      s2, 16(sp)
    sw      s3, 12(sp)

    mv      s0, a0                      /* log */
    mv      s1, a1                      /* out */
    li      s2, 0                       /* len */
    mv      s3, a2                      /* cap */

    /* "last reset: E0<code_digit>" */
    la      a0, .Lcr_prefix
    call    .Lcf_puts
    lbu     a0, 4(s0)
    addi    a0, a0, '0'
    call    .Lcf_putc

    /* If E02 (OOM), print " oom=<dec>" before pc */
    lbu     t0, 4(s0)
    li      t1, 2
    bne     t0, t1, .Lcf_chk_sd
    la      a0, .Lcr_oom
    call    .Lcf_puts
    lw      a0, 16(s0)
    call    .Lcf_put_u32
    j       .Lcf_pc_lr

.Lcf_chk_sd:
    /* If E08 (SoftDevice), print " sd=0x<hex>" before pc */
    li      t1, 8
    bne     t0, t1, .Lcf_pc_lr
    la      a0, .Lcr_sd
    call    .Lcf_puts
    lw      a0, 16(s0)
    call    .Lcf_put_hex8

.Lcf_pc_lr:
    la      a0, .Lcr_pc
    call    .Lcf_puts
    lw      a0, 8(s0)
    call    .Lcf_put_hex8
    la      a0, .Lcr_lr
    call    .Lcf_puts
    lw      a0, 12(s0)
    call    .Lcf_put_hex8

    /* Code-specific extra tag for E03(mm), E04(bf), E06(cf), E07(hf) */
    lbu     t0, 4(s0)
    li      t1, 3
    beq     t0, t1, .Lcf_mm
    li      t1, 4
    beq     t0, t1, .Lcf_bf
    li      t1, 6
    beq     t0, t1, .Lcf_cf
    li      t1, 7
    beq     t0, t1, .Lcf_hf
    j       .Lcf_rel

.Lcf_mm:
    la      a0, .Lcr_mm
    j       .Lcf_extra_hex
.Lcf_bf:
    la      a0, .Lcr_bf
    j       .Lcf_extra_hex
.Lcf_cf:
    la      a0, .Lcr_cf
    j       .Lcf_extra_hex
.Lcf_hf:
    la      a0, .Lcr_hf
.Lcf_extra_hex:
    call    .Lcf_puts
    lw      a0, 16(s0)
    call    .Lcf_put_hex8

.Lcf_rel:
    lw      t0, 20(s0)
    beqz    t0, .Lcf_done
    la      a0, .Lcr_rel
    call    .Lcf_puts
    lw      a0, 20(s0)
    call    .Lcf_put_u32

.Lcf_done:
    mv      a0, s2
    lw      ra, 28(sp)
    lw      s0, 24(sp)
    lw      s1, 20(sp)
    lw      s2, 16(sp)
    lw      s3, 12(sp)
    addi    sp, sp, 32
    ret
.Lcf_zero:
    li      a0, 0
    ret

/* Local formatting helpers using (s1=out, s2=len, s3=cap) */
.Lcf_putc:
    bgeu    s2, s3, .Lcfp_ret
    add     t0, s1, s2
    sb      a0, 0(t0)
    addi    s2, s2, 1
.Lcfp_ret:
    ret

.Lcf_puts:
    mv      t0, a0
.Lcfps_lp:
    lbu     t1, 0(t0)
    beqz    t1, .Lcfps_end
    bgeu    s2, s3, .Lcfps_end
    add     t2, s1, s2
    sb      t1, 0(t2)
    addi    s2, s2, 1
    addi    t0, t0, 1
    j       .Lcfps_lp
.Lcfps_end:
    ret

.Lcf_put_hex8:
    la      t6, .Lsto_hex_lo
    li      t1, 28
.Lcfh_lp:
    srl     t2, a0, t1
    andi    t2, t2, 0x0F
    add     t2, t6, t2
    lbu     t2, 0(t2)
    bgeu    s2, s3, .Lcfh_sk
    add     t3, s1, s2
    sb      t2, 0(t3)
    addi    s2, s2, 1
.Lcfh_sk:
    addi    t1, t1, -4
    bgez    t1, .Lcfh_lp
    ret

.Lcf_put_u32:
    addi    sp, sp, -16
    li      t0, 0
    li      t1, 10
    bnez    a0, .Lcfu_div
    li      t2, '0'
    sb      t2, 0(sp)
    li      t0, 1
    j       .Lcfu_emit
.Lcfu_div:
    beqz    a0, .Lcfu_emit
    remu    t2, a0, t1
    divu    a0, a0, t1
    addi    t2, t2, '0'
    add     t3, sp, t0
    sb      t2, 0(t3)
    addi    t0, t0, 1
    j       .Lcfu_div
.Lcfu_emit:
    addi    t0, t0, -1
    bgeu    s2, s3, .Lcfu_sk
    add     t3, sp, t0
    lbu     t2, 0(t3)
    add     t4, s1, s2
    sb      t2, 0(t4)
    addi    s2, s2, 1
.Lcfu_sk:
    bnez    t0, .Lcfu_emit
    addi    sp, sp, 16
    ret
.size mc_crash_format, .-mc_crash_format

/* ============================================================================
 * 5. EWMA Noise Floor Tracker (noise.rs + EWMA smoothing & spike recovery)
 *    NoiseFloorState (16 bytes):
 *      +0:  i16 floor
 *      +2:  u16 rejects
 *      +4:  i32 ewma_x256
 *      +8:  u8  initialized
 *      +9:  u8  open
 *      +10..15: pad
 *    i32 mc_noise_floor_update(NoiseFloorState *nf, i32 rssi_sample) -> floor
 * ============================================================================ */
.section .text.mc_noise_floor_update, "ax", @progbits
.balign 4
.globl mc_noise_floor_update
.type mc_noise_floor_update, @function
mc_noise_floor_update:
    beqz    a0, .Lnf_zero

    /* Sign-extend 16-bit rssi_sample */
    slli    a1, a1, 16
    srai    a1, a1, 16

    /* Ignore silent-radio 0 sample */
    beqz    a1, .Lnf_ret_cur

    /* Clamp incoming sample >= -120 */
    li      t0, -120
    bge     a1, t0, .Lnf_in_ok
    mv      a1, t0
.Lnf_in_ok:

    lbu     t1, 8(a0)                   /* initialized */
    bnez    t1, .Lnf_running
    /* First non-zero reading initializes immediately */
    sh      a1, 0(a0)
    sh      zero, 2(a0)                 /* rejects = 0 */
    slli    t2, a1, 8
    sw      t2, 4(a0)                   /* ewma_x256 */
    li      t2, 1
    sb      t2, 8(a0)                   /* initialized = 1 */
    sb      zero, 9(a0)                 /* open = 0 */
    mv      a0, a1
    ret

.Lnf_running:
    lh      t1, 0(a0)                   /* cur floor */
    lbu     t2, 9(a0)                   /* open */
    bnez    t2, .Lnf_snap               /* open recovery takes sample directly */

    /* Reject busy spikes >= floor + 14 */
    addi    t3, t1, 14
    blt     a1, t3, .Lnf_ewma
    lhu     t4, 2(a0)                   /* rejects */
    addi    t4, t4, 1
    li      t5, 64
    bltu    t4, t5, .Lnf_st_rej
    /* 64 consecutive high samples -> stuck-low recovery! */
    li      t5, 1
    sb      t5, 9(a0)                   /* open = 1 */
    sh      zero, 2(a0)
    mv      a0, t1
    ret
.Lnf_st_rej:
    sh      t4, 2(a0)
    mv      a0, t1
    ret

.Lnf_snap:
    sh      a1, 0(a0)
    sh      zero, 2(a0)
    slli    t2, a1, 8
    sw      t2, 4(a0)
    sb      zero, 9(a0)                 /* close filter again */
    mv      a0, a1
    ret

.Lnf_ewma:
    sh      zero, 2(a0)                 /* reset rejects */
    /* EWMA alpha = 1/8: ewma_x256 = ewma_x256 + ((sample<<8) - ewma_x256) / 8 */
    lw      t2, 4(a0)
    slli    t3, a1, 8
    sub     t4, t3, t2
    srai    t4, t4, 3
    add     t2, t2, t4
    sw      t2, 4(a0)
    /* Rounded integer floor = (ewma_x256 + 128) >> 8, clamped >= -120 */
    addi    t3, t2, 128
    srai    t3, t3, 8
    li      t0, -120
    bge     t3, t0, .Lnf_fl_ok
    mv      t3, t0
.Lnf_fl_ok:
    sh      t3, 0(a0)
    mv      a0, t3
    ret

.Lnf_ret_cur:
    lh      a0, 0(a0)
    ret
.Lnf_zero:
    li      a0, 0
    ret
.size mc_noise_floor_update, .-mc_noise_floor_update
