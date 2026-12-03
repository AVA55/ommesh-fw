/* ============================================================================
 * MeshCore Pure Assembly (RISC-V RV32IMAC, ILP32)
 * Standalone Linux-RV32 QEMU Cryptographic Test Suite
 *
 * Exercises EVERY golden vector from tools/vectors.json:
 *   - sha256_empty, sha256_abc (one-shot + streaming)
 *   - sha512_abc (one-shot + streaming)
 *   - hmac_sha256_vec1 + RFC 4231 long-key test case 6
 *   - aes128_fips197 (encrypt + decrypt roundtrip)
 *   - mc_encrypt_then_mac + mc_mac_then_decrypt (roundtrip + tampered MAC/CT + bad len)
 *   - rfc8032_test1 (from_seed, derive_pub, sign, verify valid + reject tampered msg/sig)
 *   - meshcore_upstream_orlp (seed_a, seed_b, a_pub, a_prv, b_pub, sig, verify,
 *     ecdh_shared, ECDH symmetry, neutral-point/order-2/off-curve rejection)
 * ============================================================================ */

    .section .rodata.test_vectors, "a", @progbits

/* --- Test labels --- */
str_pass_prefix: .ascii "[PASS] "
str_fail_prefix: .ascii "[FAIL] "
str_nl:          .ascii "\n"
str_summary_ok:  .ascii "ALL RV32 CRYPTO TESTS PASSED\n"
str_summary_bad: .ascii "RV32 CRYPTO TESTS FAILED\n"

lbl_sha256_empty:   .asciz "sha256_empty"
lbl_sha256_abc:     .asciz "sha256_abc"
lbl_sha256_stream:  .asciz "sha256_abc_streaming"
lbl_sha512_abc:     .asciz "sha512_abc"
lbl_sha512_stream:  .asciz "sha512_abc_streaming"
lbl_hmac_vec1:      .asciz "hmac_sha256_vec1"
lbl_hmac_longkey:   .asciz "hmac_sha256_longkey_rfc4231_tc6"
lbl_aes_enc:        .asciz "aes128_fips197_encrypt"
lbl_aes_dec:        .asciz "aes128_fips197_decrypt"
lbl_etm_enc:        .asciz "mc_encrypt_then_mac"
lbl_mtd_dec:        .asciz "mc_mac_then_decrypt_roundtrip"
lbl_mtd_tamper_mac: .asciz "mc_mac_then_decrypt_reject_tampered_mac"
lbl_mtd_tamper_ct:  .asciz "mc_mac_then_decrypt_reject_tampered_ct"
lbl_mtd_bad_len:    .asciz "mc_mac_then_decrypt_reject_bad_len"
lbl_rfc8032_pub:    .asciz "rfc8032_test1_keygen_pub"
lbl_rfc8032_dpub:   .asciz "rfc8032_test1_derive_pub"
lbl_rfc8032_sig:    .asciz "rfc8032_test1_sign"
lbl_rfc8032_ver:    .asciz "rfc8032_test1_verify_valid"
lbl_rfc8032_badm:   .asciz "rfc8032_test1_verify_reject_tampered_msg"
lbl_rfc8032_bads:   .asciz "rfc8032_test1_verify_reject_tampered_sig"
lbl_orlp_apub:      .asciz "meshcore_orlp_a_pub"
lbl_orlp_aprv:      .asciz "meshcore_orlp_a_prv"
lbl_orlp_adpub:     .asciz "meshcore_orlp_a_derive_pub"
lbl_orlp_bpub:      .asciz "meshcore_orlp_b_pub"
lbl_orlp_sig:       .asciz "meshcore_orlp_sign_advert"
lbl_orlp_ver:       .asciz "meshcore_orlp_verify_advert"
lbl_orlp_ecdh_ab:   .asciz "meshcore_orlp_ecdh_ab"
lbl_orlp_ecdh_ba:   .asciz "meshcore_orlp_ecdh_symmetry_ba"
lbl_orlp_rej_neut:  .asciz "meshcore_orlp_ecdh_reject_neutral"
lbl_orlp_rej_ord2:  .asciz "meshcore_orlp_ecdh_reject_order2"
lbl_orlp_rej_offc:  .asciz "meshcore_orlp_ecdh_reject_offcurve"
lbl_sha512_112b:    .asciz "sha512_nist_112byte_2block"
lbl_etm_empty:      .asciz "mc_encrypt_then_mac_empty"
lbl_ver_noncanon_s: .asciz "ed25519_verify_reject_noncanon_S"
lbl_ver_offcurve:   .asciz "ed25519_verify_reject_offcurve_pub"
lbl_abi_sregs:      .asciz "rv32_abi_callee_saved_regs"

