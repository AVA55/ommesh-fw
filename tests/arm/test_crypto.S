/* ============================================================================
 * MeshCore Pure Assembly — Standalone ARM Thumb-2 Crypto Test Runner (QEMU)
 * Linux EABI syscalls (r7=4 sys_write, r7=1 sys_exit, svc #0).
 * Verifies EVERY vector from tools/vectors.json plus streaming, negative,
 * tampered-MAC, tampered-sig, symmetry, neutral, off-curve & small-order tests.
 * ============================================================================ */

    .syntax unified
    .cpu cortex-m4
    .thumb

    .section .rodata, "a", %progbits
    .balign 4

/* --- Messages --- */
msg_pass_pfx: .ascii "[PASS] "
msg_fail_pfx: .ascii "[FAIL] "
msg_nl:       .ascii "\n"
msg_all_ok:   .ascii "=== ALL ARM CRYPTO TESTS PASSED ===\n"
.equ msg_all_ok_len, . - msg_all_ok

/* Test names */
t_sha256_empty:     .asciz "sha256_empty"
t_sha256_abc:       .asciz "sha256_abc"
t_sha256_stream:    .asciz "sha256_streaming"
t_sha512_abc:       .asciz "sha512_abc"
t_sha512_stream:    .asciz "sha512_streaming"
t_sha512_112:       .asciz "sha512_112_2blk_pad"
t_sha512_200:       .asciz "sha512_200_multiblk"
t_hmac_vec1:        .asciz "hmac_sha256_vec1"
t_hmac_long:        .asciz "hmac_sha256_long_key"
t_aes_enc:          .asciz "aes128_fips197_encrypt"
t_aes_dec:          .asciz "aes128_fips197_decrypt"
t_etm:              .asciz "mc_encrypt_then_mac"
t_mtd:              .asciz "mc_mac_then_decrypt"
t_mtd_tamper:       .asciz "mc_mac_then_decrypt_tampered"
t_mtd_badlen:       .asciz "mc_mac_then_decrypt_badlen"
t_rfc_keygen:       .asciz "rfc8032_test1_keygen"
t_rfc_sign:         .asciz "rfc8032_test1_sign"
t_rfc_verify:       .asciz "rfc8032_test1_verify"
t_rfc_reject:       .asciz "rfc8032_test1_reject_tampered"
t_rfc_noncanon:     .asciz "ed25519_reject_noncanon_S"
t_orlp_keygen:      .asciz "orlp_keygen_a_b"
t_orlp_derive:      .asciz "orlp_derive_pub"
t_orlp_sign:        .asciz "orlp_sign"
t_orlp_verify:      .asciz "orlp_verify"
t_orlp_ecdh:        .asciz "orlp_ecdh_shared"
t_orlp_sym:         .asciz "orlp_ecdh_symmetry"
t_orlp_neutral:     .asciz "orlp_ecdh_reject_neutral"
t_orlp_offcurve:    .asciz "orlp_ecdh_reject_off_curve"
t_orlp_smallord:    .asciz "orlp_ecdh_reject_small_order"

    .balign 4
/* --- Golden Test Vectors (byte-exact from tools/vectors.json) --- */
vec_abc:
    .ascii "abc"

vec_sha256_empty_exp:
    .byte 0xe3,0xb0,0xc4,0x42,0x98,0xfc,0x1c,0x14,0x9a,0xfb,0xf4,0xc8,0x99,0x6f,0xb9,0x24
    .byte 0x27,0xae,0x41,0xe4,0x64,0x9b,0x93,0x4c,0xa4,0x95,0x99,0x1b,0x78,0x52,0xb8,0x55

vec_sha256_abc_exp:
    .byte 0xba,0x78,0x16,0xbf,0x8f,0x01,0xcf,0xea,0x41,0x41,0x40,0xde,0x5d,0xae,0x22,0x23
    .byte 0xb0,0x03,0x61,0xa3,0x96,0x17,0x7a,0x9c,0xb4,0x10,0xff,0x61,0xf2,0x00,0x15,0xad

