/* ============================================================================
 * u32 mc_companion_load_mcrs_flash(NodeState *node, const FlashOps *fl,
 *                                  u32 comp_base, u32 comp_size, u8 *scratch_4k) -> got_id
 * ============================================================================ */
.section .text.mc_companion_load_mcrs_flash, "ax", @progbits
.balign 4
.globl mc_companion_load_mcrs_flash
.type mc_companion_load_mcrs_flash, @function
mc_companion_load_mcrs_flash:
    addi    sp, sp, -64
    sw      ra, 60(sp)
    sw      s0, 56(sp)
    sw      s1, 52(sp)
    sw      s2, 48(sp)
    sw      s3, 44(sp)
    sw      s4, 40(sp)
    sw      s5, 36(sp)
    sw      s6, 32(sp)
    sw      s7, 28(sp)

    mv      s0, a0
    mv      s1, a1
    mv      s2, a2
    mv      s3, a3
    mv      s4, a4
    li      s5, 0

    la      t0, g_comp_ota_policy
    la      t1, g_comp_ota_roots;   sw t1, 0(t0)
    sw      zero, 4(t0)
    la      t1, g_comp_ota_owners;  sw t1, 8(t0)
    sw      zero, 12(t0)
    li      t1, MCRS_BOARD_XIAO_C6; sb t1, 16(t0)
    li      t1, MCRS_ROLE_COMPANION;sb t1, 17(t0)
    sh      zero, 18(t0)
    sw      zero, 20(t0)

    call    mc_companion_init_channels

    la      t0, mc_storage_load_pair_safe
    beqz    t0, .Lrvc_done

    mv      a0, s1; mv a1, s2; li t0, 0x1000; add a2, s2, t0; mv a3, s4; li a4, 128
    call    mc_storage_load_pair_safe
    li      t0, 96
    bne     a0, t0, .Lrvc_done
    li      t0, 0
1:  add     t1, s4, t0; lbu t2, 0(t1); add t3, s0, t0; sb t2, 0(t3)
    addi    t0, t0, 1; li t4, 64; bltu t0, t4, 1b
    li      t0, 0
2:  addi    t1, t0, 64; add t1, s4, t1; lbu t2, 0(t1)
    addi    t3, s0, NODE_OFF_PUB_KEY; add t3, t3, t0; sb t2, 0(t3)
    addi    t0, t0, 1; li t4, 32; bltu t0, t4, 2b
    li      s5, 1

    mv      a0, s1; li t0, 0x6000; add a1, s2, t0; li t0, 0x7000; add a2, s2, t0; mv a3, s4; li a4, 32
    call    mc_storage_load_pair_safe
    li      t0, 4
    blt     a0, t0, .Lrvc_prefs
    mv      s6, a0
    lbu     t0, 0(s4); lbu t1, 1(s4); slli t1, t1, 8; or t0, t0, t1
    lbu     t1, 2(s4); slli t1, t1, 16; or t0, t0, t1
    lbu     t1, 3(s4); slli t1, t1, 24; or s7, t0, t1

    li      t0, 8
    bne     s6, t0, .Lrvc_clk_set
    li      t0, 0x6000; add s6, s2, t0
    lw      a0, 12(s1); mv a1, s6; mv a2, s4; li a3, 24; lw t2, 0(s1); jalr ra, t2, 0
    lw      t0, 0(s4); li t1, 0x5352434D; li t6, 0
    bne     t0, t1, 1f; lw t6, 4(s4)
1:  sw      t6, 8(sp)
    lw      a0, 12(s1); li t0, 0x7000; add a1, s2, t0; mv a2, s4; li a3, 24; lw t2, 0(s1); jalr ra, t2, 0
    lw      t0, 0(s4); li t1, 0x5352434D; bne t0, t1, .Lrvc_clk_rd
    lw      t3, 4(s4); lw t6, 8(sp); beqz t6, 2f
    sub     t4, t3, t6; blez t4, .Lrvc_clk_rd
2:  li      t0, 0x7000; add s6, s2, t0

.Lrvc_clk_rd:
    lw      a0, 12(s1); mv a1, s6; mv a2, s4; li a3, 4096; lw t2, 0(s1); jalr ra, t2, 0
    bnez    a0, .Lrvc_clk_set
    li      t0, 24; li t5, 4096