/* --- Golden Vector Data (byte-exact from tools/vectors.json) --- */
    .balign 4
vec_abc:
    .ascii "abc"
vec_x:
    .ascii "x"

exp_sha256_empty:
    .byte 0xe3,0xb0,0xc4,0x42,0x98,0xfc,0x1c,0x14,0x9a,0xfb,0xf4,0xc8,0x99,0x6f,0xb9,0x24
    .byte 0x27,0xae,0x41,0xe4,0x64,0x9b,0x93,0x4c,0xa4,0x95,0x99,0x1b,0x78,0x52,0xb8,0x55

exp_sha256_abc:
    .byte 0xba,0x78,0x16,0xbf,0x8f,0x01,0xcf,0xea,0x41,0x41,0x40,0xde,0x5d,0xae,0x22,0x23
    .byte 0xb0,0x03,0x61,0xa3,0x96,0x17,0x7a,0x9c,0xb4,0x10,0xff,0x61,0xf2,0x00,0x15,0xad

exp_sha512_abc:
    .byte 0xdd,0xaf,0x35,0xa1,0x93,0x61,0x7a,0xba,0xcc,0x41,0x73,0x49,0xae,0x20,0x41,0x31
    .byte 0x12,0xe6,0xfa,0x4e,0x89,0xa9,0x7e,0xa2,0x0a,0x9e,0xee,0xe6,0x4b,0x55,0xd3,0x9a
    .byte 0x21,0x92,0x99,0x2a,0x27,0x4f,0xc1,0xa8,0x36,0xba,0x3c,0x23,0xa3,0xfe,0xeb,0xbd
    .byte 0x45,0x4d,0x44,0x23,0x64,0x3c,0xe8,0x0e,0x2a,0x9a,0xc9,0x4f,0xa5,0x4c,0xa4,0x9f

vec_hmac1_key:
    .fill 20, 1, 0x0b
vec_hmac1_msg:
    .ascii "Hi There"
exp_hmac1_mac:
    .byte 0xb0,0x34,0x4c,0x61,0xd8,0xdb,0x38,0x53,0x5c,0xa8,0xaf,0xce,0xaf,0x0b,0xf1,0x2b
    .byte 0x88,0x1d,0xc2,0x00,0xc9,0x83,0x3d,0xa7,0x26,0xe9,0x37,0x6c,0x2e,0x32,0xcf,0xf7

vec_hmac6_key:
    .fill 131, 1, 0xaa
vec_hmac6_msg:
    .ascii "Test Using Larger Than Block-Size Key - Hash Key First"
exp_hmac6_mac:
    .byte 0x60,0xe4,0x31,0x59,0x1e,0xe0,0xb6,0x7f,0x0d,0x8a,0x26,0xaa,0xcb,0xf5,0xb7,0x7f
    .byte 0x8e,0x0b,0xc6,0x21,0x37,0x28,0xc5,0x14,0x05,0x46,0x04,0x0f,0x0e,0xe3,0x7f,0x54

vec_aes_key:
    .byte 0x2b,0x7e,0x15,0x16,0x28,0xae,0xd2,0xa6,0xab,0xf7,0x15,0x88,0x09,0xcf,0x4f,0x3c
vec_aes_pt:
    .byte 0x32,0x43,0xf6,0xa8,0x88,0x5a,0x30,0x8d,0x31,0x31,0x98,0xa2,0xe0,0x37,0x07,0x34
exp_aes_ct:
    .byte 0x39,0x25,0x84,0x1d,0x02,0xdc,0x09,0xfb,0xdc,0x11,0x85,0x97,0x19,0x6a,0x0b,0x32

vec_etm_secret:
    .byte 0x00,0x01,0x02,0x03,0x04,0x05,0x06,0x07,0x08,0x09,0x0a,0x0b,0x0c,0x0d,0x0e,0x0f
    .byte 0x10,0x11,0x12,0x13,0x14,0x15,0x16,0x17,0x18,0x19,0x1a,0x1b,0x1c,0x1d,0x1e,0x1f
vec_etm_pt:
    .ascii "Hello MeshCore ASM!"
exp_etm_out:
    .byte 0x96,0xb5,0xe7,0x66,0x93,0x63,0x73,0xc5,0xcc,0x04,0x9c,0x75,0x4b,0x5f,0x52,0x18
    .byte 0x8e,0xf8,0xe3,0xb3,0x84,0x44,0x58,0x4d,0x45,0x97,0xcf,0x09,0x62,0x6f,0x5f,0x2c
    .byte 0xbb,0x6d

