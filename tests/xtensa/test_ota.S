/* ============================================================================
 * MeshCore Pure Xtensa LX7 (QEMU Linux-Xtensa) — Phase 2 OTA Live Test Suite
 *
 * Links REAL arch/xtensa/crypto/{sha256,aes128,sha512,ed25519}.S +
 *       REAL arch/xtensa/ota/{inflate,release,inplace,ota}.S
 *
 * Syscalls (Xtensa Linux ABI):
 *   __NR_write = 13  (a2=13, a6=fd, a3=buf, a4=len)
 *   __NR_exit  = 118 (a2=118, a6=code)
 *
 * Tests:
 *   1. Adler-32 ("Wikipedia" = 0x11e60398) & CRC-32 ("123456789" = 0xcbf43926)
 *      single-shot + streaming
 *   2. RFC 1951 DEFLATE & RFC 1950 zlib:
 *      - tools/vectors_phase2.json: zlib_stored, zlib_dynamic (+ SHA-256),
 *        raw_deflate
 *      - Zopfli empty distance tree (0 dist symbols, dev.28)
 *      - Zopfli 1-symbol distance tree (1 dist symbol + RLE dist=1, dev.28)
 *      - Corrupt/malformed rejection (bad CM/CINFO/FDICT/FCHECK, bad Adler-32,
 *        bad NLEN, BTYPE=3, truncated, out_cap overflow, bad back-ref)
 *   3. bsdiff apply:
 *      - Raw bsdiff-crate stream with positive + negative signed offtin seeks
 *      - BSDIFF40 32B container format with negative offtin seeks
 *      - Overflow & OOB rejection (1<<32 copy, negative seek < 0, cap overflow)
 *   4. Signed MCFW v1 release envelopes with REAL Ed25519 + SHA-256:
 *      - Manifest parse + error rejection
 *      - Root-signed accept, stranger reject, tampered manifest reject,
 *        wrong board/role reject, downgrade reject, same-counter reinstall ok,
 *        pinned owner co-signature requirement
 *   5. In-place MCIP v1 planner, reverse rollback plan & power-fail-resumable
 *      MCRS-IP1 installer:
 *      - mc_inplace_lowest exact checks
 *      - mc_inplace_build_plan (3-page 10000B -> 10200B), parse_header, SHA-256
 *      - Bad complement rejection
 *      - Full install, simulated mid-install power-fail resume, reverse rollback
 *   6. Full OTA state machine (0xF0..0xF6):
 *      - Signed manifest upload (0xF6), unsigned rejection, INFO (0xF5)
 *      - Raw ESP32-S3 (0xE9 / chip 0x0009 / SHA-256) with OTA_FLAG_CRC32,
 *        out-of-order + duplicate + corrupt-CRC drop, STATUS missing list
 *      - allow_no_rollback (#25) + session ownership kept until COMMIT ok (#47)
 *      - Post-commit Installed lock + ABORT
 *   7. Compressed ZLIB OTA, ZLIB+DELTA bsdiff OTA (with base mismatch reject),
 *      and MCRS-NRF trailer verification (valid, bad hash, wrong chip)
 *   8. ESP32 3-boot rollback FSM (#29, incl. rollback-rejected anti-bootloop)
 *      and adaptive RTT + exponential backoff (#40: 8->12->18->27->40.5->60s)
 * ============================================================================ */

#undef BOARD_HELTEC_V4
#undef BOARD_HELTEC_V3
#undef BOARD_HELTEC_PAPER
#undef BOARD_T3S3
#include "meshcore_consts.inc"

.equ OTA_ERR_NOT_OWNER,         15
.equ OTA_ERR_INSTALLED,         17
.set OTA_ERR_NO_ROLLBACK_SPACE, 18

/* OtaSession offsets (matching ota.S) */
.equ OS_OFF_POL_ROOTS,          8
.equ OS_OFF_POL_ROOT_CNT,       12
.equ OS_OFF_POL_OWNERS,         16
.equ OS_OFF_POL_OWNER_CNT,      20
.equ OS_OFF_POL_BOARD,          24
.equ OS_OFF_POL_ROLE,           25
.equ OS_OFF_POL_MIN_CTR,        28
.equ OS_OFF_ACTIVE,             32
.equ OS_OFF_COMMITTED,          33
.equ OS_OFF_SESSION_GEN,        40
.equ OS_STRUCT_SIZE,            1824

/* FwState offsets */
.equ FW_OFF_TRIAL_SLOT,         0
.equ FW_OFF_PREV_SLOT,          1
.equ FW_OFF_BOOTS,              2
.equ FW_OFF_BOOTED_SLOT,        3
.equ FW_OFF_FLAGS,              8

/* Mock target context layout (24 bytes):
 *   +0  u8 *slot_mem
 *   +4  u32 slot_cap
 *   +8  u8 *run_mem
 *   +12 u32 run_cap
 *   +16 u32 activated
 *   +20 u32 force_no_rb
 */
.equ MT_OFF_SLOT,               0
.equ MT_OFF_SLOT_CAP,           4
.equ MT_OFF_RUN,                8
.equ MT_OFF_RUN_CAP,            12
.equ MT_OFF_ACTIVATED,          16
.equ MT_OFF_FORCE_NORB,         20

    .section .rodata
    .align 4

/* --- Status strings --- */
str_p1:     .ascii "PASS 1/8 adler32_crc32_vectors\n"
    .equ len_p1, . - str_p1
str_p2:     .ascii "PASS 2/8 deflate_zlib_zopfli_and_rejects\n"
    .equ len_p2, . - str_p2
str_p3:     .ascii "PASS 3/8 bsdiff_raw_and_bsdiff40\n"
    .equ len_p3, . - str_p3
str_p4:     .ascii "PASS 4/8 release_mcfw_ed25519_policy\n"
    .equ len_p4, . - str_p4
str_p5:     .ascii "PASS 5/8 inplace_plan_install_resume_rollback\n"
    .equ len_p5, . - str_p5
str_p6:     .ascii "PASS 6/8 ota_signed_crc_ooo_norollback_ownership\n"
    .equ len_p6, . - str_p6
str_p7:     .ascii "PASS 7/8 ota_zlib_delta_and_nrf_trailer\n"
    .equ len_p7, . - str_p7
str_p8:     .ascii "PASS 8/8 fwstate_trial_rollback_and_backoff\n"
    .equ len_p8, . - str_p8
str_all:    .ascii "ALL XTENSA OTA TESTS PASSED\n"
    .equ len_all, . - str_all
str_fail:   .ascii "FAIL step!\n"
    .equ len_fail, . - str_fail

/* --- Golden Vectors from tools/vectors_phase2.json --- */
vec_wiki:       .ascii "Wikipedia"
vec_123456789:  .ascii "123456789"
vec_stored_exp: .ascii "Hello stored zlib!"
    .equ len_stored_exp, . - vec_stored_exp

vec_zlib_stored:
    .byte 0x78, 0x01, 0x01, 0x12, 0x00, 0xed, 0xff, 0x48, 0x65, 0x6c, 0x6c, 0x6f, 0x20, 0x73, 0x74, 0x6f
    .byte 0x72, 0x65, 0x64, 0x20, 0x7a, 0x6c, 0x69, 0x62, 0x21, 0x40, 0x2b, 0x06, 0x98
    .equ len_zlib_stored, . - vec_zlib_stored

vec_zlib_dyn:
    .byte 0x78, 0xda, 0xf3, 0x4d, 0x2d, 0xce, 0x70, 0xce, 0x2f, 0x4a, 0xd5, 0x0d, 0x0a, 0x56, 0x08, 0x28
    .byte 0x2d, 0x4a, 0x55, 0x70, 0x2c, 0x2e, 0x4e, 0xcd, 0x4d, 0xca, 0xa9, 0x54, 0xf0, 0x0f, 0x71, 0x54
    .byte 0x08, 0x48, 0xac, 0xcc, 0xc9, 0x4f, 0x4c, 0x51, 0x54, 0xf0, 0x1d, 0x55, 0x86, 0xaa, 0x8c, 0x81
    .byte 0x91, 0x89, 0x99, 0x85, 0x95, 0x8d, 0x9d, 0x83, 0x93, 0x8b, 0x9b, 0x87, 0x97, 0x8f, 0x5f, 0x40
    .byte 0x50, 0x48, 0x58, 0x44, 0x54, 0x4c, 0x5c, 0x42, 0x52, 0x4a, 0x5a, 0x46, 0x56, 0x4e, 0x5e, 0x41
    .byte 0x51, 0x49, 0x59, 0x45, 0x55, 0x4d, 0x5d, 0x43, 0x53, 0x4b, 0x5b, 0x47, 0x57, 0x4f, 0xdf, 0xc0
    .byte 0xd0, 0xc8, 0xd8, 0xc4, 0xd4, 0xcc, 0xdc, 0xc2, 0xd2, 0xca, 0xda, 0xc6, 0xd6, 0xce, 0xde, 0x35
    .byte 0x2f, 0x45, 0x21, 0x3f, 0x4d, 0xc1, 0xc5, 0xd5, 0xcd, 0xc7, 0x31, 0xc4, 0x55, 0x21, 0xa5, 0x32
    .byte 0x2f, 0x31, 0x37, 0x33, 0x59, 0xc1, 0xa3, 0x34, 0x2d, 0x2d, 0x37, 0x31, 0x4f, 0xa1, 0x24, 0xb5
    .byte 0xb8, 0x44, 0x21, 0x29, 0x27, 0x3f, 0x39, 0x5b, 0x0f, 0x00, 0xa3, 0x90, 0x7f, 0xbd
    .equ len_zlib_dyn, . - vec_zlib_dyn

vec_zlib_dyn_sha256:
    .byte 0x77, 0x9f, 0x34, 0xea, 0x8a, 0xc3, 0x71, 0xf9, 0x39, 0xab, 0x81, 0xe1, 0xe9, 0xb0, 0x35, 0xc2
    .byte 0x83, 0x90, 0x82, 0xf2, 0x10, 0xf5, 0x49, 0xd8, 0xb9, 0x52, 0x96, 0x0b, 0x39, 0x88, 0x70, 0xae

vec_raw_deflate:
    .byte 0x73, 0xcb, 0xac, 0x48, 0x4d, 0xd1, 0x77, 0xa9, 0xcc, 0x4b, 0xcc, 0xcd, 0x4c, 0x56, 0x28, 0x4a
    .byte 0x2c, 0x57, 0x70, 0x71, 0x75, 0xf3, 0x71, 0x0c, 0x71, 0x55, 0x28, 0x2e, 0x29, 0x4a, 0x4d, 0xcc
    .byte 0x55, 0x28, 0x49, 0x2d, 0x2e, 0x51, 0x30, 0x34, 0x32, 0x36, 0x31, 0x35, 0x33, 0xb7, 0xb0, 0x34
    .byte 0x70, 0xa3, 0xb1, 0x7a, 0x00
    .equ len_raw_deflate, . - vec_raw_deflate

vec_raw_exp:
    .ascii "Fixed/Dynamic raw DEFLATE stream test 1234567890"
    .ascii "Fixed/Dynamic raw DEFLATE stream test 1234567890"
    .ascii "Fixed/Dynamic raw DEFLATE stream test 1234567890"
    .equ len_raw_exp, . - vec_raw_exp

/* Zopfli dynamic Huffman: empty distance tree (hdist=1, dist_len[0]=0) -> "ZZZZ" */
vec_zopfli_empty:
    .byte 0x05, 0xc0, 0x81, 0x08, 0x00, 0x00, 0x00, 0x00, 0x20, 0xcf, 0xfd, 0x41, 0x0e, 0x02
    .equ len_zopfli_empty, . - vec_zopfli_empty
vec_zopfli_empty_exp:
    .ascii "ZZZZ"

/* Zopfli dynamic Huffman: 1-symbol distance tree (hdist=1, dist_len[0]=1) -> "AAAAAAAAAAA" */
vec_zopfli_1sym:
    .byte 0x45, 0xc0, 0x21, 0x01, 0x00, 0x00, 0x00, 0x80, 0xa0, 0x6d, 0xfc, 0x3f, 0x65, 0x14, 0x0b
    .equ len_zopfli_1sym, . - vec_zopfli_1sym