vec_sha512_abc_exp:
    .byte 0xdd,0xaf,0x35,0xa1,0x93,0x61,0x7a,0xba,0xcc,0x41,0x73,0x49,0xae,0x20,0x41,0x31
    .byte 0x12,0xe6,0xfa,0x4e,0x89,0xa9,0x7e,0xa2,0x0a,0x9e,0xee,0xe6,0x4b,0x55,0xd3,0x9a
    .byte 0x21,0x92,0x99,0x2a,0x27,0x4f,0xc1,0xa8,0x36,0xba,0x3c,0x23,0xa3,0xfe,0xeb,0xbd
    .byte 0x45,0x4d,0x44,0x23,0x64,0x3c,0xe8,0x0e,0x2a,0x9a,0xc9,0x4f,0xa5,0x4c,0xa4,0x9f

vec_sha512_112_msg:
    .ascii "abcdefghbcdefghicdefghijdefghijkefghijklfghijklmghijklmnhijklmnoijklmnopjklmnopqklmnopqrlmnopqrsmnopqrstnopqrstu"
vec_sha512_112_exp:
    .byte 0x8e,0x95,0x9b,0x75,0xda,0xe3,0x13,0xda,0x8c,0xf4,0xf7,0x28,0x14,0xfc,0x14,0x3f
    .byte 0x8f,0x77,0x79,0xc6,0xeb,0x9f,0x7f,0xa1,0x72,0x99,0xae,0xad,0xb6,0x88,0x90,0x18
    .byte 0x50,0x1d,0x28,0x9e,0x49,0x00,0xf7,0xe4,0x33,0x1b,0x99,0xde,0xc4,0xb5,0x43,0x3a
    .byte 0xc7,0xd3,0x29,0xee,0xb6,0xdd,0x26,0x54,0x5e,0x96,0xe5,0x5b,0x87,0x4b,0xe9,0x09

vec_sha512_200_msg:
    .fill 200, 1, 0x41
vec_sha512_200_exp:
    .byte 0x86,0xd2,0x10,0xb9,0x46,0xc9,0x1c,0x53,0xa5,0x00,0x85,0x34,0xf9,0x45,0x02,0x43
    .byte 0x4f,0xf5,0x69,0x8a,0xb2,0xfa,0xbd,0xc0,0xc7,0x2a,0x63,0x6c,0x6a,0x25,0xd7,0x56
    .byte 0xa9,0xd9,0x8b,0x20,0xaa,0xdd,0x1a,0xa1,0xdb,0xab,0x87,0x90,0xea,0xd0,0x2d,0xd8
    .byte 0xda,0xca,0x16,0x37,0x58,0xb5,0x2f,0x40,0x87,0x11,0x0e,0xc0,0x14,0xb4,0xb6,0x44

vec_hmac1_key:
    .fill 20, 1, 0x0b
vec_hmac1_msg:
    .ascii "Hi There"
vec_hmac1_exp:
    .byte 0xb0,0x34,0x4c,0x61,0xd8,0xdb,0x38,0x53,0x5c,0xa8,0xaf,0xce,0xaf,0x0b,0xf1,0x2b
    .byte 0x88,0x1d,0xc2,0x00,0xc9,0x83,0x3d,0xa7,0x26,0xe9,0x37,0x6c,0x2e,0x32,0xcf,0xf7

/* RFC 4231 test case 6 (key > 64 bytes) */
vec_hmac6_key:
    .fill 131, 1, 0xaa
vec_hmac6_msg:
    .ascii "Test Using Larger Than Block-Size Key - Hash Key First"
.equ vec_hmac6_msg_len, . - vec_hmac6_msg
vec_hmac6_exp:
    .byte 0x60,0xe4,0x31,0x59,0x1e,0xe0,0xb6,0x7f,0x0d,0x8a,0x26,0xaa,0xcb,0xf5,0xb7,0x7f
    .byte 0x8e,0x0b,0xc6,0x21,0x37,0x28,0xc5,0x14,0x05,0x46,0x04,0x0f,0x0e,0xe3,0x7f,0x54

vec_aes_key:
    .byte 0x2b,0x7e,0x15,0x16,0x28,0xae,0xd2,0xa6,0xab,0xf7,0x15,0x88,0x09,0xcf,0x4f,0x3c
vec_aes_pt:
    .byte 0x32,0x43,0xf6,0xa8,0x88,0x5a,0x30,0x8d,0x31,0x31,0x98,0xa2,0xe0,0x37,0x07,0x34
