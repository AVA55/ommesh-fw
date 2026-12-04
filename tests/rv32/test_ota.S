/* ============================================================================
 * MeshCore Pure Assembly (RISC-V RV32IMAC, ILP32)
 * Standalone Linux-RV32 QEMU OTA Engine Test Suite
 *
 * Links REAL arch/rv32/crypto/{sha256,aes128,sha512,ed25519}.S
 *       + REAL arch/rv32/ota/{inflate,release,inplace,ota}.S
 *
 * Verifies:
 *   - mc_crc32 ("123456789" == 0xcbf43926, one-shot & streaming)
 *   - mc_adler32 ("Wikipedia" == 0x11e60398, one-shot & streaming)
 *   - zlib_stored, zlib_dynamic (+ SHA-256), raw_deflate (tools/vectors_phase2.json)
 *   - 1-symbol zopfli distance tree & empty distance tree (0.9.0-dev.28)
 *   - Bad Adler-32 & bad zlib header rejection
 *   - mc_bsdiff_apply (raw interleaved + BSDIFF40 3-stream + OOB rejection)
 *   - mc_release_verify_envelope (valid Ed25519 MCFW v1, owner co-sign,
 *     untrusted, wrong board/role, downgrade, tampered manifest reject)
 *   - mc_inplace_build_plan + mc_inplace_reverse_plan + mc_inplace_install_step
 *     (lowest/bounds check, full install, simulated power-loss resume, rollback,
 *     bad MCRS-IP1 complement reject)
 *   - Full mc_ota_handle_req session:
 *     INFO -> unsigned BEGIN reject -> MANIFEST (2 chunks) -> BEGIN(ZLIB|CRC32)
 *     -> out-of-order DATA + bad CRC32 drop + duplicate -> STATUS missing
 *     -> COMMIT NoRollbackSpace (#25) + session ownership (#47)
 *     -> COMMIT(ALLOW_NO_ROLLBACK) -> ESP32-C6 (0xE9/0x000D/SHA-256) verified!
 *     + Delta ZLIB|DELTA + MCRS-NRF trailer validation + wrong chip reject
 *   - mc_fwstate_boot_trial / mc_fwstate_confirm (ESP32 3-boot rollback FSM #29)
 *   - mc_fwpull_next_backoff_ms (adaptive RTT + 8->12->18->27->40.5->60s #40)
 *   - .section .mcrs metadata record + RV32 callee-saved register check
 * ============================================================================ */

    .include "meshcore_consts.inc"
    .equ OTA_ERR_NOT_OWNER,     15
    .set OTA_ERR_NO_ROLLBACK_SPACE, 18

    .section .rodata.test_ota, "a", @progbits
str_pass_prefix: .ascii "[PASS] "
str_fail_prefix: .ascii "[FAIL] "
str_nl:          .ascii "\n"
str_summary_ok:  .ascii "ALL RV32 OTA TESTS PASSED\n"
str_summary_bad: .ascii "RV32 OTA TESTS FAILED\n"

lbl_crc32:          .asciz "mc_crc32_123456789_oneshot_and_stream"
lbl_adler32:        .asciz "mc_adler32_wikipedia_oneshot_and_stream"
lbl_zlib_stored:    .asciz "mc_zlib_decompress_stored"
lbl_zlib_dynamic:   .asciz "mc_zlib_decompress_dynamic_and_sha256"
lbl_raw_deflate:    .asciz "mc_inflate_raw_deflate"
lbl_zopfli_1sym:    .asciz "mc_inflate_raw_zopfli_1sym_dist_tree"
lbl_zopfli_empty:   .asciz "mc_inflate_raw_zopfli_empty_dist_tree"
lbl_bad_adler:      .asciz "mc_zlib_reject_bad_adler32"
lbl_bad_hdr:        .asciz "mc_zlib_reject_bad_header"
lbl_bsdiff_raw:     .asciz "mc_bsdiff_apply_raw_roundtrip"
lbl_bsdiff40:       .asciz "mc_bsdiff_apply_bsdiff40_roundtrip"
lbl_bsdiff_oob:     .asciz "mc_bsdiff_apply_reject_oob"
lbl_rel_valid:      .asciz "mc_release_verify_valid_ed25519"
lbl_rel_owner:      .asciz "mc_release_verify_owner_cosign"
lbl_rel_untrusted:  .asciz "mc_release_reject_untrusted"
lbl_rel_target:     .asciz "mc_release_reject_wrong_board_and_role"
lbl_rel_downgrade:  .asciz "mc_release_reject_downgrade_allow_same"
lbl_rel_tampered:   .asciz "mc_release_reject_tampered_manifest"
lbl_inp_plan:       .asciz "mc_inplace_build_parse_lowest_and_bounds"
lbl_inp_install:    .asciz "mc_inplace_install_step_full"
lbl_inp_resume:     .asciz "mc_inplace_install_step_power_loss_resume"
lbl_inp_rollback:   .asciz "mc_inplace_reverse_plan_and_rollback"
lbl_ota_info_uns:   .asciz "mc_ota_info_and_reject_unsigned_begin"
lbl_ota_esp_sess:   .asciz "mc_ota_esp32c6_manifest_zlib_crc32_ooo_status_commit_25_47"
lbl_ota_nrf_delta:  .asciz "mc_ota_nrf52_delta_bsdiff_and_trailer"
lbl_ota_wrong_chip: .asciz "mc_ota_reject_wrong_esp_chip_id"
lbl_fwstate_29:     .asciz "mc_fwstate_3boot_rollback_and_confirm_29"
lbl_fwpull_40:      .asciz "mc_fwpull_adaptive_rtt_backoff_40"
lbl_mcrs_meta:      .asciz "mc_mcrs_section_metadata"
lbl_abi_sregs:      .asciz "rv32_abi_callee_saved_regs"

    .balign 4
vec_123456789:
    .ascii "123456789"
vec_wikipedia:
    .ascii "Wikipedia"

/* tools/vectors_phase2.json: zlib_stored (29 -> 18) */
vec_zstored_in:
    .byte 0x78,0x01,0x01,0x12,0x00,0xed,0xff,0x48,0x65,0x6c,0x6c,0x6f,0x20,0x73,0x74,0x6f
    .byte 0x72,0x65,0x64,0x20,0x7a,0x6c,0x69,0x62,0x21,0x40,0x2b,0x06,0x98
vec_zstored_exp:
    .ascii "Hello stored zlib!"

/* tools/vectors_phase2.json: zlib_dynamic (158 -> 418, sha256=779f34ea...) */
vec_zdyn_in:
    .byte 0x78,0xda,0xf3,0x4d,0x2d,0xce,0x70,0xce,0x2f,0x4a,0xd5,0x0d,0x0a,0x56,0x08,0x28
    .byte 0x2d,0x4a,0x55,0x70,0x2c,0x2e,0x4e,0xcd,0x4d,0xca,0xa9,0x54,0xf0,0x0f,0x71,0x54
    .byte 0x08,0x48,0xac,0xcc,0xc9,0x4f,0x4c,0x51,0x54,0xf0,0x1d,0x55,0x86,0xaa,0x8c,0x81
    .byte 0x91,0x89,0x99,0x85,0x95,0x8d,0x9d,0x83,0x93,0x8b,0x9b,0x87,0x97,0x8f,0x5f,0x40
    .byte 0x50,0x48,0x58,0x44,0x54,0x4c,0x5c,0x42,0x52,0x4a,0x5a,0x46,0x56,0x4e,0x5e,0x41
    .byte 0x51,0x49,0x59,0x45,0x55,0x4d,0x5d,0x43,0x53,0x4b,0x5b,0x47,0x57,0x4f,0xdf,0xc0
    .byte 0xd0,0xc8,0xd8,0xc4,0xd4,0xcc,0xdc,0xc2,0xd2,0xca,0xda,0xc6,0xd6,0xce,0xde,0x35
    .byte 0x2f,0x45,0x21,0x3f,0x4d,0xc1,0xc5,0xd5,0xcd,0xc7,0x31,0xc4,0x55,0x21,0xa5,0x32
    .byte 0x2f,0x31,0x37,0x33,0x59,0xc1,0xa3,0x34,0x2d,0x2d,0x37,0x31,0x4f,0xa1,0x24,0xb5
    .byte 0xb8,0x44,0x21,0x29,0x27,0x3f,0x39,0x5b,0x0f,0x00,0xa3,0x90,0x7f,0xbd
vec_zdyn_sha256:
    .byte 0x77,0x9f,0x34,0xea,0x8a,0xc3,0x71,0xf9,0x39,0xab,0x81,0xe1,0xe9,0xb0,0x35,0xc2
    .byte 0x83,0x90,0x82,0xf2,0x10,0xf5,0x49,0xd8,0xb9,0x52,0x96,0x0b,0x39,0x88,0x70,0xae

/* tools/vectors_phase2.json: raw_deflate (53 -> 144) */
vec_rawdef_in:
    .byte 0x73,0xcb,0xac,0x48,0x4d,0xd1,0x77,0xa9,0xcc,0x4b,0xcc,0xcd,0x4c,0x56,0x28,0x4a
    .byte 0x2c,0x57,0x70,0x71,0x75,0xf3,0x71,0x0c,0x71,0x55,0x28,0x2e,0x29,0x4a,0x4d,0xcc
    .byte 0x55,0x28,0x49,0x2d,0x2e,0x51,0x30,0x34,0x32,0x36,0x31,0x35,0x33,0xb7,0xb0,0x34
    .byte 0x70,0xa3,0xb1,0x7a,0x00
vec_rawdef_exp:
    .ascii "Fixed/Dynamic raw DEFLATE stream test 1234567890"
    .ascii "Fixed/Dynamic raw DEFLATE stream test 1234567890"
    .ascii "Fixed/Dynamic raw DEFLATE stream test 1234567890"

/* Zopfli 1-symbol distance tree (15B -> 64x 'A') and empty distance tree (15B -> "ABAB") */
vec_zopfli_1sym:
    .byte 0xa5,0xc0,0x81,0x00,0x00,0x00,0x00,0x80,0x20,0xb6,0xfc,0xa5,0x86,0x38,0x53
vec_zopfli_empty:
    .byte 0x05,0xc0,0x81,0x08,0x00,0x00,0x00,0xc0,0x30,0xb6,0xdf,0x1f,0x6a,0x75,0x03
vec_abab:
    .ascii "ABAB"

/* bsdiff test vectors */
vec_bs_old:
    .ascii "MeshCore-Old-Firmware-v1.0-DATA!"   /* 32 bytes */
vec_bs_new_exp:
    .ascii "MeshCore-NEW-Firmware-v2.0-PLUS-DATA!" /* 37 bytes */
/* Raw interleaved bsdiff:
 * Rec 1: mix=9 ("MeshCore-"), copy=3 ("NEW"), seek=+3 (skip "Old")
 * Rec 2: mix=12 ("-Firmware-v2" from "-Firmware-v1" with diff +1 at idx 11), copy=5 ("-PLUS"), seek=-2 (back to "-D"? Wait:
 *   Let's trace carefully:
 *   old[0..9]   = "MeshCore-"
 *   old[9..12]  = "Old"
 *   old[12..26] = "-Firmware-v1.0" (14B)
 *   old[26..32] = "-DATA!" (6B)
 *   Rec 1: mix=9 (diff=0x00*9 -> "MeshCore-"), copy=3 ("NEW"), seek=+3 -> old_pos = 9 + 3 = 12
 *   Rec 2: mix=14 (diff=0*11, +1, 0, 0 -> "-Firmware-v2.0"), copy=5 ("-PLUS"), seek=-6 -> old_pos = 26 - 6 = 20 (tests NEGATIVE seek!)
 *   Rec 3: mix=0, copy=0, seek=+6 -> old_pos = 26 (tests POSITIVE seek!)
 *   Rec 4: mix=6 (diff=0*6 -> "-DATA!"), copy=0, seek=0
 *   Total out = 9 + 3 + 14 + 5 + 6 = 37 bytes! */