vec_zopfli_1sym_exp:
    .ascii "AAAAAAAAAAA"

/* Corrupt DEFLATE test vectors */
vec_bad_btype3:     .byte 0x07
vec_bad_nlen:       .byte 0x01, 0x05, 0x00, 0x00, 0x00, 1, 2, 3, 4, 5
vec_bad_backref:    .byte 0x03, 0x02, 0x00

/* bsdiff test data */
vec_bs_old:         .ascii "ABCDEFGHIJ012345"  /* 16 bytes */
vec_bs_exp:         .ascii "ABcDEF!!012345ABC" /* 17 bytes: mix(6), copy(2), seek(+4), mix(6), seek(-16), mix(3) */

/* Raw bsdiff-crate stream transforming vec_bs_old -> vec_bs_exp:
 * Rec1: mix=6, copy=2, seek=+4, diff=[0,0,+32,0,0,0], extra="!!"
 *       old_pos: 0->6 -> +4 = 10 ("012345")
 * Rec2: mix=6, copy=0, seek=-16 (sign-magnitude: 16 | (1<<63)), diff=[0,0,0,0,0,0]
 *       old_pos: 10->16 -> -16 = 0 ("ABC")
 * Rec3: mix=3, copy=0, seek=0, diff=[0,0,0]
 */
    .align 4
vec_bs_raw_patch:
    /* Rec 1 */
    .word 6, 0, 2, 0, 4, 0
    .byte 0, 0, 32, 0, 0, 0, '!', '!'
    /* Rec 2 (seek = -16 => lo=16, hi=0x80000000) */
    .word 6, 0, 0, 0, 16, 0x80000000
    .byte 0, 0, 0, 0, 0, 0
    /* Rec 3 */
    .word 3, 0, 0, 0, 0, 0
    .byte 0, 0, 0
    .equ len_bs_raw_patch, . - vec_bs_raw_patch

/* BSDIFF40 container for the exact same transform (ctrl=72, diff=15, new_size=17) */
    .align 4
vec_bs40_patch:
    .ascii "BSDIFF40"
    .word 72, 0                     /* ctrl_len = 72 (3 * 24) */
    .word 15, 0                     /* diff_len = 15 (6 + 6 + 3) */
    .word 17, 0                     /* new_size = 17 */
    /* ctrl block */
    .word 6, 0, 2, 0, 4, 0
    .word 6, 0, 0, 0, 16, 0x80000000
    .word 3, 0, 0, 0, 0, 0
    /* diff block */
    .byte 0, 0, 32, 0, 0, 0
    .byte 0, 0, 0, 0, 0, 0
    .byte 0, 0, 0
    /* extra block */
    .byte '!', '!'
    .equ len_bs40_patch, . - vec_bs40_patch

/* Malicious 64-bit overflow patch (copy = 1<<32) */
    .align 4
vec_bs_overflow:
    .word 0, 0, 0, 1, 0, 0

/* Malicious negative seek below 0 (seek = -5 at old_pos=0) */
    .align 4
vec_bs_neg_oob:
    .word 0, 0, 0, 0, 5, 0x80000000

/* Ed25519 seeds for release tests */
seed_root:      .fill 32, 1, 0x11
seed_owner:     .fill 32, 1, 0x22
seed_stranger:  .fill 32, 1, 0x33

str_mcfw_ver:   .ascii "0.9.0"
str_mcfw_pfx:   .ascii "MCFW-SIG"
str_mcrs_ip1:   .ascii "MCRS-IP1"
str_mcrs_nrf:   .ascii "MCRS-NRF"
str_fw_ver:     .asciz "v1.18.0-asm"

    .align 4
vt_esp:
    .word mock_capacity
    .word mock_erase
    .word mock_write
    .word mock_read
    .word mock_activate
    .word mock_run_cap
    .word mock_read_run
    .word 0                         /* format_type = ESP32 */
    .word OTA_ESP_CHIP_ESP32S3      /* 0x0009 */
    .word 0                         /* load_addr */
    .word str_fw_ver

    .align 4
vt_nrf:
    .word mock_capacity
    .word mock_erase
    .word mock_write
    .word mock_read
    .word mock_activate
    .word mock_run_cap
    .word mock_read_run
    .word 1                         /* format_type = nRF52 */
    .word OTA_NRF_CHIP_NRF52840     /* 0x52840 */
    .word 0x26000                   /* load_addr */
    .word str_fw_ver

/* --- Scratch Buffers in .bss --- */
    .section .bss
    .align 4
buf_inflate:    .space 512
buf_bad_zlib:   .space 64
buf_sha:        .space 32
buf_sha2:       .space 32
buf_bs_out:     .space 64

/* Release test buffers */
key_root_prv:   .space 64
key_root_pub:   .space 32
key_root_fp:    .space 32
key_own_prv:    .space 64
key_own_pub:    .space 32
key_own_fp:     .space 32
key_str_prv:    .space 64
key_str_pub:    .space 32

buf_manifest:   .space 128
buf_sig_msg:    .space 128
buf_envelope:   .space 512
buf_rel_out:    .space 96
buf_policy:     .space 24

/* In-place test buffers */
buf_ip_old:     .space 10240        /* 10000 bytes used */
buf_ip_new:     .space 10240        /* 10200 bytes used */
buf_ip_plan:    .space 16384
buf_ip_rev:     .space 16384
buf_ip_hdr:     .space 64
buf_flash_sim:  .space 65536        /* app@0, plan@24576, req@61440 */

/* OTA engine test buffers */
ota_sess:       .space OS_STRUCT_SIZE
mock_ctx:       .space 24
mock_slot:      .space 65536
mock_run:       .space 16384
buf_img1:       .space 2048         /* ESP32 / nRF test image */
buf_img2:       .space 2048         /* modified ESP32 image for delta */
buf_zlib_img:   .space 2048
buf_delta_patch:.space 2048
buf_delta_zlib: .space 2048
buf_ota_req:    .space 256
buf_ota_rsp:    .space 256
fw_st:          .space 16

    .text

/* ============================================================================
 * _start: Linux-Xtensa ELF entry point
 * ============================================================================ */
    .global _start
    .align 4
    .type _start, @function
_start:
    movi    a0, 0
    addi    sp, sp, -64
    call4   test_main
    movi    a2, 118                 /* __NR_exit (code in a6) */
    syscall
    .size _start, .-_start

/* Helper: print_str(buf=a2, len=a3) */
    .align 4
print_str:
    entry   sp, 32
    mov     a4, a3
    mov     a3, a2
    movi    a6, 1
    movi    a2, 13                  /* __NR_write */
    syscall
    retw.n

/* Helper: fail_exit(step_code=a2) */
    .align 4
fail_exit:
    entry   sp, 32
    mov     a4, a2
    movi    a10, str_fail
    movi    a11, len_fail
    call8   print_str
    mov     a6, a4
    movi    a2, 118                 /* __NR_exit */
    syscall
    retw.n

/* Helper: mem_eq(a=a2, b=a3, len=a4) -> 1/0 */
    .align 4
mem_eq:
    entry   sp, 16
    movi    a5, 0
.Lme_lp:
    beqz    a4, .Lme_dn
    l8ui    a6, a2, 0
    l8ui    a7, a3, 0
    xor     a6, a6, a7
    or      a5, a5, a6
    addi    a2, a2, 1
    addi    a3, a3, 1
    addi    a4, a4, -1
    j       .Lme_lp
.Lme_dn:
    movi    a2, 0
    bnez    a5, .Lme_rt
    movi    a2, 1
.Lme_rt:
    retw.n

/* Helper: mem_cpy(dst=a2, src=a3, len=a4) */
    .align 4
mem_cpy:
    entry   sp, 16
.Lmc_lp:
    beqz    a4, .Lmc_dn
    l8ui    a5, a3, 0
    s8i     a5, a2, 0
    addi    a2, a2, 1
    addi    a3, a3, 1
    addi    a4, a4, -1
    j       .Lmc_lp
.Lmc_dn:
    retw.n

/* Helper: mem_set(dst=a2, val=a3, len=a4) */
    .align 4
mem_set:
    entry   sp, 16
.Lms_lp:
    beqz    a4, .Lms_dn
    s8i     a3, a2, 0
    addi    a2, a2, 1
    addi    a4, a4, -1
    j       .Lms_lp
.Lms_dn:
    retw.n

/* Helper: put_u32_le(ptr=a2, val=a3) */
    .align 4
put_u32_le:
    entry   sp, 16
    s8i     a3, a2, 0
    srli    a4, a3, 8
    s8i     a4, a2, 1
    extui   a4, a3, 16, 8
    s8i     a4, a2, 2
    extui   a4, a3, 24, 8
    s8i     a4, a2, 3
    retw.n

/* Helper: u32 make_stored_zlib(const u8 *src=a2, u32 len=a3, u8 *dst=a4) -> out_len
 * Wraps raw bytes (len <= 65535) in a valid RFC 1950 zlib stored-block stream! */
    .align 4
make_stored_zlib:
    entry   sp, 32
    /* Header: 0x78, 0x01; Stored block: BFINAL=1,BTYPE=0 -> 0x01, len(2 LE), ~len(2 LE) */
    movi    a8, 0x78
    s8i     a8, a4, 0
    movi    a8, 0x01
    s8i     a8, a4, 1
    s8i     a8, a4, 2
    s8i     a3, a4, 3
    srli    a8, a3, 8
    s8i     a8, a4, 4
    movi    a9, 0xFFFF
    xor     a8, a3, a9
    s8i     a8, a4, 5
    srli    a8, a8, 8
    s8i     a8, a4, 6

    /* Copy src bytes to dst + 7 */
    addi    a10, a4, 7
    mov     a11, a2
    mov     a12, a3
    call8   mem_cpy

    /* Compute Adler-32 and append big-endian at dst + 7 + len */
    movi    a10, 1
    mov     a11, a2
    mov     a12, a3
    call8   mc_adler32

    add     a8, a4, a3
    addi    a8, a8, 7
    extui   a9, a10, 24, 8
    s8i     a9, a8, 0
    extui   a9, a10, 16, 8
    s8i     a9, a8, 1
    extui   a9, a10, 8, 8
    s8i     a9, a8, 2
    s8i     a10, a8, 3

    addi    a2, a3, 11
    retw.n

/* Helper: build_esp_image(u8 *dst=a2, u32 len=a3, u32 seed=a4)
 * Builds valid ESP32-S3 image (0xE9, seg_count=1, chip=0x0009, hash_appended=1)
 * with exact trailing SHA-256 over [0..len-32). len must be 16-byte aligned >= 64. */
    .align 4
build_esp_image:
    entry   sp, 32
    /* Zero 24-byte header */
    mov     a10, a2
    movi    a11, 0
    movi    a12, 24
    call8   mem_set

    movi    a8, OTA_ESP_IMAGE_MAGIC
    s8i     a8, a2, 0               /* magic = 0xE9 */
    movi    a8, 1
    s8i     a8, a2, 1               /* seg_count = 1 */
    movi    a8, OTA_ESP_CHIP_ESP32S3
    s8i     a8, a2, 12              /* chip_id lo */
    srli    a8, a8, 8
    s8i     a8, a2, 13              /* chip_id hi */
    movi    a8, 1
    s8i     a8, a2, 23              /* hash_appended = 1 */

    /* Segment 0 header at +24..31: load_addr=0x42000020, seg_len = len - 32 - 16 - 32 */
    addi    a10, a2, 24
    movi    a11, 0x42000020
    call8   put_u32_le

    addi    a5, a3, -80             /* seg_len = len - 32(sha) - 16(cksum block) - 32(hdr+seghdr) */
    addi    a10, a2, 28
    mov     a11, a5
    call8   put_u32_le

    /* Fill body [32 .. len-32) with deterministic bytes */
    addi    a6, a2, 32
    addi    a7, a3, -64
    mov     a8, a4