vec_aes_ct:
    .byte 0x39,0x25,0x84,0x1d,0x02,0xdc,0x09,0xfb,0xdc,0x11,0x85,0x97,0x19,0x6a,0x0b,0x32

vec_etm_secret:
    .byte 0x00,0x01,0x02,0x03,0x04,0x05,0x06,0x07,0x08,0x09,0x0a,0x0b,0x0c,0x0d,0x0e,0x0f
    .byte 0x10,0x11,0x12,0x13,0x14,0x15,0x16,0x17,0x18,0x19,0x1a,0x1b,0x1c,0x1d,0x1e,0x1f
vec_etm_pt:
    .ascii "Hello MeshCore ASM!"
.equ vec_etm_pt_len, . - vec_etm_pt
vec_etm_pt_padded:
    .ascii "Hello MeshCore ASM!"
    .fill 13, 1, 0x00
vec_etm_out_exp:
    .byte 0x96,0xb5,0xe7,0x66,0x93,0x63,0x73,0xc5,0xcc,0x04,0x9c,0x75,0x4b,0x5f,0x52,0x18
    .byte 0x8e,0xf8,0xe3,0xb3,0x84,0x44,0x58,0x4d,0x45,0x97,0xcf,0x09,0x62,0x6f,0x5f,0x2c
    .byte 0xbb,0x6d

vec_rfc1_seed:
    .byte 0x9d,0x61,0xb1,0x9d,0xef,0xfd,0x5a,0x60,0xba,0x84,0x4a,0xf4,0x92,0xec,0x2c,0xc4
    .byte 0x44,0x49,0xc5,0x69,0x7b,0x32,0x69,0x19,0x70,0x3b,0xac,0x03,0x1c,0xae,0x7f,0x60
vec_rfc1_pub:
    .byte 0xd7,0x5a,0x98,0x01,0x82,0xb1,0x0a,0xb7,0xd5,0x4b,0xfe,0xd3,0xc9,0x64,0x07,0x3a
    .byte 0x0e,0xe1,0x72,0xf3,0xda,0xa6,0x23,0x25,0xaf,0x02,0x1a,0x68,0xf7,0x07,0x51,0x1a
vec_rfc1_sig:
    .byte 0xe5,0x56,0x43,0x00,0xc3,0x60,0xac,0x72,0x90,0x86,0xe2,0xcc,0x80,0x6e,0x82,0x8a
    .byte 0x84,0x87,0x7f,0x1e,0xb8,0xe5,0xd9,0x74,0xd8,0x73,0xe0,0x65,0x22,0x49,0x01,0x55
    .byte 0x5f,0xb8,0x82,0x15,0x90,0xa3,0x3b,0xac,0xc6,0x1e,0x39,0x70,0x1c,0xf9,0xb4,0x6b
    .byte 0xd2,0x5b,0xf5,0xf0,0x59,0x5b,0xbe,0x24,0x65,0x51,0x41,0x43,0x8e,0x7a,0x10,0x0b
vec_bad_msg:
    .ascii "x"

vec_orlp_seed_a:
    .byte 0x01,0x08,0x0f,0x16,0x1d,0x24,0x2b,0x32,0x39,0x40,0x47,0x4e,0x55,0x5c,0x63,0x6a
    .byte 0x71,0x78,0x7f,0x86,0x8d,0x94,0x9b,0xa2,0xa9,0xb0,0xb7,0xbe,0xc5,0xcc,0xd3,0xda
vec_orlp_seed_b:
    .byte 0xff,0xfc,0xf9,0xf6,0xf3,0xf0,0xed,0xea,0xe7,0xe4,0xe1,0xde,0xdb,0xd8,0xd5,0xd2
    .byte 0xcf,0xcc,0xc9,0xc6,0xc3,0xc0,0xbd,0xba,0xb7,0xb4,0xb1,0xae,0xab,0xa8,0xa5,0xa2
vec_orlp_a_pub:
    .byte 0xe4,0x03,0x09,0x98,0xcf,0xd5,0xad,0x17,0x23,0xc1,0x69,0xf9,0x56,0xaa,0x0b,0x9e
    .byte 0xb8,0x61,0x9b,0x59,0x92,0xbd,0x61,0x2c,0x2a,0xf4,0x28,0xeb,0xc7,0x9f,0x8d,0xf0