vec_bs_raw_patch:
    /* Rec 1: mix=9, copy=3, seek=+3 */
    .word 9, 0,  3, 0,  3, 0
    .byte 0,0,0,0,0,0,0,0,0
    .ascii "NEW"
    /* Rec 2: mix=14, copy=5, seek=-6 (sign-mag: lo=6, hi=0x80000000) */
    .word 14, 0,  5, 0,  6, 0x80000000
    .byte 0,0,0,0,0,0,0,0,0,0,0,1,0,0
    .ascii "-PLUS"
    /* Rec 3: mix=0, copy=0, seek=+6 */
    .word 0, 0,  0, 0,  6, 0
    /* Rec 4: mix=6, copy=0, seek=0 */
    .word 6, 0,  0, 0,  0, 0
    .byte 0,0,0,0,0,0
vec_bs_raw_patch_end:

/* Classic BSDIFF40 3-stream header patch for exact same transformation:
 * ctrl_len = 3*24 = 72, diff_len = 9+14+6 = 29, new_size = 37 */
vec_bs40_patch:
    .ascii "BSDIFF40"
    .word 72, 0,  29, 0,  37, 0
    /* ctrl (72B) */
    .word 9, 0,   3, 0,   3, 0
    .word 14, 0,  5, 0,   0, 0
    .word 6, 0,   0, 0,   0, 0
    /* diff (29B) */
    .byte 0,0,0,0,0,0,0,0,0
    .byte 0,0,0,0,0,0,0,0,0,0,0,1,0,0
    .byte 0,0,0,0,0,0
    /* extra (8B) */
    .ascii "NEW-PLUS"
vec_bs40_patch_end:

/* Out-of-bounds corrupt bsdiff patch (mix=999 > old_len) */
vec_bs_oob_patch:
    .word 999, 0,  0, 0,  0, 0

/* Seeds for Ed25519 release signing tests */
seed_root:
    .byte 0x11,0x12,0x13,0x14,0x15,0x16,0x17,0x18,0x19,0x1a,0x1b,0x1c,0x1d,0x1e,0x1f,0x20
    .byte 0x21,0x22,0x23,0x24,0x25,0x26,0x27,0x28,0x29,0x2a,0x2b,0x2c,0x2d,0x2e,0x2f,0x30
seed_owner:
    .byte 0x41,0x42,0x43,0x44,0x45,0x46,0x47,0x48,0x49,0x4a,0x4b,0x4c,0x4d,0x4e,0x4f,0x50
    .byte 0x51,0x52,0x53,0x54,0x55,0x56,0x57,0x58,0x59,0x5a,0x5b,0x5c,0x5d,0x5e,0x5f,0x60
seed_stranger:
    .byte 0x81,0x82,0x83,0x84,0x85,0x86,0x87,0x88,0x89,0x8a,0x8b,0x8c,0x8d,0x8e,0x8f,0x90
    .byte 0x91,0x92,0x93,0x94,0x95,0x96,0x97,0x98,0x99,0x9a,0x9b,0x9c,0x9d,0x9e,0x9f,0xa0

str_mcfw_sig: .ascii "MCFW-SIG"
str_rel_ver:  .ascii "0.9.0"

/* Real zlib-compressed ESP32-C6 image (319B -> 512B, 0xE9, chip_id=0x000D, hdr[23]=1, appended SHA-256) */
vec_esp_zlib:
    .byte 0x78,0xda,0x7b,0xc9,0x68,0x17,0x5b,0x33,0x7b,0xd7,0xcd,0x1f,0x32,0xd6,0x51,0xbc
    .byte 0x0c,0xdb,0xaf,0x7d,0x95,0xb4,0x08,0x2f,0x9b,0xba,0x85,0xf1,0x93,0x98,0x69,0x48
    .byte 0xf1,0xa4,0x8d,0x17,0xde,0x0b,0x1b,0x05,0x16,0xf4,0xaf,0x3b,0xfb,0x46,0x40,0xdf
    .byte 0x2f,0xb7,0x67,0xf5,0xa9,0x97,0xbc,0x3a,0xde,0x59,0x9d,0x2b,0x8e,0x3f,0xe3,0xd2
    .byte 0xf4,0x48,0x6f,0x5b,0x7a,0xe4,0x31,0xbb,0x9a,0x6b,0x4a,0xf3,0xa2,0x83,0x0f,0x58
    .byte 0x94,0x9d,0x12,0x1b,0xe6,0xef,0xbb,0xcb,0xa8,0x60,0x1f,0x57,0x3b,0x67,0xf7,0xad
    .byte 0x9f,0xb2,0x36,0xd1,0x55,0x33,0x77,0x5c,0xff,0x26,0x65,0x19,0x51,0x3e,0x6d,0xeb
    .byte 0x95,0xcf,0xe2,0x66,0xa1,0x25,0x93,0x37,0x5d,0xfc,0x20,0x62,0x1c,0x54,0x38,0x61
    .byte 0xfd,0xb9,0xb7,0x82,0x06,0xfe,0x79,0xbd,0x6b,0x4e,0xbf,0xe2,0xd3,0xf5,0xc9,0xee
    .byte 0x5a,0x79,0xe2,0x39,0xb7,0x96,0x67,0x46,0xfb,0xb2,0xa3,0x4f,0x38,0xd4,0xdd,0x52
    .byte 0x5b,0x16,0x1f,0x7a,0xc8,0xaa,0xe2,0x9c,0xd4,0xb8,0x60,0xff,0x3d,0x26,0x45,0x87
    .byte 0xf8,0xba,0xb9,0x7b,0x6e,0xff,0x92,0xb3,0x8d,0xa9,0x9e,0xb5,0xf3,0xc6,0x77,0x69
    .byte 0xab,0xc8,0x8a,0xe9,0xdb,0xae,0x7e,0x91,0x30,0x0f,0x2b,0x9d,0xb2,0xf9,0xd2,0x47
    .byte 0x51,0x93,0xe0,0xa2,0x89,0x1b,0xce,0xbf,0x13,0x32,0x0c,0xc8,0xef,0x5b,0x7b,0xe6
    .byte 0x35,0xbf,0x9e,0x6f,0x4e,0xf7,0xaa,0x93,0x2f,0x78,0xb4,0xbd,0x32,0x3b,0x96,0x1f
    .byte 0x7b,0xca,0xa9,0xe1,0x9e,0xd6,0xba,0xe4,0xf0,0x23,0x36,0x55,0x97,0xe4,0xa6,0x85
    .byte 0x07,0xee,0x33,0x2b,0x39,0x26,0xd4,0xcf,0xdb,0x7b,0x87,0x41,0x1e,0xe1,0xf5,0xca
    .byte 0x19,0x70,0xaf,0x5f,0x1e,0x56,0x5e,0x97,0x39,0x60,0x21,0x13,0xf9,0xee,0xdc,0x9f
    .byte 0xa9,0xb3,0x8e,0xd6,0x4c,0xba,0x6a,0x62,0x37,0x65,0xa5,0x55,0x85,0xce,0xfb,0xdd
    .byte 0xcd,0xd7,0x16,0x6d,0xea,0x6c,0x7f,0x6d,0x6d,0x0d,0x00,0x7f,0x20,0xfa,0xf6
vec_esp_whole_sha:
    .byte 0xa4,0xf2,0x7a,0xce,0x7c,0x12,0x60,0xcd,0x1d,0xb6,0x4e,0x65,0x99,0xfe,0x15,0xff
    .byte 0x5e,0xf6,0xb0,0x42,0x09,0xa2,0x3e,0xb6,0x26,0xf3,0x39,0x45,0xd6,0xee,0x16,0x68

/* Real zlib-compressed bsdiff patch for 256B nRF52 MCRS-NRF image (66B) */
vec_nrf_patch_zlib:
    .byte 0x78,0xda,0x4b,0x61,0x80,0x00,0x0e,0x34,0x9a,0x10,0x88,0x62,0xa0,0x1c,0xf8,0x3a
    .byte 0xeb,0x3a,0x06,0xfb,0x2a,0x2a,0x4e,0x61,0x18,0x3c,0xe0,0xa5,0xf6,0xae,0xf8,0x35
    .byte 0x8b,0x92,0xf7,0x4e,0x3d,0x72,0xb1,0xd8,0x51,0x86,0xc3,0xfb,0x48,0xb6,0xb2,0xf0
    .byte 0xe9,0xed,0x61,0xdb,0x38,0xcc,0x32,0xc4,0x76,0xac,0xf0,0xfe,0x0f,0x00,0x97,0x2a
    .byte 0x12,0x84
vec_nrf_old_sha:
    .byte 0x48,0xb9,0x49,0x3a,0xaa,0x65,0xa8,0xcb,0x58,0x5b,0xaf,0x0f,0xfc,0xda,0x52,0xef
    .byte 0xbc,0x31,0x9d,0xb9,0xc1,0x1c,0xd9,0x29,0x33,0x52,0x6c,0x6e,0x9e,0x58,0x95,0x40
vec_nrf_new_sha:
    .byte 0x0a,0x93,0xf0,0x27,0x20,0x65,0x25,0x33,0x98,0x62,0x8b,0x2a,0x3a,0xc0,0xb5,0x2b
    .byte 0x42,0xcb,0x5f,0x31,0x55,0x40,0xa0,0x3c,0x6e,0x43,0xda,0x63,0xd6,0x39,0x32,0x39
str_mcrs_nrf:
    .ascii "MCRS-NRF"

/* Mock OTA target vtable (ESP32-C6) & (nRF52) */
    .balign 4
vt_esp32c6:
    .word mock_capacity
    .word mock_erase
    .word mock_write
    .word mock_read
    .word mock_activate
    .word mock_run_cap
    .word mock_read_run
    .word 0                     /* format_type = ESP */
    .word OTA_ESP_CHIP_ESP32C6  /* 0x000D */
    .word 0

    .balign 4
vt_nrf52:
    .word mock_capacity
    .word mock_erase
    .word mock_write
    .word mock_read
    .word mock_activate
    .word mock_run_cap
    .word mock_read_run
    .word 1                     /* format_type = NRF */
    .word OTA_NRF_CHIP_NRF52840 /* 0x52840 */
    .word 0x26000

/* ============================================================================
 * BSS Buffers
 * ============================================================================ */
    .section .bss.test_ota, "aw", @nobits
    .balign 16
buf_out:         .space 1024
buf_tmp:         .space 512
buf_sha:         .space 32
buf_sha2:        .space 32

/* Ed25519 keys & fingerprints */
prv_root:        .space 64
pub_root:        .space 32
fp_root:         .space 32
prv_owner:       .space 64
pub_owner:       .space 32
fp_owner:        .space 32
prv_stranger:    .space 64
pub_stranger:    .space 32

/* Release envelope & structs */
buf_env:         .space 512
buf_sign_msg:    .space 128
buf_manifest:    .space 96
buf_policy:      .space 32

/* In-place planner & flash simulator buffers */
inp_old:         .space 12288   /* 3 pages */
inp_new:         .space 12288   /* 3 pages */
inp_plan:        .space 20480
inp_rev:         .space 20480
inp_hdr:         .space 64
inp_page_tmp:    .space 4096
flash_sim:       .space 65536   /* 0x0000: app(16K), 0x6000: plan(20K), 0xE000: req(4K) */

/* OTA session & mock flash target context */
ota_sess:        .space 1872
ota_req_buf:     .space 256
ota_rsp_buf:     .space 256
fw_state_buf:    .space 16

/* MockTargetCtx layout:
 *   +0  u32 cap (16384)
 *   +4  u32 run_cap (256)
 *   +8  u32 fail_no_rollback (1 -> return OTA_ERR_NO_ROLLBACK_SPACE if !allow_no_rb)
 *   +12 u32 activated (0/1)
 *   +16 u32 activated_size
 *   +20 u32 erase_count
 *   +24 u8* slot_mem
 *   +28 u8* run_mem
 */
mock_ctx:        .space 32
mock_slot_mem:   .space 16384
mock_run_mem:    .space 512
esp_img_plain:   .space 512

/* ============================================================================
 * Mock OTA Target Vtable Callbacks
 * ============================================================================ */
    .section .text.mock_target, "ax", @progbits
    .balign 4
