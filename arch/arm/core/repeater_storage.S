/* ============================================================================
 * MeshCore Pure ARM Thumb-2 — Repeater MCRS Flash Blob Loader & OTA Policy
 * Split from arch/arm/core/repeater.S for modular navigation.
 * ============================================================================ */
    .syntax unified
    .thumb
    .include "meshcore_consts.inc"

    .section .rodata
.Lrpk_name:         .asciz "name="
.Lrpk_pass:         .asciz "password="
.Lrpk_gpass:        .asciz "guest_password="
.Lrpk_owner:        .asciz "owner_info="
.Lrpk_freq:         .asciz "freq="
.Lrpk_bw:           .asciz "bw="
.Lrpk_sf:           .asciz "sf="
.Lrpk_cr:           .asciz "cr="
.Lrpk_tx:           .asciz "tx="
.Lrpk_rxgain:       .asciz "rxgain="
.Lrpk_disfwd:       .asciz "disable_fwd="
.Lrpk_af:           .asciz "af="
.Lrpk_seen:         .asciz "seen_size="
.Lrpk_fttl:         .asciz "flood_ttl="
.Lrpk_ota_root:     .asciz "ota_root="
.Lrpk_ota_owner:    .asciz "ota_owner="
.Lrpk_time_sync:    .asciz "time_sync="
.Lrpk_time_key:     .asciz "time_key="
.Lrpk_time_serve:   .asciz "time_serve="
.Lrpk_time_beacons: .asciz "time_beacons="
.Lrpk_time_server:  .asciz "time_server="
.Lrpk_screen:       .asciz "screen="
.Lrpk_lat:          .asciz "lat="
.Lrpk_lon:          .asciz "lon="
.Lrpk_adc_mult:     .asciz "adc_mult="
.Lrpk_adv_loc:      .asciz "advert_loc_policy="
.Lrpk_powersav:     .asciz "powersaving="
.Lrpk_ps_on_line:   .ascii "powersaving=on\n"
.Lrpk_ps_off_line:  .ascii "powersaving=off\n"
.Lrpk_hash_mode:    .asciz "hash_mode="

/* ============================================================================
 * Read-Only MCRS Repeater Blob Loader (DATA_REGION: 0xDA000 / QSPI / meshcore)
 * u32 mc_repeater_load_mcrs_flash(NodeState *node, const FlashOps *fl,
 *                                 u32 data_base, u8 *scratch_4k)
 * Loads Blob::Identity (0), Blob::Prefs (1), Blob::Acl (2), Blob::Clock (3 + journal).
 * Populates g_rptr_ota_policy (roots/owners) and returns 1 if Identity loaded.
 * ============================================================================ */
    .weak mc_storage_load_pair_safe
    .weak mc_storage_save_pair_safe
    .weak mc_acl_clear
    .weak mc_acl_add
    .weak mc_pass_throttle_check
    .weak mc_timesync_note_set
    .weak mc_timesync_build_req
    .weak mc_timesync_get_mode
    .weak mc_timesync_set_mode
    .weak mc_timesync_get_clock_state
    .weak mc_timesync_set_key
    .weak mc_timeserve_set_enabled
    .weak mc_timeserve_set_beacons
    .weak mc_timeserve_set_server

    .section .bss.rptr_ota_pol, "aw", %nobits
    .balign 4
    .global g_rptr_ota_policy
g_rptr_ota_policy:  .space 24
g_rptr_ota_roots:   .space 128
g_rptr_ota_owners:  .space 128

    .section .text.mc_repeater_load_mcrs_flash, "ax", %progbits
    .balign 4
    .global mc_repeater_load_mcrs_flash
    .type mc_repeater_load_mcrs_flash, %function
    .thumb_func