vec_rfc_seed:
    .byte 0x9d,0x61,0xb1,0x9d,0xef,0xfd,0x5a,0x60,0xba,0x84,0x4a,0xf4,0x92,0xec,0x2c,0xc4
    .byte 0x44,0x49,0xc5,0x69,0x7b,0x32,0x69,0x19,0x70,0x3b,0xac,0x03,0x1c,0xae,0x7f,0x60
exp_rfc_pub:
    .byte 0xd7,0x5a,0x98,0x01,0x82,0xb1,0x0a,0xb7,0xd5,0x4b,0xfe,0xd3,0xc9,0x64,0x07,0x3a
    .byte 0x0e,0xe1,0x72,0xf3,0xda,0xa6,0x23,0x25,0xaf,0x02,0x1a,0x68,0xf7,0x07,0x51,0x1a
exp_rfc_sig:
    .byte 0xe5,0x56,0x43,0x00,0xc3,0x60,0xac,0x72,0x90,0x86,0xe2,0xcc,0x80,0x6e,0x82,0x8a
    .byte 0x84,0x87,0x7f,0x1e,0xb8,0xe5,0xd9,0x74,0xd8,0x73,0xe0,0x65,0x22,0x49,0x01,0x55
    .byte 0x5f,0xb8,0x82,0x15,0x90,0xa3,0x3b,0xac,0xc6,0x1e,0x39,0x70,0x1c,0xf9,0xb4,0x6b
    .byte 0xd2,0x5b,0xf5,0xf0,0x59,0x5b,0xbe,0x24,0x65,0x51,0x41,0x43,0x8e,0x7a,0x10,0x0b

vec_orlp_seed_a:
    .byte 0x01,0x08,0x0f,0x16,0x1d,0x24,0x2b,0x32,0x39,0x40,0x47,0x4e,0x55,0x5c,0x63,0x6a
    .byte 0x71,0x78,0x7f,0x86,0x8d,0x94,0x9b,0xa2,0xa9,0xb0,0xb7,0xbe,0xc5,0xcc,0xd3,0xda
vec_orlp_seed_b:
    .byte 0xff,0xfc,0xf9,0xf6,0xf3,0xf0,0xed,0xea,0xe7,0xe4,0xe1,0xde,0xdb,0xd8,0xd5,0xd2
    .byte 0xcf,0xcc,0xc9,0xc6,0xc3,0xc0,0xbd,0xba,0xb7,0xb4,0xb1,0xae,0xab,0xa8,0xa5,0xa2
exp_orlp_a_pub:
    .byte 0xe4,0x03,0x09,0x98,0xcf,0xd5,0xad,0x17,0x23,0xc1,0x69,0xf9,0x56,0xaa,0x0b,0x9e
    .byte 0xb8,0x61,0x9b,0x59,0x92,0xbd,0x61,0x2c,0x2a,0xf4,0x28,0xeb,0xc7,0x9f,0x8d,0xf0
exp_orlp_a_prv:
    .byte 0x70,0xbf,0x4a,0xd3,0x5f,0x75,0x69,0xb7,0x18,0xb6,0xbb,0x9f,0xbd,0x57,0xd9,0xdf
    .byte 0x4e,0x28,0xa1,0x0b,0x53,0x50,0x4d,0x45,0x59,0x17,0xa0,0x89,0x32,0x57,0xc3,0x65
    .byte 0xbf,0xa3,0x0c,0x91,0xfd,0x63,0x90,0x26,0xb1,0x82,0xf3,0xfd,0xd6,0xcd,0xe6,0x66
    .byte 0x67,0x78,0x3d,0x86,0x10,0xfc,0xc0,0x08,0x24,0x98,0xf1,0x2d,0x49,0xe5,0xe5,0x4f
exp_orlp_b_pub:
    .byte 0x1f,0xf4,0x49,0x45,0x47,0x87,0xa6,0x31,0x92,0xc0,0x8d,0xbb,0xf6,0xa9,0x7e,0xdb
    .byte 0x61,0x5a,0xba,0x0b,0xb1,0x61,0x8a,0x3e,0xe9,0xb9,0xa5,0x5d,0x46,0x31,0xa0,0x5d
vec_orlp_msg:
    .ascii "MeshCore advert message"
exp_orlp_sig:
    .byte 0x4f,0x1f,0xf5,0xac,0xd0,0x16,0xed,0x42,0x8f,0x95,0x7b,0x28,0x9d,0x95,0x18,0x53
    .byte 0x89,0xf6,0x87,0x8d,0x7e,0x16,0x09,0x2b,0x9d,0x95,0xe9,0x32,0x1c,0xd1,0x37,0xd9
    .byte 0x46,0xdf,0x6b,0x1b,0x5e,0xb1,0x17,0x10,0xf4,0x4e,0x4e,0xed,0x6a,0x26,0x81,0xfd
    .byte 0xc3,0x4a,0x83,0x86,0x38,0x7c,0x44,0x69,0xe0,0xf3,0xd1,0x02,0x5b,0xab,0x05,0x02