mock_capacity:
    lw   a0, 0(a0)
    ret

    .balign 4
mock_erase:
    /* a0=ctx, a1=off, a2=len */
    lw   t0, 0(a0)              /* cap */
    add  t1, a1, a2
    bgtu t1, t0, 9f
    lw   t2, 20(a0)
    addi t2, t2, 1
    sw   t2, 20(a0)
    lw   t2, 24(a0)             /* slot_mem */
    add  t2, t2, a1
    add  t3, t2, a2
    li   t4, 0xFF
1:
    bgeu t2, t3, 2f
    sb   t4, 0(t2)
    addi t2, t2, 1
    j    1b
2:
    li   a0, 1
    ret
9:
    li   a0, 0
    ret

    .balign 4
mock_write:
    /* a0=ctx, a1=off, a2=data, a3=len (NOR flash AND semantics!) */
    lw   t0, 0(a0)
    add  t1, a1, a3
    bgtu t1, t0, 9f
    lw   t2, 24(a0)
    add  t2, t2, a1
    add  t3, t2, a3
1:
    bgeu t2, t3, 2f
    lbu  t4, 0(t2)
    lbu  t5, 0(a2)
    and  t4, t4, t5
    sb   t4, 0(t2)
    addi t2, t2, 1
    addi a2, a2, 1
    j    1b
2:
    li   a0, 1
    ret
9:
    li   a0, 0
    ret

    .balign 4
mock_read:
    /* a0=ctx, a1=off, a2=buf, a3=len */
    lw   t0, 0(a0)
    add  t1, a1, a3
    bgtu t1, t0, 9f
    lw   t2, 24(a0)
    add  t2, t2, a1
    add  t3, t2, a3
1:
    bgeu t2, t3, 2f
    lbu  t4, 0(t2)
    sb   t4, 0(a2)
    addi t2, t2, 1
    addi a2, a2, 1
    j    1b
2:
    li   a0, 1
    ret
9:
    li   a0, 0
    ret

    .balign 4
mock_activate:
    /* a0=ctx, a1=size, a2=allow_no_rollback -> ota_err */
    lw   t0, 8(a0)              /* fail_no_rollback */
    beqz t0, 1f
    bnez a2, 1f
    li   a0, OTA_ERR_NO_ROLLBACK_SPACE
    ret
1:
    li   t0, 1
    sw   t0, 12(a0)             /* activated = 1 */
    sw   a1, 16(a0)             /* activated_size */
    li   a0, OTA_ERR_OK
    ret

    .balign 4
mock_run_cap:
    lw   a0, 4(a0)
    ret

    .balign 4
mock_read_run:
    /* a0=ctx, a1=off, a2=buf, a3=len */
    lw   t0, 4(a0)
    add  t1, a1, a3
    bgtu t1, t0, 9f
    lw   t2, 28(a0)
    add  t2, t2, a1
    add  t3, t2, a3
1:
    bgeu t2, t3, 2f
    lbu  t4, 0(t2)
    sb   t4, 0(a2)
    addi t2, t2, 1
    addi a2, a2, 1
    j    1b
2:
    li   a0, 1
    ret
9:
    li   a0, 0
    ret

/* ============================================================================
 * Syscall & Assertion Helpers
 * ============================================================================ */
    .section .text.test_helpers, "ax", @progbits
    .balign 4
sys_write:
    mv   a2, a1
    mv   a1, a0
    li   a0, 1
    li   a7, 64                 /* SYS_write */
    ecall
    ret

    .balign 4
print_cstr:
    addi sp, sp, -16
    sw   ra, 12(sp)
    mv   t0, a0
    li   a1, 0
1:
    lbu  t1, 0(t0)
    beqz t1, 2f
    addi t0, t0, 1
    addi a1, a1, 1
    j    1b
2:
    call sys_write
    lw   ra, 12(sp)
    addi sp, sp, 16
    ret

    .balign 4
mem_eq:
    li   t0, 0
1:
    beqz a2, 2f
    lbu  t1, 0(a0)
    lbu  t2, 0(a1)
    xor  t1, t1, t2
    or   t0, t0, t1
    addi a0, a0, 1
    addi a1, a1, 1
    addi a2, a2, -1
    j    1b
2:
    seqz a0, t0
    ret

    .balign 4
mem_cpy:
    beqz a2, 2f
1:
    lbu  t0, 0(a1)
    sb   t0, 0(a0)
    addi a0, a0, 1
    addi a1, a1, 1
    addi a2, a2, -1
    bnez a2, 1b
2:
    ret

/* report(const char *label, u32 pass_bool) - updates s11 (fail_count) */
    .balign 4
report:
    addi sp, sp, -16
    sw   ra, 12(sp)
    sw   a0,  8(sp)
    bnez a1, 1f
    addi s11, s11, 1
    la   a0, str_fail_prefix
    j    2f
1:
    la   a0, str_pass_prefix
2:
    li   a1, 7
    call sys_write
    lw   a0, 8(sp)
    call print_cstr
    la   a0, str_nl
    li   a1, 1
    call sys_write
    lw   ra, 12(sp)
    addi sp, sp, 16
    ret

/* Helper: build_mcfw_manifest(dst, board, role, counter, img_len, sha32) -> mlen (58) */
    .balign 4
build_mcfw_manifest:
    addi sp, sp, -16
    sw   ra, 12(sp)
    li   t0, 'M'; sb t0, 0(a0)
    li   t0, 'C'; sb t0, 1(a0)
    li   t0, 'F'; sb t0, 2(a0)
    li   t0, 'W'; sb t0, 3(a0)
    li   t0, 1;   sb t0, 4(a0)  /* format=1 */
    sb   a1, 5(a0)              /* board */
    sb   a2, 6(a0)              /* role */
    sb   zero, 7(a0)            /* flags=0 */
    /* counter (a3) LE at +8 */
    sb   a3, 8(a0);  srli t0, a3, 8;  sb t0, 9(a0)
    srli t0, a3, 16; sb t0, 10(a0); srli t0, a3, 24; sb t0, 11(a0)
    /* image_len (a4) LE at +12 */
    sb   a4, 12(a0); srli t0, a4, 8;  sb t0, 13(a0)
    srli t0, a4, 16; sb t0, 14(a0); srli t0, a4, 24; sb t0, 15(a0)
    /* image_sha256 (a5) at +16..+47 */
    addi t1, a0, 16
    li   t2, 32
1:
    lbu  t3, 0(a5)
    sb   t3, 0(t1)
    addi a5, a5, 1
    addi t1, t1, 1
    addi t2, t2, -1
    bnez t2, 1b
    /* issued at +48..+51 = 0x6AD90000 */
    li   t0, 0x00; sb t0, 48(a0)
    li   t0, 0x00; sb t0, 49(a0)
    li   t0, 0xD9; sb t0, 50(a0)
    li   t0, 0x6A; sb t0, 51(a0)
    /* version_len = 5 ("0.9.0") */
    li   t0, 5; sb t0, 52(a0)
    la   t1, str_rel_ver
    addi t2, a0, 53
    li   t3, 5
2:
    lbu  t4, 0(t1)
    sb   t4, 0(t2)
    addi t1, t1, 1
    addi t2, t2, 1
    addi t3, t3, -1
    bnez t3, 2b
    li   a0, 58
    lw   ra, 12(sp)
    addi sp, sp, 16
    ret

/* Helper: sign_manifest_append(env_buf, mlen, entry_off, prv64, pub32) */
    .balign 4
sign_manifest_append:
    addi sp, sp, -32
    sw   ra,  0(sp)
    sw   a0,  4(sp)             /* env_buf */
    sw   a1,  8(sp)             /* mlen */
    sw   a2, 12(sp)             /* entry_off */
    sw   a3, 16(sp)             /* prv64 */
    sw   a4, 20(sp)             /* pub32 */

    /* Build buf_sign_msg = "MCFW-SIG" || env_buf[0..mlen] */
    la   a0, buf_sign_msg
    la   a1, str_mcfw_sig
    li   a2, 8
    call mem_cpy

    la   a0, buf_sign_msg
    addi a0, a0, 8
    lw   a1, 4(sp)
    lw   a2, 8(sp)
    call mem_cpy

    /* Copy pub32 into env_buf + entry_off */
    lw   a0, 4(sp)
    lw   t0, 12(sp)
    add  a0, a0, t0
    lw   a1, 20(sp)
    li   a2, 32
    call mem_cpy

    /* mc_ed25519_sign(prv64, pub32, buf_sign_msg, 8 + mlen, env_buf + entry_off + 32) */
    lw   a0, 16(sp)
    lw   a1, 20(sp)
    la   a2, buf_sign_msg
    lw   a3, 8(sp)
    addi a3, a3, 8
    lw   a4, 4(sp)
    lw   t0, 12(sp)
    add  a4, a4, t0
    addi a4, a4, 32
    call mc_ed25519_sign

    lw   ra, 0(sp)
    addi sp, sp, 32
    ret

/* Helper: write_ip_req(req_ptr, plan_at, plan_len, old_len) */
    .balign 4
write_ip_req:
    /* Fill 4096B request page with 0xFF first */
    mv   t0, a0
    li   t1, 4096
    add  t1, t0, t1
    li   t2, 0xFF
1:
    sb   t2, 0(t0)
    addi t0, t0, 1
    bltu t0, t1, 1b

    /* Write MCRS-IP1 header + complements */
    li   t0, 0x5352434D         /* "MCRS" */
    sw   t0,  0(a0)
    li   t0, 0x3150492D         /* "-IP1" */
    sw   t0,  4(a0)
    sw   a1,  8(a0)
    not  t0, a1
    sw   t0, 12(a0)
    sw   a2, 16(a0)
    not  t0, a2
    sw   t0, 20(a0)
    sw   a3, 24(a0)
    not  t0, a3
    sw   t0, 28(a0)
    ret

/* Helper: dummy_read_cb(ctx, off, dst, len) -> 1 */
    .balign 4
dummy_read_cb:
    li   a0, 1
    ret

/* ============================================================================
 * Main Entry Point (_start)
 * ============================================================================ */
    .section .text._start, "ax", @progbits
    .balign 4
    .globl _start
    .type _start, @function
_start:
    /* Set callee-saved sentinels in s0..s10; s11 = fail_count */
    li   s0,  0x10101010
    li   s1,  0x21212121
    li   s2,  0x32323232
    li   s3,  0x43434343
    li   s4,  0x54545454
    li   s5,  0x65656565
    li   s6,  0x76767676
    li   s7,  0x87878787
    li   s8,  0x98989898
    li   s9,  0xa9a9a9a9
    li   s10, 0xbabababa
    li   s11, 0                 /* fail_count = 0 */

/* ============================================================================
 * SECTION 1: inflate.S Tests (CRC-32, Adler-32, DEFLATE, zlib, zopfli, bsdiff)
 * ============================================================================ */

    /* 1. mc_crc32("123456789") == 0xcbf43926 (one-shot + streaming) */
    li   a0, 0
    la   a1, vec_123456789
    li   a2, 9
    call mc_crc32
    li   t0, 0xcbf43926
    bne  a0, t0, .Lt1_fail
    /* streaming: "1234" + "56789" */
    li   a0, 0
    la   a1, vec_123456789
    li   a2, 4
    call mc_crc32
    la   a1, vec_123456789
    addi a1, a1, 4
    li   a2, 5
    call mc_crc32
    li   t0, 0xcbf43926
    seqz a1, zero
    beq  a0, t0, .Lt1_rep
.Lt1_fail:
    li   a1, 0
.Lt1_rep:
    la   a0, lbl_crc32
    call report

    /* 2. mc_adler32("Wikipedia") == 0x11e60398 (one-shot + streaming) */
    li   a0, 1
    la   a1, vec_wikipedia
    li   a2, 9
    call mc_adler32
    li   t0, 0x11e60398
    bne  a0, t0, .Lt2_fail
    li   a0, 1
    la   a1, vec_wikipedia
    li   a2, 4
    call mc_adler32
    la   a1, vec_wikipedia
    addi a1, a1, 4
    li   a2, 5
    call mc_adler32
    li   t0, 0x11e60398
    li   a1, 1
    beq  a0, t0, .Lt2_rep