.Lbei_fill:
    beqz    a7, .Lbei_sha
    s8i     a8, a6, 0
    addi    a8, a8, 37
    addi    a6, a6, 1
    addi    a7, a7, -1
    j       .Lbei_fill

.Lbei_sha:
    mov     a10, a2
    addi    a11, a3, -32
    add     a12, a2, a11
    call8   mc_sha256
    retw.n

/* Helper: build_nrf_image(u8 *dst=a2, u32 app_len=a3, u32 chip=a4)
 * Builds nRF52 image = app[app_len] || MCRS-NRF trailer (64B) */
    .align 4
build_nrf_image:
    entry   sp, 32
    mov     a5, a2
    mov     a6, a3
    movi    a7, 0x5A
.Lbni_fill:
    beqz    a6, .Lbni_tr
    s8i     a7, a5, 0
    addi    a7, a7, 13
    addi    a5, a5, 1
    addi    a6, a6, -1
    j       .Lbni_fill
.Lbni_tr:
    add     a5, a2, a3              /* trailer ptr */
    mov     a10, a5
    movi    a11, 0
    movi    a12, 64
    call8   mem_set

    mov     a10, a5
    movi    a11, str_mcrs_nrf
    movi    a12, 8
    call8   mem_cpy

    addi    a10, a5, 8
    mov     a11, a3                 /* app_len */
    call8   put_u32_le

    addi    a10, a5, 12
    movi    a11, 0x26000            /* load_addr */
    call8   put_u32_le

    addi    a10, a5, 16
    mov     a11, a4                 /* chip */
    call8   put_u32_le

    /* SHA-256(app) into trailer+32 */
    mov     a10, a2
    mov     a11, a3
    addi    a12, a5, 32
    call8   mc_sha256
    retw.n

/* Helper: build_mcfw_manifest(u8 *dst=a2, u8 board=a3, u8 role=a4, u32 counter=a5,
 *                             u32 img_len=a6, const u8 *sha32=a7) -> mlen (58) */
    .align 4
build_mcfw_manifest:
    entry   sp, 32
    movi    a8, 'M'
    s8i     a8, a2, 0
    movi    a8, 'C'
    s8i     a8, a2, 1
    movi    a8, 'F'
    s8i     a8, a2, 2
    movi    a8, 'W'
    s8i     a8, a2, 3
    movi    a8, MCFW_FORMAT
    s8i     a8, a2, 4
    s8i     a3, a2, 5               /* board */
    s8i     a4, a2, 6               /* role */
    movi    a8, 0
    s8i     a8, a2, 7               /* flags */

    addi    a10, a2, 8
    mov     a11, a5                 /* counter */
    call8   put_u32_le

    addi    a10, a2, 12
    mov     a11, a6                 /* img_len */
    call8   put_u32_le

    addi    a10, a2, 16
    mov     a11, a7                 /* sha32 */
    movi    a12, 32
    call8   mem_cpy

    addi    a10, a2, 48
    movi    a11, 1792800000         /* issued */
    call8   put_u32_le

    movi    a8, 5
    s8i     a8, a2, 52              /* ver_len = 5 ("0.9.0") */
    addi    a10, a2, 53
    movi    a11, str_mcfw_ver
    movi    a12, 5
    call8   mem_cpy

    movi    a2, 58                  /* 53 + 5 */
    retw.n

/* Helper: sign_envelope_1(u8 *env_out=a2, const u8 *man=a3, u32 mlen=a4,
 *                         const u8 *prv64=a5, const u8 *pub32=a6) -> env_len */
    .align 4
sign_envelope_1:
    entry   sp, 48
    /* Copy manifest */
    mov     a10, a2
    mov     a11, a3
    mov     a12, a4
    call8   mem_cpy

    /* n = 1 */
    add     a7, a2, a4
    movi    a8, 1
    s8i     a8, a7, 0

    /* Build signed msg = "MCFW-SIG" || man in buf_sig_msg */
    movi    a10, buf_sig_msg
    movi    a11, str_mcfw_pfx
    movi    a12, 8
    call8   mem_cpy
    movi    a10, buf_sig_msg + 8
    mov     a11, a3
    mov     a12, a4
    call8   mem_cpy

    /* Copy pub32 to env + mlen + 1 */
    addi    a10, a7, 1
    mov     a11, a6
    movi    a12, 32
    call8   mem_cpy

    /* Ed25519 sign into env + mlen + 33 */
    mov     a10, a5                 /* prv64 */
    mov     a11, a6                 /* pub32 */
    movi    a12, buf_sig_msg
    addi    a13, a4, 8              /* 8 + mlen */
    addi    a14, a7, 33             /* sig64 */
    call8   mc_ed25519_sign

    addi    a2, a4, 97              /* mlen + 1 + 96 */
    retw.n

/* --- Mock RAM Flash Target Callbacks (simulating NOR flash: erase->0xFF, write ANDs bits) --- */
    .align 4
mock_capacity:
    entry   sp, 16
    l32i    a2, a2, MT_OFF_SLOT_CAP
    retw.n

    .align 4
mock_erase:
    entry   sp, 16
    /* a2=ctx, a3=off, a4=len */
    l32i    a5, a2, MT_OFF_SLOT_CAP
    bltu    a5, a3, .Lme_f
    sub     a5, a5, a3
    bltu    a5, a4, .Lme_f
    l32i    a6, a2, MT_OFF_SLOT
    add     a6, a6, a3
    movi    a7, 0xFF
.Lmer_lp:
    beqz    a4, .Lme_t
    s8i     a7, a6, 0
    addi    a6, a6, 1
    addi    a4, a4, -1
    j       .Lmer_lp
.Lme_t:
    movi    a2, 1
    retw.n
.Lme_f:
    movi    a2, 0
    retw.n

    .align 4
mock_write:
    entry   sp, 16
    /* a2=ctx, a3=off, a4=buf, a5=len */
    extui   a8, a3, 0, 2
    bnez    a8, .Lmw_f              /* require 4-byte aligned offset */
    extui   a8, a5, 0, 2
    bnez    a8, .Lmw_f              /* require 4-byte aligned len */
    l32i    a6, a2, MT_OFF_SLOT_CAP
    bltu    a6, a3, .Lmw_f
    sub     a6, a6, a3
    bltu    a6, a5, .Lmw_f
    l32i    a6, a2, MT_OFF_SLOT
    add     a6, a6, a3
.Lmw_lp:
    beqz    a5, .Lmw_t
    l8ui    a7, a6, 0
    l8ui    a8, a4, 0
    and     a7, a7, a8              /* NOR flash clearing semantics! */
    s8i     a7, a6, 0
    addi    a6, a6, 1
    addi    a4, a4, 1
    addi    a5, a5, -1
    j       .Lmw_lp
.Lmw_t:
    movi    a2, 1
    retw.n
.Lmw_f:
    movi    a2, 0
    retw.n

    .align 4
mock_read:
    entry   sp, 16
    /* a2=ctx, a3=off, a4=buf, a5=len */
    l32i    a6, a2, MT_OFF_SLOT_CAP
    bltu    a6, a3, .Lmr_f
    sub     a6, a6, a3
    bltu    a6, a5, .Lmr_f
    l32i    a6, a2, MT_OFF_SLOT
    add     a6, a6, a3
.Lmr_lp:
    beqz    a5, .Lmr_t
    l8ui    a7, a6, 0
    s8i     a7, a4, 0
    addi    a6, a6, 1
    addi    a4, a4, 1
    addi    a5, a5, -1
    j       .Lmr_lp
.Lmr_t:
    movi    a2, 1
    retw.n
.Lmr_f:
    movi    a2, 0
    retw.n

    .align 4
mock_activate:
    entry   sp, 16
    /* a2=ctx, a3=size, a4=allow_no_rb -> OTA_ERR_* */
    l32i    a5, a2, MT_OFF_FORCE_NORB
    beqz    a5, .Lma_ok
    bnez    a4, .Lma_ok             /* allow_no_rollback=1 overrides! */
    movi    a2, OTA_ERR_NO_ROLLBACK_SPACE
    retw.n
.Lma_ok:
    movi    a5, 1
    s32i    a5, a2, MT_OFF_ACTIVATED
    movi    a2, OTA_ERR_OK
    retw.n

    .align 4
mock_run_cap:
    entry   sp, 16
    l32i    a2, a2, MT_OFF_RUN_CAP
    retw.n

    .align 4
mock_read_run:
    entry   sp, 16
    l32i    a6, a2, MT_OFF_RUN_CAP
    bltu    a6, a3, .Lmrr_f
    sub     a6, a6, a3
    bltu    a6, a5, .Lmrr_f
    l32i    a6, a2, MT_OFF_RUN
    add     a6, a6, a3
.Lmrr_lp:
    beqz    a5, .Lmrr_t
    l8ui    a7, a6, 0
    s8i     a7, a4, 0
    addi    a6, a6, 1
    addi    a4, a4, 1
    addi    a5, a5, -1
    j       .Lmrr_lp
.Lmrr_t:
    movi    a2, 1
    retw.n
.Lmrr_f:
    movi    a2, 0
    retw.n


/* ============================================================================
 * test_main: runs all 8 comprehensive OTA test groups
 * ============================================================================ */
    .align 4
    .type test_main, @function
test_main:
    entry   sp, 80                  /* sp+0: outgoing arg 7 */

    /* ========================================================================
     * TEST 1: Adler-32 & CRC-32 (single-shot + streaming)
     * ======================================================================== */
    movi    a10, 1
    movi    a11, vec_wiki
    movi    a12, 9
    call8   mc_adler32
    movi    a3, 0x11e60398
    beq     a10, a3, .Lt1_a2
    movi    a10, 1
    call8   fail_exit
.Lt1_a2:
    /* Streaming Adler-32 ("Wiki" + "pedia") */
    movi    a10, 1
    movi    a11, vec_wiki
    movi    a12, 4
    call8   mc_adler32
    movi    a11, vec_wiki + 4
    movi    a12, 5
    call8   mc_adler32
    movi    a3, 0x11e60398
    beq     a10, a3, .Lt1_c1
    movi    a10, 2
    call8   fail_exit
.Lt1_c1:
    movi    a10, 0
    movi    a11, vec_123456789
    movi    a12, 9
    call8   mc_crc32
    movi    a3, 0xcbf43926
    beq     a10, a3, .Lt1_c2
    movi    a10, 3
    call8   fail_exit
.Lt1_c2:
    /* Streaming CRC-32 ("1234" + "56789") */
    movi    a10, 0
    movi    a11, vec_123456789
    movi    a12, 4
    call8   mc_crc32
    movi    a11, vec_123456789 + 4
    movi    a12, 5
    call8   mc_crc32
    movi    a3, 0xcbf43926
    beq     a10, a3, .Lt1_ok
    movi    a10, 4
    call8   fail_exit
.Lt1_ok:
    movi    a10, str_p1
    movi    a11, len_p1
    call8   print_str

    /* ========================================================================
     * TEST 2: DEFLATE + zlib + Zopfli 0/1-sym distance trees + Corrupt rejects
     * ======================================================================== */
    /* 2a. zlib_stored */
    movi    a10, vec_zlib_stored
    movi    a11, len_zlib_stored
    movi    a12, buf_inflate
    movi    a13, 512
    call8   mc_zlib_decompress
    movi    a3, len_stored_exp
    beq     a10, a3, .Lt2_st_cmp
    movi    a10, 5
    call8   fail_exit
.Lt2_st_cmp:
    movi    a10, buf_inflate
    movi    a11, vec_stored_exp
    movi    a12, len_stored_exp
    call8   mem_eq
    bnez    a10, .Lt2_dyn
    movi    a10, 6
    call8   fail_exit
.Lt2_dyn:
    /* 2b. zlib_dynamic + SHA-256 verification */
    movi    a10, vec_zlib_dyn
    movi    a11, len_zlib_dyn
    movi    a12, buf_inflate
    movi    a13, 512
    call8   mc_zlib_decompress
    movi    a3, 418
    beq     a10, a3, .Lt2_dyn_sha
    movi    a10, 7
    call8   fail_exit