vec_orlp_a_prv:
    .byte 0x70,0xbf,0x4a,0xd3,0x5f,0x75,0x69,0xb7,0x18,0xb6,0xbb,0x9f,0xbd,0x57,0xd9,0xdf
    .byte 0x4e,0x28,0xa1,0x0b,0x53,0x50,0x4d,0x45,0x59,0x17,0xa0,0x89,0x32,0x57,0xc3,0x65
    .byte 0xbf,0xa3,0x0c,0x91,0xfd,0x63,0x90,0x26,0xb1,0x82,0xf3,0xfd,0xd6,0xcd,0xe6,0x66
    .byte 0x67,0x78,0x3d,0x86,0x10,0xfc,0xc0,0x08,0x24,0x98,0xf1,0x2d,0x49,0xe5,0xe5,0x4f
vec_orlp_b_pub:
    .byte 0x1f,0xf4,0x49,0x45,0x47,0x87,0xa6,0x31,0x92,0xc0,0x8d,0xbb,0xf6,0xa9,0x7e,0xdb
    .byte 0x61,0x5a,0xba,0x0b,0xb1,0x61,0x8a,0x3e,0xe9,0xb9,0xa5,0x5d,0x46,0x31,0xa0,0x5d
vec_orlp_msg:
    .ascii "MeshCore advert message"
.equ vec_orlp_msg_len, . - vec_orlp_msg
vec_orlp_sig:
    .byte 0x4f,0x1f,0xf5,0xac,0xd0,0x16,0xed,0x42,0x8f,0x95,0x7b,0x28,0x9d,0x95,0x18,0x53
    .byte 0x89,0xf6,0x87,0x8d,0x7e,0x16,0x09,0x2b,0x9d,0x95,0xe9,0x32,0x1c,0xd1,0x37,0xd9
    .byte 0x46,0xdf,0x6b,0x1b,0x5e,0xb1,0x17,0x10,0xf4,0x4e,0x4e,0xed,0x6a,0x26,0x81,0xfd
    .byte 0xc3,0x4a,0x83,0x86,0x38,0x7c,0x44,0x69,0xe0,0xf3,0xd1,0x02,0x5b,0xab,0x05,0x02
vec_orlp_ecdh:
    .byte 0xd8,0xd4,0xbd,0xe8,0x71,0xff,0xa6,0xbb,0xd5,0xb6,0xad,0x71,0xe0,0x67,0xba,0x50
    .byte 0x25,0x46,0xe3,0xd6,0x2d,0xe6,0x3e,0x47,0xcb,0x70,0x3f,0x6e,0x47,0xa1,0x66,0x58

vec_neutral_pt:
    .byte 0x01
    .fill 31, 1, 0x00

vec_offcurve_pt:
    .fill 32, 1, 0x02

/* Order-2 torsion point (0, -1) => y = p - 1 = 2^255 - 20 */
vec_order2_pt:
    .byte 0xec
    .fill 30, 1, 0xff
    .byte 0x7f

/* --- Scratch BSS Buffers --- */
    .section .bss, "aw", %nobits
    .balign 8
buf_out:      .space 128
buf_out2:     .space 128
buf_ctx:      .space 256
buf_rk:       .space 176
buf_prv_a:    .space 64
buf_pub_a:    .space 32
buf_prv_b:    .space 64
buf_pub_b:    .space 32
buf_sig:      .space 64
buf_ss1:      .space 32
buf_ss2:      .space 32

/* --- Helper Functions --- */
    .section .text, "ax", %progbits

/* sys_write(const char *buf, u32 len) */
    .thumb_func
    .type sys_write, %function
sys_write:
    push    {r7, lr}
    mov     r2, r1
    mov     r1, r0
    movs    r0, #1                  /* stdout */
    movs    r7, #4                  /* __NR_write */
    svc     #0
    pop     {r7, pc}
    .size sys_write, .-sys_write

/* sys_exit(u32 code) */
    .thumb_func
    .type sys_exit, %function
sys_exit:
    movs    r7, #1                  /* __NR_exit */
    svc     #0
    b       .
    .size sys_exit, .-sys_exit

/* print_cstr(const char *s) */
    .thumb_func
    .type print_cstr, %function