.Lt2_fail:
    li   a1, 0
.Lt2_rep:
    la   a0, lbl_adler32
    call report

    /* 3. zlib_stored (29 -> 18B "Hello stored zlib!") */
    la   a0, vec_zstored_in
    li   a1, 29
    la   a2, buf_out
    li   a3, 1024
    call mc_zlib_decompress
    li   t0, 18
    bne  a0, t0, .Lt3_fail
    la   a0, buf_out
    la   a1, vec_zstored_exp
    li   a2, 18
    call mem_eq
    mv   a1, a0
    j    .Lt3_rep
.Lt3_fail:
    li   a1, 0
.Lt3_rep:
    la   a0, lbl_zlib_stored
    call report

    /* 4. zlib_dynamic (158 -> 418B + SHA-256 verify) */
    la   a0, vec_zdyn_in
    li   a1, 158
    la   a2, buf_out
    li   a3, 1024
    call mc_zlib_decompress
    li   t0, 418
    bne  a0, t0, .Lt4_fail
    la   a0, buf_out
    li   a1, 418
    la   a2, buf_sha
    call mc_sha256
    la   a0, buf_sha
    la   a1, vec_zdyn_sha256
    li   a2, 32
    call mem_eq
    mv   a1, a0
    j    .Lt4_rep
.Lt4_fail:
    li   a1, 0
.Lt4_rep:
    la   a0, lbl_zlib_dynamic
    call report

    /* 5. raw_deflate (53 -> 144B) */
    la   a0, vec_rawdef_in
    li   a1, 53
    la   a2, buf_out
    li   a3, 1024
    call mc_inflate_raw
    li   t0, 144
    bne  a0, t0, .Lt5_fail
    la   a0, buf_out
    la   a1, vec_rawdef_exp
    li   a2, 144
    call mem_eq
    mv   a1, a0
    j    .Lt5_rep
.Lt5_fail:
    li   a1, 0
.Lt5_rep:
    la   a0, lbl_raw_deflate
    call report

    /* 6. Zopfli 1-symbol distance tree (15 -> 64x 'A') */
    la   a0, vec_zopfli_1sym
    li   a1, 15
    la   a2, buf_out
    li   a3, 1024
    call mc_inflate_raw
    li   t0, 64
    bne  a0, t0, .Lt6_fail
    la   t1, buf_out
    li   t2, 64
    li   t3, 'A'
1:
    lbu  t4, 0(t1)
    bne  t4, t3, .Lt6_fail
    addi t1, t1, 1
    addi t2, t2, -1
    bnez t2, 1b
    li   a1, 1
    j    .Lt6_rep
.Lt6_fail:
    li   a1, 0
.Lt6_rep:
    la   a0, lbl_zopfli_1sym
    call report

    /* 7. Zopfli empty distance tree (15 -> "ABAB") */
    la   a0, vec_zopfli_empty
    li   a1, 15
    la   a2, buf_out
    li   a3, 1024
    call mc_inflate_raw
    li   t0, 4
    bne  a0, t0, .Lt7_fail
    la   a0, buf_out
    la   a1, vec_abab
    li   a2, 4
    call mem_eq
    mv   a1, a0
    j    .Lt7_rep
.Lt7_fail:
    li   a1, 0
.Lt7_rep:
    la   a0, lbl_zopfli_empty
    call report

    /* 8. Bad Adler-32 reject (copy zlib_stored, flip last byte) */
    la   a0, buf_tmp
    la   a1, vec_zstored_in
    li   a2, 29
    call mem_cpy
    la   t0, buf_tmp
    lbu  t1, 28(t0)
    xori t1, t1, 1
    sb   t1, 28(t0)
    la   a0, buf_tmp
    li   a1, 29
    la   a2, buf_out
    li   a3, 1024
    call mc_zlib_decompress
    slti a1, a0, 0              /* must return < 0 */
    la   a0, lbl_bad_adler
    call report

    /* 9. Bad zlib header reject (flip FCHECK byte) */
    la   a0, buf_tmp
    la   a1, vec_zstored_in
    li   a2, 29
    call mem_cpy
    la   t0, buf_tmp
    lbu  t1, 1(t0)
    xori t1, t1, 1
    sb   t1, 1(t0)
    la   a0, buf_tmp
    li   a1, 29
    la   a2, buf_out
    li   a3, 1024
    call mc_zlib_decompress
    slti a1, a0, 0
    la   a0, lbl_bad_hdr
    call report

    /* 10. mc_bsdiff_apply raw interleaved roundtrip (with negative & positive seek) */
    la   a0, vec_bs_old
    li   a1, 32
    la   a2, vec_bs_raw_patch
    la   t0, vec_bs_raw_patch_end
    sub  a3, t0, a2
    la   a4, buf_out
    li   a5, 1024
    call mc_bsdiff_apply
    li   t0, 37
    bne  a0, t0, .Lt10_fail
    la   a0, buf_out
    la   a1, vec_bs_new_exp
    li   a2, 37
    call mem_eq
    mv   a1, a0
    j    .Lt10_rep
.Lt10_fail:
    li   a1, 0
.Lt10_rep:
    la   a0, lbl_bsdiff_raw
    call report

    /* 11. mc_bsdiff_apply classic BSDIFF40 3-stream roundtrip */
    la   a0, vec_bs_old
    li   a1, 32
    la   a2, vec_bs40_patch
    la   t0, vec_bs40_patch_end
    sub  a3, t0, a2
    la   a4, buf_out
    li   a5, 1024
    call mc_bsdiff_apply
    li   t0, 37
    bne  a0, t0, .Lt11_fail
    la   a0, buf_out
    la   a1, vec_bs_new_exp
    li   a2, 37
    call mem_eq
    mv   a1, a0
    j    .Lt11_rep
.Lt11_fail:
    li   a1, 0
.Lt11_rep:
    la   a0, lbl_bsdiff40
    call report

    /* 12. mc_bsdiff_apply OOB reject */
    la   a0, vec_bs_old
    li   a1, 32
    la   a2, vec_bs_oob_patch
    li   a3, 24
    la   a4, buf_out
    li   a5, 1024
    call mc_bsdiff_apply
    slti a1, a0, 0
    la   a0, lbl_bsdiff_oob
    call report

/* ============================================================================
 * SECTION 2: release.S Tests (Ed25519 Signed MCFW v1 Envelopes)
 * ============================================================================ */

    /* Derive real Ed25519 keypairs for root, owner, stranger + SHA-256 fingerprints */
    la   a0, seed_root
    la   a1, prv_root
    la   a2, pub_root
    call mc_ed25519_from_seed
    la   a0, pub_root
    li   a1, 32
    la   a2, fp_root
    call mc_sha256

    la   a0, seed_owner
    la   a1, prv_owner
    la   a2, pub_owner
    call mc_ed25519_from_seed
    la   a0, pub_owner
    li   a1, 32
    la   a2, fp_owner
    call mc_sha256

    la   a0, seed_stranger
    la   a1, prv_stranger
    la   a2, pub_stranger
    call mc_ed25519_from_seed

    /* Set up ReleasePolicy: roots=[fp_root], owners=[], XIAO_C6, REPEATER, min_counter=41 */
    la   t0, buf_policy
    la   t1, fp_root
    sw   t1, 0(t0)
    li   t1, 1
    sw   t1, 4(t0)
    sw   zero, 8(t0)
    sw   zero, 12(t0)
    li   t1, MCRS_BOARD_XIAO_C6
    sb   t1, 16(t0)
    li   t1, MCRS_ROLE_REPEATER
    sb   t1, 17(t0)
    li   t1, 41
    sw   t1, 20(t0)

    /* 13. Valid Ed25519 signed MCFW v1 envelope (counter=42) */
    la   a0, buf_env
    li   a1, MCRS_BOARD_XIAO_C6
    li   a2, MCRS_ROLE_REPEATER
    li   a3, 42
    li   a4, 512
    la   a5, vec_esp_whole_sha
    call build_mcfw_manifest    /* returns mlen=58 */
    la   t0, buf_env
    li   t1, 1
    sb   t1, 58(t0)             /* n_sigs = 1 */
    la   a0, buf_env
    li   a1, 58
    li   a2, 59
    la   a3, prv_root
    la   a4, pub_root
    call sign_manifest_append

    la   a0, buf_env
    li   a1, 155                /* 58 + 1 + 96 */
    la   a2, buf_policy
    la   a3, buf_manifest
    call mc_release_verify_envelope
    bnez a0, .Lt13_fail
    la   t0, buf_manifest
    lw   t1, 4(t0)              /* counter */
    li   t2, 42
    bne  t1, t2, .Lt13_fail
    lw   t1, 8(t0)              /* image_len */
    li   t2, 512
    bne  t1, t2, .Lt13_fail
    li   a1, 1
    j    .Lt13_rep
.Lt13_fail:
    li   a1, 0
.Lt13_rep:
    la   a0, lbl_rel_valid
    call report

    /* 14. Owner key pinned: root-only fails (NOT_OWNER=15), root+owner succeeds (OK) */
    la   t0, buf_policy
    la   t1, fp_owner
    sw   t1, 8(t0)
    li   t1, 1
    sw   t1, 12(t0)

    la   a0, buf_env
    li   a1, 155
    la   a2, buf_policy
    la   a3, buf_manifest
    call mc_release_verify_envelope
    li   t0, OTA_ERR_NOT_OWNER
    bne  a0, t0, .Lt14_fail

    /* Add owner co-signature (n_sigs=2, total=251) */
    la   t0, buf_env
    li   t1, 2
    sb   t1, 58(t0)
    la   a0, buf_env
    li   a1, 58
    li   a2, 155                /* 59 + 96 */
    la   a3, prv_owner
    la   a4, pub_owner
    call sign_manifest_append

    la   a0, buf_env
    li   a1, 251                /* 58 + 1 + 2*96 */
    la   a2, buf_policy
    la   a3, buf_manifest
    call mc_release_verify_envelope
    seqz a1, a0
    j    .Lt14_rep
.Lt14_fail:
    li   a1, 0
.Lt14_rep:
    /* Clear pinned owner for subsequent tests */
    la   t0, buf_policy
    sw   zero, 8(t0)
    sw   zero, 12(t0)
    la   a0, lbl_rel_owner
    call report

    /* 15. Untrusted signer (stranger) -> OTA_ERR_UNTRUSTED (11) */
    la   t0, buf_env
    li   t1, 1
    sb   t1, 58(t0)
    la   a0, buf_env
    li   a1, 58
    li   a2, 59
    la   a3, prv_stranger
    la   a4, pub_stranger
    call sign_manifest_append

    la   a0, buf_env
    li   a1, 155
    la   a2, buf_policy
    la   a3, buf_manifest
    call mc_release_verify_envelope
    li   t0, OTA_ERR_UNTRUSTED
    sub  t0, a0, t0
    seqz a1, t0
    la   a0, lbl_rel_untrusted
    call report

    /* 16. Wrong board (HELTEC_V3) & wrong role (COMPANION) -> OTA_ERR_WRONG_TARGET (12) */
    la   a0, buf_env
    li   a1, MCRS_BOARD_HELTEC_V3
    li   a2, MCRS_ROLE_REPEATER
    li   a3, 42
    li   a4, 512
    la   a5, vec_esp_whole_sha
    call build_mcfw_manifest
    la   t0, buf_env
    li   t1, 1
    sb   t1, 58(t0)
    la   a0, buf_env
    li   a1, 58
    li   a2, 59
    la   a3, prv_root
    la   a4, pub_root
    call sign_manifest_append
    la   a0, buf_env
    li   a1, 155
    la   a2, buf_policy
    la   a3, buf_manifest
    call mc_release_verify_envelope
    li   t0, OTA_ERR_WRONG_TARGET
    bne  a0, t0, .Lt16_fail

    /* Wrong role (COMPANION) */
    la   a0, buf_env
    li   a1, MCRS_BOARD_XIAO_C6
    li   a2, MCRS_ROLE_COMPANION
    li   a3, 42
    li   a4, 512
    la   a5, vec_esp_whole_sha
    call build_mcfw_manifest
    la   t0, buf_env
    li   t1, 1
    sb   t1, 58(t0)
    la   a0, buf_env
    li   a1, 58
    li   a2, 59
    la   a3, prv_root
    la   a4, pub_root
    call sign_manifest_append
    la   a0, buf_env
    li   a1, 155
    la   a2, buf_policy
    la   a3, buf_manifest
    call mc_release_verify_envelope
    li   t0, OTA_ERR_WRONG_TARGET
    bne  a0, t0, .Lt16_fail
    li   a1, 1
    j    .Lt16_rep