.Lrvc_cj:
    bgeu    t0, t5, .Lrvc_clk_set
    add     t1, s4, t0; lw t2, 0(t1); lw t3, 4(t1)
    li      t4, -1; bne t2, t4, 1f; beq t3, t4, .Lrvc_clk_set
1:  not     t4, t2; bne t3, t4, 2f; mv s7, t2
2:  addi    t0, t0, 8; j .Lrvc_cj

.Lrvc_clk_set:
    addi    s7, s7, 1
    lw      t0, NODE_OFF_RTC_SEC(s0)
    bleu    s7, t0, .Lrvc_prefs
    sw      s7, NODE_OFF_RTC_SEC(s0)

.Lrvc_prefs:
    mv      a0, s1; li t0, 0x2000; add a1, s2, t0; li t0, 0x3000; add a2, s2, t0; mv a3, s4; li a4, 3072
    call    mc_storage_load_pair_safe
    blez    a0, .Lrvc_ch
    add     t0, s4, a0; sb zero, 0(t0)
    mv      s6, s4

.Lrvc_line:
    lbu     t0, 0(s6); beqz t0, .Lrvc_ch
    li      t1, '\r'; beq t0, t1, .Lrvc_sk1
    li      t1, '\n'; beq t0, t1, .Lrvc_sk1
    mv      t2, s6
1:  lbu     t0, 0(t2); beqz t0, 2f
    li      t1, '\r'; beq t0, t1, 2f
    li      t1, '\n'; beq t0, t1, 2f
    addi    t2, t2, 1; j 1b
2:  mv      s7, t2; beqz t0, 3f; sb zero, 0(t2); addi s7, t2, 1
3:
    la      a1, .Lcpk_name;      call .Lrvc_pfx; bnez a0, .Lrvc_k_name
    la      a1, .Lcpk_freq;      call .Lrvc_pfx; bnez a0, .Lrvc_k_freq
    la      a1, .Lcpk_bw;        call .Lrvc_pfx; bnez a0, .Lrvc_k_bw
    la      a1, .Lcpk_sf;        call .Lrvc_pfx; bnez a0, .Lrvc_k_sf
    la      a1, .Lcpk_cr;        call .Lrvc_pfx; bnez a0, .Lrvc_k_cr
    la      a1, .Lcpk_tx;        call .Lrvc_pfx; bnez a0, .Lrvc_k_tx
    la      a1, .Lcpk_rxgain;    call .Lrvc_pfx; bnez a0, .Lrvc_k_rxgain
    la      a1, .Lcpk_ota_root;  call .Lrvc_pfx; bnez a0, .Lrvc_k_root
    la      a1, .Lcpk_ota_owner; call .Lrvc_pfx; bnez a0, .Lrvc_k_owner
    la      a1, .Lcpk_tz_off;    call .Lrvc_pfx; bnez a0, .Lrvc_k_tz
    la      a1, .Lcpk_show_clk;  call .Lrvc_pfx; bnez a0, .Lrvc_k_sclk
    la      a1, .Lcpk_time_sync; call .Lrvc_pfx; bnez a0, .Lrvc_k_tsync
    la      a1, .Lcpk_time_key;  call .Lrvc_pfx; bnez a0, .Lrvc_k_tkey
    j       .Lrvc_next

.Lrvc_k_name:
    lbu     t0, 0(a0); beqz t0, .Lrvc_next
    addi    a1, s0, NODE_OFF_NAME; li a2, 31; li t0, 0
1:  bgeu    t0, a2, 2f; add t1, a0, t0; lbu t1, 0(t1); beqz t1, 2f
    add     t2, a1, t0; sb t1, 0(t2); addi t0, t0, 1; j 1b
2:  add     t2, a1, t0; sb zero, 0(t2); j .Lrvc_next
.Lrvc_k_freq:
    li      a1, 1000000; call .Lrvc_scaled
    li      t0, 150000000; bltu a0, t0, .Lrvc_next
    li      t0, 0x9502F900; bgtu a0, t0, .Lrvc_next
    sw      a0, (NODE_OFF_RADIO + RCFG_OFF_FREQ_HZ)(s0); j .Lrvc_next