.Lt2_dyn_sha:
    movi    a10, buf_inflate
    movi    a11, 418
    movi    a12, buf_sha
    call8   mc_sha256
    movi    a10, buf_sha
    movi    a11, vec_zlib_dyn_sha256
    movi    a12, 32
    call8   mem_eq
    bnez    a10, .Lt2_raw
    movi    a10, 8
    call8   fail_exit
.Lt2_raw:
    /* 2c. raw_deflate */
    movi    a10, vec_raw_deflate
    movi    a11, len_raw_deflate
    movi    a12, buf_inflate
    movi    a13, 512
    call8   mc_inflate_raw
    movi    a3, len_raw_exp
    beq     a10, a3, .Lt2_raw_cmp
    movi    a10, 9
    call8   fail_exit
.Lt2_raw_cmp:
    movi    a10, buf_inflate
    movi    a11, vec_raw_exp
    movi    a12, len_raw_exp
    call8   mem_eq
    bnez    a10, .Lt2_zop0
    movi    a10, 10
    call8   fail_exit
.Lt2_zop0:
    /* 2d. Zopfli empty distance tree (dev.28!) */
    movi    a10, vec_zopfli_empty
    movi    a11, len_zopfli_empty
    movi    a12, buf_inflate
    movi    a13, 512
    call8   mc_inflate_raw
    beqi    a10, 4, .Lt2_zop0_cmp
    movi    a10, 11
    call8   fail_exit
.Lt2_zop0_cmp:
    movi    a10, buf_inflate
    movi    a11, vec_zopfli_empty_exp
    movi    a12, 4
    call8   mem_eq
    bnez    a10, .Lt2_zop1
    movi    a10, 12
    call8   fail_exit
.Lt2_zop1:
    /* 2e. Zopfli 1-symbol distance tree + RLE dist=1 (dev.28!) */
    movi    a10, vec_zopfli_1sym
    movi    a11, len_zopfli_1sym
    movi    a12, buf_inflate
    movi    a13, 512
    call8   mc_inflate_raw
    movi    a3, 11
    beq     a10, a3, .Lt2_zop1_cmp
    movi    a10, 13
    call8   fail_exit
.Lt2_zop1_cmp:
    movi    a10, buf_inflate
    movi    a11, vec_zopfli_1sym_exp
    movi    a12, 11
    call8   mem_eq
    bnez    a10, .Lt2_bad
    movi    a10, 14
    call8   fail_exit
.Lt2_bad:
    /* 2f. Corrupt zlib: bad FCHECK, bad Adler-32, bad BTYPE=3, bad NLEN, bad backref, cap overflow */
    movi    a10, buf_bad_zlib
    movi    a11, vec_zlib_stored
    movi    a12, len_zlib_stored
    call8   mem_cpy
    /* Flip Adler-32 last byte */
    movi    a3, buf_bad_zlib + len_zlib_stored - 1
    l8ui    a4, a3, 0
    movi    a5, 1
    xor     a4, a4, a5
    s8i     a4, a3, 0
    movi    a10, buf_bad_zlib
    movi    a11, len_zlib_stored
    movi    a12, buf_inflate
    movi    a13, 512
    call8   mc_zlib_decompress
    bltz    a10, .Lt2_bad2
    movi    a10, 15
    call8   fail_exit
.Lt2_bad2:
    /* Bad zlib header (FCHECK fail: 0x78 0x02) */
    movi    a10, buf_bad_zlib
    movi    a11, vec_zlib_stored
    movi    a12, len_zlib_stored
    call8   mem_cpy
    movi    a3, buf_bad_zlib
    movi    a4, 0x02
    s8i     a4, a3, 1
    movi    a10, buf_bad_zlib
    movi    a11, len_zlib_stored
    movi    a12, buf_inflate
    movi    a13, 512
    call8   mc_zlib_decompress
    bltz    a10, .Lt2_bad3
    movi    a10, 16
    call8   fail_exit
.Lt2_bad3:
    /* BTYPE=3, bad NLEN, bad backref, output cap too small */
    movi    a10, vec_bad_btype3
    movi    a11, 1
    movi    a12, buf_inflate
    movi    a13, 64
    call8   mc_inflate_raw
    bltz    a10, .Lt2_bad4
    movi    a10, 17
    call8   fail_exit
.Lt2_bad4:
    movi    a10, vec_bad_nlen
    movi    a11, 10
    movi    a12, buf_inflate
    movi    a13, 64
    call8   mc_inflate_raw
    bltz    a10, .Lt2_bad5
    movi    a10, 18
    call8   fail_exit
.Lt2_bad5:
    movi    a10, vec_bad_backref
    movi    a11, 3
    movi    a12, buf_inflate
    movi    a13, 64
    call8   mc_inflate_raw
    bltz    a10, .Lt2_bad6
    movi    a10, 19
    call8   fail_exit
.Lt2_bad6:
    movi    a10, vec_zlib_stored
    movi    a11, len_zlib_stored
    movi    a12, buf_inflate
    movi    a13, 10                 /* cap < 18 */
    call8   mc_zlib_decompress
    bltz    a10, .Lt2_ok
    movi    a10, 20
    call8   fail_exit
.Lt2_ok:
    movi    a10, str_p2
    movi    a11, len_p2
    call8   print_str

    /* ========================================================================
     * TEST 3: bsdiff (raw bsdiff-crate stream + BSDIFF40 + negative offtin + OOB)
     * ======================================================================== */
    movi    a10, vec_bs_old
    movi    a11, 16
    movi    a12, vec_bs_raw_patch
    movi    a13, len_bs_raw_patch
    movi    a14, buf_bs_out
    movi    a15, 64
    call8   mc_bsdiff_apply
    movi    a3, 17
    beq     a10, a3, .Lt3_rcmp
    movi    a10, 21
    call8   fail_exit
.Lt3_rcmp:
    movi    a10, buf_bs_out
    movi    a11, vec_bs_exp
    movi    a12, 17
    call8   mem_eq
    bnez    a10, .Lt3_bs40
    movi    a10, 22
    call8   fail_exit
.Lt3_bs40:
    movi    a10, buf_bs_out
    movi    a11, 0
    movi    a12, 64
    call8   mem_set

    movi    a10, vec_bs_old
    movi    a11, 16
    movi    a12, vec_bs40_patch
    movi    a13, len_bs40_patch
    movi    a14, buf_bs_out
    movi    a15, 64
    call8   mc_bsdiff_apply
    movi    a3, 17
    beq     a10, a3, .Lt3_40cmp
    movi    a10, 23
    call8   fail_exit
.Lt3_40cmp:
    movi    a10, buf_bs_out
    movi    a11, vec_bs_exp
    movi    a12, 17
    call8   mem_eq
    bnez    a10, .Lt3_neg
    movi    a10, 24
    call8   fail_exit
.Lt3_neg:
    /* Reject 64-bit overflow copy = 1<<32 */
    movi    a10, vec_bs_old
    movi    a11, 16
    movi    a12, vec_bs_overflow
    movi    a13, 24
    movi    a14, buf_bs_out
    movi    a15, 64
    call8   mc_bsdiff_apply
    bltz    a10, .Lt3_neg2
    movi    a10, 25
    call8   fail_exit
.Lt3_neg2:
    /* Reject negative seek below 0 */
    movi    a10, vec_bs_old
    movi    a11, 16
    movi    a12, vec_bs_neg_oob
    movi    a13, 24
    movi    a14, buf_bs_out
    movi    a15, 64
    call8   mc_bsdiff_apply
    bltz    a10, .Lt3_ok
    movi    a10, 26
    call8   fail_exit
.Lt3_ok:
    movi    a10, str_p3
    movi    a11, len_p3
    call8   print_str

    /* ========================================================================
     * TEST 4: Signed MCFW v1 Release Envelopes (REAL Ed25519 + SHA-256)
     * ======================================================================== */
    /* Derive root, owner, stranger Ed25519 keypairs + fingerprints */
    movi    a10, seed_root
    movi    a11, key_root_prv
    movi    a12, key_root_pub
    call8   mc_ed25519_from_seed
    movi    a10, key_root_pub
    movi    a11, 32
    movi    a12, key_root_fp
    call8   mc_sha256

    movi    a10, seed_owner
    movi    a11, key_own_prv
    movi    a12, key_own_pub
    call8   mc_ed25519_from_seed
    movi    a10, key_own_pub
    movi    a11, 32
    movi    a12, key_own_fp
    call8   mc_sha256

    movi    a10, seed_stranger
    movi    a11, key_str_prv
    movi    a12, key_str_pub
    call8   mc_ed25519_from_seed

    /* Build manifest: HELTEC_V4(1), REPEATER(1), counter=42, img_len=1024 */
    movi    a10, buf_manifest
    movi    a11, MCRS_BOARD_HELTEC_V4
    movi    a12, MCRS_ROLE_REPEATER
    movi    a13, 42
    movi    a14, 1024
    movi    a15, vec_zlib_dyn_sha256
    call8   build_mcfw_manifest
    mov     a4, a10                 /* a4 = mlen (58) */

    /* Parse manifest directly */
    movi    a10, buf_manifest
    mov     a11, a4
    movi    a12, buf_rel_out
    call8   mc_release_parse_manifest
    beqi    a10, 1, .Lt4_pol
    movi    a10, 27
    call8   fail_exit

.Lt4_pol:
    /* Set up policy: roots=[root_fp], owners=[], board=HELTEC_V4, role=REPEATER, min_counter=41 */
    movi    a3, buf_policy
    movi    a5, key_root_fp
    s32i    a5, a3, 0
    movi    a5, 1
    s32i    a5, a3, 4
    movi    a5, 0
    s32i    a5, a3, 8
    s32i    a5, a3, 12
    movi    a5, MCRS_BOARD_HELTEC_V4
    s8i     a5, a3, 16
    movi    a5, MCRS_ROLE_REPEATER
    s8i     a5, a3, 17
    movi    a5, 41
    s32i    a5, a3, 20

    /* Sign with root -> MUST return OTA_ERR_OK (0) */
    movi    a10, buf_envelope
    movi    a11, buf_manifest
    mov     a12, a4
    movi    a13, key_root_prv
    movi    a14, key_root_pub
    call8   sign_envelope_1
    mov     a5, a10                 /* a5 = env_len (155) */

    movi    a10, buf_envelope
    mov     a11, a5
    movi    a12, buf_policy
    movi    a13, buf_rel_out
    call8   mc_release_verify_envelope
    beqz    a10, .Lt4_forged
    movi    a10, 28
    call8   fail_exit

.Lt4_forged:
    /* Tamper 1 byte in manifest sha256 -> OTA_ERR_UNTRUSTED (11) */
    movi    a6, buf_envelope
    l8ui    a7, a6, 20
    movi    a8, 1
    xor     a7, a7, a8
    s8i     a7, a6, 20
    movi    a10, buf_envelope
    mov     a11, a5
    movi    a12, buf_policy
    movi    a13, buf_rel_out
    call8   mc_release_verify_envelope
    movi    a8, OTA_ERR_UNTRUSTED
    beq     a10, a8, .Lt4_stranger
    movi    a10, 29
    call8   fail_exit

.Lt4_stranger:
    /* Signed by stranger -> OTA_ERR_UNTRUSTED (11) */
    movi    a10, buf_envelope
    movi    a11, buf_manifest
    mov     a12, a4
    movi    a13, key_str_prv
    movi    a14, key_str_pub
    call8   sign_envelope_1
    movi    a10, buf_envelope
    mov     a11, a5
    movi    a12, buf_policy
    movi    a13, buf_rel_out
    call8   mc_release_verify_envelope
    movi    a8, OTA_ERR_UNTRUSTED
    beq     a10, a8, .Lt4_wrong_tgt
    movi    a10, 30
    call8   fail_exit