.Lt16_fail:
    li   a1, 0
.Lt16_rep:
    la   a0, lbl_rel_target
    call report

    /* 17. Downgrade (counter=40 < 41 -> DOWNGRADE) & same counter (41 == 41 -> OK) */
    la   a0, buf_env
    li   a1, MCRS_BOARD_XIAO_C6
    li   a2, MCRS_ROLE_REPEATER
    li   a3, 40
    li   a4, 512
    la   a5, vec_esp_whole_sha
    call build_mcfw_manifest
    la   t0, buf_env
    li   t1, 1
    sb   t1, 58(t0)
    la   a0, buf_env
    li   a1, 58
    li   a2, 59
    la   a3, prv_root
    la   a4, pub_root
    call sign_manifest_append
    la   a0, buf_env
    li   a1, 155
    la   a2, buf_policy
    la   a3, buf_manifest
    call mc_release_verify_envelope
    li   t0, OTA_ERR_DOWNGRADE
    bne  a0, t0, .Lt17_fail

    /* Reinstall same counter=41 -> OK */
    la   a0, buf_env
    li   a1, MCRS_BOARD_XIAO_C6
    li   a2, MCRS_ROLE_REPEATER
    li   a3, 41
    li   a4, 512
    la   a5, vec_esp_whole_sha
    call build_mcfw_manifest
    la   t0, buf_env
    li   t1, 1
    sb   t1, 58(t0)
    la   a0, buf_env
    li   a1, 58
    li   a2, 59
    la   a3, prv_root
    la   a4, pub_root
    call sign_manifest_append
    la   a0, buf_env
    li   a1, 155
    la   a2, buf_policy
    la   a3, buf_manifest
    call mc_release_verify_envelope
    bnez a0, .Lt17_fail
    li   a1, 1
    j    .Lt17_rep
.Lt17_fail:
    li   a1, 0
.Lt17_rep:
    la   a0, lbl_rel_downgrade
    call report

    /* 18. Tampered manifest after signing -> OTA_ERR_UNTRUSTED (11) */
    la   t0, buf_env
    lbu  t1, 20(t0)             /* flip byte inside image_sha256 */
    xori t1, t1, 0x80
    sb   t1, 20(t0)
    la   a0, buf_env
    li   a1, 155
    la   a2, buf_policy
    la   a3, buf_manifest
    call mc_release_verify_envelope
    li   t0, OTA_ERR_UNTRUSTED
    sub  t0, a0, t0
    seqz a1, t0
    la   a0, lbl_rel_tampered
    call report

/* ============================================================================
 * SECTION 3: inplace.S Tests (MCIP v1 Planner, Power-Loss Resume & Rollback)
 * ============================================================================ */

    /* Synthesize 3-page (12288B) inp_old and modified inp_new */
    la   t0, inp_old
    la   t1, inp_new
    li   t2, 0
    li   t3, 12288
1:
    andi t4, t2, 0xFF
    srli t5, t2, 8
    xor  t4, t4, t5
    sb   t4, 0(t0)
    sb   t4, 0(t1)
    addi t0, t0, 1
    addi t1, t1, 1
    addi t2, t2, 1
    bltu t2, t3, 1b

    /* Modify bytes across pages 0, 1, 2 in inp_new */
    la   t1, inp_new
    li   t4, 0x5A
    sb   t4, 0(t1)
    sb   t4, 100(t1)
    li   t5, 4200
    add  t2, t1, t5
    sb   t4, 0(t2)
    sb   t4, 1(t2)
    li   t5, 9000
    add  t2, t1, t5
    li   t4, 0xA5
    sb   t4, 0(t2)
    sb   t4, 7(t2)

    /* 19. mc_inplace_build_plan + parse_header + SHA-256 + lowest + bad-from reject */
    la   a0, inp_old
    li   a1, 12288
    la   a2, inp_new
    li   a3, 12288
    li   a4, 4096               /* shift = 4096 */
    la   a5, inp_plan
    li   a6, 20480
    call mc_inplace_build_plan
    /* Plan should be compact: 4096 hdr + ~4099 page0 + ~40 pages1..2 < 9000 */
    li   t0, 4096
    bleu a0, t0, .Lt19_fail
    li   t0, 9000
    bgtu a0, t0, .Lt19_fail
    mv   t6, a0                 /* save plan_len in buf_tmp[0..3] */
    la   t0, buf_tmp
    sw   t6, 0(t0)

    la   a0, inp_plan
    li   a1, 4096
    la   a2, inp_hdr
    call mc_inplace_parse_header
    beqz a0, .Lt19_fail

    /* Verify header SHA-256 == mc_sha256(inp_new, 12288) */
    la   a0, inp_new
    li   a1, 12288
    la   a2, buf_sha
    call mc_sha256
    la   a0, inp_hdr
    addi a0, a0, 20
    la   a1, buf_sha
    li   a2, 32
    call mem_eq
    beqz a0, .Lt19_fail

    /* Check mc_inplace_lowest(0)==0xFFFFFFFF, (1)==4096, (2)==8192 */
    la   a0, inp_hdr
    li   a1, 0
    call mc_inplace_lowest
    li   t0, -1
    bne  a0, t0, .Lt19_fail
    la   a0, inp_hdr
    li   a1, 1
    call mc_inplace_lowest
    li   t0, 4096
    bne  a0, t0, .Lt19_fail
    la   a0, inp_hdr
    li   a1, 2
    call mc_inplace_lowest
    li   t0, 8192
    bne  a0, t0, .Lt19_fail

    /* Verify mc_inplace_make_page rejects COPY with from=0 on page 2 (below lowest=8192) */
    la   t0, buf_tmp
    li   t1, INPLACE_OP_COPY
    sb   t1, 16(t0)
    sb   zero, 17(t0); sb zero, 18(t0); sb zero, 19(t0); sb zero, 20(t0) /* from=0 */
    li   t1, 0x00; sb t1, 21(t0)
    li   t1, 0x10; sb t1, 22(t0) /* len=4096 */
    li   t1, 0x80; sb t1, 23(t0)
    li   t1, 0x20; sb t1, 24(t0) /* varint 4096 */
    sb   zero, 25(t0)            /* varint 0 */
    la   a0, inp_hdr
    li   a1, 2
    la   a2, buf_tmp
    addi a2, a2, 16
    li   a3, 10
    la   a4, dummy_read_cb
    li   a5, 0
    la   a6, inp_page_tmp
    call mc_inplace_make_page
    bnez a0, .Lt19_fail
    li   a1, 1
    j    .Lt19_rep
.Lt19_fail:
    li   a1, 0
.Lt19_rep:
    la   a0, lbl_inp_plan
    call report

    /* 20. mc_inplace_install_step full install (app=0x0000, plan=0x6000, req=0xE000) */
    la   a0, flash_sim
    la   a1, inp_old
    li   a2, 12288
    call mem_cpy

    la   a0, flash_sim
    li   t0, 0x6000
    add  a0, a0, t0
    la   a1, inp_plan
    la   t1, buf_tmp
    lw   a2, 0(t1)              /* plan_len */
    call mem_cpy

    la   a0, flash_sim
    li   t0, 0xE000
    add  a0, a0, t0
    li   a1, 0                  /* plan_at = 0 */
    la   t1, buf_tmp
    lw   a2, 0(t1)              /* plan_len */
    li   a3, 12288              /* old_len */
    call write_ip_req

    la   a0, flash_sim
    li   a1, 65536
    li   a2, 0                  /* app_off */
    li   a3, 0x6000             /* plan_off */
    li   a4, 0xE000             /* req_off */
    call mc_inplace_install_step
    beqz a0, .Lt20_fail

    /* Verify flash_sim[0..12288] == inp_new */
    la   a0, flash_sim
    la   a1, inp_new
    li   a2, 12288
    call mem_eq
    beqz a0, .Lt20_fail

    /* Verify all 6 step log words at req_off + 32 are zeroed */
    la   t0, flash_sim
    li   t1, (0xE000 + 32)
    add  t0, t0, t1
    li   t2, 6
1:
    lw   t3, 0(t0)
    bnez t3, .Lt20_fail
    addi t0, t0, 4
    addi t2, t2, -1
    bnez t2, 1b
    li   a1, 1
    j    .Lt20_rep
.Lt20_fail:
    li   a1, 0
.Lt20_rep:
    la   a0, lbl_inp_install
    call report

    /* 21. Simulated power-loss resume (cut during shift step 1 + cut during page write step 4!) */
    /* Part A: Reset flash to inp_old, manually complete step 0 (old page 2 -> off 12288),
     * log[0]=0, corrupt unlogged dest of step 1 (off 8192) with 0xAA, then resume! */
    la   a0, flash_sim
    la   a1, inp_old
    li   a2, 12288
    call mem_cpy
    la   a0, flash_sim
    li   t0, 12288
    add  a0, a0, t0             /* dst = app + shift + 2*4096 = 12288 */
    la   a1, inp_old
    li   t0, 8192
    add  a1, a1, t0             /* src = old page 2 */
    li   a2, 4096
    call mem_cpy
    /* Corrupt target of step 1 (app + shift + 1*4096 = 8192) simulating half-written page */
    la   t0, flash_sim
    li   t1, 8192
    add  t0, t0, t1
    li   t2, 0xAA
    sb   t2, 0(t0)
    sb   t2, 200(t0)
    /* Reset request page and mark step 0 logged (0) */
    la   a0, flash_sim
    li   t0, 0xE000
    add  a0, a0, t0
    li   a1, 0
    la   t1, buf_tmp
    lw   a2, 0(t1)
    li   a3, 12288
    call write_ip_req
    la   t0, flash_sim
    li   t1, (0xE000 + 32)
    add  t0, t0, t1
    sw   zero, 0(t0)            /* step 0 logged */

    /* Resume! */
    la   a0, flash_sim
    li   a1, 65536
    li   a2, 0
    li   a3, 0x6000
    li   a4, 0xE000
    call mc_inplace_install_step
    beqz a0, .Lt21_fail
    la   a0, flash_sim
    la   a1, inp_new
    li   a2, 12288
    call mem_eq
    beqz a0, .Lt21_fail

    /* Part B: Simulate power cut after step 3 (all shifts + new page 1 done):
     * corrupt new page 2 (off 8192) and new page 0 (off 0), leave shifted old page 2 intact at off 12288,
     * mark steps 0..3 logged and steps 4..5 unlogged (0xFFFFFFFF), then resume! */
    la   t0, flash_sim
    li   t2, 0xCC
    sb   t2, 0(t0)
    li   t1, 8192
    add  t3, t0, t1
    sb   t2, 0(t3)
    sb   t2, 500(t3)
    li   t1, (0xE000 + 32)
    add  t0, t0, t1
    li   t2, -1
    sw   t2, 16(t0)             /* step 4 unlogged */
    sw   t2, 20(t0)             /* step 5 unlogged */

    la   a0, flash_sim
    li   a1, 65536
    li   a2, 0
    li   a3, 0x6000
    li   a4, 0xE000
    call mc_inplace_install_step
    beqz a0, .Lt21_fail
    la   a0, flash_sim
    la   a1, inp_new
    li   a2, 12288
    call mem_eq
    mv   a1, a0
    j    .Lt21_rep
.Lt21_fail:
    li   a1, 0