exp_orlp_ecdh:
    .byte 0xd8,0xd4,0xbd,0xe8,0x71,0xff,0xa6,0xbb,0xd5,0xb6,0xad,0x71,0xe0,0x67,0xba,0x50
    .byte 0x25,0x46,0xe3,0xd6,0x2d,0xe6,0x3e,0x47,0xcb,0x70,0x3f,0x6e,0x47,0xa1,0x66,0x58

vec_neutral_pt:
    .byte 0x01
    .fill 31, 1, 0x00

vec_order2_pt:
    .byte 0xec
    .fill 30, 1, 0xff
    .byte 0x7f

vec_offcurve_pt:
    .fill 32, 1, 0x02

vec_sha512_112:
    .ascii "abcdefghbcdefghicdefghijdefghijkefghijklfghijklmghijklmnhijklmno"
    .ascii "ijklmnopjklmnopqklmnopqrlmnopqrsmnopqrstnopqrstu"
exp_sha512_112:
    .byte 0x8e,0x95,0x9b,0x75,0xda,0xe3,0x13,0xda,0x8c,0xf4,0xf7,0x28,0x14,0xfc,0x14,0x3f
    .byte 0x8f,0x77,0x79,0xc6,0xeb,0x9f,0x7f,0xa1,0x72,0x99,0xae,0xad,0xb6,0x88,0x90,0x18
    .byte 0x50,0x1d,0x28,0x9e,0x49,0x00,0xf7,0xe4,0x33,0x1b,0x99,0xde,0xc4,0xb5,0x43,0x3a
    .byte 0xc7,0xd3,0x29,0xee,0xb6,0xdd,0x26,0x54,0x5e,0x96,0xe5,0x5b,0x87,0x4b,0xe9,0x09

exp_etm_empty_mac:
    .byte 0xd3,0x8b

/* Non-canonical signature with S = L (exact group order) */
vec_sig_noncanon_s:
    .byte 0x4f,0x1f,0xf5,0xac,0xd0,0x16,0xed,0x42,0x8f,0x95,0x7b,0x28,0x9d,0x95,0x18,0x53
    .byte 0x89,0xf6,0x87,0x8d,0x7e,0x16,0x09,0x2b,0x9d,0x95,0xe9,0x32,0x1c,0xd1,0x37,0xd9
    .byte 0xed,0xd3,0xf5,0x5c,0x1a,0x63,0x12,0x58,0xd6,0x9c,0xf7,0xa2,0xde,0xf9,0xde,0x14
    .byte 0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x10

/* --- BSS Scratch Buffers --- */
    .section .bss.test_bufs, "aw", @nobits
    .balign 16
buf_out:      .space 128
buf_out2:     .space 128
buf_rk:       .space 176
buf_sha256:   .space 112
buf_sha512:   .space 224
buf_prv_a:    .space 64
buf_pub_a:    .space 32
buf_prv_b:    .space 64
buf_pub_b:    .space 32
buf_sig:      .space 64
buf_shared:   .space 32
buf_shared2:  .space 32

/* ============================================================================
 * Syscall & Assertion Helpers
 * ============================================================================ */
    .section .text.test_helpers, "ax", @progbits

/* sys_write(const u8 *buf, u32 len) */
    .balign 4
sys_write:
    mv   a2, a1
    mv   a1, a0
    li   a0, 1                  /* stdout */
    li   a7, 64                 /* SYS_write */
    ecall
    ret

/* print_cstr(const char *s) */
    .balign 4
print_cstr:
    addi sp, sp, -16
    sw   ra, 12(sp)
    mv   t0, a0
    li   a1, 0
.Lpc_len:
    lbu  t1, 0(t0)
    beqz t1, .Lpc_go
    addi t0, t0, 1
    addi a1, a1, 1
    j    .Lpc_len
.Lpc_go:
    call sys_write
    lw   ra, 12(sp)
    addi sp, sp, 16
    ret

/* mem_eq(const u8 *a, const u8 *b, u32 len) -> 1 if equal, 0 otherwise */
    .balign 4
mem_eq:
    li   t0, 0
.Lmeq_loop:
    beqz a2, .Lmeq_done
    lbu  t1, 0(a0)
    lbu  t2, 0(a1)
    xor  t1, t1, t2
    or   t0, t0, t1
    addi a0, a0, 1
    addi a1, a1, 1
    addi a2, a2, -1
    j    .Lmeq_loop