.Lrvc_k_bw:
    li      a1, 1000; call .Lrvc_scaled
    li      t0, 7000; bltu a0, t0, .Lrvc_next
    li      t0, 500000; bgtu a0, t0, .Lrvc_next
    sw      a0, (NODE_OFF_RADIO + RCFG_OFF_BW_HZ)(s0); j .Lrvc_next
.Lrvc_k_sf:
    li      a1, 1; call .Lrvc_scaled
    li      t0, 5; bltu a0, t0, .Lrvc_next
    li      t0, 12; bgtu a0, t0, .Lrvc_next
    sb      a0, (NODE_OFF_RADIO + RCFG_OFF_SF)(s0)
    li      t0, 8; li t1, 32; bleu a0, t0, 1f; li t1, 16
1:  sh      t1, (NODE_OFF_RADIO + RCFG_OFF_PREAMBLE)(s0); j .Lrvc_next
.Lrvc_k_cr:
    li      a1, 1; call .Lrvc_scaled
    li      t0, 5; bltu a0, t0, .Lrvc_next
    li      t0, 8; bgtu a0, t0, .Lrvc_next
    sb      a0, (NODE_OFF_RADIO + RCFG_OFF_CR)(s0); j .Lrvc_next
.Lrvc_k_tx:
    call    .Lrvc_i32
    li      t0, -9; blt a0, t0, .Lrvc_next
    li      t0, 22; bgt a0, t0, .Lrvc_next
    sb      a0, (NODE_OFF_RADIO + RCFG_OFF_TX_POWER)(s0); j .Lrvc_next
.Lrvc_k_rxgain:
    li      a1, 1; call .Lrvc_scaled
    lbu     t0, (NODE_OFF_RADIO + RCFG_OFF_FLAGS)(s0); andi t0, t0, ~1
    beqz    a0, 1f; ori t0, t0, 1
1:  sb      t0, (NODE_OFF_RADIO + RCFG_OFF_FLAGS)(s0); j .Lrvc_next
.Lrvc_k_root:
    la      a1, g_comp_ota_roots; call .Lrvc_fps
    la      t0, g_comp_ota_policy; sw a0, 4(t0); j .Lrvc_next
.Lrvc_k_owner:
    la      a1, g_comp_ota_owners; call .Lrvc_fps
    la      t0, g_comp_ota_policy; sw a0, 12(t0); j .Lrvc_next
.Lrvc_k_tz:
    li      t6, 0
    lbu     t0, 0(a0)
    li      t1, '-'; bne t0, t1, 1f; li t6, 1; addi a0, a0, 1; j 2f
1:  li      t1, '+'; bne t0, t1, 2f; addi a0, a0, 1
2:  sw      t6, 8(sp)
    li      a1, 3600; call .Lrvc_scaled
    li      t0, 50400; bleu a0, t0, 3f; mv a0, t0
3:  lw      t6, 8(sp); beqz t6, 4f; neg a0, a0
4:  la      t0, g_comp_tz_sec; sw a0, 0(t0)
    li      t1, 900; div t1, a0, t1
    sb      t1, NODE_OFF_TZ_QUARTER_HRS(s0); j .Lrvc_next
.Lrvc_k_sclk:
    li      a1, 1; call .Lrvc_scaled
    snez    a0, a0
    la      t0, g_comp_ui_show_clock; sb a0, 0(t0); j .Lrvc_next
.Lrvc_k_tsync:
    li      a1, 1; call .Lrvc_scaled
    la      t0, mc_timesync_set_mode; beqz t0, .Lrvc_next
    jalr    ra, t0, 0; j .Lrvc_next
.Lrvc_k_tkey:
    addi    sp, sp, -32
    mv      a1, sp; call .Lrvc_fps
    beqz    a0, 1f
    la      t0, mc_timesync_set_key; beqz t0, 1f
    mv      a0, sp; jalr ra, t0, 0
1:  addi    sp, sp, 32

.Lrvc_next:
    mv      s6, s7; j .Lrvc_line
.Lrvc_sk1:
    addi    s6, s6, 1; j .Lrvc_line

.Lrvc_ch:
    mv      a0, s1; li t0, 0x4000; add a1, s2, t0; li t0, 0x5000; add a2, s2, t0; mv a3, s4; li a4, 3072
    call    mc_storage_load_pair_safe
    li      t0, 65
    blt     a0, t0, .Lrvc_layout
    mv      s6, a0
    li      s7, 0
