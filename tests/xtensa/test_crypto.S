/* ============================================================================
 * MeshCore Pure Assembly — Xtensa LX7 (QEMU Linux-Xtensa) Crypto Test Runner
 *
 * Syscalls (Xtensa Linux ABI):
 *   __NR_write = 13  (a2=13, a6=fd, a3=buf, a4=len)
 *   __NR_exit  = 118 (a2=118, a6=code)
 *
 * Tests EVERY golden vector from tools/vectors.json + negative security cases:
 *   1.  sha256_empty
 *   2.  sha256_abc (single-shot + streaming split)
 *   3.  sha512_abc (single-shot + streaming split)
 *   4.  hmac_sha256_vec1
 *   5.  aes128_fips197 (encrypt + decrypt roundtrip)
 *   6.  mc_encrypt_then_mac + mc_mac_then_decrypt (roundtrip + tampered MAC reject)
 *   7.  rfc8032_test1 (from_seed, pub, sign, verify valid + tampered msg reject)
 *   8.  meshcore_upstream_orlp (seed_a/b -> a_pub, a_prv, b_pub, derive_pub,
 *       sign/verify "MeshCore advert message", ecdh_shared, ecdh symmetry,
 *       neutral-point & off-curve rejection, non-canonical S rejection)
 * ============================================================================ */

    .section .rodata
    .align 4

/* --- Messages --- */
msg_abc:
    .ascii "abc"
msg_x:
    .ascii "x"

str_pass_sha256_empty:  .ascii "PASS sha256_empty\n"
    .equ len_pass_sha256_empty, . - str_pass_sha256_empty
str_pass_sha256_abc:    .ascii "PASS sha256_abc\n"
    .equ len_pass_sha256_abc, . - str_pass_sha256_abc
str_pass_sha512_abc:    .ascii "PASS sha512_abc\n"
    .equ len_pass_sha512_abc, . - str_pass_sha512_abc
str_pass_hmac:          .ascii "PASS hmac_sha256_vec1\n"
    .equ len_pass_hmac, . - str_pass_hmac
str_pass_aes:           .ascii "PASS aes128_fips197\n"
    .equ len_pass_aes, . - str_pass_aes
str_pass_etm:           .ascii "PASS mc_encrypt_then_mac_and_decrypt\n"
    .equ len_pass_etm, . - str_pass_etm
str_pass_rfc8032:       .ascii "PASS rfc8032_test1\n"
    .equ len_pass_rfc8032, . - str_pass_rfc8032
str_pass_orlp_keys:     .ascii "PASS meshcore_upstream_orlp_keys\n"
    .equ len_pass_orlp_keys, . - str_pass_orlp_keys
str_pass_orlp_sig:      .ascii "PASS meshcore_upstream_orlp_sign_verify\n"
    .equ len_pass_orlp_sig, . - str_pass_orlp_sig
str_pass_orlp_ecdh:     .ascii "PASS meshcore_upstream_orlp_ecdh_and_rejects\n"
    .equ len_pass_orlp_ecdh, . - str_pass_orlp_ecdh
str_pass_edge_cases:    .ascii "PASS edge_cases_multiblk_longkey_order2\n"
    .equ len_pass_edge_cases, . - str_pass_edge_cases
str_all_pass:           .ascii "ALL XTENSA CRYPTO TESTS PASSED\n"
    .equ len_all_pass, . - str_all_pass
str_fail:               .ascii "FAIL step!\n"
    .equ len_fail, . - str_fail

/* --- Golden Vectors from tools/vectors.json --- */
    .align 4
vec_sha256_empty_exp:
    .byte 0xe3, 0xb0, 0xc4, 0x42, 0x98, 0xfc, 0x1c, 0x14, 0x9a, 0xfb, 0xf4, 0xc8, 0x99, 0x6f, 0xb9, 0x24
    .byte 0x27, 0xae, 0x41, 0xe4, 0x64, 0x9b, 0x93, 0x4c, 0xa4, 0x95, 0x99, 0x1b, 0x78, 0x52, 0xb8, 0x55

vec_sha256_abc_exp:
    .byte 0xba, 0x78, 0x16, 0xbf, 0x8f, 0x01, 0xcf, 0xea, 0x41, 0x41, 0x40, 0xde, 0x5d, 0xae, 0x22, 0x23
    .byte 0xb0, 0x03, 0x61, 0xa3, 0x96, 0x17, 0x7a, 0x9c, 0xb4, 0x10, 0xff, 0x61, 0xf2, 0x00, 0x15, 0xad

vec_sha512_abc_exp:
    .byte 0xdd, 0xaf, 0x35, 0xa1, 0x93, 0x61, 0x7a, 0xba, 0xcc, 0x41, 0x73, 0x49, 0xae, 0x20, 0x41, 0x31
    .byte 0x12, 0xe6, 0xfa, 0x4e, 0x89, 0xa9, 0x7e, 0xa2, 0x0a, 0x9e, 0xee, 0xe6, 0x4b, 0x55, 0xd3, 0x9a
    .byte 0x21, 0x92, 0x99, 0x2a, 0x27, 0x4f, 0xc1, 0xa8, 0x36, 0xba, 0x3c, 0x23, 0xa3, 0xfe, 0xeb, 0xbd
    .byte 0x45, 0x4d, 0x44, 0x23, 0x64, 0x3c, 0xe8, 0x0e, 0x2a, 0x9a, 0xc9, 0x4f, 0xa5, 0x4c, 0xa4, 0x9f