.Lt4_wrong_tgt:
    /* Wrong board (HELTEC_V3) -> OTA_ERR_WRONG_TARGET (12) */
    movi    a10, buf_manifest
    movi    a11, MCRS_BOARD_HELTEC_V3
    movi    a12, MCRS_ROLE_REPEATER
    movi    a13, 42
    movi    a14, 1024
    movi    a15, vec_zlib_dyn_sha256
    call8   build_mcfw_manifest
    movi    a10, buf_envelope
    movi    a11, buf_manifest
    mov     a12, a4
    movi    a13, key_root_prv
    movi    a14, key_root_pub
    call8   sign_envelope_1
    movi    a10, buf_envelope
    mov     a11, a5
    movi    a12, buf_policy
    movi    a13, buf_rel_out
    call8   mc_release_verify_envelope
    movi    a8, OTA_ERR_WRONG_TARGET
    beq     a10, a8, .Lt4_downgrade
    movi    a10, 31
    call8   fail_exit

.Lt4_downgrade:
    /* Counter 40 < min_counter 41 -> OTA_ERR_DOWNGRADE (13) */
    movi    a10, buf_manifest
    movi    a11, MCRS_BOARD_HELTEC_V4
    movi    a12, MCRS_ROLE_REPEATER
    movi    a13, 40
    movi    a14, 1024
    movi    a15, vec_zlib_dyn_sha256
    call8   build_mcfw_manifest
    movi    a10, buf_envelope
    movi    a11, buf_manifest
    mov     a12, a4
    movi    a13, key_root_prv
    movi    a14, key_root_pub
    call8   sign_envelope_1
    movi    a10, buf_envelope
    mov     a11, a5
    movi    a12, buf_policy
    movi    a13, buf_rel_out
    call8   mc_release_verify_envelope
    movi    a8, OTA_ERR_DOWNGRADE
    beq     a10, a8, .Lt4_owner
    movi    a10, 32
    call8   fail_exit

.Lt4_owner:
    /* Pinned owner required: root-only fails, root + owner co-signed succeeds! */
    movi    a10, buf_manifest
    movi    a11, MCRS_BOARD_HELTEC_V4
    movi    a12, MCRS_ROLE_REPEATER
    movi    a13, 41                 /* exact same counter == min_counter: allowed! */
    movi    a14, 1024
    movi    a15, vec_zlib_dyn_sha256
    call8   build_mcfw_manifest
    movi    a10, buf_envelope
    movi    a11, buf_manifest
    mov     a12, a4
    movi    a13, key_root_prv
    movi    a14, key_root_pub
    call8   sign_envelope_1

    /* Pin owner key in policy */
    movi    a3, buf_policy
    movi    a6, key_own_fp
    s32i    a6, a3, 8
    movi    a6, 1
    s32i    a6, a3, 12

    /* Root alone -> OTA_ERR_NOT_OWNER (15) */
    movi    a10, buf_envelope
    mov     a11, a5
    movi    a12, buf_policy
    movi    a13, buf_rel_out
    call8   mc_release_verify_envelope
    movi    a8, OTA_ERR_NOT_OWNER
    beq     a10, a8, .Lt4_cosign
    movi    a10, 33
    call8   fail_exit

.Lt4_cosign:
    /* Append owner signature: set n=2, append (key_own_pub, owner_sig) */
    movi    a6, buf_envelope
    add     a7, a6, a4              /* &n */
    movi    a8, 2
    s8i     a8, a7, 0
    addi    a10, a7, 97             /* second entry pub32 */
    movi    a11, key_own_pub
    movi    a12, 32
    call8   mem_cpy
    movi    a10, key_own_prv
    movi    a11, key_own_pub
    movi    a12, buf_sig_msg
    addi    a13, a4, 8
    addi    a14, a7, 129            /* second entry sig64 */
    call8   mc_ed25519_sign

    movi    a10, buf_envelope
    addi    a11, a5, 96             /* env_len + 96 */
    movi    a12, buf_policy
    movi    a13, buf_rel_out
    call8   mc_release_verify_envelope
    beqz    a10, .Lt4_ok
    movi    a10, 34
    call8   fail_exit
.Lt4_ok:
    movi    a10, str_p4
    movi    a11, len_p4
    call8   print_str

    /* ========================================================================
     * TEST 5: In-Place MCIP v1 Plan, Reverse Plan & Power-Fail Resume Installer
     * ======================================================================== */
    /* Build 10000B old image and 10200B new image (sparse diff on pages 1..2) */
    movi    a3, buf_ip_old
    movi    a4, buf_ip_new
    movi    a5, 0
    movi    a6, 10000
.Lt5_gen:
    s8i     a5, a3, 0
    s8i     a5, a4, 0
    addi    a3, a3, 1
    addi    a4, a4, 1
    addi    a5, a5, 1
    bltu    a5, a6, .Lt5_gen
    /* Mutate page 0, a few sparse bytes in page 1 & page 2, and extend tail to 10200B */
    movi    a4, buf_ip_new
    movi    a8, 0xCC
    s8i     a8, a4, 0
    s8i     a8, a4, 100
    movi    a9, 4500
    add     a9, a4, a9
    s8i     a8, a9, 0
    movi    a9, 8600
    add     a9, a4, a9
    movi    a8, 0x5A
    s8i     a8, a9, 0
    movi    a10, buf_ip_new + 10000
    movi    a11, 0x77
    movi    a12, 200
    call8   mem_set

    /* Build forward plan (shift = 4096) */
    movi    a8, 16384
    s32i    a8, sp, 0               /* 7th arg = plan_cap */
    movi    a10, buf_ip_old
    movi    a11, 10000
    movi    a12, buf_ip_new
    movi    a13, 10200
    movi    a14, 4096
    movi    a15, buf_ip_plan
    call8   mc_inplace_build_plan
    bltz    a10, .Lt5_f35
    mov     a4, a10                 /* a4 = plan_len */
    /* Verify plan compressed well (< 9000 bytes for 10200B image + 4096B hdr!) */
    movi    a8, 9000
    bltu    a4, a8, .Lt5_parse
.Lt5_f35:
    movi    a10, 35
    call8   fail_exit

.Lt5_parse:
    movi    a10, buf_ip_plan
    movi    a11, 4096
    movi    a12, buf_ip_hdr
    call8   mc_inplace_parse_header
    beqi    a10, 1, .Lt5_lowest
    movi    a10, 36
    call8   fail_exit

.Lt5_lowest:
    /* Check mc_inplace_lowest: p=0 -> 0xFFFFFFFF, p=1 -> 4096, p=2 -> 8192 */
    movi    a10, buf_ip_hdr
    movi    a11, 0
    call8   mc_inplace_lowest
    addi    a10, a10, 1
    beqz    a10, .Lt5_low1
    movi    a10, 37
    call8   fail_exit
.Lt5_low1:
    movi    a10, buf_ip_hdr
    movi    a11, 1
    call8   mc_inplace_lowest
    movi    a8, 4096
    beq     a10, a8, .Lt5_low2
    movi    a10, 38
    call8   fail_exit
.Lt5_low2:
    movi    a10, buf_ip_hdr
    movi    a11, 2
    call8   mc_inplace_lowest
    movi    a8, 8192
    beq     a10, a8, .Lt5_rev
    movi    a10, 39
    call8   fail_exit

.Lt5_rev:
    /* Build reverse rollback plan (new -> old) */
    movi    a8, 16384
    s32i    a8, sp, 0
    movi    a10, buf_ip_old
    movi    a11, 10000
    movi    a12, buf_ip_new
    movi    a13, 10200
    movi    a14, 4096
    movi    a15, buf_ip_rev
    call8   mc_inplace_reverse_plan
    movi    a8, 4096
    bge     a10, a8, .Lt5_sim_bad
    movi    a10, 40
    call8   fail_exit

.Lt5_sim_bad:
    mov     a5, a10                 /* a5 = rev_len */

    /* Prepare flash_sim: fill 0xFF, put old @ 0, plan @ 24576, req @ 61440 */
    movi    a10, buf_flash_sim
    movi    a11, 0xFF
    movi    a12, 65536
    call8   mem_set
    movi    a10, buf_flash_sim
    movi    a11, buf_ip_old
    movi    a12, 10000
    call8   mem_cpy
    movi    a10, buf_flash_sim + 24576
    movi    a11, buf_ip_plan
    mov     a12, a4
    call8   mem_cpy

    /* Write MCRS-IP1 request page @ 61440 with BAD complement -> must return 0! */
    movi    a6, buf_flash_sim + 61440
    mov     a10, a6
    movi    a11, str_mcrs_ip1
    movi    a12, 8
    call8   mem_cpy
    addi    a10, a6, 8
    movi    a11, 0
    call8   put_u32_le
    addi    a10, a6, 12
    movi    a11, -1
    call8   put_u32_le
    addi    a10, a6, 16
    mov     a11, a4                 /* plan_len */
    call8   put_u32_le
    addi    a10, a6, 20
    movi    a8, -1
    xor     a11, a4, a8
    addi    a11, a11, 1             /* CORRUPT complement! */
    call8   put_u32_le
    addi    a10, a6, 24
    movi    a11, 10000
    call8   put_u32_le
    addi    a10, a6, 28
    movi    a11, ~10000
    call8   put_u32_le

    movi    a10, buf_flash_sim
    movi    a11, 65536
    movi    a12, 0
    movi    a13, 24576
    movi    a14, 61440
    call8   mc_inplace_install_step
    beqz    a10, .Lt5_sim_resume
    movi    a10, 41
    call8   fail_exit

.Lt5_sim_resume:
    /* Fix complement, AND simulate mid-install power cut after step 0:
     * Pre-copy old page 2 -> shifted slot (4096 + 8192 = 12288), log step 0 = 0,
     * corrupt destination of step 1 (4096 + 4096 = 8192) with 0xAA! */
    movi    a6, buf_flash_sim + 61440
    addi    a10, a6, 20
    movi    a8, -1
    xor     a11, a4, a8
    call8   put_u32_le

    movi    a10, buf_flash_sim + 12288
    movi    a11, buf_flash_sim + 8192
    movi    a12, 4096
    call8   mem_cpy
    addi    a10, a6, 32             /* log step 0 = 0 */
    movi    a11, 0
    call8   put_u32_le
    /* Corrupt next destination page (step 1 writes to 4096 + 4096 = 8192) */
    movi    a10, buf_flash_sim + 8192
    movi    a11, 0xAA
    movi    a12, 100
    call8   mem_set

    /* Resume install! Must produce exact buf_ip_new byte-for-byte! */
    movi    a10, buf_flash_sim
    movi    a11, 65536
    movi    a12, 0
    movi    a13, 24576
    movi    a14, 61440
    call8   mc_inplace_install_step
    beqi    a10, 1, .Lt5_chk_new
    movi    a10, 42
    call8   fail_exit

.Lt5_chk_new:
    movi    a10, buf_flash_sim
    movi    a11, buf_ip_new
    movi    a12, 10200
    call8   mem_eq
    bnez    a10, .Lt5_chk_logs
    movi    a10, 43
    call8   fail_exit

.Lt5_chk_logs:
    /* Verify all 6 steps (3 old_pages + 3 new_pages) logged as 0 */
    movi    a6, buf_flash_sim + 61440 + 32
    movi    a7, 6
.Lt5_log_lp:
    l32i    a8, a6, 0
    beqz    a8, .Lt5_log_nx
    movi    a10, 44
    call8   fail_exit
.Lt5_log_nx:
    addi    a6, a6, 4
    addi    a7, a7, -1
    bnez    a7, .Lt5_log_lp

    /* Rollback install using buf_ip_rev (new -> old)! */
    movi    a10, buf_flash_sim + 24576
    movi    a11, buf_ip_rev
    mov     a12, a5
    call8   mem_cpy
    movi    a10, buf_flash_sim + 61440
    movi    a11, 0xFF
    movi    a12, 4096
    call8   mem_set
    movi    a6, buf_flash_sim + 61440
    mov     a10, a6
    movi    a11, str_mcrs_ip1
    movi    a12, 8
    call8   mem_cpy
    addi    a10, a6, 8
    movi    a11, 0
    call8   put_u32_le
    addi    a10, a6, 12
    movi    a11, -1
    call8   put_u32_le
    addi    a10, a6, 16
    mov     a11, a5                 /* rev_len */
    call8   put_u32_le
    addi    a10, a6, 20
    movi    a8, -1
    xor     a11, a5, a8
    call8   put_u32_le
    addi    a10, a6, 24
    movi    a11, 10200              /* old_len for rollback = new_len */
    call8   put_u32_le
    addi    a10, a6, 28
    movi    a11, ~10200
    call8   put_u32_le

    movi    a10, buf_flash_sim
    movi    a11, 65536
    movi    a12, 0
    movi    a13, 24576
    movi    a14, 61440
    call8   mc_inplace_install_step
    beqi    a10, 1, .Lt5_chk_old
    movi    a10, 45
    call8   fail_exit