1:  addi    t0, s7, 65
    bgtu    t0, s6, .Lrvc_layout
    add     t1, s4, s7
    lbu     a0, 0(t1); addi a1, t1, 1; addi a2, t1, 33; li a3, 32
    call    mc_companion_set_channel
    addi    s7, s7, 65
    j       1b

.Lrvc_layout:
    mv      a0, s1; li t0, 0xA000; add a1, s2, t0; li t0, 0xB000; add a2, s2, t0; mv a3, s4; li a4, 32
    call    mc_storage_load_pair_safe
    li      t0, 0x28000
    li      t1, 4
    bne     a0, t1, .Lrvc_mclg
    lw      t2, 0(s4)
    li      t3, 0x676E6972
    bne     t2, t3, .Lrvc_mclg
    li      t0, 0x14000

.Lrvc_mclg:
    bgeu    t0, s3, .Lrvc_done
    add     s6, s2, t0
    add     s7, s2, s3
    sw      zero, 0(sp)
    sw      zero, 4(sp)
    sw      zero, 8(sp)

.Lrvc_scan:
    addi    t0, s6, 16
    bgtu    t0, s7, .Lrvc_load_recs
    lw      a0, 12(s1); mv a1, s6; mv a2, s4; li a3, 16; lw t2, 0(s1); jalr ra, t2, 0
    bnez    a0, .Lrvc_load_recs
    lw      t0, 0(s4)
    li      t1, 0x474C434D
    beq     t0, t1, .Lrvc_hdr_ok
    srli    s6, s6, 12; addi s6, s6, 1; slli s6, s6, 12
    j       .Lrvc_scan

.Lrvc_hdr_ok:
    lw      t1, 4(s4); lw t2, 8(s4)
    addi    t3, s6, 16; add t4, t3, t2
    bgtu    t4, s7, .Lrvc_load_recs
    lw      t5, 0(sp); beqz t5, 1f
    sub     t6, t1, t5; blez t6, 2f
1:  sw      t1, 0(sp); sw t3, 4(sp); sw t2, 8(sp)
2:  addi    t2, t2, 19; andi t2, t2, -4; add s6, s6, t2
    j       .Lrvc_scan

.Lrvc_load_recs:
    lw      s6, 4(sp); lw s7, 8(sp)
    li      t0, COMP_CONT_DISK_LEN
    bltu    s7, t0, .Lrvc_done
    li      t5, 0
.Lrvc_cloop:
    li      t0, COMP_CONT_DISK_LEN; bltu s7, t0, .Lrvc_cset
    li      t0, COMP_MAX_CONTACTS;  bgeu t5, t0, .Lrvc_cset
    sw      t5, 12(sp)
    lw      a0, 12(s1); mv a1, s6; mv a2, s4; li a3, COMP_CONT_DISK_LEN; lw t2, 0(s1); jalr ra, t2, 0
    lw      t5, 12(sp)
    bnez    a0, .Lrvc_cset
    /* Unpack 151B disk record at s4 into 152B aligned slot */
    li      t0, COMP_CONT_STRIDE; mul t1, t5, t0; la t2, g_comp_contacts; add t2, t2, t1
    li      t0, 0; li t3, 67
1:  add     t4, s4, t0; lbu t4, 0(t4); add t6, t2, t0; sb t4, 0(t6); addi t0, t0, 1; bltu t0, t3, 1b
    sb      zero, 63(t2); sb zero, 67(t2)
    li      t0, 0; li t3, 84
2:  addi    t4, s4, 67; add t4, t4, t0; lbu t4, 0(t4)
    addi    t6, t2, 68; add t6, t6, t0; sb  t4, 0(t6); addi t0, t0, 1; bltu t0, t3, 2b
    addi    s6, s6, COMP_CONT_DISK_LEN
    addi    s7, s7, -COMP_CONT_DISK_LEN
    addi    t5, t5, 1
    j       .Lrvc_cloop
.Lrvc_cset:
    la      t0, g_comp_contact_cnt; sw t5, 0(t0)

.Lrvc_done:
    mv      a0, s5
    lw      s7, 28(sp); lw s6, 32(sp); lw s5, 36(sp); lw s4, 40(sp)
    lw      s3, 44(sp); lw s2, 48(sp); lw s1, 52(sp); lw s0, 56(sp); lw ra, 60(sp)
    addi    sp, sp, 64
    ret