vec_hmac_key:
    .byte 0x0b, 0x0b, 0x0b, 0x0b, 0x0b, 0x0b, 0x0b, 0x0b, 0x0b, 0x0b, 0x0b, 0x0b, 0x0b, 0x0b, 0x0b, 0x0b
    .byte 0x0b, 0x0b, 0x0b, 0x0b
vec_hmac_msg:
    .byte 0x48, 0x69, 0x20, 0x54, 0x68, 0x65, 0x72, 0x65
vec_hmac_exp:
    .byte 0xb0, 0x34, 0x4c, 0x61, 0xd8, 0xdb, 0x38, 0x53, 0x5c, 0xa8, 0xaf, 0xce, 0xaf, 0x0b, 0xf1, 0x2b
    .byte 0x88, 0x1d, 0xc2, 0x00, 0xc9, 0x83, 0x3d, 0xa7, 0x26, 0xe9, 0x37, 0x6c, 0x2e, 0x32, 0xcf, 0xf7

vec_aes_key:
    .byte 0x2b, 0x7e, 0x15, 0x16, 0x28, 0xae, 0xd2, 0xa6, 0xab, 0xf7, 0x15, 0x88, 0x09, 0xcf, 0x4f, 0x3c
vec_aes_pt:
    .byte 0x32, 0x43, 0xf6, 0xa8, 0x88, 0x5a, 0x30, 0x8d, 0x31, 0x31, 0x98, 0xa2, 0xe0, 0x37, 0x07, 0x34
vec_aes_ct:
    .byte 0x39, 0x25, 0x84, 0x1d, 0x02, 0xdc, 0x09, 0xfb, 0xdc, 0x11, 0x85, 0x97, 0x19, 0x6a, 0x0b, 0x32

vec_etm_secret:
    .byte 0x00, 0x01, 0x02, 0x03, 0x04, 0x05, 0x06, 0x07, 0x08, 0x09, 0x0a, 0x0b, 0x0c, 0x0d, 0x0e, 0x0f
    .byte 0x10, 0x11, 0x12, 0x13, 0x14, 0x15, 0x16, 0x17, 0x18, 0x19, 0x1a, 0x1b, 0x1c, 0x1d, 0x1e, 0x1f
vec_etm_pt:
    .byte 0x48, 0x65, 0x6c, 0x6c, 0x6f, 0x20, 0x4d, 0x65, 0x73, 0x68, 0x43, 0x6f, 0x72, 0x65, 0x20, 0x41
    .byte 0x53, 0x4d, 0x21
vec_etm_out:
    .byte 0x96, 0xb5, 0xe7, 0x66, 0x93, 0x63, 0x73, 0xc5, 0xcc, 0x04, 0x9c, 0x75, 0x4b, 0x5f, 0x52, 0x18
    .byte 0x8e, 0xf8, 0xe3, 0xb3, 0x84, 0x44, 0x58, 0x4d, 0x45, 0x97, 0xcf, 0x09, 0x62, 0x6f, 0x5f, 0x2c
    .byte 0xbb, 0x6d

vec_rfc_seed:
    .byte 0x9d, 0x61, 0xb1, 0x9d, 0xef, 0xfd, 0x5a, 0x60, 0xba, 0x84, 0x4a, 0xf4, 0x92, 0xec, 0x2c, 0xc4
    .byte 0x44, 0x49, 0xc5, 0x69, 0x7b, 0x32, 0x69, 0x19, 0x70, 0x3b, 0xac, 0x03, 0x1c, 0xae, 0x7f, 0x60
vec_rfc_pub:
    .byte 0xd7, 0x5a, 0x98, 0x01, 0x82, 0xb1, 0x0a, 0xb7, 0xd5, 0x4b, 0xfe, 0xd3, 0xc9, 0x64, 0x07, 0x3a
    .byte 0x0e, 0xe1, 0x72, 0xf3, 0xda, 0xa6, 0x23, 0x25, 0xaf, 0x02, 0x1a, 0x68, 0xf7, 0x07, 0x51, 0x1a
vec_rfc_sig:
    .byte 0xe5, 0x56, 0x43, 0x00, 0xc3, 0x60, 0xac, 0x72, 0x90, 0x86, 0xe2, 0xcc, 0x80, 0x6e, 0x82, 0x8a
    .byte 0x84, 0x87, 0x7f, 0x1e, 0xb8, 0xe5, 0xd9, 0x74, 0xd8, 0x73, 0xe0, 0x65, 0x22, 0x49, 0x01, 0x55
    .byte 0x5f, 0xb8, 0x82, 0x15, 0x90, 0xa3, 0x3b, 0xac, 0xc6, 0x1e, 0x39, 0x70, 0x1c, 0xf9, 0xb4, 0x6b
    .byte 0xd2, 0x5b, 0xf5, 0xf0, 0x59, 0x5b, 0xbe, 0x24, 0x65, 0x51, 0x41, 0x43, 0x8e, 0x7a, 0x10, 0x0b