.Lmeq_done:
    seqz a0, t0
    ret

/* report(const char *label, u32 pass_bool)
 * Increments s11 (fail_count) if pass_bool == 0.
 */
    .balign 4
report:
    addi sp, sp, -16
    sw   ra, 12(sp)
    sw   s0,  8(sp)
    mv   s0, a0                 /* label */
    beqz a1, .Lrep_fail
    la   a0, str_pass_prefix
    li   a1, 7
    call sys_write
    j    .Lrep_lbl
.Lrep_fail:
    addi s11, s11, 1
    la   a0, str_fail_prefix
    li   a1, 7
    call sys_write
.Lrep_lbl:
    mv   a0, s0
    call print_cstr
    la   a0, str_nl
    li   a1, 1
    call sys_write
    lw   s0,  8(sp)
    lw   ra, 12(sp)
    addi sp, sp, 16
    ret

/* ============================================================================
 * Test Entry Point (_start)
 * ============================================================================ */
    .section .text._start, "ax", @progbits
    .globl _start
    .balign 4
    .type _start, @function
_start:
    andi sp, sp, -16
    li   s11, 0                 /* fail_count = 0 */

    /* Load ABI callee-saved register sentinels s0..s10 */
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

    /* 1. sha256_empty */
    la   a0, vec_abc
    li   a1, 0
    la   a2, buf_out
    call mc_sha256
    la   a0, buf_out
    la   a1, exp_sha256_empty
    li   a2, 32
    call mem_eq
    mv   a1, a0
    la   a0, lbl_sha256_empty
    call report

    /* 2. sha256_abc (one-shot) */
    la   a0, vec_abc
    li   a1, 3
    la   a2, buf_out
    call mc_sha256
    la   a0, buf_out
    la   a1, exp_sha256_abc
    li   a2, 32
    call mem_eq
    mv   a1, a0
    la   a0, lbl_sha256_abc
    call report

    /* 3. sha256_abc (streaming 1+2 bytes) */
    la   a0, buf_sha256
    call mc_sha256_init
    la   a0, buf_sha256
    la   a1, vec_abc
    li   a2, 1
    call mc_sha256_update
    la   a0, buf_sha256
    la   a1, vec_abc
    addi a1, a1, 1
    li   a2, 2
    call mc_sha256_update
    la   a0, buf_sha256
    la   a1, buf_out
    call mc_sha256_final
    la   a0, buf_out
    la   a1, exp_sha256_abc
    li   a2, 32
    call mem_eq
    mv   a1, a0
    la   a0, lbl_sha256_stream
    call report

    /* 4. sha512_abc (one-shot) */
    la   a0, vec_abc
    li   a1, 3
    la   a2, buf_out
    call mc_sha512
    la   a0, buf_out
    la   a1, exp_sha512_abc
    li   a2, 64
    call mem_eq
    mv   a1, a0
    la   a0, lbl_sha512_abc
    call report

    /* 5. sha512_abc (streaming 2+1 bytes) */
    la   a0, buf_sha512
    call mc_sha512_init
    la   a0, buf_sha512
    la   a1, vec_abc
    li   a2, 2
    call mc_sha512_update
    la   a0, buf_sha512
    la   a1, vec_abc
    addi a1, a1, 2
    li   a2, 1
    call mc_sha512_update
    la   a0, buf_sha512
    la   a1, buf_out
    call mc_sha512_final
    la   a0, buf_out
    la   a1, exp_sha512_abc
    li   a2, 64
    call mem_eq
    mv   a1, a0
    la   a0, lbl_sha512_stream
    call report

    /* 6. hmac_sha256_vec1 */
    la   a0, vec_hmac1_key
    li   a1, 20
    la   a2, vec_hmac1_msg
    li   a3, 8
    la   a4, buf_out
    li   a5, 32
    call mc_hmac_sha256
    la   a0, buf_out
    la   a1, exp_hmac1_mac
    li   a2, 32
    call mem_eq
    mv   a1, a0
    la   a0, lbl_hmac_vec1
    call report

    /* 7. hmac_sha256 long-key RFC 4231 test case 6 (key > 64 bytes) */
    la   a0, vec_hmac6_key
    li   a1, 131
    la   a2, vec_hmac6_msg
    li   a3, 54
    la   a4, buf_out
    li   a5, 32
    call mc_hmac_sha256
    la   a0, buf_out
    la   a1, exp_hmac6_mac
    li   a2, 32
    call mem_eq
    mv   a1, a0
    la   a0, lbl_hmac_longkey
    call report

    /* 8. aes128_fips197 encrypt + decrypt roundtrip */
    la   a0, vec_aes_key
    la   a1, buf_rk
    call mc_aes128_expand_key

    /* Copy pt -> buf_out */
    la   t0, vec_aes_pt
    la   t1, buf_out
    li   t2, 16
