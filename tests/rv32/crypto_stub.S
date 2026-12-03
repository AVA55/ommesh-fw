/* ============================================================================
 * MeshCore Pure Assembly (RV32IMAC) — Deterministic Crypto Test Stub
 * Provides ABI-exact stubs for linking protocol tests and board test images
 * independently of arch/rv32/crypto/:
 *   mc_sha256_init, mc_sha256_update, mc_sha256_final, mc_sha256
 *   mc_ed25519_from_seed, mc_ed25519_derive_pub, mc_ed25519_sign,
 *   mc_ed25519_verify, mc_ed25519_key_exchange
 * ============================================================================ */

.include "meshcore_consts.inc"

/* ----------------------------------------------------------------------------
 * Streaming deterministic 256-bit mixing hash (uses standard 108-byte ctx)
 *   ctx[0..31]: 8x u32 state
 *   ctx[32]:    u32 byte count
 * ---------------------------------------------------------------------------- */
.section .text.mc_sha256_init, "ax", @progbits
.balign 4
.globl mc_sha256_init
.type mc_sha256_init, @function
mc_sha256_init:
    li      t0, 0x6A09E667
    sw      t0, 0(a0)
    li      t0, 0xBB67AE85
    sw      t0, 4(a0)
    li      t0, 0x3C6EF372
    sw      t0, 8(a0)
    li      t0, 0xA54FF53A
    sw      t0, 12(a0)
    li      t0, 0x510E527F
    sw      t0, 16(a0)
    li      t0, 0x9B05688C
    sw      t0, 20(a0)
    li      t0, 0x1F83D9AB
    sw      t0, 24(a0)
    li      t0, 0x5BE0CD19
    sw      t0, 28(a0)
    sw      zero, 32(a0)
    ret
.size mc_sha256_init, .-mc_sha256_init

.section .text.mc_sha256_update, "ax", @progbits
.balign 4
.globl mc_sha256_update
.type mc_sha256_update, @function
mc_sha256_update:
    beqz    a2, .Lsu_done
    lw      t0, 32(a0)                  /* byte count */
    li      t5, 0x01000193              /* FNV prime */
.Lsu_loop:
    lbu     t1, 0(a1)
    andi    t2, t0, 7
    slli    t2, t2, 2
    add     t3, a0, t2
    lw      t4, 0(t3)
    xor     t4, t4, t1
    xor     t4, t4, t0
    mul     t4, t4, t5
    /* Cross-lane diffusion */
    addi    t6, t0, 1
    andi    t6, t6, 7
    slli    t6, t6, 2
    add     t6, a0, t6
    lw      a3, 0(t6)
    srli    a4, t4, 13
    xor     a3, a3, a4
    addi    a3, a3, 0x9E3779B9 & 0x7FF
    sw      t4, 0(t3)
    sw      a3, 0(t6)

    addi    t0, t0, 1
    addi    a1, a1, 1
    addi    a2, a2, -1
    bnez    a2, .Lsu_loop
    sw      t0, 32(a0)
.Lsu_done:
    ret
.size mc_sha256_update, .-mc_sha256_update

.section .text.mc_sha256_final, "ax", @progbits
.balign 4
.globl mc_sha256_final
.type mc_sha256_final, @function
mc_sha256_final:
    /* Finalize by mixing total length into all 8 lanes and writing big-endian */
    lw      t0, 32(a0)
    li      t1, 0x01000193
    li      t2, 0
.Lsf_mix:
    slli    t3, t2, 2
    add     t4, a0, t3
    lw      t5, 0(t4)
    xor     t5, t5, t0
    mul     t5, t5, t1
    srli    t6, t5, 16
    xor     t5, t5, t6
    /* Write BE32 to out32 + t3 */
    add     a3, a1, t3
    srli    t6, t5, 24
    sb      t6, 0(a3)
    srli    t6, t5, 16
    sb      t6, 1(a3)
    srli    t6, t5, 8
    sb      t6, 2(a3)
    sb      t5, 3(a3)

    addi    t2, t2, 1
    li      t3, 8
    bltu    t2, t3, .Lsf_mix
    ret
.size mc_sha256_final, .-mc_sha256_final

.section .text.mc_sha256, "ax", @progbits
.balign 4
.globl mc_sha256
.type mc_sha256, @function
mc_sha256:
    addi    sp, sp, -128
    sw      ra, 124(sp)
    sw      s0, 120(sp)
    sw      s1, 116(sp)
    sw      s2, 112(sp)
    mv      s0, a0
    mv      s1, a1
    mv      s2, a2

    mv      a0, sp
    call    mc_sha256_init
    mv      a0, sp
    mv      a1, s0
    mv      a2, s1
    call    mc_sha256_update
    mv      a0, sp
    mv      a1, s2
    call    mc_sha256_final

    lw      ra, 124(sp)
    lw      s0, 120(sp)
    lw      s1, 116(sp)
    lw      s2, 112(sp)
    addi    sp, sp, 128
    ret
.size mc_sha256, .-mc_sha256

/* ----------------------------------------------------------------------------
 * Ed25519 test stubs (deterministic, tamper-detecting)
 * ---------------------------------------------------------------------------- */
.section .text.mc_ed25519_from_seed, "ax", @progbits
.balign 4
.globl mc_ed25519_from_seed
.type mc_ed25519_from_seed, @function
mc_ed25519_from_seed:
    /* a0 = seed32, a1 = prv64, a2 = pub32 */
    li      t0, 0
    li      t1, 32