vec_orlp_seed_a:
    .byte 0x01, 0x08, 0x0f, 0x16, 0x1d, 0x24, 0x2b, 0x32, 0x39, 0x40, 0x47, 0x4e, 0x55, 0x5c, 0x63, 0x6a
    .byte 0x71, 0x78, 0x7f, 0x86, 0x8d, 0x94, 0x9b, 0xa2, 0xa9, 0xb0, 0xb7, 0xbe, 0xc5, 0xcc, 0xd3, 0xda
vec_orlp_seed_b:
    .byte 0xff, 0xfc, 0xf9, 0xf6, 0xf3, 0xf0, 0xed, 0xea, 0xe7, 0xe4, 0xe1, 0xde, 0xdb, 0xd8, 0xd5, 0xd2
    .byte 0xcf, 0xcc, 0xc9, 0xc6, 0xc3, 0xc0, 0xbd, 0xba, 0xb7, 0xb4, 0xb1, 0xae, 0xab, 0xa8, 0xa5, 0xa2
vec_orlp_a_pub:
    .byte 0xe4, 0x03, 0x09, 0x98, 0xcf, 0xd5, 0xad, 0x17, 0x23, 0xc1, 0x69, 0xf9, 0x56, 0xaa, 0x0b, 0x9e
    .byte 0xb8, 0x61, 0x9b, 0x59, 0x92, 0xbd, 0x61, 0x2c, 0x2a, 0xf4, 0x28, 0xeb, 0xc7, 0x9f, 0x8d, 0xf0
vec_orlp_a_prv:
    .byte 0x70, 0xbf, 0x4a, 0xd3, 0x5f, 0x75, 0x69, 0xb7, 0x18, 0xb6, 0xbb, 0x9f, 0xbd, 0x57, 0xd9, 0xdf
    .byte 0x4e, 0x28, 0xa1, 0x0b, 0x53, 0x50, 0x4d, 0x45, 0x59, 0x17, 0xa0, 0x89, 0x32, 0x57, 0xc3, 0x65
    .byte 0xbf, 0xa3, 0x0c, 0x91, 0xfd, 0x63, 0x90, 0x26, 0xb1, 0x82, 0xf3, 0xfd, 0xd6, 0xcd, 0xe6, 0x66
    .byte 0x67, 0x78, 0x3d, 0x86, 0x10, 0xfc, 0xc0, 0x08, 0x24, 0x98, 0xf1, 0x2d, 0x49, 0xe5, 0xe5, 0x4f
vec_orlp_b_pub:
    .byte 0x1f, 0xf4, 0x49, 0x45, 0x47, 0x87, 0xa6, 0x31, 0x92, 0xc0, 0x8d, 0xbb, 0xf6, 0xa9, 0x7e, 0xdb
    .byte 0x61, 0x5a, 0xba, 0x0b, 0xb1, 0x61, 0x8a, 0x3e, 0xe9, 0xb9, 0xa5, 0x5d, 0x46, 0x31, 0xa0, 0x5d
vec_orlp_msg:
    .byte 0x4d, 0x65, 0x73, 0x68, 0x43, 0x6f, 0x72, 0x65, 0x20, 0x61, 0x64, 0x76, 0x65, 0x72, 0x74, 0x20
    .byte 0x6d, 0x65, 0x73, 0x73, 0x61, 0x67, 0x65
vec_orlp_sig:
    .byte 0x4f, 0x1f, 0xf5, 0xac, 0xd0, 0x16, 0xed, 0x42, 0x8f, 0x95, 0x7b, 0x28, 0x9d, 0x95, 0x18, 0x53
    .byte 0x89, 0xf6, 0x87, 0x8d, 0x7e, 0x16, 0x09, 0x2b, 0x9d, 0x95, 0xe9, 0x32, 0x1c, 0xd1, 0x37, 0xd9
    .byte 0x46, 0xdf, 0x6b, 0x1b, 0x5e, 0xb1, 0x17, 0x10, 0xf4, 0x4e, 0x4e, 0xed, 0x6a, 0x26, 0x81, 0xfd
    .byte 0xc3, 0x4a, 0x83, 0x86, 0x38, 0x7c, 0x44, 0x69, 0xe0, 0xf3, 0xd1, 0x02, 0x5b, 0xab, 0x05, 0x02
vec_orlp_ecdh:
    .byte 0xd8, 0xd4, 0xbd, 0xe8, 0x71, 0xff, 0xa6, 0xbb, 0xd5, 0xb6, 0xad, 0x71, 0xe0, 0x67, 0xba, 0x50
    .byte 0x25, 0x46, 0xe3, 0xd6, 0x2d, 0xe6, 0x3e, 0x47, 0xcb, 0x70, 0x3f, 0x6e, 0x47, 0xa1, 0x66, 0x58