.Lcp_aes:
    lbu  t3, 0(t0)
    sb   t3, 0(t1)
    addi t0, t0, 1
    addi t1, t1, 1
    addi t2, t2, -1
    bnez t2, .Lcp_aes

    la   a0, buf_rk
    la   a1, buf_out
    call mc_aes128_encrypt_block
    la   a0, buf_out
    la   a1, exp_aes_ct
    li   a2, 16
    call mem_eq
    mv   a1, a0
    la   a0, lbl_aes_enc
    call report

    la   a0, buf_rk
    la   a1, buf_out
    call mc_aes128_decrypt_block
    la   a0, buf_out
    la   a1, vec_aes_pt
    li   a2, 16
    call mem_eq
    mv   a1, a0
    la   a0, lbl_aes_dec
    call report

    /* 9. mc_encrypt_then_mac + mc_mac_then_decrypt */
    la   a0, vec_etm_secret
    la   a1, buf_out
    la   a2, vec_etm_pt
    li   a3, 19
    call mc_encrypt_then_mac
    li   t0, 34
    bne  a0, t0, .Letm_bad_len
    la   a0, buf_out
    la   a1, exp_etm_out
    li   a2, 34
    call mem_eq
    j    .Letm_rep
.Letm_bad_len:
    li   a0, 0
.Letm_rep:
    mv   a1, a0
    la   a0, lbl_etm_enc
    call report

    /* Decrypt roundtrip */
    la   a0, vec_etm_secret
    la   a1, buf_out2
    la   a2, buf_out
    li   a3, 34
    call mc_mac_then_decrypt
    li   t0, 32
    bne  a0, t0, .Lmtd_bad
    la   a0, buf_out2
    la   a1, vec_etm_pt
    li   a2, 19
    call mem_eq
    beqz a0, .Lmtd_bad
    /* Verify trailing 13 zero-pad bytes */
    la   t0, buf_out2
    addi t0, t0, 19
    li   t1, 13
    li   t2, 0
.Lmtd_zchk:
    lbu  t3, 0(t0)
    or   t2, t2, t3
    addi t0, t0, 1
    addi t1, t1, -1
    bnez t1, .Lmtd_zchk
    seqz a0, t2
    j    .Lmtd_rep
.Lmtd_bad:
    li   a0, 0
.Lmtd_rep:
    mv   a1, a0
    la   a0, lbl_mtd_dec
    call report

    /* Tampered MAC byte 0 -> must return -1 */
    la   t0, buf_out
    lbu  t1, 0(t0)
    xori t1, t1, 1
    sb   t1, 0(t0)
    la   a0, vec_etm_secret
    la   a1, buf_out2
    la   a2, buf_out
    li   a3, 34
    call mc_mac_then_decrypt
    li   t0, -1
    sub  a1, a0, t0
    seqz a1, a1
    la   a0, lbl_mtd_tamper_mac
    call report
    /* Restore byte 0 */
    la   t0, buf_out
    lbu  t1, 0(t0)
    xori t1, t1, 1
    sb   t1, 0(t0)

    /* Tampered ciphertext byte 5 -> must return -1 */
    la   t0, buf_out
    lbu  t1, 5(t0)
    xori t1, t1, 1
    sb   t1, 5(t0)
    la   a0, vec_etm_secret
    la   a1, buf_out2
    la   a2, buf_out
    li   a3, 34
    call mc_mac_then_decrypt
    li   t0, -1
    sub  a1, a0, t0
    seqz a1, a1
    la   a0, lbl_mtd_tamper_ct
    call report

    /* Bad length (len = 2 and len = 17) -> both must return -1 */
    la   a0, vec_etm_secret
    la   a1, buf_out2
    la   a2, exp_etm_out
    li   a3, 2
    call mc_mac_then_decrypt
    li   t0, -1
    bne  a0, t0, .Lmtd_bl_fail
    la   a0, vec_etm_secret
    la   a1, buf_out2
    la   a2, exp_etm_out
    li   a3, 17
    call mc_mac_then_decrypt
    li   t0, -1
    sub  a1, a0, t0
    seqz a1, a1
    j    .Lmtd_bl_rep
.Lmtd_bl_fail:
    li   a1, 0
