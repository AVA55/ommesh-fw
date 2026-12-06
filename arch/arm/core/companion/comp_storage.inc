/* ============================================================================
 * Read-Only MCRS CompBlob, MCRS-LNT Rescue & Contact Ring Loader
 * u32 mc_companion_load_mcrs_flash(NodeState *node, const FlashOps *fl,
 *                                  u8 *scratch_4k, u32 *out_fem_lna)
 * Supports:
 *   - Board-aware regions:
 *       * t096 / mesh-pocket: aside=(0x92000, 0xA000), comp=(0x9C000, 0x38000)
 *       * promicro / t114:    aside=[(0xD1000, 0x5000),(0xED000, 0x7000)],
 *                             comp=(0x8F000, 0x42000) + fallback 0x9C000
 *       * t-echo:             comp=(0x10000 QSPI / 0x9C000 fallback)
 *   - MCRS-LNT lent-partition rescue (MCRR records + TAG_CONTACTS zero-run unpack)
 *   - CompBlob::Clock 8-byte journal scan ([epoch, !epoch] from +24..+4096)
 *   - CompBlob::Prefs ota_root= / ota_owner= -> g_comp_ota_policy (ReleasePolicy)
 *   - CompBlob::Layout == "ring" (+0x14000) vs table (+0x28000) MCLG contacts
 * Returns 1 if Identity was loaded, 0 otherwise. Strictly READ-ONLY!
 * ============================================================================ */
    .section .bss.comp_ota_pol, "aw", %nobits
    .balign 4
    .global g_comp_ota_policy
    .global g_comp_ota_roots
    .global g_comp_ota_owners
g_comp_ota_policy:  .space 24
g_comp_ota_roots:   .space 128
g_comp_ota_owners:  .space 128
g_comp_lnt_rec:     .space 160

    .section .text.mc_companion_load_mcrs_flash, "ax", %progbits
    .global mc_companion_load_mcrs_flash
    .type mc_companion_load_mcrs_flash, %function
    .thumb_func
