/* ============================================================================
 * MeshCore Pure Assembly — Live QEMU ARM Cortex-M4F OTA Test Suite
 * Links REAL arch/arm/crypto/{sha256,aes128,sha512,ed25519}.S +
 *            arch/arm/ota/{inflate,release,inplace,ota}.S + tests/arm/test_ota.S
 * Linux ARM EABI syscalls (r7=4 sys_write, r7=1 sys_exit, svc #0).
 * ============================================================================ */

    .syntax unified
    .cpu cortex-m4
    .thumb
    .include "meshcore_consts.inc"
    .equ OTA_ERR_NOT_OWNER,     15
    .set OTA_ERR_NO_ROLLBACK_SPACE, 18

    /* Struct offsets matching release.S, inplace.S, ota.S */
    .equ RM_OFF_BOARD,          0
    .equ RM_OFF_ROLE,           1
    .equ RM_OFF_COUNTER,        4
    .equ RM_OFF_IMAGE_LEN,      8
    .equ RM_OFF_SHA256,         16
    .equ RM_OFF_WIRE_LEN,       80

    .equ RP_OFF_ROOTS,          0
    .equ RP_OFF_ROOTS_CNT,      4
    .equ RP_OFF_OWNERS,         8
    .equ RP_OFF_OWNERS_CNT,     12
    .equ RP_OFF_BOARD,          16
    .equ RP_OFF_ROLE,           17
    .equ RP_OFF_MIN_COUNTER,    20

    .equ IH_OFF_OLD_LEN,        0
    .equ IH_OFF_NEW_LEN,        4
    .equ IH_OFF_SHIFT,          8
    .equ IH_OFF_PAGES,          12
    .equ IH_OFF_LEN,            16
    .equ IH_OFF_SHA256,         20

    .equ OS_POLICY,             8
    .equ OS_STATE,              12
    .equ OS_SESSION_GEN,        16
    .equ OS_BOARD,              58
    .equ OS_ROLE,               59
    .equ OS_COUNTER,            60

    .equ FW_TRIAL_ACTIVE,       0
    .equ FW_SLOT,               1
    .equ FW_PREV_SLOT,          2
    .equ FW_BOOTS,              3

    /* MockTarget layout */
    .equ MT_SLOT,               0
    .equ MT_CAP,                4
    .equ MT_RUN,                8
    .equ MT_RUN_CAP,            12
    .equ MT_FORMAT,             16
    .equ MT_FAIL_NO_RB,         20
    .equ MT_ACTIVATED,          24
    .equ MT_ERASES,             28

/* ============================================================================
 * Read-Only Golden Test Vectors (from tools/vectors_phase2.json & vectors.json)
 * ============================================================================ */
    .section .rodata, "a", %progbits
    .balign 4

msg_pass_pfx: .ascii "[PASS] "
msg_fail_pfx: .ascii "[FAIL] "
msg_nl:       .ascii "\n"
msg_all_ok:   .ascii "=== ALL ARM OTA TESTS PASSED ===\n"
.equ msg_all_ok_len, 33

/* Test names */
t_crc32:            .asciz "crc32_123456789"
t_adler32:          .asciz "adler32_wikipedia"
t_zlib_stored:      .asciz "zlib_stored"
t_zlib_dynamic:     .asciz "zlib_dynamic"
t_raw_deflate:      .asciz "raw_deflate"
t_zopfli_1sym:      .asciz "inflate_zopfli_1sym_dist"
t_zopfli_empty:     .asciz "inflate_zopfli_empty_dist"
t_zlib_bad_adler:   .asciz "zlib_reject_bad_adler32"
t_bsdiff_rt:        .asciz "bsdiff_apply_roundtrip"
t_rel_valid:        .asciz "release_verify_valid_ed25519"
t_rel_cosign:       .asciz "release_verify_owner_cosign"
t_rel_untrusted:    .asciz "release_reject_untrusted_root"
t_rel_wrong_tgt:    .asciz "release_reject_wrong_board_role"
t_rel_downgrade:    .asciz "release_reject_downgrade"
t_rel_tampered:     .asciz "release_reject_tampered_manifest"
t_inplace_plan:     .asciz "inplace_build_parse_lowest"
t_inplace_resume:   .asciz "inplace_4page_powerloss_resume"
t_inplace_rollback: .asciz "inplace_reverse_rollback"
t_ota_e2e:          .asciz "ota_e2e_signed_zlib_crc32_ooo_norollback"
t_ota_owner47:      .asciz "ota_session_ownership_47_abort"
t_ota_esp_c6:       .asciz "ota_esp32c6_image_verify"
t_fwstate_29:       .asciz "fwstate_3boot_rollback_29"
t_fwpull_40:        .asciz "fwpull_adaptive_backoff_40"

    .balign 4
vec_123456789:      .ascii "123456789"
vec_wikipedia:      .ascii "Wikipedia"

/* zlib_stored (tools/vectors_phase2.json) */
vec_zstored_in:
    .byte 0x78,0x01,0x01,0x12,0x00,0xed,0xff,0x48,0x65,0x6c,0x6c,0x6f,0x20,0x73,0x74,0x6f
    .byte 0x72,0x65,0x64,0x20,0x7a,0x6c,0x69,0x62,0x21,0x40,0x2b,0x06,0x98
vec_zstored_exp:
    .ascii "Hello stored zlib!"

/* zlib_dynamic (tools/vectors_phase2.json: 158B -> 418B) */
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

/* raw_deflate (tools/vectors_phase2.json: 53B -> 144B) */
vec_rawdef_in:
    .byte 0x73,0xcb,0xac,0x48,0x4d,0xd1,0x77,0xa9,0xcc,0x4b,0xcc,0xcd,0x4c,0x56,0x28,0x4a
    .byte 0x2c,0x57,0x70,0x71,0x75,0xf3,0x71,0x0c,0x71,0x55,0x28,0x2e,0x29,0x4a,0x4d,0xcc
    .byte 0x55,0x28,0x49,0x2d,0x2e,0x51,0x30,0x34,0x32,0x36,0x31,0x35,0x33,0xb7,0xb0,0x34
    .byte 0x70,0xa3,0xb1,0x7a,0x00
vec_rawdef_exp:
    .ascii "Fixed/Dynamic raw DEFLATE stream test 1234567890"
    .ascii "Fixed/Dynamic raw DEFLATE stream test 1234567890"
    .ascii "Fixed/Dynamic raw DEFLATE stream test 1234567890"

/* Zopfli 1-symbol distance tree dynamic Huffman DEFLATE (16B -> 'A' * 20) */
vec_zopfli_1sym:
    .byte 0x6d,0xc0,0x01,0x09,0x00,0x00,0x00,0x80,0xa0,0x6d,0xfd,0x3f,0xd5,0x01,0x0d,0x06
vec_zopfli_1sym_exp:
    .fill 20, 1, 'A'

/* Zopfli empty distance tree dynamic Huffman DEFLATE (14B -> "AAA") */
vec_zopfli_empty:
    .byte 0x05,0xc0,0x01,0x09,0x00,0x00,0x00,0x80,0xa0,0x6d,0xfe,0x3f,0x25,0x08
vec_zopfli_empty_exp:
    .ascii "AAA"

/* Synthetic bsdiff patch (38B old -> 38B new, 110B patch with +15 & -25 offtin seeks!) */
vec_bs_old:
    .ascii "MeshCore_OLD_Firmware_v1.0_0123456789!"
vec_bs_new_exp:
    .ascii "MeshCore_NEW_v2.00123456789_Firmware_!"
vec_bs_patch:
    .byte 0x0c,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x05,0x00,0x00,0x00,0x00,0x00,0x00,0x00
    .byte 0x0f,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00
    .byte 0x00,0xff,0xf9,0x13,0x5f,0x76,0x32,0x2e,0x30,0x0a,0x00,0x00,0x00,0x00,0x00,0x00
    .byte 0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x19,0x00,0x00,0x00,0x00,0x00,0x00
    .byte 0x80,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x0a,0x00,0x00,0x00,0x00
    .byte 0x00,0x00,0x00,0x01,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00
    .byte 0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x21

/* Ed25519 seeds from tools/vectors.json (meshcore_upstream_orlp) */
    .balign 4
vec_seed_a:
    .byte 0x01,0x08,0x0f,0x16,0x1d,0x24,0x2b,0x32,0x39,0x40,0x47,0x4e,0x55,0x5c,0x63,0x6a
    .byte 0x71,0x78,0x7f,0x86,0x8d,0x94,0x9b,0xa2,0xa9,0xb0,0xb7,0xbe,0xc5,0xcc,0xd3,0xda
vec_seed_b:
    .byte 0xff,0xfc,0xf9,0xf6,0xf3,0xf0,0xed,0xea,0xe7,0xe4,0xe1,0xde,0xdb,0xd8,0xd5,0xd2
    .byte 0xcf,0xcc,0xc9,0xc6,0xc3,0xc0,0xbd,0xba,0xb7,0xb4,0xb1,0xae,0xab,0xa8,0xa5,0xa2