.Lmtd_bl_rep:
    la   a0, lbl_mtd_bad_len
    call report

    /* 10. rfc8032_test1: from_seed, derive_pub, sign, verify valid + tampered */
    la   a0, vec_rfc_seed
    la   a1, buf_prv_a
    la   a2, buf_pub_a
    call mc_ed25519_from_seed

    la   a0, buf_pub_a
    la   a1, exp_rfc_pub
    li   a2, 32
    call mem_eq
    mv   a1, a0
    la   a0, lbl_rfc8032_pub
    call report

    la   a0, buf_prv_a
    la   a1, buf_out
    call mc_ed25519_derive_pub
    la   a0, buf_out
    la   a1, exp_rfc_pub
    li   a2, 32
    call mem_eq
    mv   a1, a0
    la   a0, lbl_rfc8032_dpub
    call report

    la   a0, buf_prv_a
    la   a1, buf_pub_a
    la   a2, vec_abc
    li   a3, 0                  /* empty message */
    la   a4, buf_sig
    call mc_ed25519_sign

    la   a0, buf_sig
    la   a1, exp_rfc_sig
    li   a2, 64
    call mem_eq
    mv   a1, a0
    la   a0, lbl_rfc8032_sig
    call report

    la   a0, buf_pub_a
    la   a1, vec_abc
    li   a2, 0
    la   a3, buf_sig
    call mc_ed25519_verify
    li   t0, 1
    sub  a1, a0, t0
    seqz a1, a1
    la   a0, lbl_rfc8032_ver
    call report

    /* Reject tampered message "x" */
    la   a0, buf_pub_a
    la   a1, vec_x
    li   a2, 1
    la   a3, buf_sig
    call mc_ed25519_verify
    seqz a1, a0
    la   a0, lbl_rfc8032_badm
    call report

    /* Reject tampered signature */
    la   t0, buf_sig
    lbu  t1, 0(t0)
    xori t1, t1, 1
    sb   t1, 0(t0)
    la   a0, buf_pub_a
    la   a1, vec_abc
    li   a2, 0
    la   a3, buf_sig
    call mc_ed25519_verify
    seqz a1, a0
    la   a0, lbl_rfc8032_bads
    call report

    /* 11. meshcore_upstream_orlp */
    la   a0, vec_orlp_seed_a
    la   a1, buf_prv_a
    la   a2, buf_pub_a
    call mc_ed25519_from_seed

    la   a0, buf_pub_a
    la   a1, exp_orlp_a_pub
    li   a2, 32
    call mem_eq
    mv   a1, a0
    la   a0, lbl_orlp_apub
    call report

    la   a0, buf_prv_a
    la   a1, exp_orlp_a_prv
    li   a2, 64
    call mem_eq
    mv   a1, a0
    la   a0, lbl_orlp_aprv
    call report

    la   a0, buf_prv_a
    la   a1, buf_out
    call mc_ed25519_derive_pub
    la   a0, buf_out
    la   a1, exp_orlp_a_pub
    li   a2, 32
    call mem_eq
    mv   a1, a0
    la   a0, lbl_orlp_adpub
    call report

    la   a0, vec_orlp_seed_b
    la   a1, buf_prv_b
    la   a2, buf_pub_b
    call mc_ed25519_from_seed

    la   a0, buf_pub_b
    la   a1, exp_orlp_b_pub
    li   a2, 32
    call mem_eq
    mv   a1, a0
    la   a0, lbl_orlp_bpub
    call report

    /* Sign "MeshCore advert message" (23 bytes) */
    la   a0, buf_prv_a
    la   a1, buf_pub_a
    la   a2, vec_orlp_msg
    li   a3, 23
    la   a4, buf_sig
    call mc_ed25519_sign

    la   a0, buf_sig
    la   a1, exp_orlp_sig
    li   a2, 64
    call mem_eq
    mv   a1, a0
    la   a0, lbl_orlp_sig
    call report

    /* Verify advert signature */
    la   a0, buf_pub_a
    la   a1, vec_orlp_msg
    li   a2, 23
    la   a3, buf_sig
    call mc_ed25519_verify
    li   t0, 1
    sub  a1, a0, t0
    seqz a1, a1
    la   a0, lbl_orlp_ver
    call report

    /* ECDH A -> B */
    la   a0, buf_prv_a
    la   a1, buf_pub_b
    la   a2, buf_shared
    call mc_ed25519_key_exchange
    beqz a0, .Lecdh_ab_fail
    la   a0, buf_shared
    la   a1, exp_orlp_ecdh
    li   a2, 32
    call mem_eq
    j    .Lecdh_ab_rep
.Lecdh_ab_fail:
    li   a0, 0
.Lecdh_ab_rep:
    mv   a1, a0
    la   a0, lbl_orlp_ecdh_ab
    call report

    /* ECDH symmetry B -> A */
    la   a0, buf_prv_b
    la   a1, buf_pub_a
    la   a2, buf_shared2
    call mc_ed25519_key_exchange
    beqz a0, .Lecdh_ba_fail
    la   a0, buf_shared2
    la   a1, buf_shared
    li   a2, 32
    call mem_eq
    j    .Lecdh_ba_rep