mc_repeater_load_mcrs_flash:
    push    {r4-r11, lr}
    sub     sp, sp, #20
    mov     r4, r0                  /* node */
    mov     r5, r1                  /* fl */
    mov     r7, r2                  /* data_base */
    mov     r6, r3                  /* scratch_4k */
    movs    r8, #0                  /* got_id = 0 */

    /* Init g_rptr_ota_policy */
    ldr     r0, =g_rptr_ota_policy
    ldr     r1, =g_rptr_ota_roots;  str r1, [r0, #0]
    movs    r1, #0;                 str r1, [r0, #4]
    ldr     r2, =g_rptr_ota_owners; str r2, [r0, #8]
    str     r1, [r0, #12]
    str     r1, [r0, #16]
    movs    r2, #MCRS_ROLE_REPEATER
    strb    r2, [r0, #17]
    str     r1, [r0, #20]

    ldr     r12, =mc_storage_load_pair_safe
    cmp     r12, #0
    beq     .Lrml_done

    /* 1. Blob::Identity (base + 0x0000 / +0x1000): prv[64] || pub[32] */
    movs    r0, #128
    str     r0, [sp, #0]
    mov     r0, r5
    mov     r1, r7
    add     r2, r7, #0x1000
    mov     r3, r6
    bl      mc_storage_load_pair_safe
    cmp     r0, #96
    bne     .Lrml_clock
    movs    r1, #0
1:  ldrb    r2, [r6, r1]; strb r2, [r4, r1]; adds r1, r1, #1; cmp r1, #64; blo 1b
    movs    r1, #0
    add     r3, r4, #NODE_OFF_PUB_KEY
2:  adds    r2, r1, #64; ldrb r2, [r6, r2]; strb r2, [r3, r1]; adds r1, r1, #1; cmp r1, #32; blo 2b
    movs    r8, #1

.Lrml_clock:
    /* 2. Blob::Clock (base + 0x6000 / +0x7000) + 8-byte journal scan */
    movs    r0, #32
    str     r0, [sp, #0]
    mov     r0, r5
    add     r1, r7, #0x6000
    add     r2, r7, #0x7000
    mov     r3, r6
    bl      mc_storage_load_pair_safe
    cmp     r0, #4
    blt     .Lrml_prefs
    mov     r10, r0                 /* len (4 or 8) */
    ldrb    r9, [r6, #0]
    ldrb    r1, [r6, #1]; orr r9, r9, r1, lsl #8
    ldrb    r1, [r6, #2]; orr r9, r9, r1, lsl #16
    ldrb    r1, [r6, #3]; orr r9, r9, r1, lsl #24

    cmp     r10, #8
    bne     .Lrml_clk_set
    /* Scan active journal page */
    add     r11, r7, #0x6000
    ldr     r0, [r5, #12]
    mov     r1, r11
    mov     r2, r6
    movs    r3, #24
    ldr     r12, [r5, #0]
    blx     r12
    ldr     r0, [r6, #0]
    ldr     r1, =0x5352434D
    cmp     r0, r1
    ite     eq
    ldreq   r10, [r6, #4]
    movne   r10, #0

    ldr     r0, [r5, #12]
    add     r1, r7, #0x7000
    mov     r2, r6
    movs    r3, #24
    ldr     r12, [r5, #0]
    blx     r12
    ldr     r0, [r6, #0]
    ldr     r1, =0x5352434D
    cmp     r0, r1
    bne     .Lrml_clk_rd
    ldr     r0, [r6, #4]
    cmp     r10, #0
    beq     1f
    subs    r1, r0, r10
    cmp     r1, #0
    ble     .Lrml_clk_rd
1:  add     r11, r7, #0x7000

.Lrml_clk_rd:
    ldr     r0, [r5, #12]
    mov     r1, r11
    mov     r2, r6
    movw    r3, #4096
    ldr     r12, [r5, #0]
    blx     r12
    cmp     r0, #0
    bne     .Lrml_clk_set
    movs    r2, #24
.Lrml_clk_j:
    cmp     r2, #4096
    bhs     .Lrml_clk_set
    ldr     r0, [r6, r2]
    adds    r3, r2, #4
    ldr     r1, [r6, r3]
    adds    r3, r0, #1
    bne     1f
    adds    r3, r1, #1
    beq     .Lrml_clk_set
1:  mvn     r3, r0
    cmp     r1, r3
    it      eq
    moveq   r9, r0
    adds    r2, r2, #8
    b       .Lrml_clk_j

.Lrml_clk_set:
    adds    r9, r9, #1
    ldr     r1, [r4, #NODE_OFF_RTC_SEC]
    cmp     r9, r1
    it      hi
    strhi   r9, [r4, #NODE_OFF_RTC_SEC]

.Lrml_prefs:
    /* 3. Blob::Prefs (base + 0x2000 / +0x3000) */
    movw    r0, #3072
    str     r0, [sp, #0]
    mov     r0, r5
    add     r1, r7, #0x2000
    add     r2, r7, #0x3000
    mov     r3, r6
    bl      mc_storage_load_pair_safe
    cmp     r0, #0
    ble     .Lrml_acl
    movs    r1, #0
    strb    r1, [r6, r0]
    mov     r9, r6

.Lrml_line:
    ldrb    r0, [r9]
    cmp     r0, #0
    beq     .Lrml_acl
    cmp     r0, #'\r'; beq .Lrml_sk1
    cmp     r0, #'\n'; beq .Lrml_sk1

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
    ldr     r1, =.Lrpk_name;      bl _rpk_pfx; cmp r0, #0; bne .Lrpk_do_name
    ldr     r1, =.Lrpk_pass;      bl _rpk_pfx; cmp r0, #0; bne .Lrpk_do_pass
    ldr     r1, =.Lrpk_gpass;     bl _rpk_pfx; cmp r0, #0; bne .Lrpk_do_gpass
    ldr     r1, =.Lrpk_owner;     bl _rpk_pfx; cmp r0, #0; bne .Lrpk_do_owner
    ldr     r1, =.Lrpk_freq;      bl _rpk_pfx; cmp r0, #0; bne .Lrpk_do_freq
    ldr     r1, =.Lrpk_bw;        bl _rpk_pfx; cmp r0, #0; bne .Lrpk_do_bw
    ldr     r1, =.Lrpk_sf;        bl _rpk_pfx; cmp r0, #0; bne .Lrpk_do_sf
    ldr     r1, =.Lrpk_cr;        bl _rpk_pfx; cmp r0, #0; bne .Lrpk_do_cr
    ldr     r1, =.Lrpk_tx;        bl _rpk_pfx; cmp r0, #0; bne .Lrpk_do_tx
    ldr     r1, =.Lrpk_rxgain;    bl _rpk_pfx; cmp r0, #0; bne .Lrpk_do_rxgain
    ldr     r1, =.Lrpk_disfwd;    bl _rpk_pfx; cmp r0, #0; bne .Lrpk_do_disfwd
    ldr     r1, =.Lrpk_af;        bl _rpk_pfx; cmp r0, #0; bne .Lrpk_do_af
    ldr     r1, =.Lrpk_seen;      bl _rpk_pfx; cmp r0, #0; bne .Lrpk_do_seen
    ldr     r1, =.Lrpk_fttl;      bl _rpk_pfx; cmp r0, #0; bne .Lrpk_do_fttl
    ldr     r1, =.Lrpk_ota_root;  bl _rpk_pfx; cmp r0, #0; bne .Lrpk_do_root
    ldr     r1, =.Lrpk_ota_owner; bl _rpk_pfx; cmp r0, #0; bne .Lrpk_do_otaown
    ldr     r1, =.Lrpk_time_sync; bl _rpk_pfx; cmp r0, #0; bne .Lrpk_do_tsync
    ldr     r1, =.Lrpk_time_key;  bl _rpk_pfx; cmp r0, #0; bne .Lrpk_do_tkey
    ldr     r1, =.Lrpk_time_serve;   bl _rpk_pfx; cmp r0, #0; bne .Lrpk_do_tserve
    ldr     r1, =.Lrpk_time_beacons; bl _rpk_pfx; cmp r0, #0; bne .Lrpk_do_tbeac
    ldr     r1, =.Lrpk_time_server;  bl _rpk_pfx; cmp r0, #0; bne .Lrpk_do_tsrv
    ldr     r1, =.Lrpk_screen;    bl _rpk_pfx; cmp r0, #0; bne .Lrpk_do_screen
    ldr     r1, =.Lrpk_lat;       bl _rpk_pfx; cmp r0, #0; bne .Lrpk_do_lat
    ldr     r1, =.Lrpk_lon;       bl _rpk_pfx; cmp r0, #0; bne .Lrpk_do_lon
    ldr     r1, =.Lrpk_adc_mult;  bl _rpk_pfx; cmp r0, #0; bne .Lrpk_do_adcm
    ldr     r1, =.Lrpk_adv_loc;   bl _rpk_pfx; cmp r0, #0; bne .Lrpk_do_aloc
    ldr     r1, =.Lrpk_powersav;  bl _rpk_pfx; cmp r0, #0; bne .Lrpk_do_powersav
    ldr     r1, =.Lrpk_hash_mode; bl _rpk_pfx; cmp r0, #0; bne .Lrpk_do_hm
    b       .Lrml_next

.Lrpk_do_name:
    ldrb    r1, [r0]; cmp r1, #0; beq .Lrml_next
    add     r2, r4, #NODE_OFF_NAME; movs r3, #31
    bl      _rpk_cstr; b .Lrml_next
.Lrpk_do_pass:
    ldrb    r1, [r0]; cmp r1, #0; beq .Lrml_next
    add     r2, r4, #NODE_OFF_ADMIN_PASS; movs r3, #15
    bl      _rpk_cstr; b .Lrml_next
.Lrpk_do_gpass:
    add     r2, r4, #NODE_OFF_GUEST_PASS; movs r3, #15
    bl      _rpk_cstr; b .Lrml_next
.Lrpk_do_owner:
    ldr     r2, =g_rptr_owner_info; movs r3, #120
    bl      _rpk_cstr; b .Lrml_next
.Lrpk_do_freq:
    ldr     r1, =1000000; bl _rpk_scaled
    ldr     r1, =150000000; cmp r0, r1; blo .Lrml_next
    ldr     r1, =2500000000; cmp r0, r1; bhi .Lrml_next
    str     r0, [r4, #(NODE_OFF_RADIO + RCFG_OFF_FREQ_HZ)]; b .Lrml_next
.Lrpk_do_bw:
    movw    r1, #1000; bl _rpk_scaled
    movw    r1, #7000; cmp r0, r1; blo .Lrml_next
    ldr     r1, =500000; cmp r0, r1; bhi .Lrml_next
    str     r0, [r4, #(NODE_OFF_RADIO + RCFG_OFF_BW_HZ)]; b .Lrml_next
.Lrpk_do_sf:
    movs    r1, #1; bl _rpk_scaled
    cmp     r0, #5; blo .Lrml_next
    cmp     r0, #12; bhi .Lrml_next
    strb    r0, [r4, #(NODE_OFF_RADIO + RCFG_OFF_SF)]
    cmp     r0, #8; ite ls; movls r1, #32; movhi r1, #16
    strh    r1, [r4, #(NODE_OFF_RADIO + RCFG_OFF_PREAMBLE)]; b .Lrml_next
.Lrpk_do_cr:
    movs    r1, #1; bl _rpk_scaled
    cmp     r0, #5; blo .Lrml_next
    cmp     r0, #8; bhi .Lrml_next
    strb    r0, [r4, #(NODE_OFF_RADIO + RCFG_OFF_CR)]; b .Lrml_next
.Lrpk_do_tx:
    bl      _rpk_i32
    cmp     r0, #-9; blt .Lrml_next
    cmp     r0, #22; bgt .Lrml_next
    strb    r0, [r4, #(NODE_OFF_RADIO + RCFG_OFF_TX_POWER)]; b .Lrml_next
.Lrpk_do_rxgain:
    movs    r1, #1; bl _rpk_scaled
    ldrb    r1, [r4, #(NODE_OFF_RADIO + RCFG_OFF_FLAGS)]
    cmp     r0, #0; ite ne; orrne r1, r1, #1; biceq r1, r1, #1
    strb    r1, [r4, #(NODE_OFF_RADIO + RCFG_OFF_FLAGS)]; b .Lrml_next
.Lrpk_do_disfwd:
    movs    r1, #1; bl _rpk_scaled
    ldrh    r1, [r4, #NODE_OFF_FLAGS]
    cmp     r0, #0; ite eq; orreq r1, r1, #1; bicne r1, r1, #1
    strh    r1, [r4, #NODE_OFF_FLAGS]; b .Lrml_next
.Lrpk_do_af:
    movs    r1, #1; bl _rpk_scaled
    cmp     r0, #99; bhi .Lrml_next
    ldr     r1, =g_rptr_af; str r0, [r1]
    ldr     r1, =g_rptr_af_set; movs r2, #1; str r2, [r1]; b .Lrml_next
.Lrpk_do_seen:
    movs    r1, #1; bl _rpk_scaled
    cmp     r0, #RPTR_SEEN_MIN; blo .Lrml_next
    movw    r1, #RPTR_SEEN_MAX; cmp r0, r1; bhi .Lrml_next
    ldr     r1, =g_rptr_seen_size; str r0, [r1]; b .Lrml_next
.Lrpk_do_fttl:
    movs    r1, #1; bl _rpk_scaled
    cmp     r0, #60; bhi .Lrml_next
    ldr     r1, =g_rptr_flood_ttl; str r0, [r1]; b .Lrml_next
.Lrpk_do_root:
    ldr     r1, =g_rptr_ota_roots; bl _rpk_fps
    ldr     r1, =g_rptr_ota_policy; str r0, [r1, #4]; b .Lrml_next
.Lrpk_do_otaown:
    ldr     r1, =g_rptr_ota_owners; bl _rpk_fps
    ldr     r1, =g_rptr_ota_policy; str r0, [r1, #12]; b .Lrml_next
.Lrpk_do_tsync:
    movs    r1, #1; bl _rpk_scaled
    ldr     r12, =mc_timesync_set_mode
    cmp     r12, #0
    beq     .Lrml_next
    blx     r12
    b       .Lrml_next
.Lrpk_do_tkey:
    sub     sp, sp, #32
    mov     r1, sp
    bl      _rpk_fps
    cmp     r0, #0
    beq     1f
    ldr     r12, =mc_timesync_set_key
    cmp     r12, #0
    beq     1f
    mov     r0, sp
    blx     r12
1:  add     sp, sp, #32
    b       .Lrml_next
.Lrpk_do_tserve:
    movs    r1, #1; bl _rpk_scaled
    ldr     r12, =mc_timeserve_set_enabled; cmp r12, #0; beq .Lrml_next
    mov     r1, r0; mov r0, r4; blx r12; b .Lrml_next
.Lrpk_do_tbeac:
    movs    r1, #1; bl _rpk_scaled
    ldr     r12, =mc_timeserve_set_beacons; cmp r12, #0; beq .Lrml_next
    blx     r12; b .Lrml_next
.Lrpk_do_tsrv:
    mov     r1, #0
2:  ldrb    r2, [r0, r1]; cbz r2, 3f; adds r1, r1, #1; cmp r1, #63; blo 2b
3:  cmp     r1, #0
    beq     .Lrml_next
    ldr     r12, =mc_timeserve_set_server; cmp r12, #0; beq .Lrml_next
    blx     r12; b .Lrml_next
.Lrpk_do_screen:
    movs    r1, #1; bl _rpk_scaled
    cmp     r0, #2; it hi; movhi r0, #0
    ldr     r1, =g_rptr_screen_mode; strb r0, [r1]
    ldr     r1, =g_rptr_screen_dirty; movs r0, #1; strb r0, [r1]
    b       .Lrml_next
.Lrpk_do_lat:
    movs    r2, #0
    ldrb    r3, [r0]; cmp r3, #'-'; bne 1f; movs r2, #1; adds r0, r0, #1
1:  push    {r2, r3}; ldr r1, =1000000; bl _rpk_scaled; pop {r2, r3}
    cbz     r2, 2f; rsbs r0, r0, #0
2:  str     r0, [r4, #NODE_OFF_LAT]; b .Lrml_next
.Lrpk_do_lon:
    movs    r2, #0
    ldrb    r3, [r0]; cmp r3, #'-'; bne 1f; movs r2, #1; adds r0, r0, #1
1:  push    {r2, r3}; ldr r1, =1000000; bl _rpk_scaled; pop {r2, r3}
    cbz     r2, 2f; rsbs r0, r0, #0
2:  str     r0, [r4, #NODE_OFF_LON]; b .Lrml_next
.Lrpk_do_adcm:
    movw    r1, #1000; bl _rpk_scaled
    movw    r1, #10000; cmp r0, r1; bhi .Lrml_next
    strh    r0, [r4, #NODE_OFF_ADC_MULT_X1000]; b .Lrml_next
.Lrpk_do_aloc:
    movs    r1, #1; bl _rpk_scaled
    cmp     r0, #2; bhi .Lrml_next
    strb    r0, [r4, #NODE_OFF_ADVERT_LOC_POLICY]
    b       .Lrml_next
.Lrpk_do_powersav:
    ldrb    r1, [r0, #0]
    ldrh    r2, [r4, #NODE_OFF_FLAGS]
    cmp     r1, #'1'; beq .Lrpk_ps_set
    cmp     r1, #'t'; beq .Lrpk_ps_set
    cmp     r1, #'T'; beq .Lrpk_ps_set
    cmp     r1, #'0'; beq .Lrpk_ps_clr
    cmp     r1, #'f'; beq .Lrpk_ps_clr
    cmp     r1, #'F'; beq .Lrpk_ps_clr
    orr     r1, r1, #0x20
    cmp     r1, #'o'
    bne     .Lrml_next
    ldrb    r1, [r0, #1]
    orr     r1, r1, #0x20
    cmp     r1, #'n'
    beq     .Lrpk_ps_set
    cmp     r1, #'f'
    bne     .Lrml_next
.Lrpk_ps_clr:
    bic     r2, r2, #NODE_FLAG_POWERSAVING
    strh    r2, [r4, #NODE_OFF_FLAGS]
    b       .Lrml_next
.Lrpk_ps_set:
    orr     r2, r2, #NODE_FLAG_POWERSAVING
    strh    r2, [r4, #NODE_OFF_FLAGS]
    b       .Lrml_next
.Lrpk_do_hm:
    movs    r1, #1; bl _rpk_scaled
    cmp     r0, #2; bhi .Lrml_next
    ldrh    r2, [r4, #NODE_OFF_FLAGS]
    bic     r2, r2, #NODE_FLAG_HASH_MODE_MASK
    lsls    r0, r0, #NODE_FLAG_HASH_MODE_SHIFT
    orr     r2, r2, r0
    strh    r2, [r4, #NODE_OFF_FLAGS]

.Lrml_next:
    mov     r9, r11
    b       .Lrml_line
.Lrml_sk1:
    adds    r9, r9, #1
    b       .Lrml_line
    .ltorg

.Lrml_acl:
    /* 4. Blob::Acl (base + 0x4000 / +0x5000): 136-byte records (pub32 @ +0, perm @ +32) */
    ldr     r12, =mc_acl_add
    cmp     r12, #0
    beq     .Lrml_done
    movw    r0, #3584
    str     r0, [sp, #0]
    mov     r0, r5
    add     r1, r7, #0x4000
    add     r2, r7, #0x5000
    mov     r3, r6
    bl      mc_storage_load_pair_safe
    cmp     r0, #136
    blt     .Lrml_done
    mov     r9, r0
    ldr     r12, =mc_acl_clear
    cmp     r12, #0
    beq     1f
    blx     r12
1:  ldr     r0, =g_rptr_admin_cnt
    movs    r1, #0
    str     r1, [r0]
    movs    r10, #0
.Lrml_acl_lp:
    adds    r0, r10, #136
    cmp     r0, r9
    bhi     .Lrml_done
    add     r0, r6, r10             /* pub32 (first 6B = pub6) */
    ldrb    r1, [r0, #32]           /* perm */
    cmp     r1, #0
    beq     2f
    push    {r0-r1}
    bl      mc_acl_add
    pop     {r0-r1}
    movs    r2, #0
    bl      mc_repeater_acl_upsert
2:  adds    r10, r10, #136
    b       .Lrml_acl_lp

.Lrml_done:
    mov     r0, r8
    add     sp, sp, #20
    pop     {r4-r11, pc}
    .ltorg

_rpk_pfx:
    mov     r0, r9
1:  ldrb    r2, [r1], #1
    cbz     r2, 2f
    ldrb    r3, [r0], #1
    cmp     r2, r3
    beq     1b
    movs    r0, #0
2:  bx      lr

_rpk_cstr:
    movs    r12, #0
1:  cmp     r12, r3; bhs 2f
    ldrb    r1, [r0, r12]; cbz r1, 2f
    strb    r1, [r2, r12]; adds r12, r12, #1; b 1b
2:  movs    r1, #0; strb r1, [r2, r12]; bx lr

_rpk_scaled:
    push    {r4-r6, lr}
    mov     r4, r0; mov r5, r1; movs r0, #0; movs r6, #10
1:  ldrb    r2, [r4]; subs r3, r2, #'0'; cmp r3, #9; bhi 2f
    mla     r0, r0, r6, r3; adds r4, r4, #1; b 1b
2:  mul     r0, r0, r5; cmp r2, #'.'; bne 4f; adds r4, r4, #1
3:  udiv    r5, r5, r6; cbz r5, 4f
    ldrb    r2, [r4], #1; subs r3, r2, #'0'; cmp r3, #9; bhi 4f
    mla     r0, r3, r5, r0; b 3b
4:  pop     {r4-r6, pc}

_rpk_i32:
    mov     r1, r0; movs r0, #0; movs r2, #0
    ldrb    r3, [r1]; cmp r3, #'-'; bne 1f; movs r2, #1; adds r1, r1, #1
1:  ldrb    r3, [r1], #1; subs r3, r3, #'0'; cmp r3, #9; bhi 2f
    add     r0, r0, r0, lsl #2; lsls r0, r0, #1; adds r0, r0, r3; b 1b
2:  cbz     r2, 3f; rsbs r0, r0, #0
3:  bx      lr

_rpk_fps:
    push    {r4-r7, lr}
    mov     r4, r0; mov r5, r1; movs r6, #0
1:  cmp     r6, #4; bhs 5f; movs r7, #0
2:  cmp     r7, #32; bhs 4f
    ldrb    r0, [r4, #0]; bl _rpk_nib; cmp r0, #0; blt 5f; lsls r2, r0, #4
    ldrb    r0, [r4, #1]; bl _rpk_nib; cmp r0, #0; blt 5f; orrs r2, r2, r0
    strb    r2, [r5, r7]; adds r4, r4, #2; adds r7, r7, #1; b 2b
4:  adds    r5, r5, #32; adds r6, r6, #1
    ldrb    r0, [r4]; cmp r0, #','; bne 5f; adds r4, r4, #1; b 1b
5:  mov     r0, r6; pop {r4-r7, pc}

_rpk_nib:
    subs    r1, r0, #'0'; cmp r1, #9; bls 1f
    orr     r0, r0, #0x20; subs r1, r0, #'a'; cmp r1, #5; bhi 2f; adds r1, r1, #10
1:  mov     r0, r1; bx lr
2:  mov     r0, #-1; bx lr
    .size mc_repeater_load_mcrs_flash, . - mc_repeater_load_mcrs_flash

/* ============================================================================
 * u32 mc_repeater_save_powersaving(NodeState *node, const FlashOps *fl,
 *                                  u32 data_base, u8 *scratch_4k)
 * Reads existing Blob::Prefs (data_base + 0x2000/+0x3000), strips any old
 * "powersaving=..." line while preserving all other lines verbatim, appends
 * "powersaving=on\n" or "powersaving=off\n", and saves via mc_storage_save_pair_safe.
 * ============================================================================ */
    .section .text.mc_repeater_save_powersaving, "ax", %progbits
    .balign 4
    .global mc_repeater_save_powersaving
    .type mc_repeater_save_powersaving, %function
    .thumb_func
mc_repeater_save_powersaving:
    push    {r4-r10, lr}
    sub     sp, sp, #8
    mov     r4, r0                  /* node */
    mov     r5, r1                  /* fl */
    mov     r6, r2                  /* data_base */
    mov     r7, r3                  /* scratch_4k */

    ldr     r12, =mc_storage_load_pair_safe
    cmp     r12, #0
    beq     .Lrsp_fail
    ldr     r12, =mc_storage_save_pair_safe
    cmp     r12, #0
    beq     .Lrsp_fail
    cmp     r4, #0
    beq     .Lrsp_fail
    cmp     r5, #0
    beq     .Lrsp_fail
    cmp     r7, #0
    beq     .Lrsp_fail

    /* 1. Load existing Blob::Prefs (up to 3040 bytes to leave room for new line) */
    movw    r0, #3040
    str     r0, [sp, #0]
    mov     r0, r5
    add     r1, r6, #0x2000
    add     r2, r6, #0x3000
    mov     r3, r7
    bl      mc_storage_load_pair_safe
    cmp     r0, #0
    it      lt
    movlt   r0, #0
    mov     r8, r0                  /* r8 = src_len */

    /* 2. Filter out existing "powersaving=" lines in-place (dst <= src) */
    movs    r9, #0                  /* r9 = src_idx */
    movs    r10, #0                 /* r10 = dst_idx */
.Lrsp_line:
    cmp     r9, r8
    bhs     .Lrsp_append
    /* Find end of current line (include trailing '\n' if present) */
    mov     r0, r9
1:  cmp     r0, r8
    bhs     2f
    ldrb    r1, [r7, r0]
    adds    r0, r0, #1
    cmp     r1, #'\n'
    bne     1b
2:  mov     r3, r0                  /* r3 = line_end */
    subs    r2, r3, r9              /* r2 = line_len */
    cmp     r2, #12
    blo     .Lrsp_chk_hm
    /* Compare line start against "powersaving=" (12 bytes) */
    ldr     r12, =.Lrpk_powersav
    movs    r0, #0
3:  ldrb    r1, [r12, r0]
    add     r2, r9, r0
    ldrb    r2, [r7, r2]
    cmp     r1, r2
    bne     .Lrsp_chk_hm
    adds    r0, r0, #1
    cmp     r0, #12
    blo     3b
    /* Matched "powersaving=" -> drop this line */
    mov     r9, r3
    b       .Lrsp_line
.Lrsp_chk_hm:
    subs    r2, r3, r9
    cmp     r2, #10
    blo     .Lrsp_keep
    ldr     r12, =.Lrpk_hash_mode
    movs    r0, #0
31: ldrb    r1, [r12, r0]
    add     r2, r9, r0
    ldrb    r2, [r7, r2]
    cmp     r1, r2
    bne     .Lrsp_keep
    adds    r0, r0, #1
    cmp     r0, #10
    blo     31b
    mov     r9, r3
    b       .Lrsp_line

.Lrsp_keep:
    /* Copy [r9..r3) -> [r10..) */
4:  cmp     r9, r3
    bhs     .Lrsp_line
    ldrb    r0, [r7, r9]
    strb    r0, [r7, r10]
    adds    r9, r9, #1
    adds    r10, r10, #1
    b       4b

.Lrsp_append:
    /* 3. Ensure trailing '\n' if buffer non-empty */
    cmp     r10, #0
    beq     5f
    sub     r0, r10, #1
    ldrb    r1, [r7, r0]
    cmp     r1, #'\n'
    beq     5f
    movs    r1, #'\n'
    strb    r1, [r7, r10]
    adds    r10, r10, #1
5:
    /* Append "powersaving=on\n" (15B) or "powersaving=off\n" (16B) */
    ldrh    r0, [r4, #NODE_OFF_FLAGS]
    tst     r0, #NODE_FLAG_POWERSAVING
    bne     6f
    ldr     r1, =.Lrpk_ps_off_line
    movs    r2, #16
    b       7f
6:  ldr     r1, =.Lrpk_ps_on_line
    movs    r2, #15
7:  movs    r0, #0
8:  cmp     r0, r2
    bhs     9f
    ldrb    r3, [r1, r0]
    strb    r3, [r7, r10]
    adds    r10, r10, #1
    adds    r0, r0, #1
    b       8b
9:
    /* Append "hash_mode=<0|1|2>\n" (12B) */
    ldr     r1, =.Lrpk_hash_mode
    movs    r0, #0
91: cmp     r0, #10
    bhs     92f
    ldrb    r3, [r1, r0]
    strb    r3, [r7, r10]
    adds    r10, r10, #1
    adds    r0, r0, #1
    b       91b
92: ldrh    r0, [r4, #NODE_OFF_FLAGS]
    ubfx    r0, r0, #NODE_FLAG_HASH_MODE_SHIFT, #2
    cmp     r0, #2
    it      hi
    movhi   r0, #0
    adds    r0, r0, #'0'
    strb    r0, [r7, r10]
    adds    r10, r10, #1
    movs    r0, #'\n'
    strb    r0, [r7, r10]
    adds    r10, r10, #1

    /* 4. Write back to Blob::Prefs (data_base + 0x2000/+0x3000) */
    str     r10, [sp, #0]
    mov     r0, r5
    add     r1, r6, #0x2000
    add     r2, r6, #0x3000
    mov     r3, r7
    bl      mc_storage_save_pair_safe
    b       .Lrsp_ret

.Lrsp_fail:
    movs    r0, #0
.Lrsp_ret:
    add     sp, sp, #8
    pop     {r4-r10, pc}
    .ltorg
    .size mc_repeater_save_powersaving, . - mc_repeater_save_powersaving

    .section .text.mc_repeater_save_clock, "ax", %progbits
    .balign 4
    .global mc_repeater_save_clock
    .type mc_repeater_save_clock, %function
    .thumb_func
mc_repeater_save_clock:
    push    {r4-r6, lr}
    sub     sp, sp, #8
    cmp     r0, #0
    beq     .Lsc_fail
    cmp     r1, #0
    beq     .Lsc_fail
    ldr     r12, =mc_storage_save_pair_safe
    cmp     r12, #0
    beq     .Lsc_fail
    ldr     r3, [r0, #NODE_OFF_RTC_SEC]
    ldr     r4, =1715806200
    cmp     r3, r4
    blo     .Lsc_fail
    str     r3, [sp, #4]
    movs    r3, #4
    str     r3, [sp, #0]
    mov     r0, r1
    add     r1, r2, #0x6000
    add     r2, r2, #0x7000
    add     r3, sp, #4
    bl      mc_storage_save_pair_safe
    add     sp, sp, #8
    pop     {r4-r6, pc}
.Lsc_fail:
    movs    r0, #0
    add     sp, sp, #8
    pop     {r4-r6, pc}
    .ltorg
    .size mc_repeater_save_clock, . - mc_repeater_save_clock