.Lt21_rep:
    la   a0, lbl_inp_resume
    call report

    /* 22. Rollback via mc_inplace_reverse_plan + mc_inplace_install_step (+ bad complement reject) */
    la   a0, inp_old
    li   a1, 12288
    la   a2, inp_new
    li   a3, 12288
    li   a4, 4096
    la   a5, inp_rev
    li   a6, 20480
    call mc_inplace_reverse_plan
    li   t0, 4096
    bleu a0, t0, .Lt22_fail
    la   t1, buf_tmp
    sw   a0, 4(t1)              /* save rev_len */

    /* Copy reverse plan into flash_sim + 0x6000 (flash_sim[0..12288] currently holds inp_new!) */
    la   a0, flash_sim
    li   t0, 0x6000
    add  a0, a0, t0
    la   a1, inp_rev
    la   t1, buf_tmp
    lw   a2, 4(t1)
    call mem_cpy

    /* First verify corrupted complement in MCRS-IP1 request is rejected */
    la   a0, flash_sim
    li   t0, 0xE000
    add  a0, a0, t0
    li   a1, 0
    la   t1, buf_tmp
    lw   a2, 4(t1)
    li   a3, 12288
    call write_ip_req
    la   t0, flash_sim
    li   t1, (0xE000 + 12)      /* flip ~plan_at */
    add  t0, t0, t1
    lw   t2, 0(t0)
    xori t2, t2, 1
    sw   t2, 0(t0)
    la   a0, flash_sim
    li   a1, 65536
    li   a2, 0
    li   a3, 0x6000
    li   a4, 0xE000
    call mc_inplace_install_step
    bnez a0, .Lt22_fail         /* MUST reject bad complement! */

    /* Fix complement and execute rollback */
    la   t0, flash_sim
    li   t1, (0xE000 + 12)
    add  t0, t0, t1
    lw   t2, 0(t0)
    xori t2, t2, 1
    sw   t2, 0(t0)
    la   a0, flash_sim
    li   a1, 65536
    li   a2, 0
    li   a3, 0x6000
    li   a4, 0xE000
    call mc_inplace_install_step
    beqz a0, .Lt22_fail

    /* Verify flash_sim[0..12288] restored to inp_old byte-for-byte! */
    la   a0, flash_sim
    la   a1, inp_old
    li   a2, 12288
    call mem_eq
    mv   a1, a0
    j    .Lt22_rep
.Lt22_fail:
    li   a1, 0
.Lt22_rep:
    la   a0, lbl_inp_rollback
    call report

/* ============================================================================
 * SECTION 4: ota.S Tests (Full OTA Session, #25, #47, Delta/nRF, #29, #40)
 * ============================================================================ */

    /* Decompress vec_esp_zlib into esp_img_plain so we can compare final flashed image */
    la   a0, vec_esp_zlib
    li   a1, 319
    la   a2, esp_img_plain
    li   a3, 512
    call mc_zlib_decompress

    /* Initialize mock_ctx for ESP32-C6 (16 KiB slot, fail_no_rollback=1!) */
    la   t0, mock_ctx
    li   t1, 16384
    sw   t1, 0(t0)              /* cap */
    sw   zero, 4(t0)            /* run_cap */
    li   t1, 1
    sw   t1, 8(t0)              /* fail_no_rollback = 1 (#25 test!) */
    sw   zero, 12(t0)           /* activated = 0 */
    sw   zero, 16(t0)
    sw   zero, 20(t0)
    la   t1, mock_slot_mem
    sw   t1, 24(t0)
    la   t1, mock_run_mem
    sw   t1, 28(t0)

    la   a0, ota_sess
    la   a1, vt_esp32c6
    la   a2, mock_ctx
    call mc_ota_init

    /* Pin fp_root in ota_sess.policy (offset +128) */
    la   t0, ota_sess
    la   t1, fp_root
    sw   t1, 128(t0)            /* policy.roots */
    li   t1, 1
    sw   t1, 132(t0)            /* policy.num_roots = 1 */
    li   t1, MCRS_BOARD_XIAO_C6
    sb   t1, 144(t0)
    li   t1, MCRS_ROLE_REPEATER
    sb   t1, 145(t0)
    li   t1, 10
    sw   t1, 148(t0)            /* min_counter = 10 */

    /* 23. OTA_INFO (0xF5) + BEGIN before MANIFEST rejected with OTA_ERR_UNSIGNED (10) */
    la   a0, ota_sess
    li   a1, REQ_TYPE_OTA_INFO
    la   a2, ota_req_buf
    li   a3, 0
    la   a4, ota_rsp_buf
    li   a5, 256
    call mc_ota_handle_req
    li   t0, 20
    bltu a0, t0, .Lt23_fail
    la   t1, ota_rsp_buf
    lbu  t2, 0(t1)
    li   t3, 1
    bne  t2, t3, .Lt23_fail     /* has_target == 1 */
    /* Check last 8 bytes: board(3), role(1), min_counter(10 LE), nroots(1), nowners(0) */
    add  t2, t1, a0
    lbu  t3, -8(t2)
    li   t4, MCRS_BOARD_XIAO_C6
    bne  t3, t4, .Lt23_fail
    lbu  t3, -2(t2)
    li   t4, 1
    bne  t3, t4, .Lt23_fail     /* num_roots == 1 */

    /* Prepare BEGIN(ZLIB|CRC32) for vec_esp_zlib (size=319, raw=512, chunk=100) */
    la   t0, ota_req_buf
    li   t1, 319
    sw   t1, 0(t0)              /* size = 319 */
    addi a0, t0, 4
    la   a1, vec_esp_whole_sha
    li   a2, 32
    call mem_cpy
    la   t0, ota_req_buf
    li   t1, 100
    sb   t1, 36(t0)
    sb   zero, 37(t0)           /* chunk_size = 100 (4 chunks: 100,100,100,19) */
    li   t1, (OTA_FLAG_ZLIB | OTA_FLAG_CRC32)
    sb   t1, 38(t0)
    li   t1, 512
    sb   t1, 39(t0); srli t2, t1, 8; sb t2, 40(t0); sb zero, 41(t0); sb zero, 42(t0)

    /* Send BEGIN before MANIFEST -> MUST return OTA_ERR_UNSIGNED (10) */
    la   a0, ota_sess
    li   a1, REQ_TYPE_OTA_BEGIN
    la   a2, ota_req_buf
    li   a3, 43
    la   a4, ota_rsp_buf
    li   a5, 256
    call mc_ota_handle_req
    li   t0, 3
    bne  a0, t0, .Lt23_fail
    la   t0, ota_rsp_buf
    lbu  t1, 0(t0)
    li   t2, OTA_ERR_UNSIGNED
    bne  t1, t2, .Lt23_fail
    li   a1, 1
    j    .Lt23_rep
.Lt23_fail:
    li   a1, 0
.Lt23_rep:
    la   a0, lbl_ota_info_uns
    call report

    /* 24. Full ESP32-C6 OTA flow:
     * MANIFEST (2 pieces) -> BEGIN(ZLIB|CRC32) -> out-of-order DATA + bad CRC32 + dup
     * -> STATUS missing check -> COMMIT NoRollbackSpace (#25) + ownership (#47)
     * -> COMMIT(allow_no_rollback=1) -> Installed lock! */

    /* Build signed envelope for esp_img (counter=11, image_len=512, sha=vec_esp_whole_sha) */
    la   a0, buf_env
    li   a1, MCRS_BOARD_XIAO_C6
    li   a2, MCRS_ROLE_REPEATER
    li   a3, 11
    li   a4, 512
    la   a5, vec_esp_whole_sha
    call build_mcfw_manifest
    la   t0, buf_env
    li   t1, 1
    sb   t1, 58(t0)
    la   a0, buf_env
    li   a1, 58
    li   a2, 59
    la   a3, prv_root
    la   a4, pub_root
    call sign_manifest_append   /* total env = 155 bytes */

    /* Send MANIFEST piece 1: off=0, total=155, len=100 */
    la   t0, ota_req_buf
    sb   zero, 0(t0); sb zero, 1(t0)    /* off = 0 */
    li   t1, 155
    sb   t1, 2(t0); sb zero, 3(t0)      /* total = 155 */
    li   t1, 100
    sb   t1, 4(t0)                      /* len = 100 */
    addi a0, t0, 5
    la   a1, buf_env
    li   a2, 100
    call mem_cpy
    la   a0, ota_sess
    li   a1, REQ_TYPE_OTA_MANIFEST
    la   a2, ota_req_buf
    li   a3, 105
    la   a4, ota_rsp_buf
    li   a5, 256
    call mc_ota_handle_req
    la   t0, ota_rsp_buf
    lbu  t1, 0(t0)
    bnez t1, .Lt24_fail

    /* Send MANIFEST piece 2: off=100, total=155, len=55 */
    la   t0, ota_req_buf
    li   t1, 100; sb t1, 0(t0); sb zero, 1(t0)
    li   t1, 155; sb t1, 2(t0); sb zero, 3(t0)
    li   t1, 55;  sb t1, 4(t0)
    addi a0, t0, 5
    la   a1, buf_env
    addi a1, a1, 100
    li   a2, 55
    call mem_cpy
    la   a0, ota_sess
    li   a1, REQ_TYPE_OTA_MANIFEST
    la   a2, ota_req_buf
    li   a3, 60
    la   a4, ota_rsp_buf
    li   a5, 256
    call mc_ota_handle_req
    la   t0, ota_rsp_buf
    lbu  t1, 0(t0)
    bnez t1, .Lt24_fail

    /* Now send BEGIN(ZLIB|CRC32): size=319, raw=512, chunk=100 -> total_chunks=4 */
    la   t0, ota_req_buf
    li   t1, 319
    sw   t1, 0(t0)
    addi a0, t0, 4
    la   a1, vec_esp_whole_sha
    li   a2, 32
    call mem_cpy
    la   t0, ota_req_buf
    li   t1, 100; sb t1, 36(t0); sb zero, 37(t0)
    li   t1, (OTA_FLAG_ZLIB | OTA_FLAG_CRC32); sb t1, 38(t0)
    li   t1, 512
    sb   t1, 39(t0); srli t2, t1, 8; sb t2, 40(t0); sb zero, 41(t0); sb zero, 42(t0)

    la   a0, ota_sess
    li   a1, REQ_TYPE_OTA_BEGIN
    la   a2, ota_req_buf
    li   a3, 43
    la   a4, ota_rsp_buf
    li   a5, 256
    call mc_ota_handle_req
    la   t0, ota_rsp_buf
    lbu  t1, 0(t0)
    bnez t1, .Lt24_fail
    lbu  t1, 1(t0)
    li   t2, 4
    bne  t1, t2, .Lt24_fail     /* total_chunks == 4 */

    /* Record session_gen right after BEGIN for ownership check (#47) */
    la   t0, ota_sess
    lw   t1, 16(t0)             /* session_gen */
    la   t2, buf_tmp
    sw   t1, 8(t2)

    /* Send chunks OUT OF ORDER:
     *   1) chunk 3 (len=19, valid CRC32)
     *   2) chunk 1 (len=100, valid CRC32)
     *   3) chunk 0 (len=100, CORRUPT CRC32 -> must be silently dropped!)
     */
    /* chunk 3 (off 300, len 19) */
    li   a0, 3
    la   a1, vec_esp_zlib
    addi a1, a1, 300
    li   a2, 19
    li   a3, 0                  /* flip_crc = 0 */
    call send_ota_data_crc

    /* chunk 1 (off 100, len 100) */
    li   a0, 1
    la   a1, vec_esp_zlib
    addi a1, a1, 100
    li   a2, 100
    li   a3, 0
    call send_ota_data_crc

    /* chunk 0 with CORRUPT CRC32 */
    li   a0, 0
    la   a1, vec_esp_zlib
    li   a2, 100
    li   a3, 1                  /* flip_crc = 1 */
    call send_ota_data_crc

    /* Poll STATUS (from=0): expect received=2, total=4, n=2, missing=[0, 2] */
    la   t0, ota_req_buf
    sb   zero, 0(t0); sb zero, 1(t0)
    la   a0, ota_sess
    li   a1, REQ_TYPE_OTA_STATUS
    la   a2, ota_req_buf
    li   a3, 2
    la   a4, ota_rsp_buf
    li   a5, 256
    call mc_ota_handle_req
    li   t0, 10                 /* 6 + 2*2 */
    bne  a0, t0, .Lt24_fail
    la   t0, ota_rsp_buf
    lbu  t1, 0(t0); bnez t1, .Lt24_fail
    lbu  t1, 1(t0); li t2, 2; bne t1, t2, .Lt24_fail /* received=2 */
    lbu  t1, 3(t0); li t2, 4; bne t1, t2, .Lt24_fail /* total=4 */
    lbu  t1, 5(t0); li t2, 2; bne t1, t2, .Lt24_fail /* n=2 */
    lbu  t1, 6(t0); bnez t1, .Lt24_fail              /* missing[0]=0 */
    lbu  t1, 8(t0); li t2, 2; bne t1, t2, .Lt24_fail /* missing[1]=2 */

    /* COMMIT while incomplete -> OTA_ERR_INCOMPLETE (6) */
    la   a0, ota_sess
    li   a1, REQ_TYPE_OTA_COMMIT
    la   a2, ota_req_buf
    li   a3, 0
    la   a4, ota_rsp_buf
    li   a5, 256
    call mc_ota_handle_req
    la   t0, ota_rsp_buf
    lbu  t1, 0(t0)
    li   t2, OTA_ERR_INCOMPLETE
    bne  t1, t2, .Lt24_fail

    /* Send missing chunks 2 & 0 (valid CRC32) + duplicate chunk 1 */
    li   a0, 2
    la   a1, vec_esp_zlib
    addi a1, a1, 200
    li   a2, 100
    li   a3, 0
    call send_ota_data_crc

    li   a0, 0
    la   a1, vec_esp_zlib
    li   a2, 100
    li   a3, 0
    call send_ota_data_crc

    li   a0, 1
    la   a1, vec_esp_zlib
    addi a1, a1, 100
    li   a2, 100
    li   a3, 0
    call send_ota_data_crc      /* duplicate: received_count must remain 4 */

    /* COMMIT without ALLOW_NO_ROLLBACK -> OTA_ERR_NO_ROLLBACK_SPACE (15) (#25)
     * AND session MUST stay active with SAME session_gen (#47)! */
    la   a0, ota_sess
    li   a1, REQ_TYPE_OTA_COMMIT
    la   a2, ota_req_buf
    li   a3, 0
    la   a4, ota_rsp_buf
    li   a5, 256
    call mc_ota_handle_req
    la   t0, ota_rsp_buf
    lbu  t1, 0(t0)
    li   t2, OTA_ERR_NO_ROLLBACK_SPACE
    bne  t1, t2, .Lt24_fail

    la   t0, ota_sess
    lw   t1, 8(t0)              /* active MUST still be 1 */
    beqz t1, .Lt24_fail
    lw   t1, 16(t0)             /* session_gen MUST be unchanged (#47) */
    la   t2, buf_tmp
    lw   t2, 8(t2)
    bne  t1, t2, .Lt24_fail
    lw   t1, 12(t0)             /* committed MUST still be 0 */
    bnez t1, .Lt24_fail

    /* Now confirm COMMIT with OTA_COMMIT_ALLOW_NO_ROLLBACK (1) -> OTA_ERR_OK (0)! */
    la   t0, ota_req_buf
    li   t1, OTA_COMMIT_ALLOW_NO_ROLLBACK
    sb   t1, 0(t0)
    la   a0, ota_sess
    li   a1, REQ_TYPE_OTA_COMMIT
    la   a2, ota_req_buf
    li   a3, 1
    la   a4, ota_rsp_buf
    li   a5, 256
    call mc_ota_handle_req
    la   t0, ota_rsp_buf
    lbu  t1, 0(t0)
    bnez t1, .Lt24_fail

    /* Verify activated, active==0, committed==1, session_gen incremented, slot 0 == esp_img_plain */
    la   t0, mock_ctx
    lw   t1, 12(t0)
    beqz t1, .Lt24_fail
    la   t0, ota_sess
    lw   t1, 8(t0)
    bnez t1, .Lt24_fail
    lw   t1, 12(t0)
    beqz t1, .Lt24_fail
    lw   t1, 16(t0)
    la   t2, buf_tmp
    lw   t2, 8(t2)
    beq  t1, t2, .Lt24_fail     /* session_gen must bump on commit completion */

    la   a0, mock_slot_mem
    la   a1, esp_img_plain
    li   a2, 512
    call mem_eq
    beqz a0, .Lt24_fail

    /* Verify post-commit lock: BEGIN returns OTA_ERR_INSTALLED (17) */
    la   a0, ota_sess
    li   a1, REQ_TYPE_OTA_BEGIN
    la   a2, ota_req_buf
    li   a3, 43
    la   a4, ota_rsp_buf
    li   a5, 256
    call mc_ota_handle_req
    la   t0, ota_rsp_buf
    lbu  t1, 0(t0)
    li   t2, 17                 /* OTA_ERR_INSTALLED */
    bne  t1, t2, .Lt24_fail
    li   a1, 1
    j    .Lt24_rep