vec_neutral_pub:
    .byte 0x01, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00
    .byte 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00

vec_offcurve_pub:
    .byte 0x02, 0x02, 0x02, 0x02, 0x02, 0x02, 0x02, 0x02, 0x02, 0x02, 0x02, 0x02, 0x02, 0x02, 0x02, 0x02
    .byte 0x02, 0x02, 0x02, 0x02, 0x02, 0x02, 0x02, 0x02, 0x02, 0x02, 0x02, 0x02, 0x02, 0x02, 0x02, 0x02

/* Order-2 small-order point (0, -1) = (0, p-1) = 0xec, 0xff*30, 0x7f */
vec_order2_pub:
    .byte 0xec, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff
    .byte 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0x7f

/* NIST 112-byte 2-block SHA-256 / SHA-512 padding boundary vector */
vec_msg_112:
    .ascii "abcdefghbcdefghicdefghijdefghijkefghijklfghijklmghijklmnhijklmnoijklmnopjklmnopqklmnopqrlmnopqrsmnopqrstnopqrstu"
vec_sha256_112_exp:
    .byte 0xcf, 0x5b, 0x16, 0xa7, 0x78, 0xaf, 0x83, 0x80, 0x03, 0x6c, 0xe5, 0x9e, 0x7b, 0x04, 0x92, 0x37
    .byte 0x0b, 0x24, 0x9b, 0x11, 0xe8, 0xf0, 0x7a, 0x51, 0xaf, 0xac, 0x45, 0x03, 0x7a, 0xfe, 0xe9, 0xd1
vec_sha512_112_exp:
    .byte 0x8e, 0x95, 0x9b, 0x75, 0xda, 0xe3, 0x13, 0xda, 0x8c, 0xf4, 0xf7, 0x28, 0x14, 0xfc, 0x14, 0x3f
    .byte 0x8f, 0x77, 0x79, 0xc6, 0xeb, 0x9f, 0x7f, 0xa1, 0x72, 0x99, 0xae, 0xad, 0xb6, 0x88, 0x90, 0x18
    .byte 0x50, 0x1d, 0x28, 0x9e, 0x49, 0x00, 0xf7, 0xe4, 0x33, 0x1b, 0x99, 0xde, 0xc4, 0xb5, 0x43, 0x3a
    .byte 0xc7, 0xd3, 0x29, 0xee, 0xb6, 0xdd, 0x26, 0x54, 0x5e, 0x96, 0xe5, 0x5b, 0x87, 0x4b, 0xe9, 0x09

/* RFC 4231 test case 6: 131-byte key (0xaa * 131) */
vec_hmac_long_key:
    .fill 131, 1, 0xaa
vec_hmac_long_msg:
    .ascii "Test Using Larger Than Block-Size Key - Hash Key First"
    .equ len_hmac_long_msg, . - vec_hmac_long_msg
vec_hmac_long_exp:
    .byte 0x60, 0xe4, 0x31, 0x59, 0x1e, 0xe0, 0xb6, 0x7f, 0x0d, 0x8a, 0x26, 0xaa, 0xcb, 0xf5, 0xb7, 0x7f
    .byte 0x8e, 0x0b, 0xc6, 0x21, 0x37, 0x28, 0xc5, 0x14, 0x05, 0x46, 0x04, 0x0f, 0x0e, 0xe3, 0x7f, 0x54

/* --- Scratch Buffers in .bss --- */
    .section .bss
    .align 4
buf_out:        .space 128
buf_out2:       .space 128
buf_rk:         .space 176
buf_ctx:        .space 224
buf_a_prv:      .space 64
buf_a_pub:      .space 32
buf_b_prv:      .space 64
buf_b_pub:      .space 32
buf_sig:        .space 64
buf_shared1:    .space 32
buf_shared2:    .space 32

    .text

/* ----------------------------------------------------------------------------
 * _start: Linux-Xtensa ELF entry point
 * Uses call4 to enter test_main cleanly under Windowed ABI.
 * ---------------------------------------------------------------------------- */
    .global _start
    .align 4
    .type _start, @function
_start:
    movi    a0, 0
    addi    sp, sp, -64
    call4   test_main
    /* Return code from test_main arrives in a6 */
    movi    a2, 118                 /* __NR_exit */
    syscall
    .size _start, .-_start

/* void print_str(const u8 *buf=a2, u32 len=a3) */
    .align 4
print_str:
    entry   sp, 32
    mov     a4, a3                  /* len */
    mov     a3, a2                  /* buf */
    movi    a6, 1                   /* fd = stdout */
    movi    a2, 13                  /* __NR_write */
    syscall
    retw.n

/* u32 mem_eq(const u8 *a=a2, const u8 *b=a3, u32 len=a4) -> 1 if equal, 0 else */
    .align 4
mem_eq:
    entry   sp, 32
    movi    a5, 0