print_cstr:
    push    {r4, lr}
    mov     r4, r0
    movs    r1, #0
.Lstrlen:
    ldrb    r2, [r4, r1]
    cbz     r2, .Lstrlen_done
    adds    r1, r1, #1
    b       .Lstrlen
.Lstrlen_done:
    mov     r0, r4
    bl      sys_write
    pop     {r4, pc}
    .size print_cstr, .-print_cstr

/* print_result(const char *name, u32 ok) — exits(1) on fail! */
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
    .size print_result, .-print_result

/* memeq(const u8 *a, const u8 *b, u32 len) -> r0 (1=equal, 0=diff) */
    .thumb_func
    .type memeq, %function
memeq:
    push    {r4, lr}
    movs    r3, #0
.Lmeq_loop:
    cbz     r2, .Lmeq_done
    ldrb    r4, [r0], #1
    ldrb    r12, [r1], #1
    eor     r4, r4, r12
    orr     r3, r3, r4
    subs    r2, r2, #1
    b       .Lmeq_loop
.Lmeq_done:
    clz     r0, r3
    lsrs    r0, r0, #5
    pop     {r4, pc}
    .size memeq, .-memeq

/* ============================================================================
 * Entry Point: _start
 * ============================================================================ */
    .global _start
    .thumb_func
    .type _start, %function