.Lecdh_ba_fail:
    li   a0, 0
.Lecdh_ba_rep:
    mv   a1, a0
    la   a0, lbl_orlp_ecdh_ba
    call report

    /* Reject neutral point (order 1) */
    la   a0, buf_prv_a
    la   a1, vec_neutral_pt
    la   a2, buf_out
    call mc_ed25519_key_exchange
    seqz a1, a0
    la   a0, lbl_orlp_rej_neut
    call report

    /* Reject order-2 point (0, -1) */
    la   a0, buf_prv_a
    la   a1, vec_order2_pt
    la   a2, buf_out
    call mc_ed25519_key_exchange
    seqz a1, a0
    la   a0, lbl_orlp_rej_ord2
    call report

    /* Reject off-curve point [0x02; 32] */
    la   a0, buf_prv_a
    la   a1, vec_offcurve_pt
    la   a2, buf_out
    call mc_ed25519_key_exchange
    seqz a1, a0
    la   a0, lbl_orlp_rej_offc
    call report

    /* 12. Extra edge cases: SHA-512 112-byte 2-block boundary */
    la   a0, vec_sha512_112
    li   a1, 112
    la   a2, buf_out
    call mc_sha512
    la   a0, buf_out
    la   a1, exp_sha512_112
    li   a2, 64
    call mem_eq
    mv   a1, a0
    la   a0, lbl_sha512_112b
    call report

    /* 13. Extra edge case: mc_encrypt_then_mac empty plaintext (0 -> 2 bytes MAC) */
    la   a0, vec_etm_secret
    la   a1, buf_out
    la   a2, vec_etm_pt
    li   a3, 0
    call mc_encrypt_then_mac
    li   t0, 2
    bne  a0, t0, .Letm_emp_fail
    la   a0, buf_out
    la   a1, exp_etm_empty_mac
    li   a2, 2
    call mem_eq
    j    .Letm_emp_rep
.Letm_emp_fail:
    li   a0, 0
.Letm_emp_rep:
    mv   a1, a0
    la   a0, lbl_etm_empty
    call report

    /* 14. Extra edge case: Ed25519 verify rejects S = L (non-canonical scalar) */
    la   a0, buf_pub_a
    la   a1, vec_orlp_msg
    li   a2, 23
    la   a3, vec_sig_noncanon_s
    call mc_ed25519_verify
    seqz a1, a0
    la   a0, lbl_ver_noncanon_s
    call report

    /* 15. Extra edge case: Ed25519 verify rejects off-curve pub32 */
    la   a0, vec_offcurve_pt
    la   a1, vec_orlp_msg
    li   a2, 23
    la   a3, exp_orlp_sig
    call mc_ed25519_verify
    seqz a1, a0
    la   a0, lbl_ver_offcurve
    call report

    /* 16. Verify RV32 ILP32 callee-saved register sentinels s0..s10 survived untouched */
    li   t0, 0
    li   t1, 0x10101010
    xor  t1, t1, s0
    or   t0, t0, t1
    li   t1, 0x21212121
    xor  t1, t1, s1
    or   t0, t0, t1
    li   t1, 0x32323232
    xor  t1, t1, s2
    or   t0, t0, t1
    li   t1, 0x43434343
    xor  t1, t1, s3
    or   t0, t0, t1
    li   t1, 0x54545454
    xor  t1, t1, s4
    or   t0, t0, t1
    li   t1, 0x65656565
    xor  t1, t1, s5
    or   t0, t0, t1
    li   t1, 0x76767676
    xor  t1, t1, s6
    or   t0, t0, t1
    li   t1, 0x87878787
    xor  t1, t1, s7
    or   t0, t0, t1
    li   t1, 0x98989898
    xor  t1, t1, s8
    or   t0, t0, t1
    li   t1, 0xa9a9a9a9
    xor  t1, t1, s9
    or   t0, t0, t1
    li   t1, 0xbabababa
    xor  t1, t1, s10
    or   t0, t0, t1
    seqz a1, t0
    la   a0, lbl_abi_sregs
    call report

    /* Print summary & exit(fail_count) */
    bnez s11, .Lexit_fail
    la   a0, str_summary_ok
    li   a1, 29
    call sys_write
    li   a0, 0
    li   a7, 93                 /* SYS_exit */
    ecall

.Lexit_fail:
    la   a0, str_summary_bad
    li   a1, 25
    call sys_write
    mv   a0, s11
    li   a7, 93                 /* SYS_exit */
    ecall
    .size _start, .-_start