.Lmeq_loop:
    beqz    a4, .Lmeq_done
    l8ui    a6, a2, 0
    l8ui    a7, a3, 0
    xor     a6, a6, a7
    or      a5, a5, a6
    addi    a2, a2, 1
    addi    a3, a3, 1
    addi    a4, a4, -1
    j       .Lmeq_loop
.Lmeq_done:
    movi    a2, 0
    bnez    a5, .Lmeq_ret
    movi    a2, 1
.Lmeq_ret:
    retw.n

/* void mem_cpy(u8 *dst=a2, const u8 *src=a3, u32 len=a4) */
    .align 4
mem_cpy:
    entry   sp, 32
.Lmcpy_loop:
    beqz    a4, .Lmcpy_done
    l8ui    a5, a3, 0
    s8i     a5, a2, 0
    addi    a2, a2, 1
    addi    a3, a3, 1
    addi    a4, a4, -1
    j       .Lmcpy_loop
.Lmcpy_done:
    retw.n

/* Helper: fail_exit(u32 code=a2) -> prints FAIL and exits with code */
    .align 4
fail_exit:
    entry   sp, 32
    movi    a10, str_fail
    movi    a11, len_fail
    call8   print_str
    mov     a6, a2
    movi    a2, 118                 /* __NR_exit */
    syscall
    retw.n

/* ----------------------------------------------------------------------------
 * i32 test_main(void)
 * Returns 0 on all tests passed; exits nonzero immediately on any mismatch.
 * ---------------------------------------------------------------------------- */
    .align 4
test_main:
    entry   sp, 32

    /* ==== 1. sha256_empty ==== */
    movi    a10, msg_abc
    movi    a11, 0
    movi    a12, buf_out
    call8   mc_sha256

    movi    a10, buf_out
    movi    a11, vec_sha256_empty_exp
    movi    a12, 32
    call8   mem_eq
    bnez    a10, .Lok_sha256_empty
    movi    a10, 1
    call8   fail_exit
.Lok_sha256_empty:
    movi    a10, str_pass_sha256_empty
    movi    a11, len_pass_sha256_empty
    call8   print_str

    /* ==== 2. sha256_abc (one-shot + streaming) ==== */
    movi    a10, msg_abc
    movi    a11, 3
    movi    a12, buf_out
    call8   mc_sha256

    movi    a10, buf_out
    movi    a11, vec_sha256_abc_exp
    movi    a12, 32
    call8   mem_eq
    bnez    a10, .Lok_sha256_abc_1
    movi    a10, 2
    call8   fail_exit
.Lok_sha256_abc_1:
    /* Streaming "a" + "bc" */
    movi    a10, buf_ctx
    call8   mc_sha256_init
    movi    a10, buf_ctx
    movi    a11, msg_abc
    movi    a12, 1
    call8   mc_sha256_update
    movi    a10, buf_ctx
    movi    a11, msg_abc
    addi    a11, a11, 1
    movi    a12, 2
    call8   mc_sha256_update
    movi    a10, buf_ctx
    movi    a11, buf_out
    call8   mc_sha256_final

    movi    a10, buf_out
    movi    a11, vec_sha256_abc_exp
    movi    a12, 32
    call8   mem_eq
    bnez    a10, .Lok_sha256_abc
    movi    a10, 3
    call8   fail_exit
.Lok_sha256_abc:
    movi    a10, str_pass_sha256_abc
    movi    a11, len_pass_sha256_abc
    call8   print_str

    /* ==== 3. sha512_abc (one-shot + streaming) ==== */
    movi    a10, msg_abc
    movi    a11, 3
    movi    a12, buf_out
    call8   mc_sha512

    movi    a10, buf_out
    movi    a11, vec_sha512_abc_exp
    movi    a12, 64
    call8   mem_eq
    bnez    a10, .Lok_sha512_abc_1
    movi    a10, 4
    call8   fail_exit
.Lok_sha512_abc_1:
    movi    a10, buf_ctx
    call8   mc_sha512_init
    movi    a10, buf_ctx
    movi    a11, msg_abc
    movi    a12, 2
    call8   mc_sha512_update
    movi    a10, buf_ctx
    movi    a11, msg_abc
    addi    a11, a11, 2
    movi    a12, 1
    call8   mc_sha512_update
    movi    a10, buf_ctx
    movi    a11, buf_out
    call8   mc_sha512_final

    movi    a10, buf_out
    movi    a11, vec_sha512_abc_exp
    movi    a12, 64
    call8   mem_eq
    bnez    a10, .Lok_sha512_abc
    movi    a10, 5
    call8   fail_exit
.Lok_sha512_abc:
    movi    a10, str_pass_sha512_abc
    movi    a11, len_pass_sha512_abc
    call8   print_str

    /* ==== 4. hmac_sha256_vec1 ==== */
    movi    a10, vec_hmac_key
    movi    a11, 20
    movi    a12, vec_hmac_msg
    movi    a13, 8
    movi    a14, buf_out
    movi    a15, 32
    call8   mc_hmac_sha256

    movi    a10, buf_out
    movi    a11, vec_hmac_exp
    movi    a12, 32
    call8   mem_eq
    bnez    a10, .Lok_hmac
    movi    a10, 6
    call8   fail_exit