.Lt24_fail:
    li   a1, 0
.Lt24_rep:
    la   a0, lbl_ota_esp_sess
    call report

    /* 25. nRF52 DELTA (ZLIB|DELTA) + MCRS-NRF trailer + BaseMismatch check */
    /* Build 256B nRF52 running base image in mock_run_mem (exact formula from Python generator) */
    la   t0, mock_run_mem
    li   t1, 0
    li   t2, 192
1:
    li   t3, 17
    mul  t3, t1, t3
    addi t3, t3, 5
    sb   t3, 0(t0)
    addi t0, t0, 1
    addi t1, t1, 1
    bltu t1, t2, 1b
    /* Append 64B MCRS-NRF trailer at mock_run_mem + 192 */
    la   a0, mock_run_mem
    addi a0, a0, 192
    la   a1, str_mcrs_nrf
    li   a2, 8
    call mem_cpy
    la   t0, mock_run_mem
    li   t1, 192
    sw   t1, 200(t0)            /* app_len = 192 */
    li   t1, 0x26000
    sw   t1, 204(t0)            /* load_addr */
    li   t1, OTA_NRF_CHIP_NRF52840
    sw   t1, 208(t0)            /* chip */
    sw   zero, 212(t0)
    sw   zero, 216(t0)
    sw   zero, 220(t0)
    la   a0, mock_run_mem
    li   a1, 192
    la   a2, mock_run_mem
    addi a2, a2, 224
    call mc_sha256

    /* Setup mock_ctx for nRF52 (run_cap=256, fail_no_rollback=0) */
    la   t0, mock_ctx
    li   t1, 16384
    sw   t1, 0(t0)
    li   t1, 256
    sw   t1, 4(t0)              /* run_cap = 256 */
    sw   zero, 8(t0)            /* fail_no_rollback = 0 */
    sw   zero, 12(t0)           /* activated = 0 */

    la   a0, ota_sess
    la   a1, vt_nrf52
    la   a2, mock_ctx
    call mc_ota_init            /* no pinned roots -> unsigned allowed */

    /* First verify wrong base_sha256 -> OTA_ERR_BASE_MISMATCH (9) */
    la   t0, ota_req_buf
    li   t1, 66                 /* patch_zlib len */
    sw   t1, 0(t0)
    addi a0, t0, 4
    la   a1, vec_nrf_new_sha
    li   a2, 32
    call mem_cpy
    la   t0, ota_req_buf
    li   t1, 68; sb t1, 36(t0); sb zero, 37(t0) /* chunk_size = 68 */
    li   t1, (OTA_FLAG_ZLIB | OTA_FLAG_DELTA); sb t1, 38(t0)
    li   t1, 256
    sb   t1, 39(t0); srli t2, t1, 8; sb t2, 40(t0); sb zero, 41(t0); sb zero, 42(t0) /* raw=256 */
    sb   t1, 43(t0); srli t2, t1, 8; sb t2, 44(t0); sb zero, 45(t0); sb zero, 46(t0) /* base=256 */
    addi a0, t0, 47
    la   a1, vec_nrf_old_sha
    li   a2, 32
    call mem_cpy
    la   t0, ota_req_buf
    lbu  t1, 47(t0)
    xori t1, t1, 0xFF           /* corrupt base_sha */
    sb   t1, 47(t0)

    la   a0, ota_sess
    li   a1, REQ_TYPE_OTA_BEGIN
    la   a2, ota_req_buf
    li   a3, 79
    la   a4, ota_rsp_buf
    li   a5, 256
    call mc_ota_handle_req
    la   t0, ota_rsp_buf
    lbu  t1, 0(t0)
    li   t2, OTA_ERR_BASE_MISMATCH
    bne  t1, t2, .Lt25_fail

    /* Fix base_sha -> BEGIN succeeds, send single 66B chunk, COMMIT succeeds! */
    la   t0, ota_req_buf
    lbu  t1, 47(t0)
    xori t1, t1, 0xFF
    sb   t1, 47(t0)
    la   a0, ota_sess
    li   a1, REQ_TYPE_OTA_BEGIN
    la   a2, ota_req_buf
    li   a3, 79
    la   a4, ota_rsp_buf
    li   a5, 256
    call mc_ota_handle_req
    la   t0, ota_rsp_buf
    lbu  t1, 0(t0)
    bnez t1, .Lt25_fail

    /* Send DATA chunk 0 (66B, no CRC flag) */
    la   t0, ota_req_buf
    sb   zero, 0(t0); sb zero, 1(t0)
    addi a0, t0, 2
    la   a1, vec_nrf_patch_zlib
    li   a2, 66
    call mem_cpy
    la   a0, ota_sess
    li   a1, REQ_TYPE_OTA_DATA
    la   a2, ota_req_buf
    li   a3, 68
    la   a4, ota_rsp_buf
    li   a5, 256
    call mc_ota_handle_req

    la   a0, ota_sess
    li   a1, REQ_TYPE_OTA_COMMIT
    la   a2, ota_req_buf
    li   a3, 0
    la   a4, ota_rsp_buf
    li   a5, 256
    call mc_ota_handle_req
    la   t0, ota_rsp_buf
    lbu  t1, 0(t0)
    bnez t1, .Lt25_fail

    /* Verify "MC-ASM!!" landed at mock_slot_mem + 100 and activated == 1 */
    la   t0, mock_slot_mem
    lbu  t1, 100(t0); li t2, 'M'; bne t1, t2, .Lt25_fail
    lbu  t1, 101(t0); li t2, 'C'; bne t1, t2, .Lt25_fail
    lbu  t1, 107(t0); li t2, '!'; bne t1, t2, .Lt25_fail
    la   t0, mock_ctx
    lw   t1, 12(t0)
    beqz t1, .Lt25_fail
    li   a1, 1
    j    .Lt25_rep
.Lt25_fail:
    li   a1, 0
.Lt25_rep:
    la   a0, lbl_ota_nrf_delta
    call report

    /* 26. Reject wrong ESP chip_id (ESP32-S3 0x0009 on ESP32-C6 0x000D target) */
    la   a0, buf_out
    la   a1, esp_img_plain
    li   a2, 512
    call mem_cpy
    la   t0, buf_out
    li   t1, OTA_ESP_CHIP_ESP32S3
    sb   t1, 12(t0)             /* chip_id = 0x0009 instead of 0x000D */
    la   a0, buf_out
    li   a1, 480
    la   a2, buf_out
    addi a2, a2, 480
    call mc_sha256              /* valid appended body SHA-256 */
    la   a0, buf_out
    li   a1, 512
    la   a2, buf_sha
    call mc_sha256              /* valid whole SHA-256 */

    la   t0, mock_ctx
    sw   zero, 8(t0)
    sw   zero, 12(t0)
    la   a0, ota_sess
    la   a1, vt_esp32c6
    la   a2, mock_ctx
    call mc_ota_init

    la   t0, ota_req_buf
    li   t1, 512; sw t1, 0(t0)
    addi a0, t0, 4
    la   a1, buf_sha
    li   a2, 32
    call mem_cpy
    la   t0, ota_req_buf
    li   t1, 256; sb t1, 36(t0); srli t2, t1, 8; sb t2, 37(t0)
    sb   zero, 38(t0)           /* raw */
    la   a0, ota_sess
    li   a1, REQ_TYPE_OTA_BEGIN
    la   a2, ota_req_buf
    li   a3, 39
    la   a4, ota_rsp_buf
    li   a5, 256
    call mc_ota_handle_req

    /* Send 2 raw chunks of 256B -> wait: ota_req_buf is 256B, let's use chunk_size=128 (4 chunks)! */
    la   t0, ota_req_buf
    li   t1, 128; sb t1, 36(t0); sb zero, 37(t0)
    la   a0, ota_sess
    li   a1, REQ_TYPE_OTA_BEGIN
    la   a2, ota_req_buf
    li   a3, 39
    la   a4, ota_rsp_buf
    li   a5, 256
    call mc_ota_handle_req

    la   t0, buf_tmp
    sw   zero, 16(t0)