_start:
    /* Align SP to 8 bytes */
    mov     r0, sp
    bic     r0, r0, #7
    mov     sp, r0
    sub     sp, sp, #16             /* scratch space for stack arguments */

    /* ---- 1. sha256_empty ---- */
    ldr     r0, =vec_abc
    movs    r1, #0
    ldr     r2, =buf_out
    bl      mc_sha256
    ldr     r0, =buf_out
    ldr     r1, =vec_sha256_empty_exp
    movs    r2, #32
    bl      memeq
    mov     r1, r0
    ldr     r0, =t_sha256_empty
    bl      print_result

    /* ---- 2. sha256_abc ---- */
    ldr     r0, =vec_abc
    movs    r1, #3
    ldr     r2, =buf_out
    bl      mc_sha256
    ldr     r0, =buf_out
    ldr     r1, =vec_sha256_abc_exp
    movs    r2, #32
    bl      memeq
    mov     r1, r0
    ldr     r0, =t_sha256_abc
    bl      print_result

    /* ---- 3. sha256_streaming (1 byte at a time: "a", "b", "c") ---- */
    ldr     r0, =buf_ctx
    bl      mc_sha256_init
    ldr     r0, =buf_ctx
    ldr     r1, =vec_abc
    movs    r2, #1
    bl      mc_sha256_update
    ldr     r0, =buf_ctx
    ldr     r1, =vec_abc
    adds    r1, r1, #1
    movs    r2, #2
    bl      mc_sha256_update
    ldr     r0, =buf_ctx
    ldr     r1, =buf_out
    bl      mc_sha256_final
    ldr     r0, =buf_out
    ldr     r1, =vec_sha256_abc_exp
    movs    r2, #32
    bl      memeq
    mov     r1, r0
    ldr     r0, =t_sha256_stream
    bl      print_result

    /* ---- 4. sha512_abc ---- */
    ldr     r0, =vec_abc
    movs    r1, #3
    ldr     r2, =buf_out
    bl      mc_sha512
    ldr     r0, =buf_out
    ldr     r1, =vec_sha512_abc_exp
    movs    r2, #64
    bl      memeq
    mov     r1, r0
    ldr     r0, =t_sha512_abc
    bl      print_result

    /* ---- 5. sha512_streaming ---- */
    ldr     r0, =buf_ctx
    bl      mc_sha512_init
    ldr     r0, =buf_ctx
    ldr     r1, =vec_abc
    movs    r2, #2
    bl      mc_sha512_update
    ldr     r0, =buf_ctx
    ldr     r1, =vec_abc
    adds    r1, r1, #2
    movs    r2, #1
    bl      mc_sha512_update
    ldr     r0, =buf_ctx
    ldr     r1, =buf_out
    bl      mc_sha512_final
    ldr     r0, =buf_out
    ldr     r1, =vec_sha512_abc_exp
    movs    r2, #64
    bl      memeq
    mov     r1, r0
    ldr     r0, =t_sha512_stream
    bl      print_result

    /* ---- 5b. sha512_112 (2-block final padding) ---- */
    ldr     r0, =vec_sha512_112_msg
    movs    r1, #112
    ldr     r2, =buf_out
    bl      mc_sha512
    ldr     r0, =buf_out
    ldr     r1, =vec_sha512_112_exp
    movs    r2, #64
    bl      memeq
    mov     r1, r0
    ldr     r0, =t_sha512_112
    bl      print_result

    /* ---- 5c. sha512_200 (multi-block fast path) ---- */
    ldr     r0, =vec_sha512_200_msg
    movs    r1, #200
    ldr     r2, =buf_out
    bl      mc_sha512
    ldr     r0, =buf_out
    ldr     r1, =vec_sha512_200_exp
    movs    r2, #64
    bl      memeq
    mov     r1, r0
    ldr     r0, =t_sha512_200
    bl      print_result

    /* ---- 6. hmac_sha256_vec1 ---- */
    ldr     r0, =buf_out
    str     r0, [sp, #0]
    movs    r0, #32
    str     r0, [sp, #4]
    ldr     r0, =vec_hmac1_key
    movs    r1, #20
    ldr     r2, =vec_hmac1_msg
    movs    r3, #8
    bl      mc_hmac_sha256
    ldr     r0, =buf_out
    ldr     r1, =vec_hmac1_exp
    movs    r2, #32
    bl      memeq
    mov     r1, r0
    ldr     r0, =t_hmac_vec1
    bl      print_result

    /* ---- 7. hmac_sha256_long_key (RFC 4231 TC6) ---- */
    ldr     r0, =buf_out
    str     r0, [sp, #0]
    movs    r0, #32
    str     r0, [sp, #4]
    ldr     r0, =vec_hmac6_key
    movs    r1, #131
    ldr     r2, =vec_hmac6_msg
    ldr     r3, =vec_hmac6_msg_len
    bl      mc_hmac_sha256
    ldr     r0, =buf_out
    ldr     r1, =vec_hmac6_exp
    movs    r2, #32
    bl      memeq
    mov     r1, r0
    ldr     r0, =t_hmac_long
    bl      print_result

    /* ---- 8. aes128_fips197 encrypt + decrypt roundtrip ---- */
    ldr     r0, =vec_aes_key
    ldr     r1, =buf_rk
    bl      mc_aes128_expand_key

    /* Copy pt to buf_out */
    ldr     r0, =vec_aes_pt
    ldr     r1, =buf_out
    movs    r2, #16
.Lcp_aes_pt:
    ldrb    r3, [r0], #1
    strb    r3, [r1], #1
    subs    r2, r2, #1
    bne     .Lcp_aes_pt

    ldr     r0, =buf_rk
    ldr     r1, =buf_out
    bl      mc_aes128_encrypt_block

    ldr     r0, =buf_out
    ldr     r1, =vec_aes_ct
    movs    r2, #16
    bl      memeq
    mov     r1, r0
    ldr     r0, =t_aes_enc
    bl      print_result

    /* Decrypt back to pt */
    ldr     r0, =buf_rk
    ldr     r1, =buf_out
    bl      mc_aes128_decrypt_block

    ldr     r0, =buf_out
    ldr     r1, =vec_aes_pt
    movs    r2, #16
    bl      memeq
    mov     r1, r0
    ldr     r0, =t_aes_dec
    bl      print_result

    /* ---- 9. mc_encrypt_then_mac + mc_mac_then_decrypt + tampered reject ---- */
    ldr     r0, =vec_etm_secret
    ldr     r1, =buf_out
    ldr     r2, =vec_etm_pt
    ldr     r3, =vec_etm_pt_len
    bl      mc_encrypt_then_mac
    cmp     r0, #34
    bne     .Lfail_etm
    ldr     r0, =buf_out
    ldr     r1, =vec_etm_out_exp
    movs    r2, #34
    bl      memeq
    b       .Lchk_etm
.Lfail_etm:
    movs    r0, #0
.Lchk_etm:
    mov     r1, r0
    ldr     r0, =t_etm
    bl      print_result

    /* mac_then_decrypt */
    ldr     r0, =vec_etm_secret
    ldr     r1, =buf_out2
    ldr     r2, =buf_out
    movs    r3, #34
    bl      mc_mac_then_decrypt
    cmp     r0, #32
    bne     .Lfail_mtd
    ldr     r0, =buf_out2
    ldr     r1, =vec_etm_pt_padded
    movs    r2, #32
    bl      memeq
    b       .Lchk_mtd
.Lfail_mtd:
    movs    r0, #0
.Lchk_mtd:
    mov     r1, r0
    ldr     r0, =t_mtd
    bl      print_result

    /* Tamper ciphertext byte 5 and verify mac_then_decrypt returns -1 */
    ldr     r2, =buf_out
    ldrb    r3, [r2, #5]
    eor     r3, r3, #1
    strb    r3, [r2, #5]
    ldr     r0, =vec_etm_secret
    ldr     r1, =buf_out2
    movs    r3, #34
    bl      mc_mac_then_decrypt
    cmn     r0, #1                  /* r0 == -1 ? */
    ite     eq
    moveq   r1, #1
    movne   r1, #0
    ldr     r0, =t_mtd_tamper
    bl      print_result

    /* Reject bad lengths (src_len=2 and src_len=17) */
    ldr     r0, =vec_etm_secret
    ldr     r1, =buf_out2
    ldr     r2, =buf_out
    movs    r3, #2
    bl      mc_mac_then_decrypt
    cmn     r0, #1
    ite     eq
    moveq   r4, #1
    movne   r4, #0
    ldr     r0, =vec_etm_secret
    ldr     r1, =buf_out2
    ldr     r2, =buf_out
    movs    r3, #17
    bl      mc_mac_then_decrypt
    cmn     r0, #1
    ite     eq
    moveq   r0, #1
    movne   r0, #0
    and     r1, r4, r0
    ldr     r0, =t_mtd_badlen
    bl      print_result

    /* ---- 10. rfc8032_test1 (keygen, sign, verify, reject tampered) ---- */
    ldr     r0, =vec_rfc1_seed
    ldr     r1, =buf_prv_a
    ldr     r2, =buf_pub_a
    bl      mc_ed25519_from_seed

    ldr     r0, =buf_pub_a
    ldr     r1, =vec_rfc1_pub
    movs    r2, #32
    bl      memeq
    mov     r1, r0
    ldr     r0, =t_rfc_keygen
    bl      print_result

    /* Sign empty message */
    ldr     r0, =buf_sig
    str     r0, [sp, #0]
    ldr     r0, =buf_prv_a
    ldr     r1, =buf_pub_a
    ldr     r2, =vec_abc
    movs    r3, #0
    bl      mc_ed25519_sign

    ldr     r0, =buf_sig
    ldr     r1, =vec_rfc1_sig
    movs    r2, #64
    bl      memeq
    mov     r1, r0
    ldr     r0, =t_rfc_sign
    bl      print_result

    /* Verify valid signature */
    ldr     r0, =buf_pub_a
    ldr     r1, =vec_abc
    movs    r2, #0
    ldr     r3, =buf_sig
    bl      mc_ed25519_verify
    mov     r1, r0
    ldr     r0, =t_rfc_verify
    bl      print_result

    /* Reject tampered message "x" */
    ldr     r0, =buf_pub_a
    ldr     r1, =vec_bad_msg
    movs    r2, #1
    ldr     r3, =buf_sig
    bl      mc_ed25519_verify
    eor     r1, r0, #1              /* expect 0 */
    ldr     r0, =t_rfc_reject
    bl      print_result

    /* Reject non-canonical S >= L (set top nibble of S[31] >= 0x10) */
    ldr     r3, =buf_sig
    ldrb    r0, [r3, #63]
    orr     r0, r0, #0x10
    strb    r0, [r3, #63]
    ldr     r0, =buf_pub_a
    ldr     r1, =vec_abc
    movs    r2, #0
    bl      mc_ed25519_verify
    eor     r1, r0, #1
    ldr     r0, =t_rfc_noncanon
    bl      print_result

    /* ---- 11. meshcore_upstream_orlp (seed_a, seed_b, pub, prv, sig, verify, ecdh) ---- */
    ldr     r0, =vec_orlp_seed_a
    ldr     r1, =buf_prv_a
    ldr     r2, =buf_pub_a
    bl      mc_ed25519_from_seed

    ldr     r0, =vec_orlp_seed_b
    ldr     r1, =buf_prv_b
    ldr     r2, =buf_pub_b
    bl      mc_ed25519_from_seed

    /* Check a_pub, a_prv, b_pub */
    ldr     r0, =buf_pub_a
    ldr     r1, =vec_orlp_a_pub
    movs    r2, #32
    bl      memeq
    mov     r4, r0
    ldr     r0, =buf_prv_a
    ldr     r1, =vec_orlp_a_prv
    movs    r2, #64
    bl      memeq
    and     r4, r4, r0
    ldr     r0, =buf_pub_b
    ldr     r1, =vec_orlp_b_pub
    movs    r2, #32
    bl      memeq
    and     r1, r4, r0
    ldr     r0, =t_orlp_keygen
    bl      print_result

    /* Check mc_ed25519_derive_pub(a_prv) == a_pub */
    ldr     r0, =buf_prv_a
    ldr     r1, =buf_out
    bl      mc_ed25519_derive_pub
    ldr     r0, =buf_out
    ldr     r1, =vec_orlp_a_pub
    movs    r2, #32
    bl      memeq
    mov     r1, r0
    ldr     r0, =t_orlp_derive
    bl      print_result

    /* Sign "MeshCore advert message" */
    ldr     r0, =buf_sig
    str     r0, [sp, #0]
    ldr     r0, =buf_prv_a
    ldr     r1, =buf_pub_a
    ldr     r2, =vec_orlp_msg
    ldr     r3, =vec_orlp_msg_len
    bl      mc_ed25519_sign
    ldr     r0, =buf_sig
    ldr     r1, =vec_orlp_sig
    movs    r2, #64
    bl      memeq
    mov     r1, r0
    ldr     r0, =t_orlp_sign
    bl      print_result

    /* Verify valid signature */
    ldr     r0, =buf_pub_a
    ldr     r1, =vec_orlp_msg
    ldr     r2, =vec_orlp_msg_len
    ldr     r3, =buf_sig
    bl      mc_ed25519_verify
    mov     r1, r0
    ldr     r0, =t_orlp_verify
    bl      print_result

    /* ECDH A * B == ecdh_shared */
    ldr     r0, =buf_prv_a
    ldr     r1, =buf_pub_b
    ldr     r2, =buf_ss1
    bl      mc_ed25519_key_exchange
    mov     r4, r0
    ldr     r0, =buf_ss1
    ldr     r1, =vec_orlp_ecdh
    movs    r2, #32
    bl      memeq
    and     r1, r4, r0
    ldr     r0, =t_orlp_ecdh
    bl      print_result

    /* ECDH symmetry: B * A == A * B */
    ldr     r0, =buf_prv_b
    ldr     r1, =buf_pub_a
    ldr     r2, =buf_ss2
    bl      mc_ed25519_key_exchange
    mov     r4, r0
    ldr     r0, =buf_ss1
    ldr     r1, =buf_ss2
    movs    r2, #32
    bl      memeq
    and     r1, r4, r0
    ldr     r0, =t_orlp_sym
    bl      print_result

    /* Reject neutral point [1, 0, ..., 0] */
    ldr     r0, =buf_prv_a
    ldr     r1, =vec_neutral_pt
    ldr     r2, =buf_ss2
    bl      mc_ed25519_key_exchange
    eor     r1, r0, #1
    ldr     r0, =t_orlp_neutral
    bl      print_result

    /* Reject off-curve point [2, 2, ..., 2] */
    ldr     r0, =buf_prv_a
    ldr     r1, =vec_offcurve_pt
    ldr     r2, =buf_ss2
    bl      mc_ed25519_key_exchange
    eor     r1, r0, #1
    ldr     r0, =t_orlp_offcurve
    bl      print_result

    /* Reject order-2 small-order point (0, -1) */
    ldr     r0, =buf_prv_a
    ldr     r1, =vec_order2_pt
    ldr     r2, =buf_ss2
    bl      mc_ed25519_key_exchange
    eor     r1, r0, #1
    ldr     r0, =t_orlp_smallord
    bl      print_result

    /* All passed! */
    ldr     r0, =msg_all_ok
    ldr     r1, =msg_all_ok_len
    bl      sys_write
    movs    r0, #0
    bl      sys_exit
    .size _start, .-_start