.Lok_hmac:
    movi    a10, str_pass_hmac
    movi    a11, len_pass_hmac
    call8   print_str

    /* ==== 5. aes128_fips197 (encrypt + decrypt roundtrip) ==== */
    movi    a10, vec_aes_key
    movi    a11, buf_rk
    call8   mc_aes128_expand_key

    movi    a10, buf_out
    movi    a11, vec_aes_pt
    movi    a12, 16
    call8   mem_cpy

    movi    a10, buf_rk
    movi    a11, buf_out
    call8   mc_aes128_encrypt_block

    movi    a10, buf_out
    movi    a11, vec_aes_ct
    movi    a12, 16
    call8   mem_eq
    bnez    a10, .Lok_aes_enc
    movi    a10, 7
    call8   fail_exit
.Lok_aes_enc:
    movi    a10, buf_rk
    movi    a11, buf_out
    call8   mc_aes128_decrypt_block

    movi    a10, buf_out
    movi    a11, vec_aes_pt
    movi    a12, 16
    call8   mem_eq
    bnez    a10, .Lok_aes
    movi    a10, 8
    call8   fail_exit
.Lok_aes:
    movi    a10, str_pass_aes
    movi    a11, len_pass_aes
    call8   print_str

    /* ==== 6. mc_encrypt_then_mac + mc_mac_then_decrypt ==== */
    movi    a10, vec_etm_secret
    movi    a11, buf_out
    movi    a12, vec_etm_pt
    movi    a13, 19
    call8   mc_encrypt_then_mac

    /* Expect total_len == 34 */
    movi    a3, 34
    beq     a10, a3, .Lok_etm_len
    movi    a10, 9
    call8   fail_exit
.Lok_etm_len:
    movi    a10, buf_out
    movi    a11, vec_etm_out
    movi    a12, 34
    call8   mem_eq
    bnez    a10, .Lok_etm_bytes
    movi    a10, 10
    call8   fail_exit
.Lok_etm_bytes:
    /* Decrypt valid message */
    movi    a10, vec_etm_secret
    movi    a11, buf_out2
    movi    a12, buf_out
    movi    a13, 34
    call8   mc_mac_then_decrypt

    /* Expect dec_len == 32 */
    movi    a3, 32
    beq     a10, a3, .Lok_mtd_len
    movi    a10, 11
    call8   fail_exit
.Lok_mtd_len:
    /* First 19 bytes match plaintext */
    movi    a10, buf_out2
    movi    a11, vec_etm_pt
    movi    a12, 19
    call8   mem_eq
    bnez    a10, .Lok_mtd_pt
    movi    a10, 12
    call8   fail_exit
.Lok_mtd_pt:
    /* Remaining 13 bytes (19..31) are zero padding */
    movi    a3, buf_out2
    addi    a3, a3, 19
    movi    a4, 13
    movi    a5, 0
.Lchk_zpad:
    l8ui    a6, a3, 0
    or      a5, a5, a6
    addi    a3, a3, 1
    addi    a4, a4, -1
    bnez    a4, .Lchk_zpad
    beqz    a5, .Lok_mtd_zpad
    movi    a10, 13
    call8   fail_exit
.Lok_mtd_zpad:
    /* Tamper ciphertext byte -> mc_mac_then_decrypt MUST return -1 */
    movi    a3, buf_out
    l8ui    a4, a3, 5
    movi    a5, 1
    xor     a4, a4, a5
    s8i     a4, a3, 5

    movi    a10, vec_etm_secret
    movi    a11, buf_out2
    movi    a12, buf_out
    movi    a13, 34
    call8   mc_mac_then_decrypt

    movi    a3, -1
    beq     a10, a3, .Lok_mtd_tamper1
    movi    a10, 14
    call8   fail_exit
.Lok_mtd_tamper1:
    /* Tamper MAC byte -> MUST return -1 */
    movi    a3, buf_out
    l8ui    a4, a3, 5
    movi    a5, 1
    xor     a4, a4, a5
    s8i     a4, a3, 5               /* restore ct byte */
    l8ui    a4, a3, 0
    xor     a4, a4, a5
    s8i     a4, a3, 0               /* flip MAC byte 0 */

    movi    a10, vec_etm_secret
    movi    a11, buf_out2
    movi    a12, buf_out
    movi    a13, 34
    call8   mc_mac_then_decrypt

    movi    a3, -1
    beq     a10, a3, .Lok_etm
    movi    a10, 15
    call8   fail_exit
.Lok_etm:
    movi    a10, str_pass_etm
    movi    a11, len_pass_etm
    call8   print_str

    /* ==== 7. rfc8032_test1 ==== */
    movi    a10, vec_rfc_seed
    movi    a11, buf_a_prv
    movi    a12, buf_a_pub
    call8   mc_ed25519_from_seed

    movi    a10, buf_a_pub
    movi    a11, vec_rfc_pub
    movi    a12, 32
    call8   mem_eq
    bnez    a10, .Lok_rfc_pub
    movi    a10, 16
    call8   fail_exit