.Lt5_chk_old:
    movi    a10, buf_flash_sim
    movi    a11, buf_ip_old
    movi    a12, 10000
    call8   mem_eq
    bnez    a10, .Lt5_ok
    movi    a10, 46
    call8   fail_exit
.Lt5_ok:
    movi    a10, str_p5
    movi    a11, len_p5
    call8   print_str

    /* ========================================================================
     * TEST 6: Full OTA Engine (Signed Manifest, CRC32, OOO, #25, #47, ESP32-S3)
     * ======================================================================== */
    /* Build 1024-byte valid ESP32-S3 image in buf_img1 + compute its SHA-256 */
    movi    a10, buf_img1
    movi    a11, 1024
    movi    a12, 0x11
    call8   build_esp_image
    movi    a10, buf_img1
    movi    a11, 1024
    movi    a12, buf_sha
    call8   mc_sha256

    /* Setup mock target context */
    movi    a3, mock_ctx
    movi    a8, mock_slot
    s32i    a8, a3, MT_OFF_SLOT
    movi    a8, 65536
    s32i    a8, a3, MT_OFF_SLOT_CAP
    movi    a8, mock_run
    s32i    a8, a3, MT_OFF_RUN
    movi    a8, 16384
    s32i    a8, a3, MT_OFF_RUN_CAP
    movi    a8, 0
    s32i    a8, a3, MT_OFF_ACTIVATED
    movi    a8, 1
    s32i    a8, a3, MT_OFF_FORCE_NORB /* trigger #25 NoRollbackSpace on first COMMIT! */

    /* Put a running ESP32-S3 image in mock_run for INFO + delta tests */
    movi    a10, mock_run
    movi    a11, 1024
    movi    a12, 0x11
    call8   build_esp_image

    /* Initialize OtaSession + pin root key */
    movi    a10, ota_sess
    movi    a11, vt_esp
    movi    a12, mock_ctx
    call8   mc_ota_init

    movi    a3, ota_sess
    movi    a8, key_root_fp
    s32i    a8, a3, OS_OFF_POL_ROOTS
    movi    a8, 1
    s32i    a8, a3, OS_OFF_POL_ROOT_CNT
    movi    a8, MCRS_BOARD_HELTEC_V4
    s8i     a8, a3, OS_OFF_POL_BOARD
    movi    a8, MCRS_ROLE_REPEATER
    s8i     a8, a3, OS_OFF_POL_ROLE
    movi    a8, 5
    s32i    a8, a3, OS_OFF_POL_MIN_CTR

    /* 6a. REQ_TYPE_OTA_INFO (0xF5) */
    movi    a10, ota_sess
    movi    a11, REQ_TYPE_OTA_INFO
    movi    a12, buf_ota_req
    movi    a13, 0
    movi    a14, buf_ota_rsp
    movi    a15, 256
    call8   mc_ota_handle_req
    bgeui   a10, 32, .Lt6_info_chk
    movi    a10, 47
    call8   fail_exit
.Lt6_info_chk:
    movi    a4, buf_ota_rsp
    l8ui    a8, a4, 0               /* has_target == 1 */
    beqi    a8, 1, .Lt6_unsigned
    movi    a10, 48
    call8   fail_exit

.Lt6_unsigned:
    /* 6b. BEGIN without manifest -> OTA_ERR_UNSIGNED (10) */
    movi    a4, buf_ota_req
    mov     a10, a4
    movi    a11, 1024               /* size */
    call8   put_u32_le
    addi    a10, a4, 4
    movi    a11, buf_sha
    movi    a12, 32
    call8   mem_cpy
    movi    a8, OTA_LORA_CHUNK_SIZE /* 140 */
    s8i     a8, a4, 36
    movi    a8, 0
    s8i     a8, a4, 37
    movi    a8, OTA_FLAG_CRC32      /* 4 */
    s8i     a8, a4, 38

    movi    a10, ota_sess
    movi    a11, REQ_TYPE_OTA_BEGIN
    movi    a12, buf_ota_req
    movi    a13, 39
    movi    a14, buf_ota_rsp
    movi    a15, 256
    call8   mc_ota_handle_req
    movi    a4, buf_ota_rsp
    l8ui    a8, a4, 0
    movi    a9, OTA_ERR_UNSIGNED
    beq     a8, a9, .Lt6_manifest
    movi    a10, 49
    call8   fail_exit

.Lt6_manifest:
    /* 6c. Build & upload signed manifest in 2 pieces via REQ_TYPE_OTA_MANIFEST (0xF6) */
    movi    a10, buf_manifest
    movi    a11, MCRS_BOARD_HELTEC_V4
    movi    a12, MCRS_ROLE_REPEATER
    movi    a13, 6
    movi    a14, 1024
    movi    a15, buf_sha
    call8   build_mcfw_manifest
    mov     a4, a10                 /* mlen = 58 */
    movi    a10, buf_envelope
    movi    a11, buf_manifest
    mov     a12, a4
    movi    a13, key_root_prv
    movi    a14, key_root_pub
    call8   sign_envelope_1
    mov     a5, a10                 /* env_len = 155 */

    /* Piece 1: offset=0, total=155, len=100 */
    movi    a6, buf_ota_req
    movi    a8, 0
    s8i     a8, a6, 0
    s8i     a8, a6, 1
    s8i     a5, a6, 2
    srli    a8, a5, 8
    s8i     a8, a6, 3
    movi    a8, 100
    s8i     a8, a6, 4
    addi    a10, a6, 5
    movi    a11, buf_envelope
    movi    a12, 100
    call8   mem_cpy

    movi    a10, ota_sess
    movi    a11, REQ_TYPE_OTA_MANIFEST
    movi    a12, buf_ota_req
    movi    a13, 105
    movi    a14, buf_ota_rsp
    movi    a15, 256
    call8   mc_ota_handle_req
    movi    a6, buf_ota_rsp
    l8ui    a8, a6, 0
    beqz    a8, .Lt6_man_p2
    movi    a10, 50
    call8   fail_exit

.Lt6_man_p2:
    /* Piece 2: offset=100, total=155, len=55 */
    movi    a6, buf_ota_req
    movi    a8, 100
    s8i     a8, a6, 0
    movi    a8, 0
    s8i     a8, a6, 1
    s8i     a5, a6, 2
    srli    a8, a5, 8
    s8i     a8, a6, 3
    addi    a7, a5, -100            /* 55 */
    s8i     a7, a6, 4
    addi    a10, a6, 5
    movi    a11, buf_envelope + 100
    mov     a12, a7
    call8   mem_cpy

    movi    a10, ota_sess
    movi    a11, REQ_TYPE_OTA_MANIFEST
    movi    a12, buf_ota_req
    addi    a13, a7, 5
    movi    a14, buf_ota_rsp
    movi    a15, 256
    call8   mc_ota_handle_req
    movi    a6, buf_ota_rsp
    l8ui    a8, a6, 0
    beqz    a8, .Lt6_begin
    movi    a10, 51
    call8   fail_exit

.Lt6_begin:
    /* 6d. BEGIN with OTA_FLAG_CRC32, chunk_size=140 -> 8 chunks! */
    movi    a4, buf_ota_req
    mov     a10, a4
    movi    a11, 1024
    call8   put_u32_le
    addi    a10, a4, 4
    movi    a11, buf_sha
    movi    a12, 32
    call8   mem_cpy
    movi    a8, OTA_LORA_CHUNK_SIZE
    s8i     a8, a4, 36
    movi    a8, 0
    s8i     a8, a4, 37
    movi    a8, OTA_FLAG_CRC32
    s8i     a8, a4, 38

    movi    a10, ota_sess
    movi    a11, REQ_TYPE_OTA_BEGIN
    movi    a12, buf_ota_req
    movi    a13, 39
    movi    a14, buf_ota_rsp
    movi    a15, 256
    call8   mc_ota_handle_req
    movi    a4, buf_ota_rsp
    l8ui    a8, a4, 0
    beqz    a8, .Lt6_beg_cnt
    movi    a10, 52
    call8   fail_exit
.Lt6_beg_cnt:
    l8ui    a8, a4, 1               /* total_chunks = 8 */
    beqi    a8, 8, .Lt6_send_odd
    movi    a10, 53
    call8   fail_exit

.Lt6_send_odd:
    /* Send odd chunks 1, 3, 5, 7 with valid CRC-32; send corrupted chunk 2! */
    movi    a4, 1                   /* idx = 1, 3, 5, 7 */
.Lt6_odd_lp:
    bgeui   a4, 8, .Lt6_corrupt2
    movi    a5, 140
    mull    a6, a4, a5              /* off */
    movi    a7, 1024
    sub     a7, a7, a6
    bltu    a7, a5, .Lt6_odd_len
    mov     a7, a5
.Lt6_odd_len:
    movi    a3, buf_ota_req
    s8i     a4, a3, 0
    movi    a8, 0
    s8i     a8, a3, 1
    addi    a10, a3, 2
    movi    a11, buf_img1
    add     a11, a11, a6
    mov     a12, a7
    call8   mem_cpy

    /* Append CRC32(in[0..2+len]) */
    movi    a10, 0
    mov     a11, a3
    addi    a12, a7, 2
    call8   mc_crc32
    add     a11, a3, a7
    addi    a11, a11, 2
    mov     a8, a10
    mov     a10, a11
    mov     a11, a8
    call8   put_u32_le

    movi    a10, ota_sess
    movi    a11, REQ_TYPE_OTA_DATA
    mov     a12, a3
    addi    a13, a7, 6
    movi    a14, buf_ota_rsp
    movi    a15, 256
    call8   mc_ota_handle_req

    addi    a4, a4, 2
    j       .Lt6_odd_lp

.Lt6_corrupt2:
    /* Send chunk 2 with flipped payload byte (bad CRC -> MUST be dropped!) */
    movi    a3, buf_ota_req
    movi    a8, 2
    s8i     a8, a3, 0
    movi    a8, 0
    s8i     a8, a3, 1
    addi    a10, a3, 2
    movi    a11, buf_img1 + 280
    movi    a12, 140
    call8   mem_cpy
    movi    a10, 0
    mov     a11, a3
    movi    a12, 142
    call8   mc_crc32
    mov     a8, a10
    addi    a10, a3, 142
    mov     a11, a8
    call8   put_u32_le
    /* Flip byte 10 after computing CRC! */
    l8ui    a8, a3, 10
    movi    a9, 0x40
    xor     a8, a8, a9
    s8i     a8, a3, 10

    movi    a10, ota_sess
    movi    a11, REQ_TYPE_OTA_DATA
    mov     a12, a3
    movi    a13, 146
    movi    a14, buf_ota_rsp
    movi    a15, 256
    call8   mc_ota_handle_req

    /* STATUS: received == 4, total == 8, missing_n == 4 ([0, 2, 4, 6]) */
    movi    a3, buf_ota_req
    movi    a8, 0
    s8i     a8, a3, 0
    s8i     a8, a3, 1
    movi    a10, ota_sess
    movi    a11, REQ_TYPE_OTA_STATUS
    mov     a12, a3
    movi    a13, 2
    movi    a14, buf_ota_rsp
    movi    a15, 256
    call8   mc_ota_handle_req
    movi    a4, buf_ota_rsp
    l8ui    a8, a4, 0               /* status == 0 */
    bnez    a8, .Lt6_f54
    l8ui    a8, a4, 1               /* received == 4 */
    bnei    a8, 4, .Lt6_f54
    l8ui    a8, a4, 5               /* missing count == 4 */
    bnei    a8, 4, .Lt6_f54
    l8ui    a8, a4, 8               /* 2nd missing == chunk 2 */
    beqi    a8, 2, .Lt6_send_even