.Lt26_send:
    la   t0, buf_tmp
    lw   t2, 16(t0)
    la   t0, ota_req_buf
    sb   t2, 0(t0); sb zero, 1(t0)
    addi a0, t0, 2
    la   a1, buf_out
    slli t1, t2, 7
    add  a1, a1, t1
    li   a2, 128
    call mem_cpy
    la   a0, ota_sess
    li   a1, REQ_TYPE_OTA_DATA
    la   a2, ota_req_buf
    li   a3, 130
    la   a4, ota_rsp_buf
    li   a5, 256
    call mc_ota_handle_req
    la   t0, buf_tmp
    lw   t2, 16(t0)
    addi t2, t2, 1
    sw   t2, 16(t0)
    li   t0, 4
    bltu t2, t0, .Lt26_send

    la   a0, ota_sess
    li   a1, REQ_TYPE_OTA_COMMIT
    la   a2, ota_req_buf
    li   a3, 0
    la   a4, ota_rsp_buf
    li   a5, 256
    call mc_ota_handle_req
    la   t0, ota_rsp_buf
    lbu  t1, 0(t0)
    li   t2, OTA_ERR_BAD_IMAGE
    sub  t1, t1, t2
    seqz a1, t1
    la   a0, lbl_ota_wrong_chip
    call report

    /* 27. mc_fwstate_boot_trial / mc_fwstate_confirm (ESP32 3-boot rollback FSM #29) */
    la   t0, fw_state_buf
    li   t1, 0xFF; sb t1, 0(t0) /* NO_TRIAL */
    sb   zero, 1(t0); sb zero, 2(t0); sb zero, 3(t0)
    sw   zero, 4(t0); sw zero, 8(t0); sw zero, 12(t0)

    /* Normal boot -> 0 */
    la   a0, fw_state_buf
    call mc_fwstate_boot_trial
    bnez a0, .Lt27_fail

    /* Start trial on slot 1 (prev=0, boots=0, booted=1) */
    la   t0, fw_state_buf
    li   t1, 1; sb t1, 0(t0); sb zero, 1(t0); sb zero, 2(t0); sb t1, 3(t0)

    /* Boot 1 -> 1 (boots=1), Boot 2 -> 1 (boots=2), Boot 3 -> 1 (boots=3) */
    la   a0, fw_state_buf; call mc_fwstate_boot_trial
    li   t0, 1; bne a0, t0, .Lt27_fail
    la   a0, fw_state_buf; call mc_fwstate_boot_trial
    li   t0, 1; bne a0, t0, .Lt27_fail
    la   a0, fw_state_buf; call mc_fwstate_boot_trial
    li   t0, 1; bne a0, t0, .Lt27_fail

    /* Boot 4 -> 2 (rollback_triggered!), boots=0xFF, write_locked=1 */
    la   a0, fw_state_buf; call mc_fwstate_boot_trial
    li   t0, 2; bne a0, t0, .Lt27_fail
    la   t0, fw_state_buf
    lw   t1, 8(t0); beqz t1, .Lt27_fail /* write_locked == 1 */

    /* Confirm during ROLLBACK_PENDING must be ignored (#29) */
    la   a0, fw_state_buf; call mc_fwstate_confirm
    la   t0, fw_state_buf
    lbu  t1, 0(t0); li t2, 1; bne t1, t2, .Lt27_fail /* trial_slot still 1 */

    /* ROLLBACK_SELECTED (0xFE) returning to slot 1 -> 0 (RollbackRejected=5, no loop #29!) */
    li   t1, 0xFE; sb t1, 2(t0)
    la   a0, fw_state_buf; call mc_fwstate_boot_trial
    bnez a0, .Lt27_fail
    la   t0, fw_state_buf
    lw   t1, 12(t0); li t2, 5; bne t1, t2, .Lt27_fail

    /* Boot into prev_slot (0) -> clears trial, RolledBack=4, returns 0 */
    sb   zero, 3(t0)
    la   a0, fw_state_buf; call mc_fwstate_boot_trial
    bnez a0, .Lt27_fail
    la   t0, fw_state_buf
    lbu  t1, 0(t0); li t2, 0xFF; bne t1, t2, .Lt27_fail
    lw   t1, 12(t0); li t2, 4; bne t1, t2, .Lt27_fail

    /* Healthy trial boot 1 -> mc_fwstate_confirm -> next boot returns 0 (Normal) */
    li   t1, 1; sb t1, 0(t0); sb zero, 1(t0); sb zero, 2(t0); sb t1, 3(t0)
    la   a0, fw_state_buf; call mc_fwstate_boot_trial
    li   t0, 1; bne a0, t0, .Lt27_fail
    la   a0, fw_state_buf; call mc_fwstate_confirm
    la   a0, fw_state_buf; call mc_fwstate_boot_trial
    bnez a0, .Lt27_fail
    li   a1, 1
    j    .Lt27_rep
.Lt27_fail:
    li   a1, 0
.Lt27_rep:
    la   a0, lbl_fwstate_29
    call report

    /* 28. mc_fwpull_next_backoff_ms (#40): 8->12->18->27->40.5->60s + adaptive RTT */
    li   a0, 0; li a1, 1000; call mc_fwpull_next_backoff_ms
    li   t0, 8000;  bne a0, t0, .Lt28_fail
    li   a0, 1; li a1, 1000; call mc_fwpull_next_backoff_ms
    li   t0, 12000; bne a0, t0, .Lt28_fail
    li   a0, 2; li a1, 1000; call mc_fwpull_next_backoff_ms
    li   t0, 18000; bne a0, t0, .Lt28_fail
    li   a0, 3; li a1, 1000; call mc_fwpull_next_backoff_ms
    li   t0, 27000; bne a0, t0, .Lt28_fail
    li   a0, 4; li a1, 1000; call mc_fwpull_next_backoff_ms
    li   t0, 40500; bne a0, t0, .Lt28_fail
    li   a0, 5; li a1, 1000; call mc_fwpull_next_backoff_ms
    li   t0, 60000; bne a0, t0, .Lt28_fail
    li   a0, 6; li a1, 1000; call mc_fwpull_next_backoff_ms
    li   t0, 60000; bne a0, t0, .Lt28_fail

    /* Adaptive slow RTT = 11000 -> base 15000 -> 22500 -> 33750 -> 50625 -> 60000 */
    li   a0, 0; li a1, 11000; call mc_fwpull_next_backoff_ms
    li   t0, 15000; bne a0, t0, .Lt28_fail
    li   a0, 1; li a1, 11000; call mc_fwpull_next_backoff_ms
    li   t0, 22500; bne a0, t0, .Lt28_fail
    li   a0, 4; li a1, 11000; call mc_fwpull_next_backoff_ms
    li   t0, 60000; bne a0, t0, .Lt28_fail

    /* Extreme RTT clamped at base 30000 */
    li   a0, 0; li a1, 100000; call mc_fwpull_next_backoff_ms
    li   t0, 30000; bne a0, t0, .Lt28_fail
    li   a1, 1
    j    .Lt28_rep
.Lt28_fail:
    li   a1, 0
.Lt28_rep:
    la   a0, lbl_fwpull_40
    call report

    /* 29. Verify .section .mcrs metadata record */
    la   t0, mc_mcrs_meta
    lw   t1, 0(t0)
    li   t2, 0x5352434D         /* "MCRS" LE */
    bne  t1, t2, .Lt29_fail
    lbu  t1, 4(t0)
    li   t2, MCRS_VERSION
    bne  t1, t2, .Lt29_fail
    lbu  t1, 5(t0)
    li   t2, MCRS_BOARD_XIAO_C6
    bne  t1, t2, .Lt29_fail
    li   a1, 1
    j    .Lt29_rep
.Lt29_fail:
    li   a1, 0
.Lt29_rep:
    la   a0, lbl_mcrs_meta
    call report

    /* 30. Verify RV32 ILP32 callee-saved register sentinels s0..s10 survived untouched */
    li   t0, 0
    li   t1, 0x10101010; xor t1, t1, s0;  or t0, t0, t1
    li   t1, 0x21212121; xor t1, t1, s1;  or t0, t0, t1
    li   t1, 0x32323232; xor t1, t1, s2;  or t0, t0, t1
    li   t1, 0x43434343; xor t1, t1, s3;  or t0, t0, t1
    li   t1, 0x54545454; xor t1, t1, s4;  or t0, t0, t1
    li   t1, 0x65656565; xor t1, t1, s5;  or t0, t0, t1
    li   t1, 0x76767676; xor t1, t1, s6;  or t0, t0, t1
    li   t1, 0x87878787; xor t1, t1, s7;  or t0, t0, t1
    li   t1, 0x98989898; xor t1, t1, s8;  or t0, t0, t1
    li   t1, 0xa9a9a9a9; xor t1, t1, s9;  or t0, t0, t1
    li   t1, 0xbabababa; xor t1, t1, s10; or t0, t0, t1
    seqz a1, t0
    la   a0, lbl_abi_sregs
    call report

    /* Summary & exit(fail_count) */
    bnez s11, .Lexit_fail
    la   a0, str_summary_ok
    li   a1, 26
    call sys_write
    li   a0, 0
    li   a7, 93                 /* SYS_exit */
    ecall

.Lexit_fail:
    la   a0, str_summary_bad
    li   a1, 22
    call sys_write
    mv   a0, s11
    li   a7, 93                 /* SYS_exit */
    ecall

/* Helper: send_ota_data_crc(a0=chunk_idx, a1=src, a2=len, a3=flip_crc) */
    .balign 4
send_ota_data_crc:
    addi sp, sp, -32
    sw   ra,  0(sp)
    sw   a2,  4(sp)
    sw   a3,  8(sp)

    la   t0, ota_req_buf
    sb   a0, 0(t0)
    srli t1, a0, 8
    sb   t1, 1(t0)
    addi a0, t0, 2
    /* a1=src, a2=len */
    call mem_cpy

    /* Compute CRC-32 over [index(2) || data(len)] */
    li   a0, 0
    la   a1, ota_req_buf
    lw   a2, 4(sp)
    addi a2, a2, 2
    call mc_crc32
    lw   t1, 8(sp)
    beqz t1, 1f
    xori a0, a0, 0x40           /* corrupt CRC! */
1:
    la   t0, ota_req_buf
    lw   t2, 4(sp)
    add  t0, t0, t2
    addi t0, t0, 2
    sb   a0, 0(t0)
    srli t1, a0, 8;  sb t1, 1(t0)
    srli t1, a0, 16; sb t1, 2(t0)
    srli t1, a0, 24; sb t1, 3(t0)

    la   a0, ota_sess
    li   a1, REQ_TYPE_OTA_DATA
    la   a2, ota_req_buf
    lw   a3, 4(sp)
    addi a3, a3, 6              /* 2 + len + 4 */
    la   a4, ota_rsp_buf
    li   a5, 256
    call mc_ota_handle_req

    lw   ra, 0(sp)
    addi sp, sp, 32
    ret
    .size _start, .-_start