.Lok_rfc_pub:
    /* Sign empty message */
    movi    a10, buf_a_prv
    movi    a11, buf_a_pub
    movi    a12, msg_x
    movi    a13, 0
    movi    a14, buf_sig
    call8   mc_ed25519_sign

    movi    a10, buf_sig
    movi    a11, vec_rfc_sig
    movi    a12, 64
    call8   mem_eq
    bnez    a10, .Lok_rfc_sig
    movi    a10, 17
    call8   fail_exit
.Lok_rfc_sig:
    /* Verify valid empty-message signature */
    movi    a10, buf_a_pub
    movi    a11, msg_x
    movi    a12, 0
    movi    a13, buf_sig
    call8   mc_ed25519_verify
    beqi    a10, 1, .Lok_rfc_ver_ok
    movi    a10, 18
    call8   fail_exit
.Lok_rfc_ver_ok:
    /* Reject tampered message "x" */
    movi    a10, buf_a_pub
    movi    a11, msg_x
    movi    a12, 1
    movi    a13, buf_sig
    call8   mc_ed25519_verify
    beqz    a10, .Lok_rfc_done
    movi    a10, 19
    call8   fail_exit
.Lok_rfc_done:
    movi    a10, str_pass_rfc8032
    movi    a11, len_pass_rfc8032
    call8   print_str

    /* ==== 8. meshcore_upstream_orlp ==== */
    /* Keypair A */
    movi    a10, vec_orlp_seed_a
    movi    a11, buf_a_prv
    movi    a12, buf_a_pub
    call8   mc_ed25519_from_seed

    movi    a10, buf_a_pub
    movi    a11, vec_orlp_a_pub
    movi    a12, 32
    call8   mem_eq
    bnez    a10, .Lok_orlp_apub
    movi    a10, 20
    call8   fail_exit
.Lok_orlp_apub:
    movi    a10, buf_a_prv
    movi    a11, vec_orlp_a_prv
    movi    a12, 64
    call8   mem_eq
    bnez    a10, .Lok_orlp_aprv
    movi    a10, 21
    call8   fail_exit
.Lok_orlp_aprv:
    /* Keypair B */
    movi    a10, vec_orlp_seed_b
    movi    a11, buf_b_prv
    movi    a12, buf_b_pub
    call8   mc_ed25519_from_seed

    movi    a10, buf_b_pub
    movi    a11, vec_orlp_b_pub
    movi    a12, 32
    call8   mem_eq
    bnez    a10, .Lok_orlp_bpub
    movi    a10, 22
    call8   fail_exit
.Lok_orlp_bpub:
    /* Direct derive_pub(a_prv) == a_pub */
    movi    a10, buf_a_prv
    movi    a11, buf_out
    call8   mc_ed25519_derive_pub

    movi    a10, buf_out
    movi    a11, vec_orlp_a_pub
    movi    a12, 32
    call8   mem_eq
    bnez    a10, .Lok_orlp_keys
    movi    a10, 23
    call8   fail_exit
.Lok_orlp_keys:
    movi    a10, str_pass_orlp_keys
    movi    a11, len_pass_orlp_keys
    call8   print_str

    /* Sign "MeshCore advert message" (23 bytes) with keypair A */
    movi    a10, buf_a_prv
    movi    a11, buf_a_pub
    movi    a12, vec_orlp_msg
    movi    a13, 23
    movi    a14, buf_sig
    call8   mc_ed25519_sign

    movi    a10, buf_sig
    movi    a11, vec_orlp_sig
    movi    a12, 64
    call8   mem_eq
    bnez    a10, .Lok_orlp_sig_eq
    movi    a10, 24
    call8   fail_exit
.Lok_orlp_sig_eq:
    /* Verify valid signature */
    movi    a10, buf_a_pub
    movi    a11, vec_orlp_msg
    movi    a12, 23
    movi    a13, buf_sig
    call8   mc_ed25519_verify
    beqi    a10, 1, .Lok_orlp_ver_ok
    movi    a10, 25
    call8   fail_exit
.Lok_orlp_ver_ok:
    /* Reject non-canonical S >= L (set top bit of sig[63]) */
    movi    a3, buf_sig
    l8ui    a4, a3, 63
    movi    a5, 0x80
    or      a4, a4, a5
    s8i     a4, a3, 63

    movi    a10, buf_a_pub
    movi    a11, vec_orlp_msg
    movi    a12, 23
    movi    a13, buf_sig
    call8   mc_ed25519_verify
    beqz    a10, .Lok_orlp_sig
    movi    a10, 26
    call8   fail_exit
.Lok_orlp_sig:
    movi    a10, str_pass_orlp_sig
    movi    a11, len_pass_orlp_sig
    call8   print_str

    /* ECDH A->B == golden ecdh_shared */
    movi    a10, buf_a_prv
    movi    a11, buf_b_pub
    movi    a12, buf_shared1
    call8   mc_ed25519_key_exchange
    beqi    a10, 1, .Lok_ecdh_rc1
    movi    a10, 27
    call8   fail_exit