.Lt6_f54:
    movi    a10, 54
    call8   fail_exit

.Lt6_send_even:
    /* Send even chunks 0, 2, 4, 6 with valid CRC32 (plus duplicate chunk 0!) */
    movi    a4, 0
.Lt6_even_lp:
    bgeui   a4, 8, .Lt6_commit_norb
    movi    a5, 140
    mull    a6, a4, a5
    movi    a7, 1024
    sub     a7, a7, a6
    bltu    a7, a5, .Lt6_ev_len
    mov     a7, a5
.Lt6_ev_len:
    movi    a3, buf_ota_req
    s8i     a4, a3, 0
    movi    a8, 0
    s8i     a8, a3, 1
    addi    a10, a3, 2
    movi    a11, buf_img1
    add     a11, a11, a6
    mov     a12, a7
    call8   mem_cpy

    movi    a10, 0
    mov     a11, a3
    addi    a12, a7, 2
    call8   mc_crc32
    mov     a8, a10
    add     a10, a3, a7
    addi    a10, a10, 2
    mov     a11, a8
    call8   put_u32_le

    movi    a10, ota_sess
    movi    a11, REQ_TYPE_OTA_DATA
    mov     a12, a3
    addi    a13, a7, 6
    movi    a14, buf_ota_rsp
    movi    a15, 256
    call8   mc_ota_handle_req

    addi    a4, a4, 2
    j       .Lt6_even_lp

.Lt6_commit_norb:
    /* 6e. COMMIT without allow_no_rollback -> OTA_ERR_NO_ROLLBACK_SPACE (#25)
     *     AND session MUST remain active (#47)! */
    movi    a10, ota_sess
    movi    a11, REQ_TYPE_OTA_COMMIT
    movi    a12, buf_ota_req
    movi    a13, 0
    movi    a14, buf_ota_rsp
    movi    a15, 256
    call8   mc_ota_handle_req
    movi    a4, buf_ota_rsp
    l8ui    a8, a4, 0
    movi    a9, OTA_ERR_NO_ROLLBACK_SPACE
    bne     a8, a9, .Lt6_f55
    movi    a3, ota_sess
    l8ui    a8, a3, OS_OFF_ACTIVE
    beqi    a8, 1, .Lt6_commit_ok
.Lt6_f55:
    movi    a10, 55
    call8   fail_exit

.Lt6_commit_ok:
    /* 6f. COMMIT WITH OTA_COMMIT_ALLOW_NO_ROLLBACK -> OK, activated, committed lock! */
    movi    a3, buf_ota_req
    movi    a8, OTA_COMMIT_ALLOW_NO_ROLLBACK
    s8i     a8, a3, 0
    movi    a10, ota_sess
    movi    a11, REQ_TYPE_OTA_COMMIT
    mov     a12, a3
    movi    a13, 1
    movi    a14, buf_ota_rsp
    movi    a15, 256
    call8   mc_ota_handle_req
    movi    a4, buf_ota_rsp
    l8ui    a8, a4, 0
    bnez    a8, .Lt6_f56
    movi    a3, mock_ctx
    l32i    a8, a3, MT_OFF_ACTIVATED
    bnei    a8, 1, .Lt6_f56
    movi    a3, ota_sess
    l8ui    a8, a3, OS_OFF_ACTIVE
    bnez    a8, .Lt6_f56
    l8ui    a8, a3, OS_OFF_COMMITTED
    beqi    a8, 1, .Lt6_installed
.Lt6_f56:
    movi    a10, 56
    call8   fail_exit

.Lt6_installed:
    /* Post-commit BEGIN MUST return OTA_ERR_INSTALLED (17) */
    movi    a10, ota_sess
    movi    a11, REQ_TYPE_OTA_BEGIN
    movi    a12, buf_ota_req
    movi    a13, 39
    movi    a14, buf_ota_rsp
    movi    a15, 256
    call8   mc_ota_handle_req
    movi    a4, buf_ota_rsp
    l8ui    a8, a4, 0
    movi    a9, OTA_ERR_INSTALLED
    beq     a8, a9, .Lt6_ok
    movi    a10, 57
    call8   fail_exit
.Lt6_ok:
    movi    a10, str_p6
    movi    a11, len_p6
    call8   print_str

    /* ========================================================================
     * TEST 7: ZLIB OTA, ZLIB+DELTA bsdiff OTA, and MCRS-NRF Trailer Check
     * ======================================================================== */
    /* 7a. ZLIB compressed ESP32-S3 OTA (unsigned policy) */
    movi    a3, mock_ctx
    movi    a8, 0
    s32i    a8, a3, MT_OFF_ACTIVATED
    s32i    a8, a3, MT_OFF_FORCE_NORB

    movi    a10, ota_sess
    movi    a11, vt_esp
    movi    a12, mock_ctx
    call8   mc_ota_init

    /* Wrap buf_img1 (1024B) into a valid stored zlib stream in buf_zlib_img */
    movi    a10, buf_img1
    movi    a11, 1024
    movi    a12, buf_zlib_img
    call8   make_stored_zlib
    mov     a4, a10                 /* a4 = comp_len (1035) */

    /* BEGIN with OTA_FLAG_ZLIB (1), raw_size=1024, chunk_size=256 */
    movi    a3, buf_ota_req
    mov     a10, a3
    mov     a11, a4                 /* comp_len */
    call8   put_u32_le
    addi    a10, a3, 4
    movi    a11, buf_sha
    movi    a12, 32
    call8   mem_cpy
    movi    a8, 0
    s8i     a8, a3, 36
    movi    a8, 1                   /* 256 LE */
    s8i     a8, a3, 37
    movi    a8, OTA_FLAG_ZLIB
    s8i     a8, a3, 38
    addi    a10, a3, 39
    movi    a11, 1024               /* raw_size */
    call8   put_u32_le

    movi    a10, ota_sess
    movi    a11, REQ_TYPE_OTA_BEGIN
    mov     a12, a3
    movi    a13, 43
    movi    a14, buf_ota_rsp
    movi    a15, 256
    call8   mc_ota_handle_req
    movi    a5, buf_ota_rsp
    l8ui    a8, a5, 0
    beqz    a8, .Lt7_z_send
    movi    a10, 58
    call8   fail_exit

.Lt7_z_send:
    /* Send all 5 chunks (ceil(1035/256)=5) */
    movi    a5, 0
.Lt7_z_lp:
    bgeui   a5, 5, .Lt7_z_com
    slli    a6, a5, 8               /* off = idx * 256 */
    sub     a7, a4, a6
    movi    a8, 256
    bltu    a7, a8, .Lt7_z_l2
    mov     a7, a8
.Lt7_z_l2:
    movi    a3, buf_ota_req
    s8i     a5, a3, 0
    movi    a8, 0
    s8i     a8, a3, 1
    addi    a10, a3, 2
    movi    a11, buf_zlib_img
    add     a11, a11, a6
    mov     a12, a7
    call8   mem_cpy

    movi    a10, ota_sess
    movi    a11, REQ_TYPE_OTA_DATA
    mov     a12, a3
    addi    a13, a7, 2
    movi    a14, buf_ota_rsp
    movi    a15, 256
    call8   mc_ota_handle_req
    addi    a5, a5, 1
    j       .Lt7_z_lp

.Lt7_z_com:
    movi    a10, ota_sess
    movi    a11, REQ_TYPE_OTA_COMMIT
    movi    a12, buf_ota_req
    movi    a13, 0
    movi    a14, buf_ota_rsp
    movi    a15, 256
    call8   mc_ota_handle_req
    movi    a5, buf_ota_rsp
    l8ui    a8, a5, 0
    beqz    a8, .Lt7_z_cmp
    movi    a10, 59
    call8   fail_exit
.Lt7_z_cmp:
    movi    a10, mock_slot
    movi    a11, buf_img1
    movi    a12, 1024
    call8   mem_eq
    bnez    a10, .Lt7_delta
    movi    a10, 60
    call8   fail_exit

.Lt7_delta:
    /* 7b. ZLIB + DELTA bsdiff OTA (mock_run = buf_img1 -> new = buf_img2) */
    movi    a10, buf_img2
    movi    a11, 1024
    movi    a12, 0x55               /* different seed -> new ESP32-S3 image */
    call8   build_esp_image
    movi    a10, buf_img2
    movi    a11, 1024
    movi    a12, buf_sha2           /* expected new sha256 */
    call8   mc_sha256

    /* Build raw bsdiff patch transforming mock_run (1024B) -> buf_img2 (1024B):
     * Single control tuple: mix=1024, copy=0, seek=0, diff[i] = img2[i] - run[i] */
    movi    a3, buf_delta_patch
    mov     a10, a3
    movi    a11, 1024
    call8   put_u32_le
    addi    a10, a3, 4
    movi    a11, 0
    call8   put_u32_le
    addi    a10, a3, 8
    movi    a11, 0
    call8   put_u32_le
    addi    a10, a3, 12
    movi    a11, 0
    call8   put_u32_le
    addi    a10, a3, 16
    movi    a11, 0
    call8   put_u32_le
    addi    a10, a3, 20
    movi    a11, 0
    call8   put_u32_le
    movi    a4, mock_run
    movi    a5, buf_img2
    addi    a6, a3, 24
    movi    a7, 1024
.Lt7_mkd:
    l8ui    a8, a5, 0
    l8ui    a9, a4, 0
    sub     a8, a8, a9
    s8i     a8, a6, 0
    addi    a4, a4, 1
    addi    a5, a5, 1
    addi    a6, a6, 1
    addi    a7, a7, -1
    bnez    a7, .Lt7_mkd

    /* Wrap 1048B patch in zlib */
    movi    a10, buf_delta_patch
    movi    a11, 1048
    movi    a12, buf_delta_zlib
    call8   make_stored_zlib
    mov     a4, a10                 /* a4 = delta_zlib_len (1059) */

    movi    a10, ota_sess
    movi    a11, vt_esp
    movi    a12, mock_ctx
    call8   mc_ota_init

    /* First try WRONG base_sha256 -> OTA_ERR_BASE_MISMATCH (9) */
    movi    a3, buf_ota_req
    mov     a10, a3
    mov     a11, a4
    call8   put_u32_le
    addi    a10, a3, 4
    movi    a11, buf_sha2
    movi    a12, 32
    call8   mem_cpy
    movi    a8, 0
    s8i     a8, a3, 36
    movi    a8, 1                   /* chunk_size = 256 */
    s8i     a8, a3, 37
    movi    a8, OTA_FLAG_ZLIB | OTA_FLAG_DELTA
    s8i     a8, a3, 38
    addi    a10, a3, 39
    movi    a11, 1024               /* raw_size */
    call8   put_u32_le
    addi    a10, a3, 43
    movi    a11, 1024               /* base_len */
    call8   put_u32_le
    addi    a10, a3, 47
    movi    a11, buf_sha2           /* WRONG base_sha (new instead of old!) */
    movi    a12, 32
    call8   mem_cpy

    movi    a10, ota_sess
    movi    a11, REQ_TYPE_OTA_BEGIN
    mov     a12, a3
    movi    a13, 79
    movi    a14, buf_ota_rsp
    movi    a15, 256
    call8   mc_ota_handle_req
    movi    a5, buf_ota_rsp
    l8ui    a8, a5, 0
    movi    a9, OTA_ERR_BASE_MISMATCH
    beq     a8, a9, .Lt7_d_okbeg
    movi    a10, 61
    call8   fail_exit

.Lt7_d_okbeg:
    /* Now use correct base_sha256 (buf_sha = sha256(mock_run)) */
    addi    a10, a3, 47
    movi    a11, buf_sha
    movi    a12, 32
    call8   mem_cpy
    movi    a10, ota_sess
    movi    a11, REQ_TYPE_OTA_BEGIN
    mov     a12, a3
    movi    a13, 79
    movi    a14, buf_ota_rsp
    movi    a15, 256
    call8   mc_ota_handle_req
    movi    a5, buf_ota_rsp
    l8ui    a8, a5, 0
    beqz    a8, .Lt7_d_send
    movi    a10, 62
    call8   fail_exit