mc_companion_load_mcrs_flash:
    push    {r4-r11, lr}
    /* 36 + 76 = 112B (8B aligned):
     *   sp+0:  arg5
     *   sp+8:  temp FlashOps (24B)
     *   sp+32: data_addr (u32)
     *   sp+36: comp_base
     *   sp+40: comp_size
     *   sp+44: aside0_base
     *   sp+48: aside0_end
     *   sp+52: aside1_base
     *   sp+56: aside1_end
     *   sp+60: is_ring
     *   sp+64: fallback_base
     */
    sub     sp, sp, #76
    mov     r4, r0                  /* node */
    mov     r5, r1                  /* fl */
    mov     r6, r2                  /* scratch_4k */
    mov     r7, r3                  /* out_fem_lna */
    movs    r8, #0                  /* got_identity = 0 */

    /* Reset g_comp_ota_policy */
    ldr     r0, =g_comp_ota_policy
    ldr     r1, =g_comp_ota_roots
    str     r1, [r0, #0]
    movs    r1, #0
    str     r1, [r0, #4]            /* roots_count = 0 */
    ldr     r2, =g_comp_ota_owners
    str     r2, [r0, #8]
    str     r1, [r0, #12]           /* owners_count = 0 */
    str     r1, [r0, #16]
    movs    r2, #MCRS_ROLE_COMPANION
    strb    r2, [r0, #17]
    str     r1, [r0, #20]
    ldr     r0, =g_comp_ble_pin;   str r1, [r0]
    ldr     r0, =g_comp_bonds_len; str r1, [r0]
    ldr     r0, =g_comp_mcrs_base; str r1, [r0]
    ldr     r0, =g_comp_mcrs_lent; str r1, [r0]

    bl      mc_companion_init_channels

    /* Select board-specific layout */
    movs    r0, #0
    str     r0, [sp, #60]           /* is_ring = 0 */
    str     r0, [sp, #64]           /* fallback_base = 0 */
    ldrb    r0, [r4, #NODE_OFF_BOARD_ID]
    cmp     r0, #BOARD_T096
    beq     .Lmfl_brd_t096
    cmp     r0, #BOARD_MESHPOCKET
    beq     .Lmfl_brd_t096
    cmp     r0, #BOARD_TECHO
    beq     .Lmfl_brd_techo

    /* promicro / t114: aside=[(0xD1000,0x5000),(0xED000,0x7000)], comp=0x8F000 (fallback 0x9C000) */
    ldr     r0, =0x0008F000; str r0, [sp, #36]
    ldr     r0, =0x00042000; str r0, [sp, #40]
    ldr     r0, =0x000D1000; str r0, [sp, #44]
    ldr     r0, =0x000D6000; str r0, [sp, #48]
    ldr     r0, =0x000ED000; str r0, [sp, #52]
    ldr     r0, =0x000F4000; str r0, [sp, #56]
    ldr     r0, =0x0009C000; str r0, [sp, #64]
    b       .Lmfl_chk_lnt

.Lmfl_brd_t096:
    ldr     r0, =0x0009C000; str r0, [sp, #36]
    ldr     r0, =0x00038000; str r0, [sp, #40]
    ldr     r0, =0x00092000; str r0, [sp, #44]
    ldr     r0, =0x0009C000; str r0, [sp, #48]
    movs    r0, #0
    str     r0, [sp, #52]
    str     r0, [sp, #56]
    b       .Lmfl_chk_lnt

.Lmfl_brd_techo:
    /* t-echo QSPI companion @ 0x01010000 (1 MB COMPANION_REGION) or 0x0009C000 internal fallback */
    ldr     r0, =0x01010000; str r0, [sp, #36]
    ldr     r0, =0x00100000; str r0, [sp, #40]
    movs    r0, #0
    str     r0, [sp, #44]
    str     r0, [sp, #48]
    str     r0, [sp, #52]
    str     r0, [sp, #56]
    ldr     r0, =0x0009C000; str r0, [sp, #64]

/* ---- Step A: Check MCRS-LNT lent-partition rescue area FIRST ---- */
.Lmfl_chk_lnt:
    ldr     r9, [sp, #44]           /* aside0_base */
    cmp     r9, #0
    beq     .Lmfl_direct

    mov     r0, sp
    movs    r1, #0
    mov     r2, r6
    movs    r3, #16
    bl      _mfl_lnt_read
    cmp     r0, #0
    bne     .Lmfl_direct

    /* Verify "MCRS-LNT" (0x5352434D, 0x544E4C2D LE) */
    mov     r0, r6
    bl      _cmp_get_u32
    ldr     r1, =0x5352434D
    cmp     r0, r1
    bne     .Lmfl_direct
    adds    r0, r6, #4
    bl      _cmp_get_u32
    ldr     r1, =0x544E4C2D
    cmp     r0, r1
    bne     .Lmfl_direct

    /* Virtual two-piece capacity = (aside0_end - aside0_base) + (aside1_end - aside1_base) */
    ldr     r0, [sp, #48]
    ldr     r1, [sp, #44]
    subs    r10, r0, r1
    ldr     r0, [sp, #56]
    ldr     r1, [sp, #52]
    subs    r0, r0, r1
    add     r10, r10, r0            /* r10 = total virtual capacity */
    movs    r9, #16                 /* r9 = virtual offset at */

.Lmfl_lnt_loop:
    adds    r0, r9, #12
    cmp     r0, r10
    bhi     .Lmfl_lnt_done

    mov     r0, sp
    mov     r1, r9
    add     r2, sp, #8              /* 12B hdr in sp+8..19 */
    movs    r3, #12
    bl      _mfl_lnt_read
    cmp     r0, #0
    bne     .Lmfl_lnt_done

    add     r0, sp, #8
    bl      _cmp_get_u32
    ldr     r1, =0x5252434D         /* "MCRR" */
    cmp     r0, r1
    bne     .Lmfl_lnt_done

    ldrh    r2, [sp, #14]           /* dlen (0..65535) */
    adds    r0, r2, #15
    bic     r0, r0, #3              /* rec_size = 12 + align4(dlen) */
    adds    r1, r9, r0
    cmp     r1, r10
    bhi     .Lmfl_lnt_done

    /* Verify streaming IEEE CRC-32 over virtual [r9+12 .. r9+12+dlen) == [sp,#16] */
    mov     r0, sp
    adds    r1, r9, #12
    mov     r2, r2                  /* dlen */
    bl      _mfl_lnt_crc32
    ldr     r1, [sp, #16]
    cmp     r0, r1
    bne     .Lmfl_lnt_adv

    ldrb    r0, [sp, #12]           /* tag */
    ldrb    r1, [sp, #13]           /* key */
    ldrh    r2, [sp, #14]           /* dlen */
    cmp     r0, #2
    beq     .Lmfl_lnt_contacts
    cmp     r0, #1
    bne     .Lmfl_lnt_adv

.Lmfl_lnt_blob:
    cmp     r2, #3584
    bhi     .Lmfl_lnt_adv
    cmp     r2, #0
    beq     1f
    mov     r0, sp
    adds    r1, r9, #12
    mov     r3, r2
    mov     r2, r6
    bl      _mfl_lnt_read
    cmp     r0, #0
    bne     .Lmfl_lnt_adv
    ldrb    r1, [sp, #13]
    ldrh    r2, [sp, #14]
1:  cmp     r1, #0                  /* CompBlob::Identity */
    bne     2f
    cmp     r2, #96
    bne     .Lmfl_lnt_adv
    mov     r0, r6
    bl      _mfl_apply_id
    movs    r8, #1
    b       .Lmfl_lnt_adv
2:  cmp     r1, #1                  /* CompBlob::Prefs */
    bne     3f
    mov     r0, r2
    bl      _mfl_apply_prefs
    b       .Lmfl_lnt_adv
3:  cmp     r1, #2                  /* CompBlob::Channels */
    bne     4f
    mov     r0, r2
    bl      _mfl_apply_channels
    b       .Lmfl_lnt_adv
4:  cmp     r1, #3                  /* CompBlob::Clock */
    bne     5f
    cmp     r2, #4
    blt     .Lmfl_lnt_adv
    mov     r0, r6
    bl      _cmp_get_u32
    adds    r0, r0, #1
    ldr     r1, [r4, #NODE_OFF_RTC_SEC]
    cmp     r0, r1
    it      hi
    strhi   r0, [r4, #NODE_OFF_RTC_SEC]
    b       .Lmfl_lnt_adv
5:  cmp     r1, #4                  /* CompBlob::Bonds */
    bne     .Lmfl_lnt_adv
    cmp     r2, #200
    it      hi
    movhi   r2, #200
    ldr     r0, =g_comp_bonds_len
    str     r2, [r0]
    ldr     r0, =g_comp_bonds_buf
    movs    r1, #0
6:  cmp     r1, r2
    bhs     .Lmfl_lnt_adv
    ldrb    r3, [r6, r1]
    strb    r3, [r0, r1]
    adds    r1, r1, #1
    b       6b

.Lmfl_lnt_contacts:
    /* Stream zero-run contacts record of ANY u16 length (even >3584B & spanning aside0->aside1!) */
    mov     r0, sp
    adds    r1, r9, #12
    mov     r2, r2                  /* dlen */
    bl      _mfl_lnt_stream_contacts

.Lmfl_lnt_adv:
    ldrh    r2, [sp, #14]
    adds    r0, r2, #15
    bic     r0, r0, #3
    add     r9, r9, r0
    b       .Lmfl_lnt_loop

.Lmfl_lnt_done:
    cmp     r8, #1
    bne     .Lmfl_direct
    ldr     r0, =g_comp_mcrs_lent
    movs    r1, #1
    str     r1, [r0]
    b       .Lmfl_done

/* ---- Step B: Direct COMPANION_REGION CompBlob + Clock Journal + MCLG ---- */
.Lmfl_direct:
    ldr     r9, [sp, #36]           /* comp_base */

    /* 1. CompBlob::Identity (base + 0x0000 / +0x1000) */
    movs    r0, #128
    str     r0, [sp, #0]
    mov     r0, r5
    mov     r1, r9
    add     r2, r9, #0x1000
    mov     r3, r6
    bl      mc_storage_load_pair_safe
    cmp     r0, #96
    beq     .Lmfl_id_ok

    /* Try fallback_base (e.g. 0x9C000 on promicro/t114/t-echo) if primary empty */
    ldr     r0, [sp, #64]
    cmp     r0, #0
    beq     .Lmfl_done
    mov     r9, r0
    str     r9, [sp, #36]
    ldr     r0, =0x00038000
    str     r0, [sp, #40]
    movs    r0, #0
    str     r0, [sp, #64]
    movs    r0, #128
    str     r0, [sp, #0]
    mov     r0, r5
    mov     r1, r9
    add     r2, r9, #0x1000
    mov     r3, r6
    bl      mc_storage_load_pair_safe
    cmp     r0, #96
    bne     .Lmfl_done

.Lmfl_id_ok:
    ldr     r0, =g_comp_mcrs_base
    str     r9, [r0]
    mov     r0, r6
    bl      _mfl_apply_id
    movs    r8, #1

    /* 2. CompBlob::Clock + 8-byte journal scan (base + 0x6000 / +0x7000) */
    add     r0, r9, #0x6000
    bl      _mfl_load_clock_journal

    /* 3. CompBlob::Prefs (base + 0x2000 / +0x3000) */
    movw    r0, #3072
    str     r0, [sp, #0]
    mov     r0, r5
    add     r1, r9, #0x2000
    add     r2, r9, #0x3000
    mov     r3, r6
    bl      mc_storage_load_pair_safe
    cmp     r0, #0
    ble     .Lmfl_dir_ch
    bl      _mfl_apply_prefs

.Lmfl_dir_ch:
    /* 4. CompBlob::Channels (base + 0x4000 / +0x5000) */
    movw    r0, #3072
    str     r0, [sp, #0]
    mov     r0, r5
    add     r1, r9, #0x4000
    add     r2, r9, #0x5000
    mov     r3, r6
    bl      mc_storage_load_pair_safe
    cmp     r0, #65
    blt     .Lmfl_dir_layout
    bl      _mfl_apply_channels

.Lmfl_dir_layout:
    /* 4b. CompBlob::Bonds (base + 0x8000 / +0x9000) */
    movw    r0, #256
    str     r0, [sp, #0]
    mov     r0, r5
    add     r1, r9, #0x8000
    add     r2, r9, #0x9000
    mov     r3, r6
    bl      mc_storage_load_pair_safe
    cmp     r0, #50
    blt     .Lmfl_dir_lay2
    cmp     r0, #200
    it      gt
    movgt   r0, #200
    ldr     r1, =g_comp_bonds_len
    str     r0, [r1]
    ldr     r1, =g_comp_bonds_buf
    movs    r2, #0
1:  cmp     r2, r0
    bhs     .Lmfl_dir_lay2
    ldrb    r3, [r6, r2]
    strb    r3, [r1, r2]
    adds    r2, r2, #1
    b       1b

.Lmfl_dir_lay2:
    /* 5. CompBlob::Layout (base + 0xA000 / +0xB000): "ring" -> log at +0x14000, else +0x28000 */
    movs    r0, #32
    str     r0, [sp, #0]
    mov     r0, r5
    add     r1, r9, #0xA000
    add     r2, r9, #0xB000
    mov     r3, r6
    bl      mc_storage_load_pair_safe
    cmp     r0, #4
    bne     .Lmfl_try_log_table
    mov     r0, r6
    bl      _cmp_get_u32
    ldr     r1, =0x676E6972         /* "ring" LE */
    cmp     r0, r1
    bne     .Lmfl_try_log_table

    /* Ring layout: MCLG starts at base + 0x14000 */
    ldr     r1, [sp, #40]
    cmp     r1, #0x14000
    bls     .Lmfl_done
    add     r0, r9, #0x14000
    sub     r1, r1, #0x14000
    bl      _mfl_load_mclg
    cmp     r0, #0
    bne     .Lmfl_done

.Lmfl_try_log_table:
    /* Table layout (or fallback): MCLG starts at base + 0x28000 (or 0xA8000 on legacy) */
    ldr     r1, [sp, #40]
    cmp     r1, #0x28000
    bls     .Lmfl_done
    add     r0, r9, #0x28000
    sub     r1, r1, #0x28000
    bl      _mfl_load_mclg

.Lmfl_done:
    mov     r0, r8
    add     sp, sp, #76
    pop     {r4-r11, pc}
    .ltorg

/* ---- Internal Helper: Copy 96B Identity [prv64 || pub32] at r0 into NodeState r4 ---- */
    .type _mfl_apply_id, %function
    .thumb_func
_mfl_apply_id:
    movs    r1, #0
1:  ldrb    r2, [r0, r1]
    strb    r2, [r4, r1]
    adds    r1, r1, #1
    cmp     r1, #64
    blo     1b
    movs    r1, #0
    add     r3, r4, #NODE_OFF_PUB_KEY
2:  adds    r2, r1, #64
    ldrb    r2, [r0, r2]
    strb    r2, [r3, r1]
    adds    r1, r1, #1
    cmp     r1, #32
    blo     2b
    bx      lr

/* ---- Internal Helper: Two-piece MCRS-LNT virtual reader (frame=r0, at=r1, dst=r2, len=r3) -> 0=ok ---- */
    .type _mfl_lnt_read, %function
    .thumb_func
_mfl_lnt_read:
    push    {r4, r6-r11, lr}
    mov     r4, r0                  /* frame */
    mov     r6, r1                  /* at */
    mov     r7, r2                  /* dst */
    mov     r8, r3                  /* rem_len */
    ldr     r9, [r4, #44]           /* a0 */
    ldr     r0, [r4, #48]
    subs    r10, r0, r9             /* n0 */
.Llr_loop:
    cmp     r8, #0
    beq     .Llr_ok
    cmp     r6, r10
    bhs     .Llr_p1
    adds    r1, r9, r6              /* phys = a0 + at */
    subs    r3, r10, r6             /* avail = n0 - at */
    b       .Llr_do
.Llr_p1:
    ldr     r0, [r4, #52]           /* a1 */
    ldr     r2, [r4, #56]
    subs    r2, r2, r0              /* n1 */
    subs    r11, r6, r10            /* off1 = at - n0 */
    cmp     r11, r2
    bhs     .Llr_err
    adds    r1, r0, r11             /* phys = a1 + off1 */
    subs    r3, r2, r11             /* avail = n1 - off1 */
.Llr_do:
    cmp     r3, r8
    it      hi
    movhi   r3, r8                  /* chunk = min(rem_len, avail) */
    mov     r11, r3
    ldr     r0, [r5, #12]           /* fl->ctx */
    mov     r2, r7
    ldr     r12, [r5, #0]
    blx     r12
    cmp     r0, #0
    bne     .Llr_err
    add     r6, r6, r11
    add     r7, r7, r11
    sub     r8, r8, r11
    b       .Llr_loop
.Llr_ok:
    movs    r0, #0
    pop     {r4, r6-r11, pc}
.Llr_err:
    movs    r0, #1
    pop     {r4, r6-r11, pc}

/* ---- Internal Helper: Streaming IEEE CRC-32 over MCRS-LNT (frame=r0, at=r1, len=r2) -> r0 ---- */
    .type _mfl_lnt_crc32, %function
    .thumb_func
_mfl_lnt_crc32:
    push    {r4, r7-r11, lr}
    mov     r7, r0                  /* frame */
    mov     r8, r1                  /* at */
    mov     r9, r2                  /* rem */
    mvn     r10, #0                 /* crc = 0xFFFFFFFF */
    ldr     r11, =0xEDB88320
.Llcr_ch:
    cmp     r9, #0
    beq     .Llcr_done
    mov     r3, r9
    cmp     r3, #2048
    it      hi
    movhi   r3, #2048
    mov     r4, r3                  /* chunk */
    mov     r0, r7
    mov     r1, r8
    mov     r2, r6                  /* scratch_4k */
    bl      _mfl_lnt_read
    cmp     r0, #0
    bne     .Llcr_done
    add     r8, r8, r4
    sub     r9, r9, r4
    mov     r0, r6
1:  cmp     r4, #0
    beq     .Llcr_ch
    ldrb    r1, [r0], #1
    eor     r10, r10, r1
    movs    r2, #8
2:  lsrs    r10, r10, #1
    bcc     3f
    eor     r10, r10, r11
3:  subs    r2, r2, #1
    bne     2b
    subs    r4, r4, #1
    b       1b
.Llcr_done:
    mvn     r0, r10
    pop     {r4, r7-r11, pc}

/* ---- Internal Helper: Stream & unpack MCRS-LNT zero-run contacts (frame=r0, at=r1, len=r2) ---- */
    .type _mfl_lnt_stream_contacts, %function
    .thumb_func
_mfl_lnt_stream_contacts:
    push    {r4-r11, lr}
    sub     sp, sp, #16
    str     r0, [sp, #0]            /* frame */
    str     r1, [sp, #4]            /* at */
    str     r2, [sp, #8]            /* rem */
    str     r6, [sp, #12]           /* scratch_4k */
    ldr     r6, =g_comp_lnt_rec     /* 151B accumulator (expected in r6 by _mfl_commit_one_contact!) */
    movs    r7, #0                  /* fill */
    movs    r8, #0                  /* contact_idx */
    movs    r9, #0                  /* expect_run */

.Lulc_chunk:
    ldr     r0, [sp, #8]
    cmp     r0, #0
    beq     .Lulc_done
    mov     r3, r0
    cmp     r3, #2048
    it      hi
    movhi   r3, #2048
    mov     r11, r3                 /* chunk_len */
    ldr     r0, [sp, #0]
    ldr     r1, [sp, #4]
    ldr     r2, [sp, #12]
    bl      _mfl_lnt_read
    cmp     r0, #0
    bne     .Lulc_done
    ldr     r1, [sp, #4]
    add     r1, r1, r11
    str     r1, [sp, #4]
    ldr     r0, [sp, #8]
    sub     r0, r0, r11
    str     r0, [sp, #8]

    ldr     r4, [sp, #12]           /* in_ptr */
.Lulc_in:
    cmp     r11, #0
    beq     .Lulc_chunk
    ldrb    r0, [r4], #1
    subs    r11, r11, #1
    cmp     r9, #0
    bne     .Lulc_run
    cmp     r0, #0
    bne     .Lulc_emit1
    movs    r9, #1
    b       .Lulc_in

.Lulc_run:
    movs    r9, #0
    mov     r10, r0
.Lulc_zloop:
    cmp     r10, #0
    beq     .Lulc_in
    movs    r0, #0
    strb    r0, [r6, r7]
    adds    r7, r7, #1
    cmp     r7, #COMP_CONT_DISK_LEN
    blo     1f
    bl      _mfl_commit_one_contact
    movs    r7, #0
1:  subs    r10, r10, #1
    b       .Lulc_zloop

.Lulc_emit1:
    strb    r0, [r6, r7]
    adds    r7, r7, #1
    cmp     r7, #COMP_CONT_DISK_LEN
    blo     .Lulc_in
    bl      _mfl_commit_one_contact
    movs    r7, #0
    b       .Lulc_in

.Lulc_done:
    ldr     r0, =g_comp_contact_cnt
    str     r8, [r0]
    add     sp, sp, #16
    pop     {r4-r11, pc}

    .type _mfl_commit_one_contact, %function
    .thumb_func
_mfl_commit_one_contact:
    cmp     r8, #COMP_MAX_CONTACTS
    bhs     9f
    ldr     r0, =g_comp_contacts
    movs    r1, #COMP_CONT_STRIDE
    mla     r0, r8, r1, r0
    movs    r1, #0
1:  ldrb    r2, [r6, r1]; strb r2, [r0, r1]; adds r1, r1, #1; cmp r1, #67; blo 1b
    movs    r2, #0; strb r2, [r0, #63]; strb r2, [r0, #67]
    movs    r1, #0
2:  adds    r2, r1, #67; ldrb r2, [r6, r2]; adds r3, r1, #68; strb r2, [r0, r3]
    adds    r1, r1, #1; cmp r1, #64; blo 2b
    movs    r1, #0
3:  adds    r2, r1, #131; ldrb r2, [r6, r2]; adds r3, r1, #132; strb r2, [r0, r3]
    adds    r1, r1, #1; cmp r1, #20; blo 3b
    adds    r8, r8, #1
9:  bx      lr

/* ---- Internal Helper: Load CompBlob::Clock + scan 8B journal at pair base r0 ---- */
    .type _mfl_load_clock_journal, %function
    .thumb_func
_mfl_load_clock_journal:
    push    {r4-r10, lr}
    sub     sp, sp, #16
    mov     r7, r0                  /* addr0; addr1 = r7 + 0x1000 */
    movs    r0, #32
    str     r0, [sp, #0]
    mov     r0, r5
    mov     r1, r7
    add     r2, r7, #0x1000
    mov     r3, r6
    bl      mc_storage_load_pair_safe
    cmp     r0, #4
    blt     .Lcj_out
    mov     r8, r0                  /* payload len (4 or 8) */
    mov     r0, r6
    bl      _cmp_get_u32
    mov     r9, r0                  /* checkpoint epoch */

    cmp     r8, #8
    bne     .Lcj_set

    /* Find which of r7 or r7+0x1000 holds the newer valid MCRS Clock header */
    mov     r10, r7
    ldr     r0, [r5, #12]
    mov     r1, r7
    mov     r2, r6
    movs    r3, #24
    ldr     r12, [r5, #0]
    blx     r12
    mov     r0, r6
    bl      _cmp_get_u32
    ldr     r1, =0x5352434D
    cmp     r0, r1
    ite     eq
    ldreq   r8, [r6, #4]
    movne   r8, #0

    ldr     r0, [r5, #12]
    add     r1, r7, #0x1000
    mov     r2, r6
    movs    r3, #24
    ldr     r12, [r5, #0]
    blx     r12
    mov     r0, r6
    bl      _cmp_get_u32
    ldr     r1, =0x5352434D
    cmp     r0, r1
    bne     .Lcj_scan_start
    ldr     r0, [r6, #4]            /* seq1 */
    cmp     r8, #0
    beq     1f
    subs    r1, r0, r8
    cmp     r1, #0
    ble     .Lcj_scan_start
1:  add     r10, r7, #0x1000

.Lcj_scan_start:
    /* Read full 4KB active clock page into r6 and scan [24..4096) in 8B steps */
    ldr     r0, [r5, #12]
    mov     r1, r10
    mov     r2, r6
    movw    r3, #4096
    ldr     r12, [r5, #0]
    blx     r12
    cmp     r0, #0
    bne     .Lcj_set

    movs    r7, #24
.Lcj_jloop:
    cmp     r7, #4096
    bhs     .Lcj_set
    ldr     r0, [r6, r7]
    adds    r1, r7, #4
    ldr     r1, [r6, r1]
    adds    r2, r0, #1
    BNE     1f
    adds    r2, r1, #1
    beq     .Lcj_set                /* [0xFFFFFFFF, 0xFFFFFFFF] -> end of journal */
1:  mvn     r2, r0
    cmp     r1, r2
    it      eq
    moveq   r9, r0
    adds    r7, r7, #8
    b       .Lcj_jloop

.Lcj_set:
    adds    r0, r9, #1
    ldr     r1, [r4, #NODE_OFF_RTC_SEC]
    cmp     r0, r1
    it      hi
    strhi   r0, [r4, #NODE_OFF_RTC_SEC]
.Lcj_out:
    add     sp, sp, #16
    pop     {r4-r10, pc}
    .ltorg

/* ---- Internal Helper: Apply Prefs buffer at r6 of length r0 ---- */
    .type _mfl_apply_prefs, %function
    .thumb_func
_mfl_apply_prefs:
    push    {r8-r11, lr}
    movs    r1, #0
    strb    r1, [r6, r0]
    mov     r9, r6

.Lmfl_line:
    ldrb    r0, [r9]
    cmp     r0, #0
    beq     .Lmfl_prefs_out
    cmp     r0, #'\r'; beq .Lmfl_skip1
    cmp     r0, #'\n'; beq .Lmfl_skip1

    mov     r10, r9
1:  ldrb    r0, [r10]
    cbz     r0, 2f
    cmp     r0, #'\r'; beq 2f
    cmp     r0, #'\n'; beq 2f
    adds    r10, r10, #1
    b       1b
2:  mov     r11, r10
    cbz     r0, 3f
    movs    r1, #0
    strb    r1, [r10]
    adds    r11, r10, #1
3:
    ldr     r1, =.Lk_name;      bl _mfl_match_pfx; cmp r0, #0; bne .Lmfl_k_name
    ldr     r1, =.Lk_freq;      bl _mfl_match_pfx; cmp r0, #0; bne .Lmfl_k_freq
    ldr     r1, =.Lk_bw;        bl _mfl_match_pfx; cmp r0, #0; bne .Lmfl_k_bw
    ldr     r1, =.Lk_sf;        bl _mfl_match_pfx; cmp r0, #0; bne .Lmfl_k_sf
    ldr     r1, =.Lk_cr;        bl _mfl_match_pfx; cmp r0, #0; bne .Lmfl_k_cr
    ldr     r1, =.Lk_tx;        bl _mfl_match_pfx; cmp r0, #0; bne .Lmfl_k_tx
    ldr     r1, =.Lk_rxgain;    bl _mfl_match_pfx; cmp r0, #0; bne .Lmfl_k_rxgain
    ldr     r1, =.Lk_femgain;   bl _mfl_match_pfx; cmp r0, #0; bne .Lmfl_k_femgain
    ldr     r1, =.Lk_pin;       bl _mfl_match_pfx; cmp r0, #0; bne .Lmfl_k_pin
    ldr     r1, =.Lk_hash_mode; bl _mfl_match_pfx; cmp r0, #0; bne .Lmfl_k_hash_mode
    ldr     r1, =.Lk_defs_nm;   bl _mfl_match_pfx; cmp r0, #0; bne .Lmfl_k_defs_nm
    ldr     r1, =.Lk_defs_key;  bl _mfl_match_pfx; cmp r0, #0; bne .Lmfl_k_defs_key
    ldr     r1, =.Lk_ota_root;  bl _mfl_match_pfx; cmp r0, #0; bne .Lmfl_k_ota_root
    ldr     r1, =.Lk_ota_owner; bl _mfl_match_pfx; cmp r0, #0; bne .Lmfl_k_ota_owner
    ldr     r1, =.Lk_tz_off;    bl _mfl_match_pfx; cmp r0, #0; bne .Lmfl_k_tz_off
    ldr     r1, =.Lk_show_clk;  bl _mfl_match_pfx; cmp r0, #0; bne .Lmfl_k_show_clk
    ldr     r1, =.Lk_screen;    bl _mfl_match_pfx; cmp r0, #0; bne .Lmfl_k_screen
    ldr     r1, =.Lk_time_sync; bl _mfl_match_pfx; cmp r0, #0; bne .Lmfl_k_time_sync
    ldr     r1, =.Lk_time_key;  bl _mfl_match_pfx; cmp r0, #0; bne .Lmfl_k_time_key
    b       .Lmfl_next_line

.Lmfl_k_name:
    ldrb    r1, [r0]
    cmp     r1, #0
    beq     .Lmfl_next_line
    add     r2, r4, #NODE_OFF_NAME
    movs    r3, #0
1:  cmp     r3, #31; bhs 2f
    ldrb    r1, [r0, r3]; cbz r1, 2f
    strb    r1, [r2, r3]; adds r3, r3, #1; b 1b
2:  movs    r1, #0; strb r1, [r2, r3]
    b       .Lmfl_next_line

.Lmfl_k_freq:
    ldr     r1, =1000000
    bl      _mfl_parse_scaled
    ldr     r1, =150000000
    cmp     r0, r1; blo .Lmfl_next_line
    ldr     r1, =2500000000
    cmp     r0, r1; bhi .Lmfl_next_line
    str     r0, [r4, #(NODE_OFF_RADIO + RCFG_OFF_FREQ_HZ)]
    b       .Lmfl_next_line

.Lmfl_k_bw:
    movw    r1, #1000
    bl      _mfl_parse_scaled
    movw    r1, #7000
    cmp     r0, r1; blo .Lmfl_next_line
    ldr     r1, =500000
    cmp     r0, r1; bhi .Lmfl_next_line
    str     r0, [r4, #(NODE_OFF_RADIO + RCFG_OFF_BW_HZ)]
    b       .Lmfl_next_line

.Lmfl_k_sf:
    movs    r1, #1
    bl      _mfl_parse_scaled
    cmp     r0, #5;  blo .Lmfl_next_line
    cmp     r0, #12; bhi .Lmfl_next_line
    strb    r0, [r4, #(NODE_OFF_RADIO + RCFG_OFF_SF)]
    cmp     r0, #8
    ite     ls
    movls   r1, #32
    movhi   r1, #16
    strh    r1, [r4, #(NODE_OFF_RADIO + RCFG_OFF_PREAMBLE)]
    b       .Lmfl_next_line

.Lmfl_k_cr:
    movs    r1, #1
    bl      _mfl_parse_scaled
    cmp     r0, #5; blo .Lmfl_next_line
    cmp     r0, #8; bhi .Lmfl_next_line
    strb    r0, [r4, #(NODE_OFF_RADIO + RCFG_OFF_CR)]
    b       .Lmfl_next_line

.Lmfl_k_tx:
    bl      _mfl_parse_i32
    cmp     r0, #-9; blt .Lmfl_next_line
    cmp     r0, #22; bgt .Lmfl_next_line
    strb    r0, [r4, #(NODE_OFF_RADIO + RCFG_OFF_TX_POWER)]
    b       .Lmfl_next_line

.Lmfl_k_rxgain:
    movs    r1, #1
    bl      _mfl_parse_scaled
    ldrb    r1, [r4, #(NODE_OFF_RADIO + RCFG_OFF_FLAGS)]
    cmp     r0, #0
    ite     ne
    orrne   r1, r1, #0x01
    biceq   r1, r1, #0x01
    strb    r1, [r4, #(NODE_OFF_RADIO + RCFG_OFF_FLAGS)]
    b       .Lmfl_next_line

.Lmfl_k_femgain:
    movs    r1, #1
    bl      _mfl_parse_scaled
    cmp     r7, #0
    beq     .Lmfl_next_line
    ands    r0, r0, #1
    str     r0, [r7]
    b       .Lmfl_next_line

.Lmfl_k_pin:
    movs    r1, #1
    bl      _mfl_parse_scaled
    ldr     r1, =999999
    cmp     r0, r1
    bhi     .Lmfl_next_line
    ldr     r1, =g_comp_ble_pin
    str     r0, [r1]
    b       .Lmfl_next_line

.Lmfl_k_hash_mode:
    movs    r1, #1
    bl      _mfl_parse_scaled
    cmp     r0, #2
    bhi     .Lmfl_next_line
    ldr     r1, =g_comp_hash_mode
    strb    r0, [r1]
    b       .Lmfl_next_line

.Lmfl_k_defs_nm:
    ldr     r2, =g_comp_scope_name
    movs    r3, #0
1:  cmp     r3, #31; bhs 2f
    ldrb    r1, [r0, r3]; cbz r1, 2f
    strb    r1, [r2, r3]; adds r3, r3, #1; b 1b
2:  movs    r1, #0; strb r1, [r2, r3]
    b       .Lmfl_next_line

.Lmfl_k_defs_key:
    mov     r2, r0
    ldr     r3, =g_comp_scope_key
    movs    r1, #0
1:  cmp     r1, #16; bhs .Lmfl_next_line
    ldrb    r0, [r2, #0]
    push    {r1-r3}
    bl      _mfl_hex_nib
    pop     {r1-r3}
    cmp     r0, #0; blt .Lmfl_next_line
    lsls    r12, r0, #4
    ldrb    r0, [r2, #1]
    push    {r1-r3, r12}
    bl      _mfl_hex_nib
    pop     {r1-r3, r12}
    cmp     r0, #0; blt .Lmfl_next_line
    orrs    r12, r12, r0
    strb    r12, [r3, r1]
    adds    r2, r2, #2
    adds    r1, r1, #1
    b       1b

.Lmfl_k_ota_root:
    ldr     r1, =g_comp_ota_roots
    bl      _mfl_parse_fps
    ldr     r1, =g_comp_ota_policy
    str     r0, [r1, #4]
    b       .Lmfl_next_line

.Lmfl_k_ota_owner:
    ldr     r1, =g_comp_ota_owners
    bl      _mfl_parse_fps
    ldr     r1, =g_comp_ota_policy
    str     r0, [r1, #12]
    b       .Lmfl_next_line

.Lmfl_k_tz_off:
    bl      _mfl_parse_tz_sec
    ldr     r1, =g_comp_tz_sec
    str     r0, [r1]
    movw    r1, #900
    sdiv    r0, r0, r1
    strb    r0, [r4, #NODE_OFF_TZ_QUARTER_HRS]
    b       .Lmfl_next_line

.Lmfl_k_show_clk:
    movs    r1, #1
    bl      _mfl_parse_scaled
    cmp     r0, #0
    ite     ne
    movne   r0, #1
    moveq   r0, #0
    ldr     r1, =g_comp_ui_show_clock
    strb    r0, [r1]
    b       .Lmfl_next_line

.Lmfl_k_screen:
    movs    r1, #1
    bl      _mfl_parse_scaled
    cmp     r0, #2
    it      hi
    movhi   r0, #0
    ldr     r1, =g_comp_screen_mode
    strb    r0, [r1]
    ldr     r1, =g_comp_screen_dirty
    movs    r0, #1
    strb    r0, [r1]
    b       .Lmfl_next_line

.Lmfl_k_time_sync:
    movs    r1, #1
    bl      _mfl_parse_scaled
    bl      mc_timesync_set_mode
    b       .Lmfl_next_line

.Lmfl_k_time_key:
    sub     sp, sp, #32
    mov     r2, r0
    mov     r3, sp
    movs    r1, #0
1:  cmp     r1, #32; bhs 2f
    ldrb    r0, [r2, #0]
    push    {r1-r3}
    bl      _mfl_hex_nib
    pop     {r1-r3}
    cmp     r0, #0; blt 3f
    lsls    r12, r0, #4
    ldrb    r0, [r2, #1]
    push    {r1-r3, r12}
    bl      _mfl_hex_nib
    pop     {r1-r3, r12}
    cmp     r0, #0; blt 3f
    orrs    r12, r12, r0
    strb    r12, [r3, r1]
    adds    r2, r2, #2
    adds    r1, r1, #1
    b       1b
2:  mov     r0, sp
    bl      mc_timesync_set_key
3:  add     sp, sp, #32

.Lmfl_next_line:
    mov     r9, r11
    b       .Lmfl_line
.Lmfl_skip1:
    adds    r9, r9, #1
    b       .Lmfl_line
.Lmfl_prefs_out:
    pop     {r8-r11, pc}
    .ltorg

/* ---- Internal Helper: Parse comma-separated 64-hex SHA-256 fingerprints at r0 -> r1 (max 4) ---- */
    .type _mfl_parse_fps, %function
    .thumb_func
_mfl_parse_fps:
    push    {r4-r7, lr}
    mov     r4, r0                  /* str */
    mov     r5, r1                  /* dst */
    movs    r6, #0                  /* count */
.Lpfp_item:
    cmp     r6, #4
    bhs     .Lpfp_done
    movs    r7, #0                  /* byte_idx 0..31 */
.Lpfp_byte:
    cmp     r7, #32
    bhs     .Lpfp_item_ok
    ldrb    r0, [r4, #0]
    bl      _mfl_hex_nib
    cmp     r0, #0
    blt     .Lpfp_done
    lsls    r2, r0, #4
    ldrb    r0, [r4, #1]
    bl      _mfl_hex_nib
    cmp     r0, #0
    blt     .Lpfp_done
    orrs    r2, r2, r0
    strb    r2, [r5, r7]
    adds    r4, r4, #2
    adds    r7, r7, #1
    b       .Lpfp_byte
.Lpfp_item_ok:
    adds    r5, r5, #32
    adds    r6, r6, #1
    ldrb    r0, [r4]
    cmp     r0, #','
    bne     .Lpfp_done
    adds    r4, r4, #1
    b       .Lpfp_item
.Lpfp_done:
    mov     r0, r6
    pop     {r4-r7, pc}

    .type _mfl_hex_nib, %function
    .thumb_func
_mfl_hex_nib:
    subs    r1, r0, #'0'
    cmp     r1, #9
    bls     1f
    orr     r0, r0, #0x20
    subs    r1, r0, #'a'
    cmp     r1, #5
    bhi     2f
    adds    r1, r1, #10
1:  mov     r0, r1
    bx      lr
2:  mov     r0, #-1
    bx      lr

/* ---- Internal Helper: Apply N * 65B Channels at r6 of length r0 ---- */
    .type _mfl_apply_channels, %function
    .thumb_func
_mfl_apply_channels:
    push    {r8-r10, lr}
    mov     r9, r0
    movs    r10, #0
1:  adds    r0, r10, #65
    cmp     r0, r9
    bhi     2f
    add     r1, r6, r10
    ldrb    r0, [r1, #0]
    adds    r2, r1, #33
    adds    r1, r1, #1
    movs    r3, #32
    bl      mc_companion_set_channel
    adds    r10, r10, #65
    b       1b
2:  pop     {r8-r10, pc}

/* ---- Internal Helper: Load MCLG contact log at (base=r0, size=r1) -> count ---- */
    .type _mfl_load_mclg, %function
    .thumb_func
_mfl_load_mclg:
    push    {r8-r11, lr}
    sub     sp, sp, #32
    ldr     r2, [r5, #0];  str r2, [sp, #0]
    ldr     r2, [r5, #4];  str r2, [sp, #4]
    ldr     r2, [r5, #8];  str r2, [sp, #8]
    ldr     r2, [r5, #12]; str r2, [sp, #12]
    str     r0, [sp, #16]           /* base */
    str     r1, [sp, #20]           /* size */

    mov     r0, sp
    add     r1, sp, #24             /* &data_addr */
    bl      mc_log_find_latest_addr
    cmp     r0, #COMP_CONT_DISK_LEN
    blt     .Lmclg_zero

    mov     r9, r0
    ldr     r10, [sp, #24]
    movs    r8, #0                  /* contact_idx (used by _mfl_commit_one_contact) */
.Lmclg_loop:
    cmp     r9, #COMP_CONT_DISK_LEN
    blo     .Lmclg_set
    cmp     r8, #COMP_MAX_CONTACTS
    bhs     .Lmclg_set

    ldr     r0, [r5, #12]
    mov     r1, r10
    mov     r2, r6
    movs    r3, #152
    ldr     r12, [r5, #0]
    blx     r12
    cmp     r0, #0
    bne     .Lmclg_set

    bl      _mfl_commit_one_contact
    adds    r10, r10, #COMP_CONT_DISK_LEN
    subs    r9, r9, #COMP_CONT_DISK_LEN
    b       .Lmclg_loop

.Lmclg_set:
    ldr     r0, =g_comp_contact_cnt
    str     r8, [r0]
    mov     r0, r8
    add     sp, sp, #32
    pop     {r8-r11, pc}
.Lmclg_zero:
    movs    r0, #0
    add     sp, sp, #32
    pop     {r8-r11, pc}
    .ltorg

/* Match prefix r1 against line r9 -> returns value ptr in r0 (or 0 if no match) */
    .type _mfl_match_pfx, %function
    .thumb_func
_mfl_match_pfx:
    mov     r0, r9
1:
    ldrb    r2, [r1], #1
    cbz     r2, 2f
    ldrb    r3, [r0], #1
    cmp     r2, r3
    beq     1b
    movs    r0, #0
2:
    bx      lr

/* Parse unsigned decimal with optional fractional digits at r0, scaled by r1 -> r0 */
    .type _mfl_parse_scaled, %function
    .thumb_func
_mfl_parse_scaled:
    push    {r4-r6, lr}
    mov     r4, r0                  /* str */
    mov     r5, r1                  /* scale */
    movs    r0, #0                  /* int_part */
    movs    r6, #10
1:
    ldrb    r2, [r4]
    subs    r3, r2, #'0'
    cmp     r3, #9
    bhi     2f
    mla     r0, r0, r6, r3
    adds    r4, r4, #1
    b       1b
2:
    mul     r0, r0, r5              /* total = int_part * scale */
    cmp     r2, #'.'
    bne     4f
    adds    r4, r4, #1
3:
    udiv    r5, r5, r6              /* scale /= 10 */
    cbz     r5, 4f
    ldrb    r2, [r4], #1
    subs    r3, r2, #'0'
    cmp     r3, #9
    bhi     4f
    mla     r0, r3, r5, r0
    b       3b
4:
    pop     {r4-r6, pc}

/* Parse signed decimal integer at r0 -> r0 */
    .type _mfl_parse_i32, %function
    .thumb_func
_mfl_parse_i32:
    mov     r1, r0
    movs    r0, #0
    movs    r2, #0                  /* neg */
    ldrb    r3, [r1]
    cmp     r3, #'-'
    bne     1f
    movs    r2, #1
    adds    r1, r1, #1
1:
    ldrb    r3, [r1], #1
    subs    r3, r3, #'0'
    cmp     r3, #9
    bhi     2f
    add     r0, r0, r0, lsl #2
    lsls    r0, r0, #1
    adds    r0, r0, r3
    b       1b
2:
    cbz     r2, 3f
    rsbs    r0, r0, #0
3:
    bx      lr
    .size mc_companion_load_mcrs_flash, . - mc_companion_load_mcrs_flash


/* Parse signed fractional timezone hours (e.g. "6", "5.5", "5.75", "-3.5") -> seconds (i32) */
    .type _mfl_parse_tz_sec, %function
    .thumb_func
_mfl_parse_tz_sec:
    push    {r4-r6, lr}
    mov     r4, r0
    movs    r5, #0
    ldrb    r0, [r4]
    cmp     r0, #'-'
    bne     1f
    movs    r5, #1
    adds    r4, r4, #1
    b       2f
1:  cmp     r0, #'+'
    it      eq
    addeq   r4, r4, #1
2:  mov     r0, r4
    movw    r1, #3600
    bl      _mfl_parse_scaled
    ldr     r1, =50400
    cmp     r0, r1
    it      hi
    movhi   r0, r1
    cbz     r5, 3f
    rsbs    r0, r0, #0
3:  pop     {r4-r6, pc}

/* Lookup 32B contact pub_key by 6B prefix (r0=prefix6, r1=out_pub32) -> 1=found, 0=not found */
    .section .text.mc_companion_find_pub_by_prefix6, "ax", %progbits
    .global mc_companion_find_pub_by_prefix6
    .type mc_companion_find_pub_by_prefix6, %function
    .thumb_func
mc_companion_find_pub_by_prefix6:
    push    {r4-r6, lr}
    ldr     r2, =g_comp_contact_cnt
    ldr     r2, [r2]
    ldr     r3, =g_comp_contacts
    movs    r4, #0
.Lcfp_lp:
    cmp     r4, r2
    bhs     .Lcfp_nf
    movs    r5, #0
1:  ldrb    r6, [r3, r5]
    ldrb    r12, [r0, r5]
    cmp     r6, r12
    bne     .Lcfp_nxt
    adds    r5, r5, #1
    cmp     r5, #6
    blo     1b
    movs    r5, #0
2:  ldrb    r6, [r3, r5]
    strb    r6, [r1, r5]
    adds    r5, r5, #1
    cmp     r5, #32
    blo     2b
    movs    r0, #1
    pop     {r4-r6, pc}
.Lcfp_nxt:
    add     r3, r3, #COMP_CONT_STRIDE
    adds    r4, r4, #1
    b       .Lcfp_lp
.Lcfp_nf:
    movs    r0, #0
    pop     {r4-r6, pc}
    .size mc_companion_find_pub_by_prefix6, . - mc_companion_find_pub_by_prefix6

/* CLI string helpers for CMD_RUN_CLI_COMMAND (r5=cmd, r6=len) */
    .section .text.comp_helpers, "ax", %progbits
    .type _ccli_eq, %function
    .thumb_func
_ccli_eq:
    movs    r2, #0
1:  ldrb    r3, [r1, r2]
    cbz     r3, 2f
    cmp     r2, r6
    bhs     3f
    ldrb    r12, [r5, r2]
    cmp     r12, r3
    bne     3f
    adds    r2, r2, #1
    b       1b
2:  cmp     r2, r6
    bne     3f
    movs    r0, #1
    bx      lr
3:  movs    r0, #0
    bx      lr

    .type _ccli_pfx, %function
    .thumb_func
_ccli_pfx:
    movs    r2, #0
1:  ldrb    r3, [r1, r2]
    cbz     r3, 2f
    cmp     r2, r6
    bhs     3f
    ldrb    r12, [r5, r2]
    cmp     r12, r3
    bne     3f
    adds    r2, r2, #1
    b       1b
2:  add     r0, r5, r2
    bx      lr
3:  movs    r0, #0
    bx      lr

    .type _cmp_put_dec_u32, %function
    .thumb_func
_cmp_put_dec_u32:
    push    {r4-r6, lr}
    sub     sp, sp, #16
    mov     r4, sp
    movs    r5, #0
    movs    r6, #10
    cbnz    r0, 1f
    movs    r0, #'0'
    bl      _cmp_put8
    b       3f
1:  udiv    r1, r0, r6
    mls     r2, r1, r6, r0
    adds    r2, r2, #'0'
    strb    r2, [r4, r5]
    adds    r5, r5, #1
    mov     r0, r1
    cmp     r0, #0
    bne     1b
2:  subs    r5, r5, #1
    ldrb    r0, [r4, r5]
    bl      _cmp_put8
    cmp     r5, #0
    bne     2b
3:  add     sp, sp, #16
    pop     {r4-r6, pc}

/* Weak fallbacks when mcrs_ext.S / region_room.S / storage_fs.S are not linked */
    .section .text.mc_mcrs_weak, "ax", %progbits
    .weak mc_storage_load_pair_safe
    .weak mc_log_find_latest_addr
    .weak mc_mcrs_handle_cmd
    .type mc_mcrs_handle_cmd, %function
    .thumb_func
mc_mcrs_handle_cmd:
    movs    r0, #0
    bx      lr
    .size mc_mcrs_handle_cmd, . - mc_mcrs_handle_cmd

    .weak mc_timesync_rx_packet
    .type mc_timesync_rx_packet, %function
    .thumb_func
mc_timesync_rx_packet:
    movs    r0, #0
    bx      lr

    .weak mc_timesync_build_req
    .type mc_timesync_build_req, %function
    .thumb_func
mc_timesync_build_req:
    movs    r0, #0
    bx      lr

    .weak mc_timesync_note_set
    .type mc_timesync_note_set, %function
    .thumb_func
mc_timesync_note_set:
    bx      lr

    .weak mc_timesync_get_mode
    .type mc_timesync_get_mode, %function
    .thumb_func
mc_timesync_get_mode:
    movs    r0, #TIME_MODE_LISTEN
    bx      lr

    .weak mc_timesync_set_mode
    .type mc_timesync_set_mode, %function
    .thumb_func
mc_timesync_set_mode:
    bx      lr

    .weak mc_timesync_get_clock_state
    .type mc_timesync_get_clock_state, %function
    .thumb_func
mc_timesync_get_clock_state:
    movs    r0, #TIME_CLOCK_UNKNOWN
    bx      lr

    .weak mc_timesync_set_key
    .type mc_timesync_set_key, %function
    .thumb_func
mc_timesync_set_key:
    bx      lr

    .weak mc_timesync_learn_pub
    .type mc_timesync_learn_pub, %function
    .thumb_func
mc_timesync_learn_pub:
    bx      lr

    .weak mc_mcrs_push_peer_data
    .type mc_mcrs_push_peer_data, %function
    .thumb_func
mc_mcrs_push_peer_data:
    movs    r0, #0
    bx      lr

    .weak mc_flood_guard_peer_data
    .type mc_flood_guard_peer_data, %function
    .thumb_func
mc_flood_guard_peer_data:
    movs    r0, #0
    bx      lr

    .weak g_ui_ota_src
    .weak g_ui_ota_ver
    .weak g_ui_gps_valid
    .weak mc_ota_handle_req
