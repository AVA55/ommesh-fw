/* Shared Curve25519 / Ed25519 (RFC 8032 / RFC 7748) read-only curve constants.
 * All values are 32-byte little-endian (8 x u32 = 16 x u16 LE on ARM, RV32, Xtensa). */

.macro MC_ED25519_FE_ZERO
    .word 0x00000000, 0x00000000, 0x00000000, 0x00000000
    .word 0x00000000, 0x00000000, 0x00000000, 0x00000000
.endm

.macro MC_ED25519_FE_ONE
    .word 0x00000001, 0x00000000, 0x00000000, 0x00000000
    .word 0x00000000, 0x00000000, 0x00000000, 0x00000000
.endm

/* p = 2^255 - 19 */
.macro MC_ED25519_FE_P
    .word 0xffffffed, 0xffffffff, 0xffffffff, 0xffffffff
    .word 0xffffffff, 0xffffffff, 0xffffffff, 0x7fffffff
.endm

/* d = -121665 / 121666 mod p */
.macro MC_ED25519_FE_D
    .word 0x135978a3, 0x75eb4dca, 0x4141d8ab, 0x00700a4d
    .word 0x7779e898, 0x8cc74079, 0x2b6ffe73, 0x52036cee
.endm

/* 2*d mod p */
.macro MC_ED25519_FE_2D
    .word 0x26b2f159, 0xebd69b94, 0x8283b156, 0x00e0149a
    .word 0xeef3d130, 0x198e80f2, 0x56dffce7, 0x2406d9dc
.endm

/* sqrt(-1) = 2^((p-1)/4) mod p */
.macro MC_ED25519_FE_SQRTM1
    .word 0x4a0ea0b0, 0xc4ee1b27, 0xad2fe478, 0x2f431806
    .word 0x3dfbd7a7, 0x2b4d0099, 0x4fc1df0b, 0x2b832480
.endm

/* Montgomery a24 = (486662 - 2) / 4 = 121665 = 0x1db41 */
.macro MC_ED25519_FE_A24
    .word 0x0001db41, 0x00000000, 0x00000000, 0x00000000
    .word 0x00000000, 0x00000000, 0x00000000, 0x00000000
.endm

/* Ed25519 Base Point B coordinates (Bx, By, Bt = Bx*By mod p) */
.macro MC_ED25519_FE_BX
    .word 0x8f25d51a, 0xc9562d60, 0x9525a7b2, 0x692cc760
    .word 0xfdd6dc5c, 0xc0a4e231, 0xcd6e53fe, 0x216936d3
.endm

.macro MC_ED25519_FE_BY
    .word 0x66666658, 0x66666666, 0x66666666, 0x66666666
    .word 0x66666666, 0x66666666, 0x66666666, 0x66666666
.endm

.macro MC_ED25519_FE_BT
    .word 0xa5b7dda3, 0x6dde8ab3, 0x775152f5, 0x20f09f80
    .word 0x64abe37d, 0x66ea4e8e, 0xd78b7665, 0x67875f0f
.endm

/* Extended base point B = (Bx, By, 1, Bt) (128 bytes) */
.macro MC_ED25519_BASE_B
    MC_ED25519_FE_BX
    MC_ED25519_FE_BY
    MC_ED25519_FE_ONE
    MC_ED25519_FE_BT
.endm

/* Group order L = 2^252 + 27742317777372353535851937790883648493 */
.macro MC_ED25519_SC_L
    .word 0x5cf5d3ed, 0x5812631a, 0xa2f79cd6, 0x14def9de
    .word 0x00000000, 0x00000000, 0x00000000, 0x10000000
.endm

/* L << 3 */
.macro MC_ED25519_SC_L_SHL3
    .word 0xe7ae9f68, 0xc09318d2, 0x17bce6b2, 0xa6f7cef5
    .word 0x00000000, 0x00000000, 0x00000000, 0x80000000
.endm