.Lt7_d_send:
    movi    a5, 0
.Lt7_d_lp:
    bgeui   a5, 5, .Lt7_d_com
    slli    a6, a5, 8
    sub     a7, a4, a6
    movi    a8, 256
    bltu    a7, a8, .Lt7_d_l2
    mov     a7, a8
.Lt7_d_l2:
    movi    a3, buf_ota_req
    s8i     a5, a3, 0
    movi    a8, 0
    s8i     a8, a3, 1
    addi    a10, a3, 2
    movi    a11, buf_delta_zlib
    add     a11, a11, a6
    mov     a12, a7
    call8   mem_cpy

    movi    a10, ota_sess
    movi    a11, REQ_TYPE_OTA_DATA
    mov     a12, a3
    addi    a13, a7, 2
    movi    a14, buf_ota_rsp
    movi    a15, 256
    call8   mc_ota_handle_req
    addi    a5, a5, 1
    j       .Lt7_d_lp

.Lt7_d_com:
    movi    a10, ota_sess
    movi    a11, REQ_TYPE_OTA_COMMIT
    movi    a12, buf_ota_req
    movi    a13, 0
    movi    a14, buf_ota_rsp
    movi    a15, 256
    call8   mc_ota_handle_req
    movi    a5, buf_ota_rsp
    l8ui    a8, a5, 0
    beqz    a8, .Lt7_d_cmp
    movi    a10, 63
    call8   fail_exit
.Lt7_d_cmp:
    movi    a10, mock_slot
    movi    a11, buf_img2
    movi    a12, 1024
    call8   mem_eq
    bnez    a10, .Lt7_nrf
    movi    a10, 64
    call8   fail_exit

.Lt7_nrf:
    /* 7c. MCRS-NRF trailer verification: reject wrong chip, accept valid nRF52840 */
    movi    a10, buf_img1
    movi    a11, 512                /* app_len = 512 -> total = 576 */
    movi    a12, 0x12345            /* WRONG chip_id */
    call8   build_nrf_image
    movi    a10, buf_img1
    movi    a11, 576
    movi    a12, buf_sha
    call8   mc_sha256

    movi    a10, ota_sess
    movi    a11, vt_nrf
    movi    a12, mock_ctx
    call8   mc_ota_init

    movi    a3, buf_ota_req
    mov     a10, a3
    movi    a11, 576
    call8   put_u32_le
    addi    a10, a3, 4
    movi    a11, buf_sha
    movi    a12, 32
    call8   mem_cpy
    movi    a8, 0x40                /* chunk_size = 576 (0x0240) */
    s8i     a8, a3, 36
    movi    a8, 0x02
    s8i     a8, a3, 37
    movi    a10, ota_sess
    movi    a11, REQ_TYPE_OTA_BEGIN
    mov     a12, a3
    movi    a13, 38
    movi    a14, buf_ota_rsp
    movi    a15, 256
    call8   mc_ota_handle_req
    /* Send single 576B chunk directly into buf_img1 via scratch? Wait: buf_ota_req is 256B, use chunk_size=192 (3 chunks)! */
    movi    a8, 192
    s8i     a8, a3, 36
    movi    a8, 0
    s8i     a8, a3, 37
    movi    a10, ota_sess
    movi    a11, REQ_TYPE_OTA_BEGIN
    mov     a12, a3
    movi    a13, 38
    movi    a14, buf_ota_rsp
    movi    a15, 256
    call8   mc_ota_handle_req
    movi    a5, 0
.Lt7_n1_lp:
    bgeui   a5, 3, .Lt7_n1_com
    movi    a3, buf_ota_req
    s8i     a5, a3, 0
    movi    a8, 0
    s8i     a8, a3, 1
    movi    a8, 192
    mull    a6, a5, a8
    addi    a10, a3, 2
    movi    a11, buf_img1
    add     a11, a11, a6
    movi    a12, 192
    call8   mem_cpy
    movi    a10, ota_sess
    movi    a11, REQ_TYPE_OTA_DATA
    mov     a12, a3
    movi    a13, 194
    movi    a14, buf_ota_rsp
    movi    a15, 256
    call8   mc_ota_handle_req
    addi    a5, a5, 1
    j       .Lt7_n1_lp
.Lt7_n1_com:
    movi    a10, ota_sess
    movi    a11, REQ_TYPE_OTA_COMMIT
    movi    a12, buf_ota_req
    movi    a13, 0
    movi    a14, buf_ota_rsp
    movi    a15, 256
    call8   mc_ota_handle_req
    movi    a5, buf_ota_rsp
    l8ui    a8, a5, 0
    movi    a9, OTA_ERR_BAD_IMAGE
    beq     a8, a9, .Lt7_n2
    movi    a10, 65
    call8   fail_exit

.Lt7_n2:
    /* Now valid nRF52840 chip_id -> MUST return OTA_ERR_OK (0) */
    movi    a10, buf_img1
    movi    a11, 512
    movi    a12, OTA_NRF_CHIP_NRF52840
    call8   build_nrf_image
    movi    a10, buf_img1
    movi    a11, 576
    movi    a12, buf_sha
    call8   mc_sha256

    movi    a3, buf_ota_req
    mov     a10, a3
    movi    a11, 576
    call8   put_u32_le
    addi    a10, a3, 4
    movi    a11, buf_sha
    movi    a12, 32
    call8   mem_cpy
    movi    a8, 192
    s8i     a8, a3, 36
    movi    a8, 0
    s8i     a8, a3, 37
    movi    a10, ota_sess
    movi    a11, REQ_TYPE_OTA_BEGIN
    mov     a12, a3
    movi    a13, 38
    movi    a14, buf_ota_rsp
    movi    a15, 256
    call8   mc_ota_handle_req
    movi    a5, 0
.Lt7_n2_lp:
    bgeui   a5, 3, .Lt7_n2_com
    movi    a3, buf_ota_req
    s8i     a5, a3, 0
    movi    a8, 0
    s8i     a8, a3, 1
    movi    a8, 192
    mull    a6, a5, a8
    addi    a10, a3, 2
    movi    a11, buf_img1
    add     a11, a11, a6
    movi    a12, 192
    call8   mem_cpy
    movi    a10, ota_sess
    movi    a11, REQ_TYPE_OTA_DATA
    mov     a12, a3
    movi    a13, 194
    movi    a14, buf_ota_rsp
    movi    a15, 256
    call8   mc_ota_handle_req
    addi    a5, a5, 1
    j       .Lt7_n2_lp
.Lt7_n2_com:
    movi    a10, ota_sess
    movi    a11, REQ_TYPE_OTA_COMMIT
    movi    a12, buf_ota_req
    movi    a13, 0
    movi    a14, buf_ota_rsp
    movi    a15, 256
    call8   mc_ota_handle_req
    movi    a5, buf_ota_rsp
    l8ui    a8, a5, 0
    beqz    a8, .Lt7_ok
    movi    a10, 66
    call8   fail_exit
.Lt7_ok:
    movi    a10, str_p7
    movi    a11, len_p7
    call8   print_str

    /* ========================================================================
     * TEST 8: ESP32 3-Boot Trial Rollback FSM (#29) & Adaptive Backoff (#40)
     * ======================================================================== */
    movi    a3, fw_st
    movi    a10, fw_st
    movi    a11, 0
    movi    a12, 16
    call8   mem_set

    /* Normal (trial_slot = 0xFF) -> 0 */
    movi    a8, 0xFF
    s8i     a8, a3, FW_OFF_TRIAL_SLOT
    movi    a10, fw_st
    call8   mc_fwstate_boot_trial
    beqz    a10, .Lt8_trial3
    movi    a10, 67
    call8   fail_exit

.Lt8_trial3:
    /* Active trial: slot=1, prev=0, boots=0, booted=1 */
    movi    a8, 1
    s8i     a8, a3, FW_OFF_TRIAL_SLOT
    movi    a8, 0
    s8i     a8, a3, FW_OFF_PREV_SLOT
    s8i     a8, a3, FW_OFF_BOOTS
    movi    a8, 1
    s8i     a8, a3, FW_OFF_BOOTED_SLOT

    /* Boot 1 -> 1 (boots=1), Boot 2 -> 1 (boots=2), Boot 3 -> 1 (boots=3), Boot 4 -> 2 (rollback!) */
    movi    a10, fw_st
    call8   mc_fwstate_boot_trial
    bnei    a10, 1, .Lt8_f68
    movi    a10, fw_st
    call8   mc_fwstate_boot_trial
    bnei    a10, 1, .Lt8_f68
    movi    a10, fw_st
    call8   mc_fwstate_boot_trial
    bnei    a10, 1, .Lt8_f68
    movi    a10, fw_st
    call8   mc_fwstate_boot_trial
    beqi    a10, 2, .Lt8_rej29
.Lt8_f68:
    movi    a10, 68
    call8   fail_exit

.Lt8_rej29:
    /* Fix #29: ROLLBACK_SELECTED (0xFE) on booted==trial_slot -> returns 0 (anti-bootloop!) */
    movi    a8, 0xFE
    s8i     a8, a3, FW_OFF_BOOTS
    movi    a10, fw_st
    call8   mc_fwstate_boot_trial
    bnez    a10, .Lt8_f69
    l32i    a8, a3, FW_OFF_FLAGS
    extui   a8, a8, 2, 1            /* rollback_rejected bit2 set */
    beqi    a8, 1, .Lt8_conf
.Lt8_f69:
    movi    a10, 69
    call8   fail_exit

.Lt8_conf:
    /* Confirm ends trial -> next boot returns 0 */
    movi    a8, 1
    s8i     a8, a3, FW_OFF_TRIAL_SLOT
    s8i     a8, a3, FW_OFF_BOOTS
    movi    a10, fw_st
    call8   mc_fwstate_confirm
    movi    a10, fw_st
    call8   mc_fwstate_boot_trial
    beqz    a10, .Lt8_bo
    movi    a10, 70
    call8   fail_exit

.Lt8_bo:
    /* Backoff (#40): fast link (rtt=500) -> 8000, 12000, 18000, 27000, 40500, 60000 */
    movi    a10, 0
    movi    a11, 500
    call8   mc_fwpull_next_backoff_ms
    movi    a8, 8000
    bne     a10, a8, .Lt8_f71

    movi    a10, 1
    movi    a11, 500
    call8   mc_fwpull_next_backoff_ms
    movi    a8, 12000
    bne     a10, a8, .Lt8_f71

    movi    a10, 2
    movi    a11, 500
    call8   mc_fwpull_next_backoff_ms
    movi    a8, 18000
    bne     a10, a8, .Lt8_f71

    movi    a10, 3
    movi    a11, 500
    call8   mc_fwpull_next_backoff_ms
    movi    a8, 27000
    bne     a10, a8, .Lt8_f71

    movi    a10, 4
    movi    a11, 500
    call8   mc_fwpull_next_backoff_ms
    movi    a8, 40500
    bne     a10, a8, .Lt8_f71

    movi    a10, 5
    movi    a11, 500
    call8   mc_fwpull_next_backoff_ms
    movi    a8, 60000
    bne     a10, a8, .Lt8_f71

    /* Adaptive slow RTT = 11000 -> retry 0 = 15000, retry 1 = 22500 */
    movi    a10, 0
    movi    a11, 11000
    call8   mc_fwpull_next_backoff_ms
    movi    a8, 15000
    bne     a10, a8, .Lt8_f71

    movi    a10, 1
    movi    a11, 11000
    call8   mc_fwpull_next_backoff_ms
    movi    a8, 22500
    beq     a10, a8, .Lt8_ok
.Lt8_f71:
    movi    a10, 71
    call8   fail_exit

.Lt8_ok:
    movi    a10, str_p8
    movi    a11, len_p8
    call8   print_str

    movi    a10, str_all
    movi    a11, len_all
    call8   print_str

    movi    a2, 0
    retw.n
    .size test_main, .-test_main