.Lfs_loop:
    add     t2, a0, t0
    lbu     t3, 0(t2)
    xori    t4, t3, 0x5A
    add     t5, a1, t0
    sb      t4, 0(t5)
    xori    t4, t3, 0xA5
    sb      t4, 32(t5)
    xori    t4, t3, 0x3C
    add     t5, a2, t0
    sb      t4, 0(t5)
    addi    t0, t0, 1
    bltu    t0, t1, .Lfs_loop
    ret
.size mc_ed25519_from_seed, .-mc_ed25519_from_seed

.section .text.mc_ed25519_derive_pub, "ax", @progbits
.balign 4
.globl mc_ed25519_derive_pub
.type mc_ed25519_derive_pub, @function
mc_ed25519_derive_pub:
    /* a0 = prv64, a1 = pub32 */
    li      t0, 0
    li      t1, 32
.Ldp_loop:
    add     t2, a0, t0
    lbu     t3, 0(t2)
    xori    t3, t3, (0x5A ^ 0x3C)
    add     t4, a1, t0
    sb      t3, 0(t4)
    addi    t0, t0, 1
    bltu    t0, t1, .Ldp_loop
    ret
.size mc_ed25519_derive_pub, .-mc_ed25519_derive_pub

/* void mc_ed25519_sign(prv64, pub32, msg, msg_len, sig64) */
.section .text.mc_ed25519_sign, "ax", @progbits
.balign 4
.globl mc_ed25519_sign
.type mc_ed25519_sign, @function
mc_ed25519_sign:
    addi    sp, sp, -144
    sw      ra, 140(sp)
    sw      s0, 136(sp)
    sw      s1, 132(sp)
    sw      s2, 128(sp)
    sw      s3, 124(sp)

    mv      s0, a1                      /* pub32 */
    mv      s1, a2                      /* msg */
    mv      s2, a3                      /* msg_len */
    mv      s3, a4                      /* sig64 */

    /* sig64[0..32] = stub_sha256(pub32 || msg) */
    mv      a0, sp
    call    mc_sha256_init
    mv      a0, sp
    mv      a1, s0
    li      a2, 32
    call    mc_sha256_update
    mv      a0, sp
    mv      a1, s1
    mv      a2, s2
    call    mc_sha256_update
    mv      a0, sp
    mv      a1, s3
    call    mc_sha256_final

    /* sig64[32..64] = ~sig64[0..32] */
    li      t0, 0
    li      t1, 32
.Lsig_inv:
    add     t2, s3, t0
    lbu     t3, 0(t2)
    xori    t3, t3, 0xFF
    sb      t3, 32(t2)
    addi    t0, t0, 1
    bltu    t0, t1, .Lsig_inv

    lw      ra, 140(sp)
    lw      s0, 136(sp)
    lw      s1, 132(sp)
    lw      s2, 128(sp)
    lw      s3, 124(sp)
    addi    sp, sp, 144
    ret
.size mc_ed25519_sign, .-mc_ed25519_sign

/* u32 mc_ed25519_verify(pub32, msg, msg_len, sig64) -> 1=ok, 0=fail */
.section .text.mc_ed25519_verify, "ax", @progbits
.balign 4
.globl mc_ed25519_verify
.type mc_ed25519_verify, @function
mc_ed25519_verify:
    addi    sp, sp, -192
    sw      ra, 188(sp)
    sw      s0, 184(sp)
    sw      s1, 180(sp)
    sw      s2, 176(sp)
    sw      s3, 172(sp)

    mv      s0, a0                      /* pub32 */
    mv      s1, a1                      /* msg */
    mv      s2, a2                      /* msg_len */
    mv      s3, a3                      /* sig64 */

    /* Recompute expected 32-byte digest at sp[112..143] */
    mv      a0, sp
    call    mc_sha256_init
    mv      a0, sp
    mv      a1, s0
    li      a2, 32
    call    mc_sha256_update
    mv      a0, sp
    mv      a1, s1
    mv      a2, s2
    call    mc_sha256_update
    mv      a0, sp
    addi    a1, sp, 112
    call    mc_sha256_final

    /* Compare sig64[0..31] == expected and sig64[32..63] == ~expected */
    li      t0, 0
    li      t1, 32
.Lver_cmp:
    addi    t2, sp, 112
    add     t2, t2, t0
    lbu     t3, 0(t2)
    add     t4, s3, t0
    lbu     t5, 0(t4)
    bne     t3, t5, .Lver_bad
    xori    t3, t3, 0xFF
    lbu     t5, 32(t4)
    bne     t3, t5, .Lver_bad
    addi    t0, t0, 1
    bltu    t0, t1, .Lver_cmp

    li      a0, 1
    j       .Lver_ret
.Lver_bad:
    li      a0, 0
.Lver_ret:
    lw      ra, 188(sp)
    lw      s0, 184(sp)
    lw      s1, 180(sp)
    lw      s2, 176(sp)
    lw      s3, 172(sp)
    addi    sp, sp, 192
    ret
.size mc_ed25519_verify, .-mc_ed25519_verify

.section .text.mc_ed25519_key_exchange, "ax", @progbits
.balign 4
.globl mc_ed25519_key_exchange
.type mc_ed25519_key_exchange, @function
mc_ed25519_key_exchange:
    li      t0, 0
    li      t1, 32
.Lke_loop:
    add     t2, a0, t0
    lbu     t3, 0(t2)
    add     t4, a1, t0
    lbu     t5, 0(t4)
    xor     t3, t3, t5
    add     t6, a2, t0
    sb      t3, 0(t6)
    addi    t0, t0, 1
    bltu    t0, t1, .Lke_loop
    li      a0, 1
    ret
.size mc_ed25519_key_exchange, .-mc_ed25519_key_exchange