.Lrvc_pfx:
    mv      a0, s6
1:  lbu     t0, 0(a1); beqz t0, 2f
    lbu     t1, 0(a0); bne t0, t1, 3f
    addi    a1, a1, 1; addi a0, a0, 1; j 1b
2:  ret
3:  li      a0, 0; ret

.Lrvc_scaled:
    mv      t0, a0; mv t1, a1; li a0, 0; li t2, 10
1:  lbu     t3, 0(t0); addi t4, t3, -'0'; bgeu t4, t2, 2f
    mul     a0, a0, t2; add a0, a0, t4; addi t0, t0, 1; j 1b
2:  mul     a0, a0, t1; li t4, '.'; bne t3, t4, 4f; addi t0, t0, 1
3:  divu    t1, t1, t2; beqz t1, 4f
    lbu     t3, 0(t0); addi t0, t0, 1; addi t4, t3, -'0'; bgeu t4, t2, 4f
    mul     t4, t4, t1; add a0, a0, t4; j 3b
4:  ret

.Lrvc_i32:
    mv      t0, a0; li a0, 0; li t1, 0; li t2, 10
    lbu     t3, 0(t0); li t4, '-'; bne t3, t4, 1f; li t1, 1; addi t0, t0, 1
1:  lbu     t3, 0(t0); addi t0, t0, 1; addi t4, t3, -'0'; bgeu t4, t2, 2f
    mul     a0, a0, t2; add a0, a0, t4; j 1b
2:  beqz    t1, 3f; neg a0, a0
3:  ret

.Lrvc_fps:
    addi    sp, sp, -16; sw ra, 12(sp)
    mv      t0, a0; mv t1, a1; li t2, 0
1:  li      t3, 4; bgeu t2, t3, 5f; li t3, 0
2:  li      t4, 32; bgeu t3, t4, 4f
    lbu     a0, 0(t0); call .Lrvc_nib; bltz a0, 5f; slli t5, a0, 4
    lbu     a0, 1(t0); call .Lrvc_nib; bltz a0, 5f; or t5, t5, a0
    add     t4, t1, t3; sb t5, 0(t4); addi t0, t0, 2; addi t3, t3, 1; j 2b
4:  addi    t1, t1, 32; addi t2, t2, 1
    lbu     t4, 0(t0); li t5, ','; bne t4, t5, 5f; addi t0, t0, 1; j 1b
5:  mv      a0, t2; lw ra, 12(sp); addi sp, sp, 16; ret

.Lrvc_nib:
    addi    t4, a0, -'0'; li t6, 10; bltu t4, t6, 1f
    ori     a0, a0, 0x20; addi t4, a0, -'a'; li t6, 6; bgeu t4, t6, 2f; addi t4, t4, 10
1:  mv      a0, t4; ret
2:  li      a0, -1; ret
.size mc_companion_load_mcrs_flash, .-mc_companion_load_mcrs_flash

/* Lookup 32B contact pub_key by 6B prefix (a0=prefix6, a1=out_pub32) -> 1/0 */
.section .text.mc_companion_find_pub_by_prefix6, "ax", @progbits
.balign 4
.globl mc_companion_find_pub_by_prefix6
.type mc_companion_find_pub_by_prefix6, @function
mc_companion_find_pub_by_prefix6:
    la      t0, g_comp_contact_cnt; lw t0, 0(t0)
    la      t1, g_comp_contacts
    li      t2, 0
1:  bgeu    t2, t0, 4f
    li      t3, 0; li t4, 6
2:  add     t5, t1, t3; lbu t5, 0(t5)
    add     t6, a0, t3; lbu t6, 0(t6)
    bne     t5, t6, 3f
    addi    t3, t3, 1; bltu t3, t4, 2b
    li      t3, 0; li t4, 32
5:  add     t5, t1, t3; lbu t5, 0(t5)
    add     t6, a1, t3; sb  t5, 0(t6)
    addi    t3, t3, 1; bltu t3, t4, 5b
    li      a0, 1; ret
3:  addi    t1, t1, COMP_CONT_STRIDE; addi t2, t2, 1; j 1b
4:  li      a0, 0; ret
.size mc_companion_find_pub_by_prefix6, .-mc_companion_find_pub_by_prefix6