.Lok_ecdh_rc1:
    movi    a10, buf_shared1
    movi    a11, vec_orlp_ecdh
    movi    a12, 32
    call8   mem_eq
    bnez    a10, .Lok_ecdh_val
    movi    a10, 28
    call8   fail_exit
.Lok_ecdh_val:
    /* ECDH symmetry: B->A == A->B */
    movi    a10, buf_b_prv
    movi    a11, buf_a_pub
    movi    a12, buf_shared2
    call8   mc_ed25519_key_exchange
    beqi    a10, 1, .Lok_ecdh_rc2
    movi    a10, 29
    call8   fail_exit
.Lok_ecdh_rc2:
    movi    a10, buf_shared1
    movi    a11, buf_shared2
    movi    a12, 32
    call8   mem_eq
    bnez    a10, .Lok_ecdh_sym
    movi    a10, 30
    call8   fail_exit
.Lok_ecdh_sym:
    /* Reject neutral point [1, 0, ..., 0] */
    movi    a10, buf_a_prv
    movi    a11, vec_neutral_pub
    movi    a12, buf_shared2
    call8   mc_ed25519_key_exchange
    beqz    a10, .Lok_ecdh_neutral
    movi    a10, 31
    call8   fail_exit
.Lok_ecdh_neutral:
    /* Reject off-curve point [0x02; 32] */
    movi    a10, buf_a_prv
    movi    a11, vec_offcurve_pub
    movi    a12, buf_shared2
    call8   mc_ed25519_key_exchange
    beqz    a10, .Lok_ecdh_done
    movi    a10, 32
    call8   fail_exit
.Lok_ecdh_done:
    movi    a10, str_pass_orlp_ecdh
    movi    a11, len_pass_orlp_ecdh
    call8   print_str

    /* ==== 9. Extra edge cases: 112B SHA-256/512, 131B HMAC key, empty ETM, order-2 point ==== */
    /* SHA-256 112B multi-block */
    movi    a10, vec_msg_112
    movi    a11, 112
    movi    a12, buf_out
    call8   mc_sha256
    movi    a10, buf_out
    movi    a11, vec_sha256_112_exp
    movi    a12, 32
    call8   mem_eq
    bnez    a10, .Lok_edge_s256
    movi    a10, 33
    call8   fail_exit
.Lok_edge_s256:
    /* SHA-512 112B exact 2-block padding boundary */
    movi    a10, vec_msg_112
    movi    a11, 112
    movi    a12, buf_out
    call8   mc_sha512
    movi    a10, buf_out
    movi    a11, vec_sha512_112_exp
    movi    a12, 64
    call8   mem_eq
    bnez    a10, .Lok_edge_s512
    movi    a10, 34
    call8   fail_exit
.Lok_edge_s512:
    /* HMAC-SHA256 RFC 4231 tc6 (131-byte key > 64B block) */
    movi    a10, vec_hmac_long_key
    movi    a11, 131
    movi    a12, vec_hmac_long_msg
    movi    a13, len_hmac_long_msg
    movi    a14, buf_out
    movi    a15, 32
    call8   mc_hmac_sha256
    movi    a10, buf_out
    movi    a11, vec_hmac_long_exp
    movi    a12, 32
    call8   mem_eq
    bnez    a10, .Lok_edge_hmac
    movi    a10, 35
    call8   fail_exit
.Lok_edge_hmac:
    /* Empty ETM returns 2; MTD rejects len=2 and len=17 */
    movi    a10, vec_etm_secret
    movi    a11, buf_out
    movi    a12, vec_etm_pt
    movi    a13, 0
    call8   mc_encrypt_then_mac
    beqi    a10, 2, .Lok_edge_etm0
    movi    a10, 36
    call8   fail_exit
.Lok_edge_etm0:
    movi    a10, vec_etm_secret
    movi    a11, buf_out2
    movi    a12, buf_out
    movi    a13, 2
    call8   mc_mac_then_decrypt
    movi    a3, -1
    beq     a10, a3, .Lok_edge_mtd2
    movi    a10, 37
    call8   fail_exit
.Lok_edge_mtd2:
    movi    a10, vec_etm_secret
    movi    a11, buf_out2
    movi    a12, buf_out
    movi    a13, 17
    call8   mc_mac_then_decrypt
    movi    a3, -1
    beq     a10, a3, .Lok_edge_mtd17
    movi    a10, 38
    call8   fail_exit
.Lok_edge_mtd17:
    /* Reject order-2 small-order point (0, -1) in ECDH */
    movi    a10, buf_a_prv
    movi    a11, vec_order2_pub
    movi    a12, buf_shared2
    call8   mc_ed25519_key_exchange
    beqz    a10, .Lok_edge_done
    movi    a10, 39
    call8   fail_exit
.Lok_edge_done:
    movi    a10, str_pass_edge_cases
    movi    a11, len_pass_edge_cases
    call8   print_str

    /* All passed! */
    movi    a10, str_all_pass
    movi    a11, len_all_pass
    call8   print_str

    movi    a2, 0
    retw.n