/* Zlib-compressed valid 320B nRF52840 MCRS-NRF image (201B compressed) */
vec_nrf_zlib:
    .byte 0x78,0xda,0x63,0x17,0x51,0xd4,0xb3,0xf6,0x08,0x4d,0xca,0xaf,0xe9,0x9c,0xb6,0x78
    .byte 0xc3,0xde,0x53,0xd7,0x9f,0x7c,0xfc,0xc7,0x2d,0xa1,0x6a,0x64,0xef,0x13,0x99,0x56
    .byte 0xdc,0xd0,0x3b,0x6b,0xf9,0x96,0x83,0xe7,0x6e,0xbf,0xf8,0xca,0xc4,0x2f,0xa3,0x69
    .byte 0xe6,0x1c,0x10,0x9b,0x55,0xde,0x32,0x71,0xde,0xea,0x1d,0x47,0x2f,0xdd,0x7f,0xf3
    .byte 0x93,0x4d,0x58,0x41,0xd7,0xca,0x3d,0x24,0x31,0xaf,0xba,0x63,0xea,0xa2,0xf5,0x7b
    .byte 0x4e,0x5e,0x7b,0xfc,0xe1,0x2f,0x97,0xb8,0x8a,0xa1,0x9d,0x77,0x44,0x6a,0x51,0x7d
    .byte 0xcf,0xcc,0x65,0x9b,0x0f,0x9c,0xbd,0xf5,0xfc,0x0b,0x23,0x9f,0xb4,0x86,0xa9,0x93
    .byte 0x7f,0x4c,0x66,0x59,0xf3,0x84,0xb9,0xab,0xb6,0x1f,0xb9,0x78,0xef,0xf5,0x0f,0x56
    .byte 0x21,0x79,0x1d,0x4b,0xb7,0xe0,0x84,0xdc,0xaa,0x55,0x03,0x0c,0x7c,0x9d,0x83,0x82
    .byte 0x75,0xfd,0x82,0xdc,0x18,0x18,0x19,0x18,0x18,0x12,0x98,0x18,0x1c,0x34,0x58,0x19
    .byte 0x90,0xc1,0x16,0x0b,0xbf,0xd5,0x31,0x06,0xdf,0x8e,0xae,0xd5,0x5a,0x7f,0xb0,0xe5
    .byte 0xe4,0x8b,0xda,0x1a,0x05,0xf6,0x83,0xd6,0xe2,0x96,0x53,0x7a,0x39,0x35,0xb5,0xdd
    .byte 0x7c,0xa6,0x6c,0x06,0x00,0xaa,0x12,0xa3,0xc4
vec_nrf_sha256:
    .byte 0xdf,0xe4,0xa1,0x7a,0xf3,0xcb,0x15,0x94,0xe3,0x78,0x82,0x04,0x5f,0x2e,0xc4,0x7b
    .byte 0xe7,0x5a,0x44,0xe1,0xea,0xc6,0x47,0xbd,0x50,0x45,0xa3,0xc9,0x18,0x10,0xd2,0x22

str_sig_pfx:        .ascii "MCFW-SIG"
str_ver_090:        .ascii "0.9.0"

    .balign 4
/* Mock OtaTargetVtable for nRF52840 / ESP32-C6 live OTA tests */
mock_vt:
    .word mt_capacity
    .word mt_erase
    .word mt_write
    .word mt_read
    .word mt_activate_with
    .word mt_running_cap
    .word mt_read_running
    .word mt_get_format
    .word 0x00026000                /* nrf_load_addr */
    .word OTA_NRF_CHIP_NRF52840     /* nrf_chip_id */

/* ============================================================================
 * BSS Buffers
 * ============================================================================ */
    .section .bss, "aw", %nobits
    .balign 8
buf_out:        .space 1024
buf_tmp:        .space 256
buf_sha:        .space 32

/* Release keys & envelope buffers */
prv_a:          .space 64
pub_a:          .space 32
fp_a:           .space 32
prv_b:          .space 64
pub_b:          .space 32
fp_b:           .space 32
sig_buf:        .space 64
signed_msg:     .space 128
env_buf:        .space 512
rel_manifest:   .space 96
rel_policy:     .space 32

/* In-place 4-page flash simulation (16KB old, 16KB new, 64KB flash_sim, 24KB plan) */
    .balign 4
ip_old_img:     .space 16384
ip_new_img:     .space 16384
ip_flash_sim:   .space 65536
ip_plan_buf:    .space 24576
ip_rev_buf:     .space 24576
ip_hdr:         .space 64

/* OTA session & mock NOR flash */
    .balign 4
ota_sess:       .space 4096
mock_ctx:       .space 32
mock_slot:      .space 32768
ota_req_buf:    .space 256
ota_rsp_buf:    .space 256
esp_img_buf:    .space 256
fw_state:       .space 16

/* ============================================================================
 * Test Harness Helpers & Mock Target Callbacks
 * ============================================================================ */
    .section .text, "ax", %progbits

    .thumb_func
    .type sys_write, %function
sys_write:
    push    {r7, lr}
    mov     r2, r1
    mov     r1, r0
    movs    r0, #1
    movs    r7, #4
    svc     #0
    pop     {r7, pc}
    .size sys_write, . - sys_write

    .thumb_func
    .type sys_exit, %function
sys_exit:
    movs    r7, #1
    svc     #0
    b       .
    .size sys_exit, . - sys_exit

    .thumb_func
    .type print_cstr, %function
print_cstr:
    push    {r4, lr}
    mov     r4, r0
    movs    r1, #0
1:  ldrb    r2, [r4, r1]
    cbz     r2, 2f
    adds    r1, r1, #1
    b       1b
2:  mov     r0, r4
    bl      sys_write
    pop     {r4, pc}
    .size print_cstr, . - print_cstr

/* print_result(const char *name, u32 ok) — exits(1) immediately on fail! */
    .thumb_func
    .type print_result, %function
print_result:
    push    {r4-r5, lr}
    sub     sp, sp, #4
    mov     r4, r0
    mov     r5, r1
    cbz     r5, .Lpr_fail
    ldr     r0, =msg_pass_pfx
    movs    r1, #7
    bl      sys_write
    mov     r0, r4
    bl      print_cstr
    ldr     r0, =msg_nl
    movs    r1, #1
    bl      sys_write
    add     sp, sp, #4
    pop     {r4-r5, pc}
.Lpr_fail:
    ldr     r0, =msg_fail_pfx
    movs    r1, #7
    bl      sys_write
    mov     r0, r4
    bl      print_cstr
    ldr     r0, =msg_nl
    movs    r1, #1
    bl      sys_write
    movs    r0, #1
    bl      sys_exit
    .size print_result, . - print_result

    .thumb_func
    .type memeq, %function
memeq:
    push    {r4, lr}
    movs    r3, #0
1:  cbz     r2, 2f
    ldrb    r4, [r0], #1
    ldrb    r12, [r1], #1
    eor     r4, r4, r12
    orr     r3, r3, r4
    subs    r2, r2, #1
    b       1b
2:  clz     r0, r3
    lsrs    r0, r0, #5
    pop     {r4, pc}
    .size memeq, . - memeq

/* --- Mock NOR Flash Target Callbacks --- */
    .thumb_func
mt_capacity:
    ldr     r0, [r0, #MT_CAP]
    bx      lr

    .thumb_func
mt_erase:
    /* r0=ctx, r1=off, r2=len */
    ldr     r3, [r0, #MT_ERASES]
    adds    r3, r3, #1
    str     r3, [r0, #MT_ERASES]
    ldr     r3, [r0, #MT_SLOT]
    adds    r3, r3, r1
    movs    r12, #0xFF
1:  cbz     r2, 2f
    strb    r12, [r3], #1
    subs    r2, r2, #1
    b       1b
2:  movs    r0, #1
    bx      lr

    .thumb_func
mt_write:
    /* r0=ctx, r1=off, r2=data, r3=len (NOR flash AND semantics!) */
    push    {r4-r5, lr}
    ldr     r4, [r0, #MT_SLOT]
    adds    r4, r4, r1
1:  cbz     r3, 2f
    ldrb    r5, [r4]
    ldrb    r12, [r2], #1
    and     r5, r5, r12             /* NOR can only clear bits! */
    strb    r5, [r4], #1
    subs    r3, r3, #1
    b       1b
2:  movs    r0, #1
    pop     {r4-r5, pc}

    .thumb_func
mt_read:
    /* r0=ctx, r1=off, r2=buf, r3=len */
    ldr     r0, [r0, #MT_SLOT]
    adds    r0, r0, r1
1:  cbz     r3, 2f
    ldrb    r12, [r0], #1
    strb    r12, [r2], #1
    subs    r3, r3, #1
    b       1b
2:  movs    r0, #1
    bx      lr

    .thumb_func
mt_activate_with:
    /* r0=ctx, r1=size, r2=allow_no_rollback */
    ldr     r3, [r0, #MT_FAIL_NO_RB]
    cbz     r3, 1f
    cbnz    r2, 1f                  /* allowed without rollback! */
    movs    r0, #OTA_ERR_NO_ROLLBACK_SPACE
    bx      lr
1:  movs    r3, #1
    str     r3, [r0, #MT_ACTIVATED]
    movs    r0, #OTA_ERR_OK
    bx      lr

    .thumb_func
mt_running_cap:
    ldr     r0, [r0, #MT_RUN_CAP]
    bx      lr

    .thumb_func
mt_read_running:
    ldr     r0, [r0, #MT_RUN]
    adds    r0, r0, r1
1:  cbz     r3, 2f
    ldrb    r12, [r0], #1
    strb    r12, [r2], #1
    subs    r3, r3, #1
    b       1b
2:  movs    r0, #1
    bx      lr

    .thumb_func
mt_get_format:
    ldr     r0, [r0, #MT_FORMAT]
    bx      lr

/* Helper: build_manifest(u8 *dst, u8 board, u8 role, u32 counter, u32 img_len, const u8 *sha32) -> len (58) */
    .thumb_func
    .type build_manifest, %function
build_manifest:
    push    {r4-r7, lr}
    /* r0=dst, r1=board, r2=role, r3=counter, [sp,#20]=img_len, [sp,#24]=sha32 */
    ldr     r4, [sp, #20]           /* img_len */
    ldr     r5, [sp, #24]           /* sha32 */
    movs    r6, #'M'; strb r6, [r0, #0]
    movs    r6, #'C'; strb r6, [r0, #1]
    movs    r6, #'F'; strb r6, [r0, #2]
    movs    r6, #'W'; strb r6, [r0, #3]
    movs    r6, #1;   strb r6, [r0, #4]   /* format=1 */
    strb    r1, [r0, #5]            /* board */
    strb    r2, [r0, #6]            /* role */
    movs    r6, #0;   strb r6, [r0, #7]   /* flags=0 */
    str     r3, [r0, #8]            /* counter (dst is 4B-aligned) */
    str     r4, [r0, #12]           /* image_len */
    movs    r6, #0
1:  ldrb    r7, [r5, r6]
    adds    r12, r6, #16
    strb    r7, [r0, r12]
    adds    r6, r6, #1
    cmp     r6, #32
    blo     1b
    ldr     r6, =1792800000
    str     r6, [r0, #48]           /* issued */
    movs    r6, #5;   strb r6, [r0, #52]  /* ver_len = 5 ("0.9.0") */
    ldr     r6, =str_ver_090
    movs    r7, #0
2:  ldrb    r12, [r6, r7]
    adds    r3, r7, #53
    strb    r12, [r0, r3]
    adds    r7, r7, #1
    cmp     r7, #5
    blo     2b
    movs    r0, #58                 /* 53 + 5 */
    pop     {r4-r7, pc}
    .size build_manifest, . - build_manifest

/* Helper: sign_manifest_into(u8 *env_buf, u32 mlen, const u8 *prv64, const u8 *pub32, u32 sig_idx)
 * Writes "MCFW-SIG" || env_buf[0..mlen] into signed_msg, signs it, appends (pub32, sig64) at entry sig_idx,
 * updates env_buf[mlen] = sig_idx + 1, returns total env_len. */
    .thumb_func
    .type sign_manifest_into, %function
sign_manifest_into:
    push    {r4-r8, lr}
    /* r0=env, r1=mlen, r2=prv64, r3=pub32, [sp,#24]=sig_idx */
    ldr     r8, [sp, #24]
    sub     sp, sp, #8              /* 24 + 8 = 32 (8B aligned) */
    mov     r4, r0
    mov     r5, r1
    mov     r6, r2
    mov     r7, r3

    /* Build signed_msg = "MCFW-SIG" || manifest */
    ldr     r0, =signed_msg
    ldr     r1, =str_sig_pfx
    movs    r2, #0
1:  ldrb    r3, [r1, r2]
    strb    r3, [r0, r2]
    adds    r2, r2, #1
    cmp     r2, #8
    blo     1b
    movs    r2, #0
2:  cmp     r2, r5
    bhs     3f
    ldrb    r3, [r4, r2]
    adds    r12, r2, #8
    strb    r3, [r0, r12]
    adds    r2, r2, #1
    b       2b
3:
    /* mc_ed25519_sign(prv64, pub32, signed_msg, mlen+8, sig_buf) */
    ldr     r0, =sig_buf
    str     r0, [sp, #0]
    mov     r0, r6
    mov     r1, r7
    ldr     r2, =signed_msg
    adds    r3, r5, #8
    bl      mc_ed25519_sign

    /* Write count = sig_idx + 1 at env[mlen], copy pub32 + sig64 to entry slot */
    adds    r0, r8, #1
    strb    r0, [r4, r5]
    movs    r1, #96
    mul     r1, r8, r1
    adds    r1, r1, r5
    adds    r1, r1, #1
    adds    r1, r4, r1              /* entry dst */
    movs    r2, #0
4:  ldrb    r3, [r7, r2]
    strb    r3, [r1, r2]
    adds    r2, r2, #1
    cmp     r2, #32
    blo     4b
    ldr     r0, =sig_buf
    movs    r2, #0
5:  ldrb    r3, [r0, r2]
    adds    r12, r2, #32
    strb    r3, [r1, r12]
    adds    r2, r2, #1
    cmp     r2, #64
    blo     5b

    adds    r0, r8, #1
    movs    r1, #96
    mul     r0, r0, r1
    adds    r0, r0, r5
    adds    r0, r0, #1
    add     sp, sp, #8
    pop     {r4-r8, pc}
    .size sign_manifest_into, . - sign_manifest_into

/* Helper: send_ota_data_chunk(OtaSession *s, u16 idx, const u8 *src, u32 len, u32 with_crc, u32 corrupt_crc) */
    .thumb_func
    .type send_ota_data_chunk, %function
send_ota_data_chunk:
    push    {r4-r8, lr}
    /* r0=s, r1=idx, r2=src, r3=len, [sp,#24]=with_crc, [sp,#28]=corrupt_crc */
    ldr     r7, [sp, #24]
    ldr     r8, [sp, #28]
    sub     sp, sp, #8
    mov     r4, r0
    mov     r5, r3                  /* len */

    ldr     r6, =ota_req_buf
    strb    r1, [r6, #0]
    lsrs    r0, r1, #8
    strb    r0, [r6, #1]
    movs    r0, #0
1:  cmp     r0, r5
    bhs     2f
    ldrb    r1, [r2, r0]
    adds    r12, r0, #2
    strb    r1, [r6, r12]
    adds    r0, r0, #1
    b       1b
2:  adds    r3, r5, #2              /* in_len */
    cbz     r7, 3f
    /* Append CRC32(ota_req_buf[0 .. 2+len]) LE */
    movs    r0, #0
    mov     r1, r6
    mov     r2, r3
    push    {r3, r12}
    bl      mc_crc32
    pop     {r3, r12}
    cmp     r8, #0
    beq     4f
    eor     r0, r0, #0x40           /* corrupt CRC! */
4:  strb    r0, [r6, r3]; adds r3, r3, #1
    lsrs    r0, r0, #8; strb r0, [r6, r3]; adds r3, r3, #1
    lsrs    r0, r0, #8; strb r0, [r6, r3]; adds r3, r3, #1
    lsrs    r0, r0, #8; strb r0, [r6, r3]; adds r3, r3, #1
3:
    ldr     r0, =ota_rsp_buf
    str     r0, [sp, #0]
    movs    r0, #256
    str     r0, [sp, #4]
    mov     r0, r4
    movs    r1, #REQ_TYPE_OTA_DATA
    mov     r2, r6
    /* r3 = in_len */
    bl      mc_ota_handle_req
    add     sp, sp, #8
    pop     {r4-r8, pc}
    .size send_ota_data_chunk, . - send_ota_data_chunk

/* Helper: write MCRS-IP1 request page at ip_flash_sim + req_off */
    .thumb_func
    .type write_ip_request, %function
write_ip_request:
    /* r0=req_ptr, r1=plan_at, r2=plan_len, r3=old_len */
    push    {r4-r5, lr}
    /* Fill page with 0xFF first (unlogged steps) */
    mvn     r4, #0
    mov     r5, #INPLACE_PAGE
1:  subs    r5, r5, #4
    str     r4, [r0, r5]
    bne     1b

    movw    r4, #0x434D; movt r4, #0x5352; str r4, [r0, #0]   /* "MCRS" */
    movw    r4, #0x492D; movt r4, #0x3150; str r4, [r0, #4]   /* "-IP1" */
    str     r1, [r0, #8];  mvn r4, r1; str r4, [r0, #12]
    str     r2, [r0, #16]; mvn r4, r2; str r4, [r0, #20]
    str     r3, [r0, #24]; mvn r4, r3; str r4, [r0, #28]
    pop     {r4-r5, pc}
    .size write_ip_request, . - write_ip_request

/* ============================================================================
 * Entry Point: _start
 * ============================================================================ */
    .global _start
    .thumb_func
    .type _start, %function
_start:
    mov     r0, sp
    bic     r0, r0, #7
    mov     sp, r0
    sub     sp, sp, #32             /* stack arg scratch */

    /* ---- 1. mc_crc32("123456789") == 0xCBF43926 (+ streaming split) ---- */
    movs    r0, #0
    ldr     r1, =vec_123456789
    movs    r2, #9
    bl      mc_crc32
    ldr     r4, =0xCBF43926
    cmp     r0, r4
    ite     eq
    moveq   r5, #1
    movne   r5, #0
    /* Streaming: "1234" then "56789" */
    movs    r0, #0
    ldr     r1, =vec_123456789
    movs    r2, #4
    bl      mc_crc32
    ldr     r1, =vec_123456789
    adds    r1, r1, #4
    movs    r2, #5
    bl      mc_crc32
    cmp     r0, r4
    ite     eq
    moveq   r0, #1
    movne   r0, #0
    and     r1, r5, r0
    ldr     r0, =t_crc32
    bl      print_result

    /* ---- 2. mc_adler32(1, "Wikipedia") == 0x11E60398 (+ streaming) ---- */
    movs    r0, #1
    ldr     r1, =vec_wikipedia
    movs    r2, #9
    bl      mc_adler32
    ldr     r4, =0x11E60398
    cmp     r0, r4
    ite     eq
    moveq   r5, #1
    movne   r5, #0
    movs    r0, #1
    ldr     r1, =vec_wikipedia
    movs    r2, #4
    bl      mc_adler32
    ldr     r1, =vec_wikipedia
    adds    r1, r1, #4
    movs    r2, #5
    bl      mc_adler32
    cmp     r0, r4
    ite     eq
    moveq   r0, #1
    movne   r0, #0
    and     r1, r5, r0
    ldr     r0, =t_adler32
    bl      print_result

    /* ---- 3. zlib_stored (vectors_phase2.json) ---- */
    ldr     r0, =vec_zstored_in
    movs    r1, #29
    ldr     r2, =buf_out
    movw    r3, #1024
    bl      mc_zlib_decompress
    cmp     r0, #18
    bne     1f
    ldr     r0, =buf_out
    ldr     r1, =vec_zstored_exp
    movs    r2, #18
    bl      memeq
    b       2f
1:  movs    r0, #0
2:  mov     r1, r0
    ldr     r0, =t_zlib_stored
    bl      print_result

    /* ---- 4. zlib_dynamic (vectors_phase2.json, verify SHA-256) ---- */
    ldr     r0, =vec_zdyn_in
    movs    r1, #158
    ldr     r2, =buf_out
    movw    r3, #1024
    bl      mc_zlib_decompress
    movw    r4, #418
    cmp     r0, r4
    bne     1f
    ldr     r0, =buf_out
    movw    r1, #418
    ldr     r2, =buf_sha
    bl      mc_sha256
    ldr     r0, =buf_sha
    ldr     r1, =vec_zdyn_sha256
    movs    r2, #32
    bl      memeq
    b       2f
1:  movs    r0, #0
2:  mov     r1, r0
    ldr     r0, =t_zlib_dynamic
    bl      print_result

    /* ---- 5. raw_deflate (vectors_phase2.json) ---- */
    ldr     r0, =vec_rawdef_in
    movs    r1, #53
    ldr     r2, =buf_out
    movw    r3, #1024
    bl      mc_inflate_raw
    cmp     r0, #144
    bne     1f
    ldr     r0, =buf_out
    ldr     r1, =vec_rawdef_exp
    movs    r2, #144
    bl      memeq
    b       2f
1:  movs    r0, #0
2:  mov     r1, r0
    ldr     r0, =t_raw_deflate
    bl      print_result

    /* ---- 6a. 1-symbol zopfli distance tree (dev.28!) ---- */
    ldr     r0, =vec_zopfli_1sym
    movs    r1, #16
    ldr     r2, =buf_out
    movw    r3, #1024
    bl      mc_inflate_raw
    cmp     r0, #20
    bne     1f
    ldr     r0, =buf_out
    ldr     r1, =vec_zopfli_1sym_exp
    movs    r2, #20
    bl      memeq
    b       2f
1:  movs    r0, #0
2:  mov     r1, r0
    ldr     r0, =t_zopfli_1sym
    bl      print_result

    /* ---- 6b. Empty distance tree dynamic Huffman (dev.28!) ---- */
    ldr     r0, =vec_zopfli_empty
    movs    r1, #14
    ldr     r2, =buf_out
    movw    r3, #1024
    bl      mc_inflate_raw
    cmp     r0, #3
    bne     1f
    ldr     r0, =buf_out
    ldr     r1, =vec_zopfli_empty_exp
    movs    r2, #3
    bl      memeq
    b       2f
1:  movs    r0, #0
2:  mov     r1, r0
    ldr     r0, =t_zopfli_empty
    bl      print_result

    /* ---- 7. Corrupted Adler-32 trailer rejection ---- */
    ldr     r0, =vec_zdyn_in
    ldr     r1, =buf_tmp
    movs    r2, #158
1:  ldrb    r3, [r0], #1
    strb    r3, [r1], #1
    subs    r2, r2, #1
    bne     1b
    ldr     r0, =buf_tmp
    ldrb    r1, [r0, #157]          /* flip last byte of Adler-32 */
    eor     r1, r1, #1
    strb    r1, [r0, #157]
    movs    r1, #158
    ldr     r2, =buf_out
    movw    r3, #1024
    bl      mc_zlib_decompress
    cmp     r0, #0
    ite     lt
    movlt   r1, #1
    movge   r1, #0
    ldr     r0, =t_zlib_bad_adler
    bl      print_result

    /* ---- 8. mc_bsdiff_apply synthetic roundtrip (+15 & -25 offtin seeks) ---- */
    ldr     r0, =buf_out
    str     r0, [sp, #0]
    movw    r0, #1024
    str     r0, [sp, #4]
    ldr     r0, =vec_bs_old
    movs    r1, #38
    ldr     r2, =vec_bs_patch
    movs    r3, #110
    bl      mc_bsdiff_apply
    cmp     r0, #38
    bne     1f
    ldr     r0, =buf_out
    ldr     r1, =vec_bs_new_exp
    movs    r2, #38
    bl      memeq
    b       2f
1:  movs    r0, #0
2:  mov     r1, r0
    ldr     r0, =t_bsdiff_rt
    bl      print_result

    /* ---- 9. Signed Release Envelopes (LIVE Ed25519 via seed_a & seed_b!) ---- */
    ldr     r0, =vec_seed_a
    ldr     r1, =prv_a
    ldr     r2, =pub_a
    bl      mc_ed25519_from_seed
    ldr     r0, =pub_a
    movs    r1, #32
    ldr     r2, =fp_a
    bl      mc_sha256

    ldr     r0, =vec_seed_b
    ldr     r1, =prv_b
    ldr     r2, =pub_b
    bl      mc_ed25519_from_seed
    ldr     r0, =pub_b
    movs    r1, #32
    ldr     r2, =fp_b
    bl      mc_sha256

    /* Policy: root=fp_a, owners=none, board=PROMICRO, role=REPEATER, min_counter=41 */
    ldr     r4, =rel_policy
    ldr     r0, =fp_a; str r0, [r4, #RP_OFF_ROOTS]
    movs    r0, #1;    str r0, [r4, #RP_OFF_ROOTS_CNT]
    movs    r0, #0;    str r0, [r4, #RP_OFF_OWNERS]
    str     r0, [r4, #RP_OFF_OWNERS_CNT]
    movs    r0, #MCRS_BOARD_PROMICRO; strb r0, [r4, #RP_OFF_BOARD]
    movs    r0, #MCRS_ROLE_REPEATER;  strb r0, [r4, #RP_OFF_ROLE]
    movs    r0, #41;   str r0, [r4, #RP_OFF_MIN_COUNTER]

    /* 9a. Valid signed MCFW envelope (counter=42, signed by seed_a) */
    movw    r0, #320; str r0, [sp, #0]
    ldr     r0, =vec_nrf_sha256; str r0, [sp, #4]
    ldr     r0, =env_buf
    movs    r1, #MCRS_BOARD_PROMICRO
    movs    r2, #MCRS_ROLE_REPEATER
    movs    r3, #42
    bl      build_manifest
    mov     r5, r0                  /* mlen = 58 */

    movs    r0, #0; str r0, [sp, #0] /* sig_idx = 0 */
    ldr     r0, =env_buf
    mov     r1, r5
    ldr     r2, =prv_a
    ldr     r3, =pub_a
    bl      sign_manifest_into
    mov     r6, r0                  /* env_len */

    ldr     r0, =env_buf
    mov     r1, r6
    ldr     r2, =rel_policy
    ldr     r3, =rel_manifest
    bl      mc_release_verify_envelope
    cmp     r0, #OTA_ERR_OK
    ite     eq
    moveq   r1, #1
    movne   r1, #0
    ldr     r0, =t_rel_valid
    bl      print_result

    /* 9b. Owner co-sign check: pin fp_b as owner -> single root fails (NotOwner=15), co-signed passes! */
    ldr     r4, =rel_policy
    ldr     r0, =fp_b; str r0, [r4, #RP_OFF_OWNERS]
    movs    r0, #1;    str r0, [r4, #RP_OFF_OWNERS_CNT]
    ldr     r0, =env_buf
    mov     r1, r6
    mov     r2, r4
    ldr     r3, =rel_manifest
    bl      mc_release_verify_envelope
    cmp     r0, #OTA_ERR_NOT_OWNER
    ite     eq
    moveq   r7, #1
    movne   r7, #0

    /* Append owner (seed_b) signature as entry #1 */
    movs    r0, #1; str r0, [sp, #0]
    ldr     r0, =env_buf
    mov     r1, r5
    ldr     r2, =prv_b
    ldr     r3, =pub_b
    bl      sign_manifest_into
    mov     r6, r0
    ldr     r0, =env_buf
    mov     r1, r6
    ldr     r2, =rel_policy
    ldr     r3, =rel_manifest
    bl      mc_release_verify_envelope
    cmp     r0, #OTA_ERR_OK
    ite     eq
    moveq   r0, #1
    movne   r0, #0
    and     r1, r7, r0
    ldr     r0, =t_rel_cosign
    bl      print_result

    /* Reset policy owners = 0 for remaining negative tests */
    ldr     r4, =rel_policy
    movs    r0, #0; str r0, [r4, #RP_OFF_OWNERS_CNT]

    /* 9c. Reject untrusted root (signed only by seed_b when seed_a is pinned) */
    movs    r0, #0; str r0, [sp, #0]
    ldr     r0, =env_buf
    mov     r1, r5
    ldr     r2, =prv_b
    ldr     r3, =pub_b
    bl      sign_manifest_into
    mov     r6, r0
    ldr     r0, =env_buf
    mov     r1, r6
    ldr     r2, =rel_policy
    ldr     r3, =rel_manifest
    bl      mc_release_verify_envelope
    cmp     r0, #OTA_ERR_UNTRUSTED
    ite     eq
    moveq   r1, #1
    movne   r1, #0
    ldr     r0, =t_rel_untrusted
    bl      print_result

    /* 9d. Reject wrong board & wrong role (signed by seed_a, board=T_ECHO) */
    movw    r0, #320; str r0, [sp, #0]
    ldr     r0, =vec_nrf_sha256; str r0, [sp, #4]
    ldr     r0, =env_buf
    movs    r1, #MCRS_BOARD_T_ECHO
    movs    r2, #MCRS_ROLE_REPEATER
    movs    r3, #42
    bl      build_manifest
    movs    r0, #0; str r0, [sp, #0]
    ldr     r0, =env_buf
    mov     r1, r5
    ldr     r2, =prv_a
    ldr     r3, =pub_a
    bl      sign_manifest_into
    mov     r6, r0
    ldr     r0, =env_buf
    mov     r1, r6
    ldr     r2, =rel_policy
    ldr     r3, =rel_manifest
    bl      mc_release_verify_envelope
    cmp     r0, #OTA_ERR_WRONG_TARGET
    ite     eq
    moveq   r1, #1
    movne   r1, #0
    ldr     r0, =t_rel_wrong_tgt
    bl      print_result

    /* 9e. Reject downgrade (counter=40 < min_counter=41, signed by seed_a) */
    movw    r0, #320; str r0, [sp, #0]
    ldr     r0, =vec_nrf_sha256; str r0, [sp, #4]
    ldr     r0, =env_buf
    movs    r1, #MCRS_BOARD_PROMICRO
    movs    r2, #MCRS_ROLE_REPEATER
    movs    r3, #40
    bl      build_manifest
    movs    r0, #0; str r0, [sp, #0]
    ldr     r0, =env_buf
    mov     r1, r5
    ldr     r2, =prv_a
    ldr     r3, =pub_a
    bl      sign_manifest_into
    mov     r6, r0
    ldr     r0, =env_buf
    mov     r1, r6
    ldr     r2, =rel_policy
    ldr     r3, =rel_manifest
    bl      mc_release_verify_envelope
    cmp     r0, #OTA_ERR_DOWNGRADE
    ite     eq
    moveq   r1, #1
    movne   r1, #0
    ldr     r0, =t_rel_downgrade
    bl      print_result

    /* 9f. Reject tampered manifest (flip counter byte after signing!) */
    ldr     r0, =env_buf
    ldrb    r1, [r0, #8]
    eor     r1, r1, #0x08           /* 40 -> 48 without re-signing */
    strb    r1, [r0, #8]
    mov     r1, r6
    ldr     r2, =rel_policy
    ldr     r3, =rel_manifest
    bl      mc_release_verify_envelope
    cmp     r0, #OTA_ERR_UNTRUSTED
    ite     eq
    moveq   r1, #1
    movne   r1, #0
    ldr     r0, =t_rel_tampered
    bl      print_result

    /* ---- 10. In-Place 4-Page Upgrade + Power-Loss Resume + Reverse Rollback ---- */
    /* Fill 16KB old_img & 16KB new_img (page 0 changed, page 1 sparse, page 2 identical, page 3 modified) */
    ldr     r4, =ip_old_img
    ldr     r5, =ip_new_img
    movs    r0, #0
    mov     r1, #16384
1:  and     r2, r0, #0xFF
    eor     r2, r2, r0, lsr #8
    strb    r2, [r4, r0]
    strb    r2, [r5, r0]
    adds    r0, r0, #1
    cmp     r0, r1
    blo     1b
    /* Mutate page 0 (bytes 0..255), page 1 sparse (offsets 4100, 4200, 5000), page 3 (12288..13000) */
    movs    r0, #0
2:  ldrb    r2, [r5, r0]; eor r2, r2, #0xA5; strb r2, [r5, r0]
    adds    r0, r0, #1; cmp r0, #256; blo 2b
    movw    r0, #4100; movs r2, #0x77; strb r2, [r5, r0]
    movw    r0, #4200; movs r2, #0x88; strb r2, [r5, r0]
    movw    r0, #5000; movs r2, #0x99; strb r2, [r5, r0]
    movw    r0, #12288
    movw    r1, #13000
3:  ldrb    r2, [r5, r0]; adds r2, r2, #17; strb r2, [r5, r0]
    adds    r0, r0, #1; cmp r0, r1; blo 3b

    /* Build forward plan: shift=4096 */
    mov     r0, #4096; str r0, [sp, #0]
    ldr     r0, =ip_plan_buf; str r0, [sp, #4]
    mov     r0, #24576; str r0, [sp, #8]
    ldr     r0, =ip_old_img
    mov     r1, #16384
    ldr     r2, =ip_new_img
    mov     r3, #16384
    bl      mc_inplace_build_plan
    mov     r6, r0                  /* forward plan_len */

    cmp     r6, #4096
    blo     .Lip_plan_fail
    ldr     r0, =ip_plan_buf
    mov     r1, r6
    ldr     r2, =ip_hdr
    bl      mc_inplace_parse_header
    cbz     r0, .Lip_plan_fail
    /* Check lowest(0) == 0xFFFFFFFF, lowest(1) == 4096, lowest(2) == 8192 */
    ldr     r0, =ip_hdr; movs r1, #0; bl mc_inplace_lowest
    cmn     r0, #1; bne .Lip_plan_fail
    ldr     r0, =ip_hdr; movs r1, #1; bl mc_inplace_lowest
    cmp     r0, #4096; bne .Lip_plan_fail
    ldr     r0, =ip_hdr; movs r1, #2; bl mc_inplace_lowest
    cmp     r0, #8192; bne .Lip_plan_fail
    movs    r1, #1
    b       .Lip_plan_rep
.Lip_plan_fail:
    movs    r1, #0
.Lip_plan_rep:
    ldr     r0, =t_inplace_plan
    bl      print_result

    /* Populate flash_sim: app at 0x0000 (16KB), plan at 0x6000, request at 0xE000 */
    ldr     r0, =ip_old_img
    ldr     r1, =ip_flash_sim
    mov     r2, #16384
1:  ldr     r3, [r0], #4; str r3, [r1], #4; subs r2, r2, #4; bne 1b

    ldr     r0, =ip_plan_buf
    ldr     r1, =ip_flash_sim
    add     r1, r1, #0x6000
    mov     r2, r6
2:  ldrb    r3, [r0], #1; strb r3, [r1], #1; subs r2, r2, #1; bne 2b

    ldr     r0, =ip_flash_sim
    add     r0, r0, #0xE000
    movs    r1, #0                  /* plan_at = 0 */
    mov     r2, r6                  /* plan_len */
    mov     r3, #16384              /* old_len */
    bl      write_ip_request

    /* Simulate mid-install power loss after 5 steps (4 shift steps + page 1 written)! */
    movs    r7, #5
.Lip_half_loop:
    mov     r0, #0xE000; str r0, [sp, #0]
    ldr     r0, =ip_flash_sim
    mov     r1, #65536
    movs    r2, #0
    mov     r3, #0x6000
    bl      mc_inplace_install_one_step
    cmp     r0, #2
    bne     .Lip_res_fail
    subs    r7, r7, #1
    bne     .Lip_half_loop

    /* Corrupt target page 2 (0x2000) to simulate torn flash erase/write on power loss! */
    ldr     r0, =ip_flash_sim
    add     r0, r0, #0x2000
    ldr     r1, =0xDEADBEEF
    str     r1, [r0, #0]
    str     r1, [r0, #4]

    /* Resume install via mc_inplace_install_step to completion! */
    mov     r0, #0xE000; str r0, [sp, #0]
    ldr     r0, =ip_flash_sim
    mov     r1, #65536
    movs    r2, #0
    mov     r3, #0x6000
    bl      mc_inplace_install_step
    cmp     r0, #1
    bne     .Lip_res_fail

    /* Verify flash_sim[0..16384] == ip_new_img byte-for-byte! */
    ldr     r0, =ip_flash_sim
    ldr     r1, =ip_new_img
    mov     r2, #16384
    bl      memeq
    mov     r1, r0
    b       .Lip_res_rep
.Lip_res_fail:
    movs    r1, #0
.Lip_res_rep:
    ldr     r0, =t_inplace_resume
    bl      print_result

    /* Full Reverse Rollback back to ip_old_img! */
    mov     r0, #4096; str r0, [sp, #0]
    ldr     r0, =ip_rev_buf; str r0, [sp, #4]
    mov     r0, #24576; str r0, [sp, #8]
    ldr     r0, =ip_old_img
    mov     r1, #16384
    ldr     r2, =ip_new_img
    mov     r3, #16384
    bl      mc_inplace_reverse_plan
    mov     r6, r0                  /* rev_len */
    cmp     r6, #4096
    blo     .Lip_rb_fail

    /* Stage rev_plan at 0x6000 & fresh MCRS-IP1 request at 0xE000 */
    ldr     r0, =ip_rev_buf
    ldr     r1, =ip_flash_sim
    add     r1, r1, #0x6000
    mov     r2, r6
1:  ldrb    r3, [r0], #1; strb r3, [r1], #1; subs r2, r2, #1; bne 1b

    ldr     r0, =ip_flash_sim
    add     r0, r0, #0xE000
    movs    r1, #0
    mov     r2, r6
    mov     r3, #16384
    bl      write_ip_request

    mov     r0, #0xE000; str r0, [sp, #0]
    ldr     r0, =ip_flash_sim
    mov     r1, #65536
    movs    r2, #0
    mov     r3, #0x6000
    bl      mc_inplace_install_step
    cmp     r0, #1
    bne     .Lip_rb_fail

    /* Verify flash_sim[0..16384] == ip_old_img byte-for-byte! */
    ldr     r0, =ip_flash_sim
    ldr     r1, =ip_old_img
    mov     r2, #16384
    bl      memeq
    mov     r1, r0
    b       .Lip_rb_rep
.Lip_rb_fail:
    movs    r1, #0
.Lip_rb_rep:
    ldr     r0, =t_inplace_rollback
    bl      print_result

    /* ---- 11. End-to-End Signed OTA Session (MANIFEST -> BEGIN(zlib+CRC32) ->
     *          out-of-order DATA + corrupted CRC drop -> STATUS -> remaining DATA ->
     *          COMMIT NoRollbackSpace #25 -> COMMIT allow_no_rollback!) ---- */
    /* Setup mock_ctx (32KB NOR flash slot, NRF format=0, fail_no_rb=1) */
    ldr     r4, =mock_ctx
    ldr     r0, =mock_slot; str r0, [r4, #MT_SLOT]
    mov     r0, #32768;     str r0, [r4, #MT_CAP]
    movs    r0, #0;         str r0, [r4, #MT_RUN]
    str     r0, [r4, #MT_RUN_CAP]
    str     r0, [r4, #MT_FORMAT]    /* NRF format */
    movs    r0, #1;         str r0, [r4, #MT_FAIL_NO_RB] /* trigger #25 first! */
    movs    r0, #0;         str r0, [r4, #MT_ACTIVATED]
    str     r0, [r4, #MT_ERASES]

    /* Init OtaSession with pinned root policy (fp_a) */
    ldr     r0, =ota_sess
    ldr     r1, =mock_vt
    mov     r2, r4
    bl      mc_ota_init

    ldr     r5, =ota_sess
    ldr     r0, =rel_policy; str r0, [r5, #OS_POLICY]
    movs    r0, #MCRS_BOARD_PROMICRO; strb r0, [r5, #OS_BOARD]
    movs    r0, #MCRS_ROLE_REPEATER;  strb r0, [r5, #OS_ROLE]
    movs    r0, #41;                  str  r0, [r5, #OS_COUNTER]

    /* 11a. REQ_TYPE_OTA_INFO (0xF5) */
    ldr     r0, =ota_rsp_buf; str r0, [sp, #0]
    movs    r0, #256;         str r0, [sp, #4]
    mov     r0, r5
    movs    r1, #REQ_TYPE_OTA_INFO
    ldr     r2, =ota_req_buf
    movs    r3, #0
    bl      mc_ota_handle_req
    cmp     r0, #37; bne .Lota_e2e_fail
    ldr     r1, =ota_rsp_buf
    ldrb    r0, [r1, #0]; cmp r0, #1; bne .Lota_e2e_fail /* has_target==1 */

    /* Build fresh valid signed envelope for vec_nrf_sha256 (320B, counter=42, signed by seed_a) */
    movw    r0, #320; str r0, [sp, #0]
    ldr     r0, =vec_nrf_sha256; str r0, [sp, #4]
    ldr     r0, =env_buf
    movs    r1, #MCRS_BOARD_PROMICRO
    movs    r2, #MCRS_ROLE_REPEATER
    movs    r3, #42
    bl      build_manifest
    mov     r6, r0                  /* mlen = 58 */
    movs    r0, #0; str r0, [sp, #0]
    ldr     r0, =env_buf
    mov     r1, r6
    ldr     r2, =prv_a
    ldr     r3, =pub_a
    bl      sign_manifest_into
    mov     r6, r0                  /* total env_len = 155 */

    /* 11b. Send REQ_TYPE_OTA_MANIFEST in 2 pieces (0..80, 80..155) */
    ldr     r7, =ota_req_buf
    movs    r0, #0;   strb r0, [r7, #0]; strb r0, [r7, #1]   /* offset=0 */
    strb    r6, [r7, #2]; lsrs r0, r6, #8; strb r0, [r7, #3] /* total=155 */
    movs    r0, #80;  strb r0, [r7, #4]                      /* len=80 */
    ldr     r1, =env_buf
    movs    r2, #0
1:  ldrb    r3, [r1, r2]; adds r12, r2, #5; strb r3, [r7, r12]
    adds    r2, r2, #1; cmp r2, #80; blo 1b
    ldr     r0, =ota_rsp_buf; str r0, [sp, #0]
    movs    r0, #256;         str r0, [sp, #4]
    mov     r0, r5
    movs    r1, #REQ_TYPE_OTA_MANIFEST
    mov     r2, r7
    movs    r3, #85
    bl      mc_ota_handle_req
    ldr     r1, =ota_rsp_buf
    ldrb    r0, [r1, #0]; cmp r0, #0; bne .Lota_e2e_fail

    /* Piece 2: offset=80, len=75 */
    movs    r0, #80; strb r0, [r7, #0]; movs r0, #0; strb r0, [r7, #1]
    strb    r6, [r7, #2]; lsrs r0, r6, #8; strb r0, [r7, #3]
    subs    r8, r6, #80             /* 75 */
    strb    r8, [r7, #4]
    ldr     r1, =env_buf; adds r1, r1, #80
    movs    r2, #0
2:  ldrb    r3, [r1, r2]; adds r12, r2, #5; strb r3, [r7, r12]
    adds    r2, r2, #1; cmp r2, r8; blo 2b
    ldr     r0, =ota_rsp_buf; str r0, [sp, #0]
    movs    r0, #256;         str r0, [sp, #4]
    mov     r0, r5
    movs    r1, #REQ_TYPE_OTA_MANIFEST
    mov     r2, r7
    adds    r3, r8, #5
    bl      mc_ota_handle_req
    ldr     r1, =ota_rsp_buf
    ldrb    r0, [r1, #0]; cmp r0, #0; bne .Lota_e2e_fail

    /* 11c. REQ_TYPE_OTA_BEGIN (size=201, sha256=vec_nrf_sha256, chunk=64, flags=ZLIB|CRC32, raw_size=320) */
    ldr     r7, =ota_req_buf
    movs    r0, #201; str r0, [r7, #0]
    ldr     r1, =vec_nrf_sha256
    movs    r2, #0
3:  ldrb    r3, [r1, r2]; adds r12, r2, #4; strb r3, [r7, r12]
    adds    r2, r2, #1; cmp r2, #32; blo 3b
    movs    r0, #64;  strb r0, [r7, #36]; movs r0, #0; strb r0, [r7, #37]
    movs    r0, #(OTA_FLAG_ZLIB | OTA_FLAG_CRC32); strb r0, [r7, #38]
    movw    r0, #320
    strb    r0, [r7, #39]; lsrs r0, r0, #8; strb r0, [r7, #40]
    movs    r0, #0; strb r0, [r7, #41]; strb r0, [r7, #42]

    ldr     r0, =ota_rsp_buf; str r0, [sp, #0]
    movs    r0, #256;         str r0, [sp, #4]
    mov     r0, r5
    movs    r1, #REQ_TYPE_OTA_BEGIN
    mov     r2, r7
    movs    r3, #43
    bl      mc_ota_handle_req
    ldr     r1, =ota_rsp_buf
    ldrb    r0, [r1, #0]; cmp r0, #0; bne .Lota_e2e_fail
    ldrb    r0, [r1, #1]; cmp r0, #4; bne .Lota_e2e_fail /* total_chunks == 4 (64+64+64+9=201) */

    /* Claim session ownership (#47) */
    mov     r0, r5
    bl      mc_ota_claim_owner
    mov     r9, r0                  /* gen */
    cmp     r9, #0; beq .Lota_e2e_fail

    /* 11d. Send DATA out-of-order: chunk 3 (9B, good), chunk 1 (64B, CORRUPT CRC), chunk 0 (64B, good), dup chunk 3 */
    movs    r0, #1; str r0, [sp, #0]; movs r0, #0; str r0, [sp, #4]
    mov     r0, r5; movs r1, #3; ldr r2, =vec_nrf_zlib; adds r2, r2, #192; movs r3, #9
    bl      send_ota_data_chunk

    movs    r0, #1; str r0, [sp, #0]; movs r0, #1; str r0, [sp, #4] /* CORRUPT CRC! */
    mov     r0, r5; movs r1, #1; ldr r2, =vec_nrf_zlib; adds r2, r2, #64; movs r3, #64
    bl      send_ota_data_chunk

    movs    r0, #1; str r0, [sp, #0]; movs r0, #0; str r0, [sp, #4]
    mov     r0, r5; movs r1, #0; ldr r2, =vec_nrf_zlib; movs r3, #64
    bl      send_ota_data_chunk

    /* Duplicate chunk 3 (must be ignored) */
    movs    r0, #1; str r0, [sp, #0]; movs r0, #0; str r0, [sp, #4]
    mov     r0, r5; movs r1, #3; ldr r2, =vec_nrf_zlib; adds r2, r2, #192; movs r3, #9
    bl      send_ota_data_chunk

    /* 11e. REQ_TYPE_OTA_STATUS -> expect status=0, received=2, total=4, n=2, missing=[1, 2] */
    ldr     r7, =ota_req_buf
    movs    r0, #0; strh r0, [r7]
    ldr     r0, =ota_rsp_buf; str r0, [sp, #0]
    movs    r0, #256;         str r0, [sp, #4]
    mov     r0, r5
    movs    r1, #REQ_TYPE_OTA_STATUS
    mov     r2, r7
    movs    r3, #2
    bl      mc_ota_handle_req
    cmp     r0, #10; bne .Lota_e2e_fail
    ldr     r1, =ota_rsp_buf
    ldrb    r0, [r1, #0]; cmp r0, #0; bne .Lota_e2e_fail /* ok */
    ldrb    r0, [r1, #1]; cmp r0, #2; bne .Lota_e2e_fail /* received=2 */
    ldrb    r0, [r1, #3]; cmp r0, #4; bne .Lota_e2e_fail /* total=4 */
    ldrb    r0, [r1, #5]; cmp r0, #2; bne .Lota_e2e_fail /* n=2 */
    ldrb    r0, [r1, #6]; cmp r0, #1; bne .Lota_e2e_fail /* missing[0]=1 */
    ldrb    r0, [r1, #8]; cmp r0, #2; bne .Lota_e2e_fail /* missing[1]=2 */

    /* 11f. Send remaining chunks 2 and 1 with valid CRC */
    movs    r0, #1; str r0, [sp, #0]; movs r0, #0; str r0, [sp, #4]
    mov     r0, r5; movs r1, #2; ldr r2, =vec_nrf_zlib; adds r2, r2, #128; movs r3, #64
    bl      send_ota_data_chunk
    movs    r0, #1; str r0, [sp, #0]; movs r0, #0; str r0, [sp, #4]
    mov     r0, r5; movs r1, #1; ldr r2, =vec_nrf_zlib; adds r2, r2, #64; movs r3, #64
    bl      send_ota_data_chunk

    /* 11g. COMMIT without allow_no_rollback -> MUST return OTA_ERR_NO_ROLLBACK_SPACE (15)
     *      and KEEP session alive & owned (#25 + #47)! */
    ldr     r7, =ota_req_buf
    movs    r0, #0; strb r0, [r7]
    ldr     r0, =ota_rsp_buf; str r0, [sp, #0]
    movs    r0, #256;         str r0, [sp, #4]
    mov     r0, r5
    movs    r1, #REQ_TYPE_OTA_COMMIT
    mov     r2, r7
    movs    r3, #1
    bl      mc_ota_handle_req
    ldr     r1, =ota_rsp_buf
    ldrb    r0, [r1, #0]
    cmp     r0, #OTA_ERR_NO_ROLLBACK_SPACE
    bne     .Lota_e2e_fail

    /* Verify session STILL owned by gen (r9) after NoRollbackSpace! */
    mov     r0, r5
    mov     r1, r9
    bl      mc_ota_owns_session
    cmp     r0, #1; bne .Lota_e2e_fail

    /* 11h. COMMIT with OTA_COMMIT_ALLOW_NO_ROLLBACK -> MUST succeed (0) & activate! */
    movs    r0, #OTA_COMMIT_ALLOW_NO_ROLLBACK; strb r0, [r7]
    ldr     r0, =ota_rsp_buf; str r0, [sp, #0]
    movs    r0, #256;         str r0, [sp, #4]
    mov     r0, r5
    movs    r1, #REQ_TYPE_OTA_COMMIT
    mov     r2, r7
    movs    r3, #1
    bl      mc_ota_handle_req
    ldr     r1, =ota_rsp_buf
    ldrb    r0, [r1, #0]; cmp r0, #OTA_ERR_OK; bne .Lota_e2e_fail

    /* Verify activated == 1 and SHA-256(mock_slot[0..320]) == vec_nrf_sha256! */
    ldr     r4, =mock_ctx
    ldr     r0, [r4, #MT_ACTIVATED]; cmp r0, #1; bne .Lota_e2e_fail
    ldr     r0, =mock_slot
    movw    r1, #320
    ldr     r2, =buf_sha
    bl      mc_sha256
    ldr     r0, =buf_sha
    ldr     r1, =vec_nrf_sha256
    movs    r2, #32
    bl      memeq
    mov     r1, r0
    b       .Lota_e2e_rep
.Lota_e2e_fail:
    movs    r1, #0
.Lota_e2e_rep:
    ldr     r0, =t_ota_e2e
    bl      print_result

    /* ---- 12. Session Ownership Takeover + ABORT (#47) ---- */
    ldr     r0, =ota_sess
    ldr     r1, =mock_vt
    ldr     r2, =mock_ctx
    bl      mc_ota_init
    ldr     r5, =ota_sess

    /* BEGIN raw session 1 (128B, chunk=64) */
    ldr     r7, =ota_req_buf
    movs    r0, #128; str r0, [r7, #0]
    movs    r0, #64;  strb r0, [r7, #36]; movs r0, #0; strb r0, [r7, #37]
    ldr     r0, =ota_rsp_buf; str r0, [sp, #0]
    movs    r0, #256;         str r0, [sp, #4]
    mov     r0, r5; movs r1, #REQ_TYPE_OTA_BEGIN; mov r2, r7; movs r3, #38
    bl      mc_ota_handle_req
    mov     r0, r5; bl mc_ota_claim_owner
    mov     r8, r0                  /* gen1 */
    mov     r0, r5; mov r1, r8; bl mc_ota_owns_session
    cmp     r0, #1; bne .Lown_fail

    /* Another actor calls BEGIN -> takes over session -> gen2 != gen1, gen1 no longer owns! */
    ldr     r0, =ota_rsp_buf; str r0, [sp, #0]
    movs    r0, #256;         str r0, [sp, #4]
    mov     r0, r5; movs r1, #REQ_TYPE_OTA_BEGIN; mov r2, r7; movs r3, #38
    bl      mc_ota_handle_req
    mov     r0, r5; mov r1, r8; bl mc_ota_owns_session
    cmp     r0, #0; bne .Lown_fail  /* gen1 MUST NOT own new session! */
    mov     r0, r5; bl mc_ota_claim_owner
    mov     r9, r0                  /* gen2 */
    cmp     r8, r9; beq .Lown_fail

    /* ABORT clears session and invalidates gen2 */
    ldr     r0, =ota_rsp_buf; str r0, [sp, #0]
    movs    r0, #256;         str r0, [sp, #4]
    mov     r0, r5; movs r1, #REQ_TYPE_OTA_ABORT; mov r2, r7; movs r3, #0
    bl      mc_ota_handle_req
    mov     r0, r5; mov r1, r9; bl mc_ota_owns_session
    cmp     r0, #0; bne .Lown_fail

    /* STATUS after ABORT returns OTA_ERR_NO_SESSION */
    ldr     r0, =ota_rsp_buf; str r0, [sp, #0]
    movs    r0, #256;         str r0, [sp, #4]
    mov     r0, r5; movs r1, #REQ_TYPE_OTA_STATUS; mov r2, r7; movs r3, #0
    bl      mc_ota_handle_req
    ldr     r1, =ota_rsp_buf
    ldrb    r0, [r1, #0]
    cmp     r0, #OTA_ERR_NO_SESSION
    bne     .Lown_fail
    movs    r1, #1
    b       .Lown_rep
.Lown_fail:
    movs    r1, #0
.Lown_rep:
    ldr     r0, =t_ota_owner47
    bl      print_result

    /* ---- 13. ESP32-C6 Image Verification (0xE9 + chip_id=0x000D + appended SHA-256) ---- */
    ldr     r4, =mock_ctx
    movs    r0, #OTA_ESP_CHIP_ESP32C6; str r0, [r4, #MT_FORMAT]
    movs    r0, #0; str r0, [r4, #MT_FAIL_NO_RB]; str r0, [r4, #MT_ACTIVATED]
    ldr     r0, =ota_sess; ldr r1, =mock_vt; mov r2, r4; bl mc_ota_init

    /* Construct 128-byte synthetic ESP32-C6 image (96B body + 32B SHA-256) */
    ldr     r6, =esp_img_buf
    movs    r0, #0
1:  strb    r0, [r6, r0]; adds r0, r0, #1; cmp r0, #96; blo 1b
    movs    r0, #OTA_ESP_IMAGE_MAGIC; strb r0, [r6, #0]
    movs    r0, #OTA_ESP_CHIP_ESP32C6; strb r0, [r6, #12]; movs r0, #0; strb r0, [r6, #13]
    movs    r0, #1; strb r0, [r6, #23]  /* hash_appended = 1 */
    mov     r0, r6; movs r1, #96; adds r2, r6, #96; bl mc_sha256
    mov     r0, r6; movs r1, #128; ldr r2, =buf_sha; bl mc_sha256

    /* BEGIN raw 128B (chunk=64) -> send 2 chunks -> COMMIT */
    ldr     r7, =ota_req_buf
    movs    r0, #128; str r0, [r7, #0]
    ldr     r1, =buf_sha; movs r2, #0
2:  ldrb    r3, [r1, r2]; adds r12, r2, #4; strb r3, [r7, r12]
    adds    r2, r2, #1; cmp r2, #32; blo 2b
    movs    r0, #64; strb r0, [r7, #36]; movs r0, #0; strb r0, [r7, #37]

    ldr     r5, =ota_sess
    ldr     r0, =ota_rsp_buf; str r0, [sp, #0]; movs r0, #256; str r0, [sp, #4]
    mov     r0, r5; movs r1, #REQ_TYPE_OTA_BEGIN; mov r2, r7; movs r3, #38
    bl      mc_ota_handle_req
    movs    r0, #0; str r0, [sp, #0]; str r0, [sp, #4]
    mov     r0, r5; movs r1, #0; mov r2, r6; movs r3, #64; bl send_ota_data_chunk
    movs    r0, #0; str r0, [sp, #0]; str r0, [sp, #4]
    mov     r0, r5; movs r1, #1; adds r2, r6, #64; movs r3, #64; bl send_ota_data_chunk
    ldr     r0, =ota_rsp_buf; str r0, [sp, #0]; movs r0, #256; str r0, [sp, #4]
    mov     r0, r5; movs r1, #REQ_TYPE_OTA_COMMIT; mov r2, r7; movs r3, #0
    bl      mc_ota_handle_req
    ldr     r1, =ota_rsp_buf
    ldrb    r0, [r1, #0]
    cmp     r0, #OTA_ERR_OK
    ite     eq
    moveq   r1, #1
    movne   r1, #0
    ldr     r0, =t_ota_esp_c6
    bl      print_result

    /* ---- 14. mc_fwstate_boot_trial & mc_fwstate_confirm (3-boot rollback #29) ---- */
    ldr     r4, =fw_state
    movs    r0, #0; str r0, [r4, #0]; str r0, [r4, #4]; str r0, [r4, #8]
    /* Normal -> 0 */
    mov     r0, r4; bl mc_fwstate_boot_trial; cmp r0, #0; bne .Lfw_fail
    /* Start trial (trial_active=1, boots=0): boots 1, 2, 3 -> 1; 4th -> 2 (rollback!) */
    movs    r0, #1; strb r0, [r4, #FW_TRIAL_ACTIVE]
    mov     r0, r4; bl mc_fwstate_boot_trial; cmp r0, #1; bne .Lfw_fail
    mov     r0, r4; bl mc_fwstate_boot_trial; cmp r0, #1; bne .Lfw_fail
    mov     r0, r4; bl mc_fwstate_boot_trial; cmp r0, #1; bne .Lfw_fail
    mov     r0, r4; bl mc_fwstate_boot_trial; cmp r0, #2; bne .Lfw_fail
    /* Confirm resets trial -> next boot returns 0 */
    movs    r0, #1; strb r0, [r4, #FW_TRIAL_ACTIVE]
    movs    r0, #0; strb r0, [r4, #FW_BOOTS]
    mov     r0, r4; bl mc_fwstate_boot_trial; cmp r0, #1; bne .Lfw_fail
    mov     r0, r4; bl mc_fwstate_confirm
    mov     r0, r4; bl mc_fwstate_boot_trial; cmp r0, #0; bne .Lfw_fail
    movs    r1, #1
    b       .Lfw_rep
.Lfw_fail:
    movs    r1, #0
.Lfw_rep:
    ldr     r0, =t_fwstate_29
    bl      print_result

    /* ---- 15. mc_fwpull_next_backoff_ms (adaptive RTT + 8->12->18->27->40.5->60s #40) ---- */
    movs    r0, #0; movs r1, #0; bl mc_fwpull_next_backoff_ms; movw r2, #8000;  cmp r0, r2; bne .Lfp_fail
    movs    r0, #1; movs r1, #0; bl mc_fwpull_next_backoff_ms; movw r2, #12000; cmp r0, r2; bne .Lfp_fail
    movs    r0, #2; movs r1, #0; bl mc_fwpull_next_backoff_ms; movw r2, #18000; cmp r0, r2; bne .Lfp_fail
    movs    r0, #3; movs r1, #0; bl mc_fwpull_next_backoff_ms; movw r2, #27000; cmp r0, r2; bne .Lfp_fail
    movs    r0, #4; movs r1, #0; bl mc_fwpull_next_backoff_ms; movw r2, #40500; cmp r0, r2; bne .Lfp_fail
    movs    r0, #5; movs r1, #0; bl mc_fwpull_next_backoff_ms; movw r2, #60000; cmp r0, r2; bne .Lfp_fail
    movs    r0, #6; movs r1, #0; bl mc_fwpull_next_backoff_ms; movw r2, #60000; cmp r0, r2; bne .Lfp_fail
    /* Adaptive RTT=10000 -> base 14000, retry 1 -> 21000, retry 4 -> 60000 */
    movs    r0, #0; movw r1, #10000; bl mc_fwpull_next_backoff_ms; movw r2, #14000; cmp r0, r2; bne .Lfp_fail
    movs    r0, #1; movw r1, #10000; bl mc_fwpull_next_backoff_ms; movw r2, #21000; cmp r0, r2; bne .Lfp_fail
    movs    r0, #4; movw r1, #10000; bl mc_fwpull_next_backoff_ms; movw r2, #60000; cmp r0, r2; bne .Lfp_fail
    /* High RTT=50000 -> clamped at 30000, retry 2 -> 60000 */
    movs    r0, #0; movw r1, #50000; bl mc_fwpull_next_backoff_ms; movw r2, #30000; cmp r0, r2; bne .Lfp_fail
    movs    r0, #2; movw r1, #50000; bl mc_fwpull_next_backoff_ms; movw r2, #60000; cmp r0, r2; bne .Lfp_fail
    movs    r1, #1
    b       .Lfp_rep
.Lfp_fail:
    movs    r1, #0
.Lfp_rep:
    ldr     r0, =t_fwpull_40
    bl      print_result

    /* All passed! */
    ldr     r0, =msg_all_ok
    movs    r1, #msg_all_ok_len
    bl      sys_write
    movs    r0, #0
    bl      sys_exit
    .size _start, . - _start
