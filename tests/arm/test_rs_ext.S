/* ============================================================================
 * MeshCore Pure ARM Thumb-2 — Phase 2 meshcore-rs Extension QEMU Test Suite
 * Live Linux-EABI QEMU runner (svc #0 write/exit) linking the REAL
 * arch/arm/{crypto,core,proto} sources (no stubs).
 *
 * Covers every Phase 2 module and every numbered meshcore-rs bug fix:
 *   #58 #50 #32 #57 #49 #22 #23 #28 #31 #34 #37 #42 #43 #48 #51 #54 #55
 *   #59 #61 #62 #26 #33 #27(optional, sx1262.S) + dyncr, MCRS v3, 32-ACK,
 *   flood.guard, pass throttle, regions, Room Server, signed TimeSync,
 *   Bridge, MQTT/WS/JWT, LittleFS v1, Crash log, Noise floor, LPP, sensors,
 *   GPS midnight coherence, UI buttons + role-split renderer.
 * ============================================================================ */
    .syntax unified
    .cpu cortex-m4
    .thumb
    .include "meshcore_consts.inc"

/* Proto struct sizes / offsets used by the tests (mirrors the proto modules) */
.equ FG_STRUCT_SIZE,        912
.equ ROOM_STRUCT_SIZE,      3024
.equ ROOM_OFF_POST_COUNT,   4
.equ ROOM_OFF_SUB_COUNT,    8
.equ ROOM_OFF_PUSH_COUNT,   12
.equ ROOM_OFF_SUBS,         16
.equ ROOM_SUB_STRIDE,       48
.equ ROOM_OFF_POSTS,        400
.equ NODE_OFF_PASS_FAILS,   1000
.equ FLASH_SIZE,            16384
.equ LFS_IMG_SIZE,          1024

/* Optional symbols (only present when sx1262.S is linked) */
    .weak sx1262_cad_timeout_ms

/* ----------------------------------------------------------------------------
 * EQ val : compare r0 against val; on mismatch print id/got/exp/addr and mark
 * the running test as failed. Clobbers r1, r2 (r0 and r3..r12 preserved).
 * ---------------------------------------------------------------------------- */
.macro EQ val
    ldr     r1, =\val
    ldr     r2, =\@
    bl      t_expect
.endm

/* NE val : expect r0 != val */
.macro NE val
    ldr     r1, =\val
    ldr     r2, =\@
    bl      t_expect_ne
.endm

    .bss
    .align 3
t_nodeA:        .space NODE_STRUCT_SIZE
t_nodeB:        .space NODE_STRUCT_SIZE
t_pkt:          .space PKT_STRUCT_SIZE
t_pkt2:         .space PKT_STRUCT_SIZE
t_in:           .space 512
t_out:          .space 512
t_tmp:          .space 512
t_big:          .space 1088
t_fg:           .space FG_STRUCT_SIZE
t_duty:         .space 16
t_room:         .space ROOM_STRUCT_SIZE
t_seen:         .space SEEN_STRUCT_SIZE
t_seen2:        .space SEEN_STRUCT_SIZE
t_rtbl:         .space 136
t_secret:       .space 32
t_u64:          .space 8
t_tok:          .space 96
t_kprv:         .space 64
t_kpub:         .space 32
t_kpub2:        .space 32
t_flash:        .space FLASH_SIZE
t_nwrite:       .space (FLASH_SIZE / 4)
t_lfs:          .space LFS_IMG_SIZE
t_logst:        .space 32
t_misc:         .space 64
t_failures:     .word 0
t_test_bad:     .word 0
t_fl_violation: .word 0
t_fl_wfail_cd:  .word 0         /* fail the Nth write call (0 = never) */
t_fl_rerr_lo:   .word 0         /* injected read error range [lo, hi) */
t_fl_rerr_hi:   .word 0
t_fl_erases:    .word 0
t_fl_writes:    .word 0
t_hexbuf:       .space 16

    .data
    .align 2
/* FlashOps vtables (read, write, erase, ctx, base, size) */
t_flops_log:    .word fl_read, fl_write, fl_erase, 0, 0, 8192
t_flops_all:    .word fl_read, fl_write, fl_erase, 0, 0, FLASH_SIZE

    .text

/* ============================================================================
 * Linux syscalls & reporting helpers
 * ============================================================================ */
    .type sys_write_str, %function
    .thumb_func
sys_write_str:
    push    {r4-r7, lr}
    mov     r1, r0
    movs    r2, #0
1:
    ldrb    r3, [r1, r2]
    cbz     r3, 2f
    adds    r2, r2, #1
    b       1b
2:
    movs    r0, #1
    movs    r7, #4
    svc     #0
    pop     {r4-r7, pc}

    .type sys_exit, %function
    .thumb_func
sys_exit:
    movs    r7, #1
    svc     #0
    b       sys_exit

/* put_hex32(r0) */
    .type put_hex32, %function
    .thumb_func
put_hex32:
    push    {r4-r6, lr}
    ldr     r4, =t_hexbuf
    ldr     r6, =.Ls_hexdig
    movs    r5, #0
1:
    lsr     r1, r0, #28
    ldrb    r1, [r6, r1]
    strb    r1, [r4, r5]
    lsls    r0, r0, #4
    adds    r5, r5, #1
    cmp     r5, #8
    blo     1b
    movs    r1, #0
    strb    r1, [r4, #8]
    mov     r0, r4
    bl      sys_write_str
    pop     {r4-r6, pc}

/* t_expect: r0=got, r1=exp, r2=id. Preserves r0, r3..r12. */
    .type t_expect, %function
    .thumb_func
t_expect:
    cmp     r0, r1
    it      eq
    bxeq    lr
    b       t_mismatch

    .type t_expect_ne, %function
    .thumb_func
t_expect_ne:
    cmp     r0, r1
    it      ne
    bxne    lr
    b       t_mismatch

    .type t_mismatch, %function
    .thumb_func
t_mismatch:
    push    {r0-r7, r12, lr}
    mov     r4, r0
    mov     r5, r1
    mov     r6, r2
    mov     r7, lr
    ldr     r0, =t_test_bad
    movs    r1, #1
    str     r1, [r0]
    ldr     r0, =.Ls_chk
    bl      sys_write_str
    mov     r0, r6
    bl      put_hex32
    ldr     r0, =.Ls_got
    bl      sys_write_str
    mov     r0, r4
    bl      put_hex32
    ldr     r0, =.Ls_exp
    bl      sys_write_str
    mov     r0, r5
    bl      put_hex32
    ldr     r0, =.Ls_at
    bl      sys_write_str
    subs    r0, r7, #5
    bl      put_hex32
    ldr     r0, =.Ls_nl
    bl      sys_write_str
    pop     {r0-r7, r12, lr}
    bx      lr

/* t_begin(): clear per-test failure flag */
    .type t_begin, %function
    .thumb_func
t_begin:
    ldr     r0, =t_test_bad
    movs    r1, #0
    str     r1, [r0]
    bx      lr

/* t_end(r0 = name): print PASS/FAIL line */
    .type t_end, %function
    .thumb_func
t_end:
    push    {r4, lr}
    mov     r4, r0
    ldr     r0, =t_test_bad
    ldr     r0, [r0]
    cbnz    r0, 1f
    ldr     r0, =.Ls_pass
    bl      sys_write_str
    b       2f
1:
    ldr     r0, =t_failures
    ldr     r1, [r0]
    adds    r1, r1, #1
    str     r1, [r0]
    ldr     r0, =.Ls_fail
    bl      sys_write_str
2:
    mov     r0, r4
    bl      sys_write_str
    ldr     r0, =.Ls_nl
    bl      sys_write_str
    pop     {r4, pc}

/* memeq(r0=a, r1=b, r2=len) -> 1/0 */
    .type memeq, %function
    .thumb_func
memeq:
    push    {r4, lr}
    movs    r3, #0
1:
    cmp     r3, r2
    bhs     2f
    ldrb    r12, [r0, r3]
    ldrb    r4, [r1, r3]
    cmp     r12, r4
    bne     3f
    adds    r3, r3, #1
    b       1b
2:
    movs    r0, #1
    pop     {r4, pc}
3:
    movs    r0, #0
    pop     {r4, pc}

/* memzero(r0, r1) */
    .type memzero, %function
    .thumb_func
memzero:
    movs    r2, #0
1:
    cbz     r1, 2f
    strb    r2, [r0], #1
    subs    r1, r1, #1
    b       1b
2:
    bx      lr

/* memset8(r0=ptr, r1=len, r2=byte) */
    .type memset8, %function
    .thumb_func
memset8:
1:
    cbz     r1, 2f
    strb    r2, [r0], #1
    subs    r1, r1, #1
    b       1b
2:
    bx      lr

/* memcpy8(r0=dst, r1=src, r2=len) */
    .type memcpy8, %function
    .thumb_func
memcpy8:
1:
    cbz     r2, 2f
    ldrb    r3, [r1], #1
    strb    r3, [r0], #1
    subs    r2, r2, #1
    b       1b
2:
    bx      lr

/* strlen(r0) -> r0 */
    .type t_strlen, %function
    .thumb_func
t_strlen:
    movs    r1, #0
1:
    ldrb    r2, [r0, r1]
    cbz     r2, 2f
    adds    r1, r1, #1
    b       1b
2:
    mov     r0, r1
    bx      lr

/* out_eq(r0=len, r1=expected cstr) -> 1 if t_out[0..len) == expected exactly */
    .type out_eq, %function
    .thumb_func
out_eq:
    push    {r4-r5, lr}
    mov     r4, r0
    mov     r5, r1
    mov     r0, r1
    bl      t_strlen
    cmp     r0, r4
    bne     1f
    mov     r2, r0
    ldr     r0, =t_out
    mov     r1, r5
    bl      memeq
    pop     {r4-r5, pc}
1:
    movs    r0, #0
    pop     {r4-r5, pc}

/* out_pfx(r0=len, r1=prefix cstr) -> 1 if t_out starts with prefix */
    .type out_pfx, %function
    .thumb_func
out_pfx:
    push    {r4-r5, lr}
    mov     r4, r0
    mov     r5, r1
    mov     r0, r1
    bl      t_strlen
    cmp     r0, r4
    bhi     1f
    mov     r2, r0
    ldr     r0, =t_out
    mov     r1, r5
    bl      memeq
    pop     {r4-r5, pc}
1:
    movs    r0, #0
    pop     {r4-r5, pc}

/* mk_node(r0=node, r1=seed32, r2=role): zero, derive keys, repeat on, max_hops 64 */
    .type mk_node, %function
    .thumb_func
mk_node:
    push    {r4-r6, lr}
    mov     r4, r0
    mov     r5, r1
    mov     r6, r2
    movw    r1, #NODE_STRUCT_SIZE
    bl      memzero
    mov     r0, r5
    add     r1, r4, #NODE_OFF_PRV_KEY
    add     r2, r4, #NODE_OFF_PUB_KEY
    bl      mc_ed25519_from_seed
    strb    r6, [r4, #NODE_OFF_ROLE]
    movs    r0, #1
    strh    r0, [r4, #NODE_OFF_FLAGS]
    movs    r0, #64
    strb    r0, [r4, #NODE_OFF_MAX_HOPS]
    movs    r0, #'N'; strb r0, [r4, #(NODE_OFF_NAME + 0)]
    movs    r0, #'o'; strb r0, [r4, #(NODE_OFF_NAME + 1)]
    movs    r0, #'d'; strb r0, [r4, #(NODE_OFF_NAME + 2)]
    movs    r0, #'e'; strb r0, [r4, #(NODE_OFF_NAME + 3)]
    movw    r0, #4137
    strh    r0, [r4, #NODE_OFF_BATT_MV]
    ldr     r0, =869618000
    str     r0, [r4, #(NODE_OFF_RADIO + RCFG_OFF_FREQ_HZ)]
    ldr     r0, =62500
    str     r0, [r4, #(NODE_OFF_RADIO + RCFG_OFF_BW_HZ)]
    movs    r0, #8
    strb    r0, [r4, #(NODE_OFF_RADIO + RCFG_OFF_SF)]
    movs    r0, #5
    strb    r0, [r4, #(NODE_OFF_RADIO + RCFG_OFF_CR)]
    pop     {r4-r6, pc}

/* cli(r0=cmd cstr) -> len of mc_repeater_cli(t_nodeA, cmd, strlen, t_out, 255) */
    .type cli, %function
    .thumb_func
cli:
    push    {r4, lr}
    sub     sp, sp, #8
    mov     r4, r0
    bl      t_strlen
    mov     r2, r0
    movs    r0, #255
    str     r0, [sp, #0]
    ldr     r0, =t_nodeA
    mov     r1, r4
    ldr     r3, =t_out
    bl      mc_repeater_cli
    add     sp, sp, #8
    pop     {r4, pc}

/* cli_eq(r0=cmd, r1=expected) -> 1/0 */
    .type cli_eq, %function
    .thumb_func
cli_eq:
    push    {r4, lr}
    mov     r4, r1
    bl      cli
    mov     r1, r4
    bl      out_eq
    pop     {r4, pc}

/* cli_pfx(r0=cmd, r1=prefix) -> 1/0 */
    .type cli_pfx, %function
    .thumb_func
cli_pfx:
    push    {r4, lr}
    mov     r4, r1
    bl      cli
    mov     r1, r4
    bl      out_pfx
    pop     {r4, pc}

/* comp(r0=frame, r1=len) -> mc_companion_handle_frame(t_nodeA, frame, len, t_out, 255) */
    .type comp, %function
    .thumb_func
comp:
    push    {r4, lr}
    sub     sp, sp, #8
    mov     r2, r1
    mov     r1, r0
    movs    r0, #255
    str     r0, [sp, #0]
    ldr     r0, =t_nodeA
    ldr     r3, =t_out
    bl      mc_companion_handle_frame
    add     sp, sp, #8
    pop     {r4, pc}

/* mcrs(r0=in, r1=in_len, r2=out_cap) -> mc_mcrs_handle_cmd(t_nodeA, in, len, t_out, cap) */
    .type mcrs, %function
    .thumb_func
mcrs:
    push    {r4, lr}
    sub     sp, sp, #8
    str     r2, [sp, #0]
    mov     r2, r1
    mov     r1, r0
    ldr     r0, =t_nodeA
    ldr     r3, =t_out
    bl      mc_mcrs_handle_cmd
    add     sp, sp, #8
    pop     {r4, pc}
    .ltorg

/* ============================================================================
 * NOR flash simulator (1->0 only, nWRITE <= 2 per word, injectable faults)
 * ============================================================================ */
/* u32 fl_read(ctx, addr, out, len) */
    .type fl_read, %function
    .thumb_func
fl_read:
    push    {r4-r5, lr}
    ldr     r4, =t_fl_rerr_lo
    ldr     r4, [r4]
    ldr     r5, =t_fl_rerr_hi
    ldr     r5, [r5]
    cmp     r4, r5
    beq     2f
    /* overlap if addr < hi && addr + len > lo */
    cmp     r1, r5
    bhs     2f
    add     r12, r1, r3
    cmp     r12, r4
    bls     2f
    movs    r0, #1
    pop     {r4-r5, pc}
2:
    movw    r12, #FLASH_SIZE
    add     r4, r1, r3
    cmp     r4, r12
    bhi     9f
    ldr     r4, =t_flash
    add     r1, r4, r1
    mov     r0, r2
    mov     r2, r3
    bl      memcpy8
    movs    r0, #0
    pop     {r4-r5, pc}
9:
    movs    r0, #1
    pop     {r4-r5, pc}

/* u32 fl_write(ctx, addr, data, len) */
    .type fl_write, %function
    .thumb_func
fl_write:
    push    {r4-r8, lr}
    ldr     r4, =t_fl_writes
    ldr     r5, [r4]
    adds    r5, r5, #1
    str     r5, [r4]
    /* Injected write failure countdown */
    ldr     r4, =t_fl_wfail_cd
    ldr     r5, [r4]
    cbz     r5, 1f
    subs    r5, r5, #1
    str     r5, [r4]
    cbnz    r5, 1f
    movs    r0, #1
    pop     {r4-r8, pc}
1:
    /* alignment + bounds */
    orr     r4, r1, r3
    tst     r4, #3
    bne     .Lfw_viol
    movw    r12, #FLASH_SIZE
    add     r4, r1, r3
    cmp     r4, r12
    bhi     .Lfw_viol
    ldr     r6, =t_flash
    ldr     r7, =t_nwrite
    movs    r4, #0
2:
    cmp     r4, r3
    bhs     .Lfw_ok
    add     r5, r1, r4              /* byte addr */
    ldr     r8, [r2, r4]            /* new word (unaligned ok) */
    ldr     r0, [r6, r5]            /* old word */
    /* NOR: may only clear bits */
    bic     r12, r8, r0
    cmp     r12, #0
    bne     .Lfw_viol_pop
    and     r0, r0, r8
    str     r0, [r6, r5]
    lsrs    r5, r5, #2
    ldrb    r0, [r7, r5]
    adds    r0, r0, #1
    strb    r0, [r7, r5]
    cmp     r0, #2
    bhi     .Lfw_viol_pop
    adds    r4, r4, #4
    b       2b
.Lfw_ok:
    movs    r0, #0
    pop     {r4-r8, pc}
.Lfw_viol_pop:
.Lfw_viol:
    ldr     r0, =t_fl_violation
    ldr     r1, [r0]
    adds    r1, r1, #1
    str     r1, [r0]
    movs    r0, #1
    pop     {r4-r8, pc}

/* u32 fl_erase(ctx, addr, len) */
    .type fl_erase, %function
    .thumb_func
fl_erase:
    push    {r4-r6, lr}
    ldr     r4, =t_fl_erases
    ldr     r5, [r4]
    adds    r5, r5, #1
    str     r5, [r4]
    movw    r3, #4095
    tst     r1, r3
    bne     9f
    movw    r12, #FLASH_SIZE
    add     r4, r1, r2
    cmp     r4, r12
    bhi     9f
    mov     r4, r1
    mov     r5, r2
    ldr     r0, =t_flash
    add     r0, r0, r4
    mov     r1, r5
    movs    r2, #0xFF
    bl      memset8
    ldr     r0, =t_nwrite
    add     r0, r0, r4, lsr #2
    lsrs    r1, r5, #2
    bl      memzero
    movs    r0, #0
    pop     {r4-r6, pc}
9:
    ldr     r0, =t_fl_violation
    ldr     r1, [r0]
    adds    r1, r1, #1
    str     r1, [r0]
    movs    r0, #1
    pop     {r4-r6, pc}

/* fl_reset(): whole flash erased, counters cleared, no faults */
    .type fl_reset, %function
    .thumb_func
fl_reset:
    push    {r4, lr}
    ldr     r0, =t_flash
    movw    r1, #FLASH_SIZE
    movs    r2, #0xFF
    bl      memset8
    ldr     r0, =t_nwrite
    movw    r1, #(FLASH_SIZE / 4)
    bl      memzero
    movs    r0, #0
    ldr     r1, =t_fl_violation; str r0, [r1]
    ldr     r1, =t_fl_wfail_cd;  str r0, [r1]
    ldr     r1, =t_fl_rerr_lo;   str r0, [r1]
    ldr     r1, =t_fl_rerr_hi;   str r0, [r1]
    ldr     r1, =t_fl_erases;    str r0, [r1]
    ldr     r1, =t_fl_writes;    str r0, [r1]
    pop     {r4, pc}
    .ltorg


/* ============================================================================
 * Entry point
 * ============================================================================ */
    .global _start
    .type _start, %function
    .thumb_func
_start:
    mov     r0, sp
    bic     r0, r0, #7
    mov     sp, r0

    bl      test_advert_58
    bl      test_mesh_hops_50_32
    bl      test_companion_57_49
    bl      test_repeater_cli_22
    bl      test_dyncr
    bl      test_mcrs_info_acl_31
    bl      test_mcrs_peer_data
    bl      test_ack_table_32
    bl      test_flood_guard
    bl      test_pass_throttle
    bl      test_dutycycle_23_28
    bl      test_rest_entry

    ldr     r0, =t_failures
    ldr     r0, [r0]
    cbnz    r0, 1f
    ldr     r0, =.Ls_summary_ok
    bl      sys_write_str
    movs    r0, #0
    bl      sys_exit
1:
    ldr     r0, =.Ls_summary_fail
    bl      sys_write_str
    movs    r0, #1
    bl      sys_exit
    .ltorg


/* ----------------------------------------------------------------------------
 * #58: ADVERT with unsigned tail > MC_MAX_ADVERT_DATA_SIZE rejected by verify
 *      AND by mesh routing before seen-table insertion.
 * ---------------------------------------------------------------------------- */
    .type test_advert_58, %function
    .thumb_func
test_advert_58:
    push    {r4-r6, lr}
    bl      t_begin
    ldr     r0, =t_nodeA
    ldr     r1, =.Lv_seed_a
    movs    r2, #MC_ADV_TYPE_REPEATER
    bl      mk_node
    ldr     r0, =t_nodeB
    ldr     r1, =.Lv_seed_b
    movs    r2, #MC_ADV_TYPE_CHAT
    bl      mk_node

    ldr     r0, =t_nodeB
    ldr     r1, =t_pkt
    bl      mc_advert_build_packet
    ldr     r4, =t_pkt
    mov     r0, r4
    bl      mc_advert_verify_packet
    EQ      1
    ldrh    r5, [r4, #PKT_OFF_PAYLOAD_LEN]
    mov     r0, r5
    cmp     r0, #(100 + MC_MAX_ADVERT_DATA_SIZE)
    ite     ls
    movls   r0, #1
    movhi   r0, #0
    EQ      1

    /* Append unsigned tail so app_data = 33 bytes -> 133 B payload -> reject */
    movs    r0, #(100 + MC_MAX_ADVERT_DATA_SIZE + 1)
    strh    r0, [r4, #PKT_OFF_PAYLOAD_LEN]
    mov     r0, r4
    bl      mc_advert_verify_packet
    EQ      0
    /* Too short (99 B) -> reject */
    movs    r0, #99
    strh    r0, [r4, #PKT_OFF_PAYLOAD_LEN]
    mov     r0, r4
    bl      mc_advert_verify_packet
    EQ      0

    /* Mesh: oversized ADVERT dropped as error, before seen-table insertion */
    ldr     r6, =t_nodeA
    movs    r0, #(100 + MC_MAX_ADVERT_DATA_SIZE + 1)
    strh    r0, [r4, #PKT_OFF_PAYLOAD_LEN]
    ldr     r0, [r6, #NODE_OFF_SEEN + SEEN_OFF_COUNT]
    mov     r5, r0                  /* seen count before */
    mov     r0, r6
    mov     r1, r4
    bl      mc_mesh_route_rx
    EQ      ROUTE_DROP
    ldr     r0, [r6, #NODE_OFF_ERR_COUNT]
    EQ      1
    ldr     r0, [r6, #NODE_OFF_SEEN + SEEN_OFF_COUNT]
    subs    r0, r0, r5
    EQ      0                       /* not poisoned */

    /* Rebuild the genuine advert: accepted, forwarded, neighbour recorded */
    ldr     r0, =t_nodeB
    mov     r1, r4
    bl      mc_advert_build_packet
    mov     r0, r6
    mov     r1, r4
    bl      mc_mesh_route_rx
    EQ      ROUTE_FORWARD_FLOOD
    ldr     r0, [r6, #NODE_OFF_NEIGHBOR_COUNT]
    EQ      1
    ldr     r0, =.Ln_adv58
    bl      t_end
    pop     {r4-r6, pc}
    .ltorg


/* ----------------------------------------------------------------------------
 * #50 (TRACE <= 63 hops + alignment) and #32 (FLOOD capped at 63, mode 3 reserved)
 * ---------------------------------------------------------------------------- */
/* Local: build flood pkt in t_pkt with path_len r0, payload tag r1 (hops != us) */
    .type mk_flood, %function
    .thumb_func
mk_flood:
    push    {r4-r6, lr}
    mov     r5, r0
    mov     r6, r1
    ldr     r4, =t_pkt
    mov     r0, r4
    movw    r1, #PKT_STRUCT_SIZE
    bl      memzero
    movs    r0, #((MC_PT_TXT_MSG << 2) | MC_ROUTE_FLOOD)
    strb    r0, [r4, #PKT_OFF_HEADER]
    strb    r5, [r4, #PKT_OFF_PATH_LEN]
    /* fill path with hop hash = our_hash ^ 0x5A */
    ldr     r0, =t_nodeA
    ldrb    r2, [r0, #NODE_OFF_PUB_KEY]
    eor     r2, r2, #0x5A
    add     r0, r4, #PKT_OFF_PATH
    movs    r1, #MC_MAX_PATH_SIZE
    bl      memset8
    movs    r0, #4
    strh    r0, [r4, #PKT_OFF_PAYLOAD_LEN]
    strb    r6, [r4, #PKT_OFF_PAYLOAD]
    pop     {r4-r6, pc}

/* Local: build trace pkt: r0=path_len, r1=n_hash_bytes, r2=flags, r3=tag */
    .type mk_trace, %function
    .thumb_func
mk_trace:
    push    {r4-r8, lr}
    mov     r5, r0
    mov     r6, r1
    mov     r7, r2
    mov     r8, r3
    ldr     r4, =t_pkt
    mov     r0, r4
    movw    r1, #PKT_STRUCT_SIZE
    bl      memzero
    movs    r0, #((MC_PT_TRACE << 2) | MC_ROUTE_DIRECT)
    strb    r0, [r4, #PKT_OFF_HEADER]
    strb    r5, [r4, #PKT_OFF_PATH_LEN]
    movs    r0, #20
    strb    r0, [r4, #PKT_OFF_SNR]
    adds    r0, r6, #9
    strh    r0, [r4, #PKT_OFF_PAYLOAD_LEN]
    strb    r8, [r4, #PKT_OFF_PAYLOAD]
    strb    r7, [r4, #(PKT_OFF_PAYLOAD + 8)]
    /* all hop hashes = our hash */
    ldr     r0, =t_nodeA
    ldrb    r2, [r0, #NODE_OFF_PUB_KEY]
    add     r0, r4, #(PKT_OFF_PAYLOAD + 9)
    mov     r1, r6
    bl      memset8
    pop     {r4-r8, pc}

    .type test_mesh_hops_50_32, %function
    .thumb_func
test_mesh_hops_50_32:
    push    {r4-r6, lr}
    bl      t_begin
    ldr     r6, =t_nodeA
    ldr     r4, =t_pkt

    /* FLOOD with 62 hops -> forwarded (63rd hop appended) */
    movs    r0, #62
    movs    r1, #0x11
    bl      mk_flood
    mov     r0, r6
    mov     r1, r4
    bl      mc_mesh_route_rx
    EQ      ROUTE_FORWARD_FLOOD
    ldrb    r0, [r4, #PKT_OFF_PATH_LEN]
    EQ      63
    /* FLOOD with 63 hops -> stop forwarding (#32) */
    movs    r0, #63
    movs    r1, #0x12
    bl      mk_flood
    mov     r0, r6
    mov     r1, r4
    bl      mc_mesh_route_rx
    EQ      ROUTE_DROP
    /* Reserved 4-byte hop-hash mode (path_len 0xC1) -> drop */
    movs    r0, #0xC1
    movs    r1, #0x13
    bl      mk_flood
    mov     r0, r6
    mov     r1, r4
    bl      mc_mesh_route_rx
    EQ      ROUTE_DROP
    /* 2-byte hashes x 31 hops (62 B) + 1 more = 64 B -> forward; x32 -> drop (path size) */
    movs    r0, #(0x40 | 31)
    movs    r1, #0x14
    bl      mk_flood
    mov     r0, r6
    mov     r1, r4
    bl      mc_mesh_route_rx
    EQ      ROUTE_FORWARD_FLOOD
    movs    r0, #(0x40 | 32)
    movs    r1, #0x15
    bl      mk_flood
    mov     r0, r6
    mov     r1, r4
    bl      mc_mesh_route_rx
    EQ      ROUTE_DROP

    /* TRACE: 63 x 1-byte hashes, path_len 62 -> forward, path_len becomes 63 */
    movs    r0, #62
    movs    r1, #63
    movs    r2, #0
    movs    r3, #0x21
    bl      mk_trace
    mov     r0, r6
    mov     r1, r4
    bl      mc_mesh_route_rx
    EQ      ROUTE_FORWARD_TRACE
    ldrb    r0, [r4, #PKT_OFF_PATH_LEN]
    EQ      63
    ldrb    r0, [r4, #(PKT_OFF_PATH + 62)]
    EQ      20                      /* SNR appended */
    /* TRACE with 64 hop hashes -> rejected (#50 6-bit counter overflow) */
    movs    r0, #10
    movs    r1, #64
    movs    r2, #0
    movs    r3, #0x22
    bl      mk_trace
    mov     r0, r6
    mov     r1, r4
    bl      mc_mesh_route_rx
    EQ      ROUTE_DROP
    /* TRACE with misaligned 2-byte hash table (5 bytes) -> rejected */
    movs    r0, #0
    movs    r1, #5
    movs    r2, #1
    movs    r3, #0x23
    bl      mk_trace
    mov     r0, r6
    mov     r1, r4
    bl      mc_mesh_route_rx
    EQ      ROUTE_DROP
    /* TRACE at path_len 63 with 63 hashes -> reached end (local), never 64 */
    movs    r0, #63
    movs    r1, #63
    movs    r2, #0
    movs    r3, #0x24
    bl      mk_trace
    mov     r0, r6
    mov     r1, r4
    bl      mc_mesh_route_rx
    EQ      ROUTE_LOCAL
    ldrb    r0, [r4, #PKT_OFF_PATH_LEN]
    EQ      63
    ldr     r0, =.Ln_hops
    bl      t_end
    pop     {r4-r6, pc}
    .ltorg


/* ----------------------------------------------------------------------------
 * #57 truncated CMD_SET_DEFAULT_FLOOD_SCOPE (2..47 B) and #49 frames > 176 B;
 * 0x70 wired through mc_companion_handle_frame to mc_mcrs_handle_cmd.
 * ---------------------------------------------------------------------------- */
    .type test_companion_57_49, %function
    .thumb_func
test_companion_57_49:
    push    {r4-r6, lr}
    bl      t_begin
    ldr     r4, =t_in
    ldr     r5, =t_out

    /* len 1 -> clear -> OK */
    movs    r0, #'<'; strb r0, [r4, #0]
    movs    r0, #1;   strb r0, [r4, #1]
    movs    r0, #0;   strb r0, [r4, #2]
    movs    r0, #63;  strb r0, [r4, #3]
    mov     r0, r4
    movs    r1, #4
    bl      comp
    EQ      4
    ldrb    r0, [r5, #3]
    EQ      RESP_CODE_OK

    /* len 2, 20, 47 -> ERR ILLEGAL_ARG (#57) */
    movs    r6, #2
1:
    strb    r6, [r4, #1]
    movs    r0, #'X'
    strb    r0, [r4, #4]
    mov     r0, r4
    adds    r1, r6, #3
    bl      comp
    EQ      5
    ldrb    r0, [r5, #3]
    EQ      RESP_CODE_ERR
    ldrb    r0, [r5, #4]
    EQ      2
    cmp     r6, #2
    ite     eq
    moveq   r6, #20
    addne   r6, r6, #27
    cmp     r6, #47
    bls     1b

    /* len 48 valid: "#Europe" + NUL pad (31 B) + 16 B key -> OK */
    adds    r0, r4, #4
    movs    r1, #47
    bl      memzero
    movs    r0, #48;  strb r0, [r4, #1]
    adds    r0, r4, #4
    ldr     r1, =.Ls_europe
    movs    r2, #7
    bl      memcpy8
    adds    r0, r4, #(4 + 31)
    movs    r1, #16
    movs    r2, #0xA5
    bl      memset8
    mov     r0, r4
    movs    r1, #51
    bl      comp
    EQ      4
    ldrb    r0, [r5, #3]
    EQ      RESP_CODE_OK
    /* GET returns 28 (RESP_CODE_DEFAULT_FLOOD_SCOPE) + name(31) + key(16) */
    movs    r0, #1;  strb r0, [r4, #1]
    movs    r0, #64; strb r0, [r4, #3]
    mov     r0, r4
    movs    r1, #4
    bl      comp
    EQ      (3 + 1 + 31 + 16)
    ldrb    r0, [r5, #3]
    EQ      28
    adds    r0, r5, #4
    ldr     r1, =.Ls_europe
    movs    r2, #7
    bl      memeq
    EQ      1
    ldrb    r0, [r5, #(4 + 31)]
    EQ      0xA5

    /* Clear default flood scope (1-byte CMD 63) so later tests remain unscoped */
    movs    r0, #1;  strb r0, [r4, #1]
    movs    r0, #63; strb r0, [r4, #3]
    mov     r0, r4
    movs    r1, #4
    bl      comp
    EQ      4
    ldrb    r0, [r5, #3]
    EQ      RESP_CODE_OK

    /* #49: plen 177 -> dropped (0), plen 176 accepted (unsupported cmd -> ERR) */
    mov     r0, r4
    movs    r1, #200
    movs    r2, #0
    bl      memset8
    movs    r0, #'<'; strb r0, [r4, #0]
    movs    r0, #177; strb r0, [r4, #1]
    movs    r0, #0;   strb r0, [r4, #2]
    movs    r0, #0x55; strb r0, [r4, #3]
    mov     r0, r4
    movs    r1, #180
    bl      comp
    EQ      0
    movs    r0, #176; strb r0, [r4, #1]
    mov     r0, r4
    movs    r1, #180
    bl      comp
    EQ      5

    /* 0x70 0x00 via companion -> MCRS SUB_INFO (25 B body) */
    movs    r0, #2;    strb r0, [r4, #1]
    movs    r0, #0;    strb r0, [r4, #2]
    movs    r0, #0x70; strb r0, [r4, #3]
    movs    r0, #0x00; strb r0, [r4, #4]
    mov     r0, r4
    movs    r1, #5
    bl      comp
    EQ      28
    ldrb    r0, [r5, #3]
    EQ      MCRS_OPCODE
    ldrb    r0, [r5, #5]
    EQ      MCRS_VERSION
    ldr     r0, =.Ln_comp
    bl      t_end
    pop     {r4-r6, pc}
    .ltorg


/* ----------------------------------------------------------------------------
 * Repeater CLI: #22 empty resets, mcrs, fw, seen.size, flood.ttl, dutycycle (#23/#28)
 * ---------------------------------------------------------------------------- */
    .type test_repeater_cli_22, %function
    .thumb_func
test_repeater_cli_22:
    push    {r4, lr}
    bl      t_begin
    ldr     r0, =.Lc_sg_pw
    ldr     r1, =.Ls_ok
    bl      cli_eq
    EQ      1
    ldr     r0, =.Lc_gg_pw
    ldr     r1, =.Le_gg_pw
    bl      cli_eq
    EQ      1
    ldr     r0, =.Lc_sg_empty
    ldr     r1, =.Ls_ok
    bl      cli_eq
    EQ      1
    ldr     r4, =t_nodeA
    ldrb    r0, [r4, #NODE_OFF_GUEST_PASS]
    EQ      0
    ldr     r0, =.Lc_gg_pw
    ldr     r1, =.Ls_gt
    bl      cli_eq
    EQ      1
    ldr     r0, =.Lc_so_info
    ldr     r1, =.Ls_ok
    bl      cli_eq
    EQ      1
    ldr     r0, =.Lc_go_info
    ldr     r1, =.Le_go_info
    bl      cli_eq
    EQ      1
    ldr     r0, =.Lc_so_empty
    ldr     r1, =.Ls_ok
    bl      cli_eq
    EQ      1
    ldr     r0, =.Lc_go_info
    ldr     r1, =.Ls_gt
    bl      cli_eq
    EQ      1
    ldr     r0, =.Lc_mcrs
    ldr     r1, =.Le_mcrs
    bl      cli_pfx
    EQ      1
    ldr     r0, =.Lc_fw
    ldr     r1, =.Le_fw
    bl      cli_pfx
    EQ      1
    ldr     r0, =.Lc_seen_100
    ldr     r1, =.Le_seen_err
    bl      cli_eq
    EQ      1
    ldr     r0, =.Lc_seen_513
    ldr     r1, =.Le_seen_err
    bl      cli_eq
    EQ      1
    ldr     r0, =.Lc_seen_256
    ldr     r1, =.Le_seen_256
    bl      cli_eq
    EQ      1
    ldr     r0, =.Lc_gseen
    ldr     r1, =.Le_gseen
    bl      cli_eq
    EQ      1
    ldr     r0, =.Lc_fttl_30
    ldr     r1, =.Le_fttl_30
    bl      cli_eq
    EQ      1
    ldr     r0, =.Lc_fttl_3
    ldr     r1, =.Le_fttl_err
    bl      cli_eq
    EQ      1
    ldr     r0, =.Lc_fttl_off
    ldr     r1, =.Le_fttl_off
    bl      cli_eq
    EQ      1
    ldr     r0, =.Lc_gfttl
    ldr     r1, =.Le_gfttl0
    bl      cli_eq
    EQ      1
    ldr     r0, =.Lc_dc_1
    ldr     r1, =.Ls_ok
    bl      cli_eq
    EQ      1
    ldr     r0, =g_rptr_af
    ldr     r0, [r0]
    EQ      99
    ldr     r0, =.Lc_gdc
    ldr     r1, =.Le_gdc1
    bl      cli_eq
    EQ      1
    ldr     r0, =.Lc_dc_0
    ldr     r1, =.Le_dc_err
    bl      cli_eq
    EQ      1
    ldr     r0, =.Ln_cli
    bl      t_end
    pop     {r4, pc}
    .ltorg


/* ----------------------------------------------------------------------------
 * dyncr: mc_radio_dynamic_cr strong (>=15 dB) / weak (<7 dB) / default
 * ---------------------------------------------------------------------------- */
    .type test_dyncr, %function
    .thumb_func
test_dyncr:
    push    {r4, lr}
    bl      t_begin
    ldr     r4, =t_misc
    movs    r0, #8;  strb r0, [r4, #RCFG_OFF_SF]
    movs    r0, #6;  strb r0, [r4, #RCFG_OFF_CR]
    /* SF8 threshold -10 dB: SNR +5 dB (x4=20) -> margin 15 dB -> CR5 */
    mov     r0, r4
    movs    r1, #20
    bl      mc_radio_dynamic_cr
    EQ      5
    /* SNR +4.75 dB (x4=19) -> margin 14.75 -> default CR6 */
    mov     r0, r4
    movs    r1, #19
    bl      mc_radio_dynamic_cr
    EQ      6
    /* SNR -3 dB (x4=-12) -> margin 7 dB -> default */
    mov     r0, r4
    mvn     r1, #11
    bl      mc_radio_dynamic_cr
    EQ      6
    /* SNR -3.25 dB (x4=-13) -> margin 6.75 dB -> CR8 */
    mov     r0, r4
    mvn     r1, #12
    bl      mc_radio_dynamic_cr
    EQ      8
    /* SF12 threshold -20 dB: SNR -10 dB (x4=-40) -> margin 10 dB -> default */
    movs    r0, #12; strb r0, [r4, #RCFG_OFF_SF]
    mov     r0, r4
    mvn     r1, #39
    bl      mc_radio_dynamic_cr
    EQ      6
    ldr     r0, =.Ln_dyncr
    bl      t_end
    pop     {r4, pc}
    .ltorg


/* ----------------------------------------------------------------------------
 * MCRS v3 SUB_INFO + SUB_ACL_PAGE pagination (#31)
 * ---------------------------------------------------------------------------- */
    .type test_mcrs_info_acl_31, %function
    .thumb_func
test_mcrs_info_acl_31:
    push    {r4-r6, lr}
    bl      t_begin
    ldr     r4, =t_in
    ldr     r5, =t_out
    movs    r0, #0x70; strb r0, [r4, #0]
    movs    r0, #0x00; strb r0, [r4, #1]
    mov     r0, r4
    movs    r1, #2
    movs    r2, #255
    bl      mcrs
    EQ      25
    ldrb    r0, [r5, #2]
    EQ      3
    ldrb    r0, [r5, #4]
    EQ      MCRS_ROLE_REPEATER
    ldr     r0, [r5, #9]
    ands    r0, r0, #(MCRS_CAP_PEER_DATA | MCRS_CAP_ACL_PAGES)
    EQ      (MCRS_CAP_PEER_DATA | MCRS_CAP_ACL_PAGES)
    ldrb    r0, [r5, #13]
    EQ      11
    adds    r0, r5, #14
    ldr     r1, =.Ls_ver
    movs    r2, #11
    bl      memeq
    EQ      1
    /* Unknown sub-command -> ERR unsupported */
    movs    r0, #0x09; strb r0, [r4, #1]
    mov     r0, r4
    movs    r1, #2
    movs    r2, #255
    bl      mcrs
    EQ      2
    ldrb    r0, [r5, #0]
    EQ      RESP_CODE_ERR

    /* ACL with 25 entries: page 0 -> 21 rows, page 21 -> 4 rows, page 25 -> 0 */
    bl      mc_acl_clear
    movs    r6, #0
1:
    ldr     r0, =t_misc
    strb    r6, [r0, #0]
    movs    r1, #0xEE
    strb    r1, [r0, #1]
    strb    r1, [r0, #2]
    strb    r1, [r0, #3]
    strb    r1, [r0, #4]
    strb    r6, [r0, #5]
    and     r1, r6, #3
    bl      mc_acl_add
    EQ      1
    adds    r6, r6, #1
    cmp     r6, #25
    blo     1b

    movs    r0, #0x04; strb r0, [r4, #1]
    movs    r0, #0;    strb r0, [r4, #2]
    mov     r0, r4
    movs    r1, #3
    movs    r2, #255
    bl      mcrs
    EQ      (4 + 21 * 7)
    ldrb    r0, [r5, #2]
    EQ      25
    ldrb    r0, [r5, #3]
    EQ      21
    ldrb    r0, [r5, #(4 + 20 * 7)]  /* row 20 pub[0] */
    EQ      20
    ldrb    r0, [r5, #(4 + 20 * 7 + 6)] /* perm = 20 & 3 */
    EQ      0

    movs    r0, #21;   strb r0, [r4, #2]
    mov     r0, r4
    movs    r1, #3
    movs    r2, #255
    bl      mcrs
    EQ      (4 + 4 * 7)
    ldrb    r0, [r5, #3]
    EQ      4
    ldrb    r0, [r5, #4]
    EQ      21
    ldrb    r0, [r5, #(4 + 3 * 7)]
    EQ      24

    movs    r0, #25;   strb r0, [r4, #2]
    mov     r0, r4
    movs    r1, #3
    movs    r2, #255
    bl      mcrs
    EQ      4
    ldrb    r0, [r5, #3]
    EQ      0

    /* Small out_cap (4 + 3*7 = 25) limits page to 3 rows */
    movs    r0, #0;    strb r0, [r4, #2]
    mov     r0, r4
    movs    r1, #3
    movs    r2, #25
    bl      mcrs
    EQ      25
    ldrb    r0, [r5, #3]
    EQ      3
    ldr     r0, =.Ln_mcrs_acl
    bl      t_end
    pop     {r4-r6, pc}
    .ltorg


/* ----------------------------------------------------------------------------
 * MCRS v3 SUB_SEND_PEER_DATA (<=150 B, real ECDH + encrypt-then-MAC, ACK recorded)
 * and SUB_SYNC_PEER_DATA queue.
 * ---------------------------------------------------------------------------- */
    .type test_mcrs_peer_data, %function
    .thumb_func
test_mcrs_peer_data:
    push    {r4-r8, lr}
    bl      t_begin
    movs    r0, #0
    bl      mc_ack_table_init
    ldr     r4, =t_in
    ldr     r5, =t_out
    /* in = [70 01 attempt=0 ts(4) dstB(6) app_id=0x1234 "hello"] */
    movs    r0, #0x70; strb r0, [r4, #0]
    movs    r0, #0x01; strb r0, [r4, #1]
    movs    r0, #0;    strb r0, [r4, #2]
    ldr     r0, =1792670000
    strb    r0, [r4, #3]
    lsrs    r0, r0, #8;  strb r0, [r4, #4]
    lsrs    r0, r0, #8;  strb r0, [r4, #5]
    lsrs    r0, r0, #8;  strb r0, [r4, #6]
    adds    r0, r4, #7
    ldr     r1, =t_nodeB
    adds    r1, r1, #NODE_OFF_PUB_KEY
    movs    r2, #6
    bl      memcpy8
    movs    r0, #0x34; strb r0, [r4, #13]
    movs    r0, #0x12; strb r0, [r4, #14]
    adds    r0, r4, #15
    ldr     r1, =.Ls_hello
    movs    r2, #5
    bl      memcpy8

    mov     r0, r4
    movs    r1, #20
    movs    r2, #255
    bl      mcrs
    EQ      11
    ldrb    r0, [r5, #2]
    EQ      1
    ldr     r6, [r5, #3]            /* expected ACK (LE32, unaligned ok) */
    mov     r0, r6
    NE      0
    ldrh    r0, [r5, #7]
    EQ      4000

    /* Datagram: [dst_hash, src_hash, mac2, ct...]; peer B decrypts with ECDH(B, A) */
    ldr     r7, =g_mcrs_last_tx_buf
    ldrb    r0, [r7, #0]
    ldr     r1, =t_nodeB
    ldrb    r1, [r1, #NODE_OFF_PUB_KEY]
    subs    r0, r0, r1
    EQ      0
    ldr     r0, =g_mcrs_last_tx_len
    ldr     r8, [r0]
    mov     r0, r8
    EQ      (2 + 2 + 16)
    ldr     r0, =t_nodeB
    adds    r0, r0, #NODE_OFF_PRV_KEY
    ldr     r1, =t_nodeA
    adds    r1, r1, #NODE_OFF_PUB_KEY
    ldr     r2, =t_secret
    bl      mc_ed25519_key_exchange
    EQ      1
    ldr     r0, =t_secret
    ldr     r1, =t_tmp
    adds    r2, r7, #2
    sub     r3, r8, #2
    bl      mc_mac_then_decrypt
    EQ      16
    ldr     r7, =t_tmp
    ldrb    r0, [r7, #4]
    EQ      MC_TXT_TYPE_PEER_DATA
    ldrh    r0, [r7, #5]
    EQ      0x1234
    ldrb    r0, [r7, #7]
    EQ      5
    ldr     r0, =t_tmp
    adds    r0, r0, #8
    ldr     r1, =.Ls_hello
    movs    r2, #5
    bl      memeq
    EQ      1
    /* Expected ACK recorded in the 32-slot table */
    movs    r0, #0
    mov     r1, r6
    movs    r2, #0
    bl      mc_ack_table_match
    EQ      1

    /* Through the companion frame path too (0x70 wired) */
    ldr     r0, =t_tmp
    movs    r1, #'<'; strb r1, [r0, #0]
    movs    r1, #20;  strb r1, [r0, #1]
    movs    r1, #0;   strb r1, [r0, #2]
    adds    r0, r0, #3
    mov     r1, r4
    movs    r2, #20
    bl      memcpy8
    ldr     r0, =t_tmp
    movs    r1, #23
    bl      comp
    EQ      14
    ldrb    r0, [r5, #4]
    EQ      MCRS_SUB_SEND_PEER_DATA

    /* 150 B payload ok, 151 B rejected, app_id 0 rejected, unknown dst rejected */
    mov     r0, r4
    movs    r1, #(15 + 150)
    movs    r2, #255
    bl      mcrs
    EQ      11
    mov     r0, r4
    movs    r1, #(15 + 151)
    movs    r2, #255
    bl      mcrs
    EQ      2
    ldrb    r0, [r5, #0]
    EQ      RESP_CODE_ERR
    ldrb    r0, [r5, #1]
    EQ      2
    movs    r0, #0
    strb    r0, [r4, #13]
    strb    r0, [r4, #14]
    mov     r0, r4
    movs    r1, #20
    movs    r2, #255
    bl      mcrs
    EQ      2
    movs    r0, #0x34; strb r0, [r4, #13]
    ldrb    r0, [r4, #7]
    eor     r0, r0, #0xFF
    strb    r0, [r4, #7]
    mov     r0, r4
    movs    r1, #20
    movs    r2, #255
    bl      mcrs
    EQ      2

    /* SYNC queue: two pushed frames pop in order, then empty */
    bl      mc_mcrs_queue_reset
    ldr     r0, =.Ls_hello
    movs    r1, #5
    bl      mc_mcrs_push_peer_data
    EQ      1
    ldr     r0, =.Ls_europe
    movs    r1, #7
    bl      mc_mcrs_push_peer_data
    EQ      1
    movs    r0, #0x70; strb r0, [r4, #0]
    movs    r0, #0x02; strb r0, [r4, #1]
    mov     r0, r4
    movs    r1, #2
    movs    r2, #255
    bl      mcrs
    EQ      5
    mov     r0, r5
    ldr     r1, =.Ls_hello
    movs    r2, #5
    bl      memeq
    EQ      1
    mov     r0, r4
    movs    r1, #2
    movs    r2, #255
    bl      mcrs
    EQ      7
    mov     r0, r4
    movs    r1, #2
    movs    r2, #255
    bl      mcrs
    EQ      2
    ldrb    r0, [r5, #1]
    EQ      MCRS_SUB_SYNC_PEER_DATA
    ldr     r0, =.Ln_mcrs_pd
    bl      t_end
    pop     {r4-r8, pc}
    .ltorg


/* ----------------------------------------------------------------------------
 * 32-slot expected ACK table (8 primary + 24 overflow, dev.23)
 * ---------------------------------------------------------------------------- */
    .type test_ack_table_32, %function
    .thumb_func
test_ack_table_32:
    push    {r4-r5, lr}
    sub     sp, sp, #8
    bl      t_begin
    movs    r0, #0
    bl      mc_ack_table_init
    /* 32 acks all retained */
    movs    r4, #0
1:
    movs    r0, #0
    add     r1, r4, #0x1000
    add     r2, r4, #100
    movs    r3, #0
    bl      mc_ack_table_add
    adds    r4, r4, #1
    cmp     r4, #32
    blo     1b
    movs    r4, #0
2:
    movs    r0, #0
    add     r1, r4, #0x1000
    mov     r2, sp
    bl      mc_ack_table_match
    EQ      1
    ldr     r0, [sp, #0]
    subs    r0, r0, r4
    EQ      100
    adds    r4, r4, #1
    cmp     r4, #32
    blo     2b
    /* consumed: second match misses */
    movs    r0, #0
    movw    r1, #0x1005
    movs    r2, #0
    bl      mc_ack_table_match
    EQ      0
    /* 33 acks: the oldest is evicted, the other 32 match */
    movs    r0, #0
    bl      mc_ack_table_init
    movs    r4, #0
3:
    movs    r0, #0
    add     r1, r4, #0x2000
    mov     r2, r4
    movs    r3, #0
    bl      mc_ack_table_add
    adds    r4, r4, #1
    cmp     r4, #33
    blo     3b
    movs    r0, #0
    movw    r1, #0x2000
    movs    r2, #0
    bl      mc_ack_table_match
    EQ      0
    movs    r4, #1
4:
    movs    r0, #0
    add     r1, r4, #0x2000
    movs    r2, #0
    bl      mc_ack_table_match
    EQ      1
    adds    r4, r4, #1
    cmp     r4, #33
    blo     4b
    add     sp, sp, #8
    ldr     r0, =.Ln_ack
    bl      t_end
    pop     {r4-r5, pc}
    .ltorg


/* ----------------------------------------------------------------------------
 * flood.guard: 32-pkt PEER_DATA dedup, 20 s PATH+ACK window, <=2-hop/180 s guard
 * ---------------------------------------------------------------------------- */
/* fg(r0=mode, r1=now, r2=arg1, r3=arg2) */
    .type fg, %function
    .thumb_func
fg:
    push    {r4, lr}
    sub     sp, sp, #8
    str     r3, [sp, #0]
    mov     r3, r2
    mov     r2, r1
    mov     r1, r0
    ldr     r0, =t_fg
    bl      mc_flood_guard_check
    add     sp, sp, #8
    pop     {r4, pc}

    .type test_flood_guard, %function
    .thumb_func
test_flood_guard:
    push    {r4-r6, lr}
    bl      t_begin
    ldr     r0, =t_fg
    movw    r1, #FG_STRUCT_SIZE
    bl      memzero
    ldr     r4, =t_tmp
    /* datagram key: sender6 | ts4 | app_id2 | payload "hello" */
    mov     r0, r4
    movs    r1, #17
    movs    r2, #0x42
    bl      memset8
    adds    r0, r4, #12
    ldr     r1, =.Ls_hello
    movs    r2, #5
    bl      memcpy8
    movs    r0, #0
    movw    r1, #1000
    mov     r2, r4
    movs    r3, #17
    bl      fg
    EQ      0
    movs    r0, #0
    movw    r1, #1001
    mov     r2, r4
    movs    r3, #17
    bl      fg
    EQ      1                       /* duplicate */
    /* 32 other datagrams push the first one out of the 32-entry window */
    movs    r5, #0
1:
    strb    r5, [r4, #6]            /* vary ts */
    movs    r0, #1
    strb    r0, [r4, #7]
    movs    r0, #0
    movw    r1, #1002
    mov     r2, r4
    movs    r3, #17
    bl      fg
    EQ      0
    adds    r5, r5, #1
    cmp     r5, #32
    blo     1b
    movs    r0, #0x42
    strb    r0, [r4, #6]
    strb    r0, [r4, #7]
    movs    r0, #0
    movw    r1, #1003
    mov     r2, r4
    movs    r3, #17
    bl      fg
    EQ      0                       /* evicted -> new again */
    /* different payload, same header -> new */
    movs    r0, #'X'
    strb    r0, [r4, #12]
    movs    r0, #0
    movw    r1, #1004
    mov     r2, r4
    movs    r3, #17
    bl      fg
    EQ      0

    /* PATH+ACK 20 s cooldown per peer */
    ldr     r5, =.Lv_peer6
    movs    r0, #1
    ldr     r1, =50000
    mov     r2, r5
    movs    r3, #0
    bl      fg
    EQ      0                       /* allow flood */
    movs    r0, #1
    ldr     r1, =69999
    mov     r2, r5
    movs    r3, #0
    bl      fg
    EQ      1                       /* within 20 s */
    movs    r0, #1
    ldr     r1, =70000
    mov     r2, r5
    movs    r3, #0
    bl      fg
    EQ      0                       /* window elapsed */

    /* Short-route guard: confirmed 2-hop path at t=100000 */
    movs    r0, #2
    ldr     r1, =100000
    mov     r2, r5
    movs    r3, #2
    bl      fg
    movs    r0, #3
    ldr     r1, =150000
    mov     r2, r5
    movs    r3, #5
    bl      fg
    EQ      1                       /* keep the shorter route */
    movs    r0, #3
    ldr     r1, =150000
    mov     r2, r5
    movs    r3, #3
    bl      fg
    EQ      0                       /* old+1 is fine */
    movs    r0, #3
    ldr     r1, =280001
    mov     r2, r5
    movs    r3, #5
    bl      fg
    EQ      0                       /* 180 s expired */
    /* a 3-hop confirmed route is not protected */
    movs    r0, #2
    ldr     r1, =300000
    mov     r2, r5
    movs    r3, #3
    bl      fg
    movs    r0, #3
    ldr     r1, =300100
    mov     r2, r5
    movs    r3, #6
    bl      fg
    EQ      0
    ldr     r0, =.Ln_fg
    bl      t_end
    pop     {r4-r6, pc}
    .ltorg


/* ----------------------------------------------------------------------------
 * Password brute-force throttle: 10 bad / 10 min (monotonic clock)
 * ---------------------------------------------------------------------------- */
    .type test_pass_throttle, %function
    .thumb_func
test_pass_throttle:
    push    {r4-r5, lr}
    bl      t_begin
    ldr     r4, =t_nodeA
    movs    r0, #0
    str     r0, [r4, #NODE_OFF_PASS_FAILS]
    movs    r5, #0
1:
    mov     r0, r4
    movw    r1, #5000
    add     r1, r1, r5
    movs    r2, #1
    bl      mc_pass_throttle_check
    EQ      1
    adds    r5, r5, #1
    cmp     r5, #10
    blo     1b
    mov     r0, r4
    ldr     r1, =60000
    movs    r2, #0
    bl      mc_pass_throttle_check
    EQ      0                       /* locked: even a correct password */
    mov     r0, r4
    ldr     r1, =604999
    movs    r2, #1
    bl      mc_pass_throttle_check
    EQ      0
    mov     r0, r4
    ldr     r1, =605000
    movs    r2, #0
    bl      mc_pass_throttle_check
    EQ      1                       /* 10 min after the first failure */
    ldr     r0, [r4, #NODE_OFF_PASS_FAILS]
    EQ      0
    ldr     r0, =.Ln_pass
    bl      t_end
    pop     {r4-r5, pc}
    .ltorg


/* ----------------------------------------------------------------------------
 * Shared Repeater + Room Server duty-cycle budget (#23/#28, airtime_factor 1..99)
 * ---------------------------------------------------------------------------- */
    .type test_dutycycle_23_28, %function
    .thumb_func
test_dutycycle_23_28:
    push    {r4, lr}
    bl      t_begin
    ldr     r4, =t_duty
    mov     r0, r4
    movs    r1, #16
    bl      memzero
    /* af = 99 (1 %): budget 36000 ms per hour. Repeater burns it all. */
    mov     r0, r4
    movs    r1, #0
    ldr     r2, =36000
    movs    r3, #99
    bl      mc_dutycycle_allow
    EQ      0
    /* Room Server shares the same bucket: must wait (100 - 0) * 100 = 10000 ms */
    mov     r0, r4
    movs    r1, #0
    movs    r2, #50
    movs    r3, #99
    bl      mc_dutycycle_allow
    EQ      10000
    mov     r0, r4
    movw    r1, #9999
    movs    r2, #50
    movs    r3, #99
    bl      mc_dutycycle_allow
    NE      0
    mov     r0, r4
    movw    r1, #10000
    movs    r2, #50
    movs    r3, #99
    bl      mc_dutycycle_allow
    EQ      0
    /* af = 0 (100 %): capacity 3600000, after a long idle any TX allowed */
    mov     r0, r4
    ldr     r1, =4000000
    ldr     r2, =100000
    movs    r3, #0
    bl      mc_dutycycle_allow
    EQ      0
    /* factor > 99 is clamped to 99 (never a zero budget) */
    mov     r0, r4
    movs    r1, #16
    bl      memzero
    mov     r0, r4
    movs    r1, #0
    movs    r2, #10
    movs    r3, #250
    bl      mc_dutycycle_allow
    EQ      0
    ldr     r0, [r4, #8]
    EQ      99
    ldr     r0, =.Ln_duty
    bl      t_end
    pop     {r4, pc}
    .ltorg


/* ============================================================================
 * Remaining suites (regions, room, timesync, bridge, uplink, storage, LFS,
 * crash, noise, LPP, sensors, GPS, UI) — see test_rest_entry below.
 * ============================================================================ */
    .type test_rest_entry, %function
    .thumb_func
test_rest_entry:
    push    {r4, lr}
    bl      test_regions
    bl      test_room_server
    bl      test_timesync
    bl      test_bridge
    bl      test_uplink
    bl      test_rest2_entry
    pop     {r4, pc}


/* ----------------------------------------------------------------------------
 * Regions: SHA-256 transport codes (#Europe 0xA347, #Russia 0x4068) + filter
 * ---------------------------------------------------------------------------- */
    .type test_regions, %function
    .thumb_func
test_regions:
    push    {r4-r5, lr}
    bl      t_begin
    ldr     r0, =.Ls_europe
    movs    r1, #7
    bl      mc_region_transport_code
    EQ      0xA347
    ldr     r0, =.Ls_europe + 1
    movs    r1, #6
    bl      mc_region_transport_code
    EQ      0xA347
    ldr     r0, =.Ls_russia
    movs    r1, #7
    bl      mc_region_transport_code
    EQ      0x4068
    ldr     r0, =.Ls_russia + 1
    movs    r1, #6
    bl      mc_region_transport_code
    EQ      0x4068

    /* Table: #Europe allowed, #Russia DENY_FLOOD, wildcard allowed */
    ldr     r4, =t_rtbl
    mov     r0, r4
    movs    r1, #136
    bl      memzero
    movs    r0, #2
    str     r0, [r4, #0]
    movw    r0, #0xA347
    strh    r0, [r4, #8]
    movw    r0, #0x4068
    strh    r0, [r4, #16]
    movs    r0, #1
    strb    r0, [r4, #18]
    ldr     r5, =t_pkt
    mov     r0, r5
    movw    r1, #PKT_STRUCT_SIZE
    bl      memzero
    movs    r0, #((MC_PT_GRP_TXT << 2) | MC_ROUTE_TRANSPORT_FLOOD)
    strb    r0, [r5, #PKT_OFF_HEADER]
    movw    r0, #0xA347
    strh    r0, [r5, #PKT_OFF_TC0]
    mov     r0, r4
    mov     r1, r5
    bl      mc_region_filter_check
    EQ      1
    movw    r0, #0x4068
    strh    r0, [r5, #PKT_OFF_TC0]
    mov     r0, r4
    mov     r1, r5
    bl      mc_region_filter_check
    EQ      0
    movw    r0, #0x1111
    strh    r0, [r5, #PKT_OFF_TC0]
    mov     r0, r4
    mov     r1, r5
    bl      mc_region_filter_check
    EQ      0                       /* unknown scope not repeated */
    movs    r0, #((MC_PT_GRP_TXT << 2) | MC_ROUTE_FLOOD)
    strb    r0, [r5, #PKT_OFF_HEADER]
    mov     r0, r4
    mov     r1, r5
    bl      mc_region_filter_check
    EQ      1                       /* wildcard flood allowed */
    movs    r0, #1
    str     r0, [r4, #4]
    mov     r0, r4
    mov     r1, r5
    bl      mc_region_filter_check
    EQ      0                       /* wildcard denied */
    ldr     r0, =.Ln_regions
    bl      t_end
    pop     {r4-r5, pc}
    .ltorg


/* ----------------------------------------------------------------------------
 * Room Server: subscribers, post ring, push + ACK, room CLI
 * ---------------------------------------------------------------------------- */
    .type test_room_server, %function
    .thumb_func
test_room_server:
    push    {r4-r7, lr}
    sub     sp, sp, #12
    bl      t_begin
    ldr     r4, =t_room
    mov     r0, r4
    movw    r1, #ROOM_STRUCT_SIZE
    bl      memzero
    mov     r0, r4
    ldr     r1, =t_nodeA + NODE_OFF_PUB_KEY
    movs    r2, #1
    bl      mc_room_add_sub
    EQ      1
    mov     r0, r4
    ldr     r1, =t_nodeB + NODE_OFF_PUB_KEY
    movs    r2, #2
    bl      mc_room_add_sub
    EQ      1
    ldr     r0, [r4, #ROOM_OFF_SUB_COUNT]
    EQ      2

    /* Post by A at ts T: pushed to B only */
    movs    r0, #6
    str     r0, [sp, #0]
    mov     r0, r4
    ldr     r1, =t_nodeA + NODE_OFF_PUB_KEY
    ldr     r2, =1792670000
    ldr     r3, =.Ls_hi_all
    bl      mc_room_handle_post
    EQ      1
    ldr     r0, [r4, #ROOM_OFF_POST_COUNT]
    EQ      1
    ldr     r0, [r4, #ROOM_OFF_PUSH_COUNT]
    EQ      1
    ldr     r0, [r4, #(ROOM_OFF_SUBS + 36)]
    EQ      0                       /* author not pushed */
    ldr     r0, =t_room + ROOM_OFF_POSTS + 12
    ldr     r1, =.Ls_hi_all
    movs    r2, #7
    bl      memeq
    EQ      1

    /* Expected ACK = SHA-256(ts | 0x08 | authorA[0..3] | text | B.pub)[0..3] */
    ldr     r5, =t_tmp
    ldr     r0, =1792670000
    str     r0, [r5, #0]
    movs    r0, #8
    strb    r0, [r5, #4]
    adds    r0, r5, #5
    ldr     r1, =t_nodeA + NODE_OFF_PUB_KEY
    movs    r2, #4
    bl      memcpy8
    adds    r0, r5, #9
    ldr     r1, =.Ls_hi_all
    movs    r2, #6
    bl      memcpy8
    adds    r0, r5, #15
    ldr     r1, =t_nodeB + NODE_OFF_PUB_KEY
    movs    r2, #32
    bl      memcpy8
    mov     r0, r5
    movs    r1, #47
    ldr     r2, =t_misc
    bl      mc_sha256
    ldr     r6, =t_misc
    ldr     r6, [r6]
    mov     r0, r4
    eor     r1, r6, #0x01000000
    bl      mc_room_ack_push
    EQ      0                       /* wrong ack */
    mov     r0, r4
    mov     r1, r6
    bl      mc_room_ack_push
    EQ      1
    ldr     r0, [r4, #(ROOM_OFF_SUBS + ROOM_SUB_STRIDE + 32)]
    EQ      1792670000              /* B sync_since advanced */
    mov     r0, r4
    mov     r1, r6
    bl      mc_room_ack_push
    EQ      0                       /* consumed */

    /* Room CLI */
    ldr     r7, =t_out
    str     r7, [sp, #0]
    movs    r0, #64
    str     r0, [sp, #4]
    mov     r0, r4
    ldr     r1, =1792670100
    ldr     r2, =.Lc_room_post
    movs    r3, #15
    bl      mc_room_cli
    ldr     r1, =.Ls_ok
    bl      out_eq
    EQ      1
    ldr     r0, [r4, #ROOM_OFF_POST_COUNT]
    EQ      2
    mov     r0, r4
    ldr     r1, =1792670100
    ldr     r2, =.Lc_room_post
    movs    r3, #10
    bl      mc_room_cli
    ldr     r1, =.Le_room_empty
    bl      out_eq
    EQ      1
    mov     r0, r4
    movs    r1, #0
    ldr     r2, =.Lc_room_rep
    movs    r3, #13
    bl      mc_room_cli
    ldr     r1, =.Le_room_rep
    bl      out_eq
    EQ      1
    mov     r0, r4
    movs    r1, #0
    ldr     r2, =.Lc_room_role
    movs    r3, #8
    bl      mc_room_cli
    ldr     r1, =.Le_room_role
    bl      out_eq
    EQ      1
    mov     r0, r4
    movs    r1, #0
    ldr     r2, =.Lc_room_nbr
    movs    r3, #9
    bl      mc_room_cli
    ldr     r1, =.Le_room_nbr
    bl      out_eq
    EQ      1
    mov     r0, r4
    movs    r1, #0
    ldr     r2, =.Ls_ver
    movs    r3, #3
    bl      mc_room_cli
    EQ      0                       /* not a room command */
    add     sp, sp, #12
    ldr     r0, =.Ln_room
    bl      t_end
    pop     {r4-r7, pc}
    .ltorg


/* ----------------------------------------------------------------------------
 * Signed TimeSync ("meshcore-time/1" Ed25519 + key_id + beacon fwd-only + RTT)
 * ---------------------------------------------------------------------------- */
/* build_token(r0=ms_lo, r1=ms_hi, r2=nonce8): fill t_tok and sign with t_kprv/t_kpub */
    .type build_token, %function
    .thumb_func
build_token:
    push    {r4-r6, lr}
    sub     sp, sp, #8
    ldr     r4, =t_tok
    mov     r5, r0
    mov     r6, r1
    movs    r3, #TIME_TOKEN_VERSION
    strb    r3, [r4, #0]
    adds    r0, r4, #9
    mov     r1, r2
    movs    r2, #8
    bl      memcpy8
    /* unix_ms LE64 at [1..8] */
    strb    r5, [r4, #1]
    lsrs    r0, r5, #8;  strb r0, [r4, #2]
    lsrs    r0, r5, #16; strb r0, [r4, #3]
    lsrs    r0, r5, #24; strb r0, [r4, #4]
    strb    r6, [r4, #5]
    lsrs    r0, r6, #8;  strb r0, [r4, #6]
    lsrs    r0, r6, #16; strb r0, [r4, #7]
    lsrs    r0, r6, #24; strb r0, [r4, #8]
    /* key_id = SHA-256(pub)[0..3] */
    ldr     r0, =t_kpub
    movs    r1, #32
    ldr     r2, =t_misc
    bl      mc_sha256
    adds    r0, r4, #17
    ldr     r1, =t_misc
    movs    r2, #4
    bl      memcpy8
    bl      sign_token
    add     sp, sp, #8
    pop     {r4-r6, pc}

/* sign_token(): re-sign t_tok[21..84] over "meshcore-time/1" || tok[0..16] */
    .type sign_token, %function
    .thumb_func
sign_token:
    push    {r4, lr}
    sub     sp, sp, #8
    ldr     r0, =t_misc
    ldr     r1, =.Ls_ts_ctx
    movs    r2, #15
    bl      memcpy8
    ldr     r0, =t_misc + 15
    ldr     r1, =t_tok
    movs    r2, #17
    bl      memcpy8
    ldr     r0, =t_tok + 21
    str     r0, [sp, #0]
    ldr     r0, =t_kprv
    ldr     r1, =t_kpub
    ldr     r2, =t_misc
    movs    r3, #32
    bl      mc_ed25519_sign
    add     sp, sp, #8
    pop     {r4, pc}

/* ts_apply(r0=nonce_or_null, r1=rtt) -> mc_timesync_apply(t_u64, t_tok, t_kpub, nonce, rtt) */
    .type ts_apply, %function
    .thumb_func
ts_apply:
    push    {r4, lr}
    sub     sp, sp, #8
    str     r1, [sp, #0]
    mov     r3, r0
    ldr     r0, =t_u64
    ldr     r1, =t_tok
    ldr     r2, =t_kpub
    bl      mc_timesync_apply
    add     sp, sp, #8
    pop     {r4, pc}

/* set_u64(r0=lo, r1=hi) */
    .type set_u64, %function
    .thumb_func
set_u64:
    ldr     r2, =t_u64
    str     r0, [r2, #0]
    str     r1, [r2, #4]
    bx      lr
    .ltorg

.equ TS_MS_LO, 0x637563FB           /* 1792670000123 ms = 0x1A1_637563FB */
.equ TS_MS_HI, 0x1A1

    .type test_timesync, %function
    .thumb_func
test_timesync:
    push    {r4-r6, lr}
    bl      t_begin
    ldr     r0, =.Lv_seed_b
    ldr     r1, =t_kprv
    ldr     r2, =t_kpub
    bl      mc_ed25519_from_seed
    ldr     r0, =TS_MS_LO
    ldr     r1, =TS_MS_HI
    ldr     r2, =.Lv_nonce
    bl      build_token

    /* Valid with nonce, valid as beacon (NULL nonce), timestamp extracted */
    ldr     r0, =t_tok
    ldr     r1, =t_kpub
    ldr     r2, =.Lv_nonce
    ldr     r3, =t_u64
    bl      mc_timesync_verify_token
    EQ      1
    ldr     r4, =t_u64
    ldr     r0, [r4, #0]
    EQ      TS_MS_LO
    ldr     r0, [r4, #4]
    EQ      TS_MS_HI
    ldr     r0, =t_tok
    ldr     r1, =t_kpub
    movs    r2, #0
    movs    r3, #0
    bl      mc_timesync_verify_token
    EQ      1
    /* Wrong nonce */
    ldr     r0, =t_tok
    ldr     r1, =t_kpub
    ldr     r2, =.Lv_nonce + 1
    movs    r3, #0
    bl      mc_timesync_verify_token
    EQ      0
    /* Wrong server key (key_id mismatch + signature) */
    ldr     r0, =t_tok
    ldr     r1, =t_nodeA + NODE_OFF_PUB_KEY
    movs    r2, #0
    movs    r3, #0
    bl      mc_timesync_verify_token
    EQ      0
    /* Tampered signature byte */
    ldr     r4, =t_tok
    ldrb    r0, [r4, #40]
    eor     r0, r0, #0x10
    strb    r0, [r4, #40]
    mov     r0, r4
    ldr     r1, =t_kpub
    movs    r2, #0
    movs    r3, #0
    bl      mc_timesync_verify_token
    EQ      0
    /* Bad key_id even though correctly signed */
    ldrb    r0, [r4, #17]
    eor     r0, r0, #0xFF
    strb    r0, [r4, #17]
    bl      sign_token
    mov     r0, r4
    ldr     r1, =t_kpub
    movs    r2, #0
    movs    r3, #0
    bl      mc_timesync_verify_token
    EQ      0
    /* Tampered timestamp (signature no longer matches) */
    ldr     r0, =TS_MS_LO
    ldr     r1, =TS_MS_HI
    ldr     r2, =.Lv_nonce
    bl      build_token
    ldrb    r0, [r4, #1]
    adds    r0, r0, #1
    strb    r0, [r4, #1]
    mov     r0, r4
    ldr     r1, =t_kpub
    movs    r2, #0
    movs    r3, #0
    bl      mc_timesync_verify_token
    EQ      0

    /* Beacon forward-only: clock ahead -> rejected; behind -> stepped forward */
    ldr     r0, =TS_MS_LO
    ldr     r1, =TS_MS_HI
    ldr     r2, =.Lv_nonce
    bl      build_token
    ldr     r0, =TS_MS_LO + 1000
    ldr     r1, =TS_MS_HI
    bl      set_u64
    movs    r0, #0
    movs    r1, #0
    bl      ts_apply
    EQ      0
    ldr     r0, =TS_MS_LO - 1000
    ldr     r1, =TS_MS_HI
    bl      set_u64
    movs    r0, #0
    movs    r1, #0
    bl      ts_apply
    EQ      1
    ldr     r4, =t_u64
    ldr     r0, [r4, #0]
    EQ      TS_MS_LO
    movs    r0, #0
    movs    r1, #0
    bl      ts_apply
    EQ      0                       /* equal is not forward */

    /* Nonce request: RTT > 30 s rejected; RTT <= 30 s may step back (+RTT/2) */
    ldr     r0, =TS_MS_LO + 999999
    ldr     r1, =TS_MS_HI
    bl      set_u64
    ldr     r0, =.Lv_nonce
    movw    r1, #30001
    bl      ts_apply
    EQ      0
    ldr     r0, =.Lv_nonce
    movw    r1, #30000
    bl      ts_apply
    EQ      1
    ldr     r0, [r4, #0]
    EQ      TS_MS_LO + 15000
    ldr     r0, [r4, #4]
    EQ      TS_MS_HI
    ldr     r0, =.Ln_ts
    bl      t_end
    pop     {r4-r6, pc}
    .ltorg


/* ----------------------------------------------------------------------------
 * ESP-NOW Bridge: Fletcher-16, LVSITANOS XOR, anti-loop dedup, tamper reject
 * ---------------------------------------------------------------------------- */
/* br_unwrap(r0=seen, r1=secret, r2=slen, r3=frame_len) -> unwrap(t_out frame -> t_pkt2) */
    .type br_unwrap, %function
    .thumb_func
br_unwrap:
    push    {r4, lr}
    sub     sp, sp, #8
    str     r3, [sp, #0]
    ldr     r3, =t_pkt2
    str     r3, [sp, #4]
    ldr     r3, =t_out
    bl      mc_bridge_unwrap
    add     sp, sp, #8
    pop     {r4, pc}

    .type test_bridge, %function
    .thumb_func
test_bridge:
    push    {r4-r6, lr}
    sub     sp, sp, #8
    bl      t_begin
    ldr     r0, =.Ls_abcde
    movs    r1, #5
    bl      mc_fletcher16
    EQ      0xC8F0

    ldr     r0, =t_seen
    movw    r1, #SEEN_STRUCT_SIZE
    bl      memzero
    ldr     r0, =t_seen2
    movw    r1, #SEEN_STRUCT_SIZE
    bl      memzero
    movs    r0, #2
    movs    r1, #0x31
    bl      mk_flood
    ldr     r4, =t_pkt
    movs    r0, #5
    strh    r0, [r4, #PKT_OFF_PAYLOAD_LEN]
    add     r0, r4, #PKT_OFF_PAYLOAD
    ldr     r1, =.Ls_hello
    movs    r2, #5
    bl      memcpy8

    ldr     r0, =t_out
    str     r0, [sp, #0]
    ldr     r0, =t_seen
    ldr     r1, =.Ls_lvsitanos
    movs    r2, #9
    mov     r3, r4
    bl      mc_bridge_wrap
    EQ      (4 + 2 + 2 + 5)
    mov     r5, r0
    ldr     r6, =t_out
    ldrb    r0, [r6, #0]
    EQ      0xC0
    ldrb    r0, [r6, #1]
    EQ      0x3E
    /* Wrapping the same packet again is suppressed (anti-loop) */
    ldr     r0, =t_tmp
    str     r0, [sp, #0]
    ldr     r0, =t_seen
    ldr     r1, =.Ls_lvsitanos
    movs    r2, #9
    mov     r3, r4
    bl      mc_bridge_wrap
    EQ      -1

    /* Receive side: valid once, then deduplicated */
    ldr     r0, =t_seen2
    ldr     r1, =.Ls_lvsitanos
    movs    r2, #9
    mov     r3, r5
    bl      br_unwrap
    EQ      1
    ldr     r0, =t_pkt2 + PKT_OFF_PAYLOAD
    ldr     r1, =.Ls_hello
    movs    r2, #5
    bl      memeq
    EQ      1
    ldr     r0, =t_pkt2
    ldrb    r0, [r0, #PKT_OFF_PATH_LEN]
    EQ      2
    ldr     r0, =t_seen2
    ldr     r1, =.Ls_lvsitanos
    movs    r2, #9
    mov     r3, r5
    bl      br_unwrap
    EQ      0
    /* NULL secret defaults to LVSITANOS */
    movs    r0, #0
    movs    r1, #0
    movs    r2, #0
    mov     r3, r5
    bl      br_unwrap
    EQ      1
    /* Wrong secret */
    movs    r0, #0
    ldr     r1, =.Ls_wrong_secret
    movs    r2, #9
    mov     r3, r5
    bl      br_unwrap
    EQ      0
    /* Tampered byte */
    ldrb    r0, [r6, #8]
    eor     r0, r0, #0x04
    strb    r0, [r6, #8]
    movs    r0, #0
    ldr     r1, =.Ls_lvsitanos
    movs    r2, #9
    mov     r3, r5
    bl      br_unwrap
    EQ      0
    /* Bad magic */
    ldrb    r0, [r6, #8]
    eor     r0, r0, #0x04
    strb    r0, [r6, #8]
    movs    r0, #0xC1
    strb    r0, [r6, #0]
    movs    r0, #0
    ldr     r1, =.Ls_lvsitanos
    movs    r2, #9
    mov     r3, r5
    bl      br_unwrap
    EQ      0
    add     sp, sp, #8
    ldr     r0, =.Ln_bridge
    bl      t_end
    pop     {r4-r6, pc}
    .ltorg


/* ----------------------------------------------------------------------------
 * Uplink: MQTT 3.1.1 CONNECT/PUBLISH, RFC 6455 masked frames, Ed25519 JWT
 * ---------------------------------------------------------------------------- */
/* hexdec(r0=src hex, r1=n_bytes, r2=dst) -> 1 ok / 0 bad digit */
    .type hexdec, %function
    .thumb_func
hexdec:
    push    {r4-r6, lr}
1:
    cbz     r1, 3f
    movs    r6, #0
    movs    r5, #2
2:
    ldrb    r3, [r0], #1
    subs    r4, r3, #'0'
    cmp     r4, #9
    bls     4f
    subs    r4, r3, #'A'
    cmp     r4, #5
    bhi     5f
    adds    r4, r4, #10
4:
    orr     r6, r4, r6, lsl #4
    subs    r5, r5, #1
    bne     2b
    strb    r6, [r2], #1
    subs    r1, r1, #1
    b       1b
3:
    movs    r0, #1
    pop     {r4-r6, pc}
5:
    movs    r0, #0
    pop     {r4-r6, pc}

    .type test_uplink, %function
    .thumb_func
test_uplink:
    push    {r4-r6, lr}
    sub     sp, sp, #8
    bl      t_begin
    ldr     r4, =t_out
    /* CONNECT("mqtt_x", "meshcore", "meshcore", 30) */
    str     r4, [sp, #0]
    movs    r0, #255
    str     r0, [sp, #4]
    ldr     r0, =.Ls_mqtt_x
    ldr     r1, =.Ls_meshcore
    ldr     r2, =.Ls_meshcore
    movs    r3, #30
    bl      mc_mqtt_encode_connect
    EQ      40
    mov     r0, r4
    ldr     r1, =.Lv_mqtt_conn
    movs    r2, #20
    bl      memeq
    EQ      1
    ldrb    r0, [r4, #39]
    EQ      'e'
    /* PUBLISH("a/b", "hi", qos1, retain, id 7) */
    str     r4, [sp, #0]
    movs    r0, #255
    str     r0, [sp, #4]
    ldr     r0, =.Ls_a_b
    ldr     r1, =.Ls_hi
    movs    r2, #2
    ldr     r3, =(1 | 4 | (7 << 16))
    bl      mc_mqtt_encode_publish
    EQ      11
    mov     r0, r4
    ldr     r1, =.Lv_mqtt_pub
    movs    r2, #11
    bl      memeq
    EQ      1
    /* 200-byte payload -> remaining length 203 = CB 01 */
    ldr     r0, =t_tmp
    movs    r1, #200
    bl      memzero
    ldr     r5, =t_big
    str     r5, [sp, #0]
    movw    r0, #1000
    str     r0, [sp, #4]
    ldr     r0, =.Ls_t
    ldr     r1, =t_tmp
    movs    r2, #200
    movs    r3, #0
    bl      mc_mqtt_encode_publish
    EQ      206
    ldrb    r0, [r5, #0]
    EQ      0x30
    ldrb    r0, [r5, #1]
    EQ      0xCB
    ldrb    r0, [r5, #2]
    EQ      0x01
    /* Buffer too small -> 0 */
    str     r4, [sp, #0]
    movs    r0, #10
    str     r0, [sp, #4]
    ldr     r0, =.Ls_a_b
    ldr     r1, =.Ls_hi
    movs    r2, #2
    ldr     r3, =(1 | 4 | (7 << 16))
    bl      mc_mqtt_encode_publish
    EQ      0

    /* WebSocket: RFC 6455 example "Hello" masked 37 fa 21 3d */
    str     r4, [sp, #0]
    movs    r0, #255
    str     r0, [sp, #4]
    movs    r0, #1
    ldr     r1, =.Ls_Hello
    movs    r2, #5
    ldr     r3, =.Lv_ws_mask
    bl      mc_ws_frame_encode
    EQ      11
    mov     r0, r4
    ldr     r1, =.Lv_ws_hello
    movs    r2, #11
    bl      memeq
    EQ      1
    /* 300-byte binary -> 16-bit length form 82 FE 01 2C */
    str     r5, [sp, #0]
    movw    r0, #1000
    str     r0, [sp, #4]
    movs    r0, #2
    ldr     r1, =t_tmp
    movw    r2, #300
    ldr     r3, =.Lv_zero4
    bl      mc_ws_frame_encode
    EQ      308
    ldr     r0, [r5, #0]
    EQ      0x2C01FE82

    /* JWT: seed [9]*32, aud agent.ommesh.ru, iat 1792670000 */
    ldr     r0, =.Lv_seed9
    ldr     r1, =t_kprv
    ldr     r2, =t_kpub
    bl      mc_ed25519_from_seed
    ldr     r0, =t_kpub
    ldr     r0, [r0]
    EQ      0x382417FD              /* pub = fd172438... */
    str     r5, [sp, #0]
    movw    r0, #1000
    str     r0, [sp, #4]
    ldr     r0, =t_kprv
    ldr     r1, =t_kpub
    ldr     r2, =.Ls_aud
    ldr     r3, =1792670000
    bl      mc_jwt_build_ed25519
    EQ      (39 + 1 + 184 + 1 + 128)
    mov     r0, r5
    ldr     r1, =.Le_jwt_hdr_payload
    movs    r2, #(39 + 1 + 184 + 1)
    bl      memeq
    EQ      1
    /* Signature (uppercase hex) verifies over "header.payload" */
    add     r0, r5, #(39 + 1 + 184 + 1)
    movs    r1, #64
    ldr     r2, =t_tmp
    bl      hexdec
    EQ      1
    ldr     r0, =t_kpub
    mov     r1, r5
    movs    r2, #(39 + 1 + 184)
    ldr     r3, =t_tmp
    bl      mc_ed25519_verify
    EQ      1
    add     sp, sp, #8
    ldr     r0, =.Ln_uplink
    bl      t_end
    pop     {r4-r6, pc}
    .ltorg


/* ============================================================================
 * Part 3 suites (storage, LFS, crash, noise, LPP, sensors, GPS, UI)
 * ============================================================================ */
    .type test_rest2_entry, %function
    .thumb_func
test_rest2_entry:
    push    {r4, lr}
    bl      test_log_storage
    bl      test_pair_59
    bl      test_rescue_61_62
    bl      test_lfs_upstream
    bl      test_crash_log
    bl      test_noise_floor
    bl      test_rest3_entry
    pop     {r4, pc}


/* ----------------------------------------------------------------------------
 * Power-fail-safe ring log: #54 LOG_MAGIC last, #55 latest protected, #51
 * ambiguous commit, #26/#33 nWRITE <= 2 + torn header skip, no wipe on read error
 * ---------------------------------------------------------------------------- */
/* log_append(r0=data, r1=len) -> mc_log_append_safe(t_flops_log, t_logst, data, len) */
    .type log_append, %function
    .thumb_func
log_append:
    push    {r4, lr}
    mov     r2, r0
    mov     r3, r1
    ldr     r0, =t_flops_log
    ldr     r1, =t_logst
    bl      mc_log_append_safe
    pop     {r4, pc}

/* log_latest_is(r0=expected, r1=len) -> 1 if newest snapshot == expected */
    .type log_latest_is, %function
    .thumb_func
log_latest_is:
    push    {r4-r5, lr}
    mov     r4, r0
    mov     r5, r1
    ldr     r0, =t_flops_log
    ldr     r1, =t_tmp
    movs    r2, #255
    bl      mc_log_read_latest
    cmp     r0, r5
    bne     1f
    ldr     r0, =t_tmp
    mov     r1, r4
    mov     r2, r5
    bl      memeq
    pop     {r4-r5, pc}
1:
    movs    r0, #0
    pop     {r4-r5, pc}

    .type test_log_storage, %function
    .thumb_func
test_log_storage:
    push    {r4-r6, lr}
    bl      t_begin
    bl      fl_reset
    ldr     r0, =t_logst
    movs    r1, #32
    bl      memzero
    ldr     r0, =t_flops_log
    ldr     r1, =t_tmp
    movs    r2, #64
    bl      mc_log_read_latest
    EQ      -1                      /* empty log */

    ldr     r0, =.Ls_snapA
    movs    r1, #5
    bl      log_append
    EQ      1
    ldr     r0, =.Ls_snapA
    movs    r1, #5
    bl      log_latest_is
    EQ      1
    /* 120 appends of 100 B: wraps the 8 KiB region several times */
    movs    r4, #0
1:
    ldr     r0, =t_big
    movs    r1, #100
    mov     r2, r4
    bl      memset8
    ldr     r0, =t_big
    movs    r1, #100
    bl      log_append
    EQ      1
    adds    r4, r4, #1
    cmp     r4, #120
    blo     1b
    ldr     r0, =t_big
    movs    r1, #100
    bl      log_latest_is
    EQ      1
    ldr     r0, =t_fl_violation
    ldr     r0, [r0]
    EQ      0                       /* NOR rules + nWRITE <= 2 respected */

    /* #54: commit (magic) write fails -> previous snapshot remains the latest */
    ldr     r0, =t_fl_wfail_cd
    movs    r1, #3
    str     r1, [r0]
    ldr     r0, =.Ls_snapB
    movs    r1, #12
    bl      log_append
    EQ      0
    ldr     r0, =t_big
    movs    r1, #100
    bl      log_latest_is
    EQ      1
    /* #51: next append resolves the ambiguous commit and succeeds */
    ldr     r0, =.Ls_snapB
    movs    r1, #12
    bl      log_append
    EQ      1
    ldr     r0, =.Ls_snapB
    movs    r1, #12
    bl      log_latest_is
    EQ      1
    /* body write fails -> latest unchanged */
    ldr     r0, =t_fl_wfail_cd
    movs    r1, #2
    str     r1, [r0]
    ldr     r0, =.Ls_snapA
    movs    r1, #5
    bl      log_append
    EQ      0
    ldr     r0, =.Ls_snapB
    movs    r1, #12
    bl      log_latest_is
    EQ      1

    /* Read error on a fresh boot: refuse to append, never erase/wipe */
    ldr     r0, =t_logst
    movs    r1, #32
    bl      memzero
    ldr     r0, =t_fl_rerr_lo
    movs    r1, #0
    str     r1, [r0]
    ldr     r0, =t_fl_rerr_hi
    movw    r1, #8192
    str     r1, [r0]
    ldr     r5, =t_fl_erases
    ldr     r6, [r5]
    ldr     r0, =.Ls_snapA
    movs    r1, #5
    bl      log_append
    EQ      0
    ldr     r0, [r5]
    subs    r0, r0, r6
    EQ      0
    ldr     r0, =t_flops_log
    ldr     r1, =t_tmp
    movs    r2, #64
    bl      mc_log_read_latest
    EQ      -1                      /* read error reported, not "empty" data */
    ldr     r0, =t_fl_rerr_hi
    movs    r1, #0
    str     r1, [r0]
    ldr     r0, =.Ls_snapB
    movs    r1, #12
    bl      log_latest_is
    EQ      1                       /* snapshot survived */

    /* #26/#33: torn header at the head (partially programmed) is skipped */
    ldr     r0, =.Ls_snapA
    movs    r1, #5
    bl      log_append
    EQ      1
    ldr     r4, =t_logst
    ldr     r5, [r4, #0]            /* head */
    movw    r0, #4095
    tst     r5, r0
    beq     2f                      /* head already sector aligned: append once more */
    ldr     r0, =t_flash
    add     r0, r0, r5
    movs    r1, #0x12
    strb    r1, [r0, #5]            /* torn: a few bits programmed */
    ldr     r0, =t_nwrite
    add     r0, r0, r5, lsr #2
    movs    r1, #1
    strb    r1, [r0, #1]
2:
    ldr     r0, =.Ls_snapB
    movs    r1, #12
    bl      log_append
    EQ      1
    ldr     r0, =.Ls_snapB
    movs    r1, #12
    bl      log_latest_is
    EQ      1
    ldr     r0, [r4, #8]            /* latest_start */
    cmp     r0, r5
    ite     eq
    moveq   r0, #0
    movne   r0, #1
    EQ      1                       /* not written over the torn header */
    ldr     r0, =t_fl_violation
    ldr     r0, [r0]
    EQ      0
    ldr     r0, =.Ln_log
    bl      t_end
    pop     {r4-r6, pc}
    .ltorg


/* ----------------------------------------------------------------------------
 * #59 double-sector blob: peer-sector read error never erases the live slot
 * ---------------------------------------------------------------------------- */
/* pair_save(r0=data, r1=len) */
    .type pair_save, %function
    .thumb_func
pair_save:
    push    {r4, lr}
    sub     sp, sp, #8
    str     r1, [sp, #0]
    mov     r3, r0
    ldr     r0, =t_flops_all
    movw    r1, #8192
    movw    r2, #12288
    bl      mc_storage_save_pair_safe
    add     sp, sp, #8
    pop     {r4, pc}

    .type test_pair_59, %function
    .thumb_func
test_pair_59:
    push    {r4-r6, lr}
    bl      t_begin
    bl      fl_reset
    ldr     r4, =t_flash
    ldr     r0, =.Ls_cfg1
    movs    r1, #6
    bl      pair_save
    EQ      1
    movw    r5, #8192
    ldr     r0, [r4, r5]
    EQ      0x5352434D              /* "MCRS" in sec0 */
    ldr     r0, =.Ls_cfg2
    movs    r1, #6
    bl      pair_save
    EQ      1
    movw    r5, #12288
    ldr     r0, [r4, r5]
    EQ      0x5352434D              /* sec1 now active (seq 2) */
    adds    r0, r5, #4
    ldr     r0, [r4, r0]
    EQ      2

    /* Read error on sec0 (the target): no erase anywhere, sec1 intact */
    ldr     r6, =t_fl_erases
    ldr     r6, [r6]
    ldr     r0, =t_fl_rerr_lo
    movw    r1, #8192
    str     r1, [r0]
    ldr     r0, =t_fl_rerr_hi
    movw    r1, #12288
    str     r1, [r0]
    ldr     r0, =.Ls_cfg3
    movs    r1, #6
    bl      pair_save
    EQ      0
    ldr     r0, =t_fl_erases
    ldr     r0, [r0]
    subs    r0, r0, r6
    EQ      0
    /* Read error on sec1 (the live slot): sec0 must not be erased either */
    ldr     r0, =t_fl_rerr_lo
    movw    r1, #12288
    str     r1, [r0]
    ldr     r0, =t_fl_rerr_hi
    movw    r1, #16384
    str     r1, [r0]
    ldr     r0, =.Ls_cfg3
    movs    r1, #6
    bl      pair_save
    EQ      0
    ldr     r0, =t_fl_erases
    ldr     r0, [r0]
    subs    r0, r0, r6
    EQ      0
    movw    r5, #12288
    ldr     r0, [r4, r5]
    EQ      0x5352434D
    adds    r0, r5, #16
    add     r0, r0, r4
    ldr     r1, =.Ls_cfg2
    movs    r2, #6
    bl      memeq
    EQ      1
    /* Errors cleared -> v3 lands in sec0 with seq 3 */
    ldr     r0, =t_fl_rerr_hi
    movs    r1, #0
    str     r1, [r0]
    ldr     r0, =t_fl_rerr_lo
    str     r1, [r0]
    ldr     r0, =.Ls_cfg3
    movs    r1, #6
    bl      pair_save
    EQ      1
    movw    r5, #8192
    adds    r0, r5, #4
    ldr     r0, [r4, r0]
    EQ      3
    ldr     r0, =t_fl_violation
    ldr     r0, [r0]
    EQ      0
    ldr     r0, =.Ln_pair
    bl      t_end
    pop     {r4-r6, pc}
    .ltorg


/* ----------------------------------------------------------------------------
 * #61/#62 lend/take_back rescue retirement: zero the magic, never erase
 * ---------------------------------------------------------------------------- */
/* mk_rescue(): erase sector @4096, program "MCRS-LNT" + 8 data bytes */
    .type mk_rescue, %function
    .thumb_func
mk_rescue:
    push    {r4, lr}
    movs    r0, #0
    movw    r1, #4096
    movw    r2, #4096
    bl      fl_erase
    movs    r0, #0
    movw    r1, #4096
    ldr     r2, =.Ls_rescue
    movs    r3, #16
    bl      fl_write
    pop     {r4, pc}

    .type test_rescue_61_62, %function
    .thumb_func
test_rescue_61_62:
    push    {r4-r6, lr}
    bl      t_begin
    bl      fl_reset
    bl      mk_rescue
    ldr     r6, =t_fl_erases
    ldr     r5, [r6]
    ldr     r0, =t_flops_all
    movw    r1, #4096
    bl      mc_storage_retire_rescue_safe
    EQ      1
    ldr     r4, =t_flash + 4096
    ldr     r0, [r4, #0]
    EQ      0
    ldr     r0, [r4, #4]
    EQ      0                       /* magic zeroed */
    adds    r0, r4, #8
    ldr     r1, =.Ls_rescue + 8
    movs    r2, #8
    bl      memeq
    EQ      1                       /* live data untouched */
    ldr     r0, [r6]
    subs    r0, r0, r5
    EQ      0                       /* no erase */
    /* Write reports failure and nothing changed -> rescue still active (0) */
    bl      mk_rescue
    ldr     r0, =t_fl_wfail_cd
    movs    r1, #1
    str     r1, [r0]
    ldr     r0, =t_flops_all
    movw    r1, #4096
    bl      mc_storage_retire_rescue_safe
    EQ      0
    /* Write failed AND unreadable -> conservative 0 */
    ldr     r0, =t_fl_wfail_cd
    movs    r1, #1
    str     r1, [r0]
    ldr     r0, =t_fl_rerr_lo
    movw    r1, #4096
    str     r1, [r0]
    ldr     r0, =t_fl_rerr_hi
    movw    r1, #8192
    str     r1, [r0]
    ldr     r0, =t_flops_all
    movw    r1, #4096
    bl      mc_storage_retire_rescue_safe
    EQ      0
    ldr     r0, =t_fl_violation
    ldr     r0, [r0]
    EQ      0
    ldr     r0, =.Ln_rescue
    bl      t_end
    pop     {r4-r6, pc}
    .ltorg


/* ----------------------------------------------------------------------------
 * LittleFS v1 upstream _main.id migration (superblock + root dir + 2-block CTZ)
 * ---------------------------------------------------------------------------- */
/* lfs_w32(r0=offset, r1=value) little-endian into t_lfs */
    .type lfs_w32, %function
    .thumb_func
lfs_w32:
    ldr     r2, =t_lfs
    add     r2, r2, r0
    strb    r1, [r2, #0]
    lsrs    r1, r1, #8
    strb    r1, [r2, #1]
    lsrs    r1, r1, #8
    strb    r1, [r2, #2]
    lsrs    r1, r1, #8
    strb    r1, [r2, #3]
    bx      lr

/* lfs_seal(r0=block_off, r1=size): CRC-32 (no final xor) over [0, size-4) -> LE at size-4 */
    .type lfs_seal, %function
    .thumb_func
lfs_seal:
    push    {r4-r6, lr}
    mov     r4, r0
    subs    r5, r1, #4
    ldr     r6, =t_lfs
    add     r1, r6, r4
    mvn     r0, #0
    ldr     r3, =0xEDB88320
    mov     r2, r5
1:
    cbz     r2, 3f
    ldrb    r12, [r1], #1
    eor     r0, r0, r12
    movs    r12, #8
2:
    lsrs    r0, r0, #1
    it      cs
    eorcs   r0, r0, r3
    subs    r12, r12, #1
    bne     2b
    subs    r2, r2, #1
    b       1b
3:
    mov     r1, r0
    add     r0, r4, r5
    bl      lfs_w32
    pop     {r4-r6, pc}

/* build_lfs(): image with pub||prv (t_kpub/t_kprv) in a 200-byte CTZ file */
    .type build_lfs, %function
    .thumb_func
build_lfs:
    push    {r4, lr}
    ldr     r0, =t_lfs
    movw    r1, #LFS_IMG_SIZE
    movs    r2, #0xFF
    bl      memset8
    /* Superblock dir @ block 0 */
    movs    r0, #0;  movs r1, #1;  bl lfs_w32          /* rev */
    movs    r0, #4;  movs r1, #52; bl lfs_w32          /* size */
    movs    r0, #8;  movs r1, #2;  bl lfs_w32          /* tail -> root */
    movs    r0, #12; movs r1, #3;  bl lfs_w32
    ldr     r4, =t_lfs
    movs    r0, #0x2E; strb r0, [r4, #16]
    movs    r0, #20;   strb r0, [r4, #17]
    movs    r0, #0;    strb r0, [r4, #18]
    movs    r0, #8;    strb r0, [r4, #19]
    movs    r0, #20; movs r1, #2;   bl lfs_w32        /* root[0] */
    movs    r0, #24; movs r1, #3;   bl lfs_w32        /* root[1] */
    movs    r0, #28; movs r1, #128; bl lfs_w32        /* block_size */
    movs    r0, #32; movs r1, #8;   bl lfs_w32        /* block_count */
    movs    r0, #36; ldr r1, =0x00010001; bl lfs_w32  /* version 1.1 */
    adds    r0, r4, #40
    ldr     r1, =.Ls_littlefs
    movs    r2, #8
    bl      memcpy8
    movs    r0, #0
    movs    r1, #52
    bl      lfs_seal
    /* Root dir @ block 2: one regular file "_main.id", head = block 5, size 200 */
    movw    r0, #(256 + 0); movs r1, #1;  bl lfs_w32
    movw    r0, #(256 + 4); movs r1, #40; bl lfs_w32
    movw    r0, #(256 + 8); mvn r1, #0;   bl lfs_w32
    movw    r0, #(256 + 12); mvn r1, #0;  bl lfs_w32
    add     r4, r4, #256
    movs    r0, #0x11; strb r0, [r4, #16]
    movs    r0, #8;    strb r0, [r4, #17]
    movs    r0, #0;    strb r0, [r4, #18]
    movs    r0, #8;    strb r0, [r4, #19]
    movw    r0, #(256 + 20); movs r1, #5;   bl lfs_w32
    movw    r0, #(256 + 24); movs r1, #200; bl lfs_w32
    adds    r0, r4, #28
    ldr     r1, =.Ls_main_id
    movs    r2, #8
    bl      memcpy8
    movw    r0, #256
    movs    r1, #40
    bl      lfs_seal
    /* File block k=0 @ block 4: pub32 || prv64 || 32 filler bytes */
    ldr     r4, =t_lfs + 512
    mov     r0, r4
    ldr     r1, =t_kpub
    movs    r2, #32
    bl      memcpy8
    adds    r0, r4, #32
    ldr     r1, =t_kprv
    movs    r2, #64
    bl      memcpy8
    adds    r0, r4, #96
    movs    r1, #32
    movs    r2, #0x5A
    bl      memset8
    /* File block k=1 @ block 5: ptr[0] = 4, then 72 data bytes */
    movw    r0, #640
    movs    r1, #4
    bl      lfs_w32
    pop     {r4, pc}
    .ltorg

/* lfs_read() -> mc_lfs_read_upstream_key(t_lfs, 1024, t_kpub2, t_tmp) */
    .type lfs_read, %function
    .thumb_func
lfs_read:
    push    {r4, lr}
    ldr     r0, =t_lfs
    movw    r1, #LFS_IMG_SIZE
    ldr     r2, =t_kpub2
    ldr     r3, =t_tmp
    bl      mc_lfs_read_upstream_key
    pop     {r4, pc}

    .type test_lfs_upstream, %function
    .thumb_func
test_lfs_upstream:
    push    {r4, lr}
    bl      t_begin
    ldr     r0, =.Lv_seed_a
    ldr     r1, =t_kprv
    ldr     r2, =t_kpub
    bl      mc_ed25519_from_seed
    bl      build_lfs
    bl      lfs_read
    EQ      1
    ldr     r0, =t_kpub2
    ldr     r1, =t_kpub
    movs    r2, #32
    bl      memeq
    EQ      1
    ldr     r0, =t_tmp
    ldr     r1, =t_kprv
    movs    r2, #64
    bl      memeq
    EQ      1
    /* Corrupt root dir (name byte) -> CRC fails -> not found */
    ldr     r4, =t_lfs + 256 + 30
    ldrb    r0, [r4]
    eor     r0, r0, #0x20
    strb    r0, [r4]
    bl      lfs_read
    EQ      0
    ldrb    r0, [r4]
    eor     r0, r0, #0x20
    strb    r0, [r4]
    bl      lfs_read
    EQ      1
    /* Key pair mismatch (private key byte flipped) -> rejected */
    ldr     r4, =t_lfs + 512 + 40
    ldrb    r0, [r4]
    eor     r0, r0, #0x01
    strb    r0, [r4]
    bl      lfs_read
    EQ      0
    /* Erased flash -> no filesystem */
    ldr     r0, =t_lfs
    movw    r1, #LFS_IMG_SIZE
    movs    r2, #0xFF
    bl      memset8
    bl      lfs_read
    EQ      0
    /* Too small flash -> rejected */
    ldr     r0, =t_lfs
    movs    r1, #256
    ldr     r2, =t_kpub2
    ldr     r3, =t_tmp
    bl      mc_lfs_read_upstream_key
    EQ      0
    ldr     r0, =.Ln_lfs
    bl      t_end
    pop     {r4, pc}
    .ltorg


/* ----------------------------------------------------------------------------
 * Crash log record + "last reset: E01..E08" formatting
 * ---------------------------------------------------------------------------- */
/* crash(r0=code, r1=pc, r2=lr, r3=cfsr, [sp+0] passed via t_misc+32: extra, release) */
    .type crash_rec, %function
    .thumb_func
crash_rec:
    push    {r4, lr}
    sub     sp, sp, #16
    str     r3, [sp, #0]
    ldr     r12, =t_misc + 32
    ldr     r3, [r12, #0]
    str     r3, [sp, #4]
    ldr     r3, [r12, #4]
    str     r3, [sp, #8]
    mov     r3, r2
    mov     r2, r1
    mov     r1, r0
    ldr     r0, =t_misc
    bl      mc_crash_record
    ldr     r0, =t_misc
    ldr     r1, =t_out
    movs    r2, #128
    bl      mc_crash_format
    add     sp, sp, #16
    pop     {r4, pc}

    .type test_crash_log, %function
    .thumb_func
test_crash_log:
    push    {r4, lr}
    bl      t_begin
    ldr     r4, =t_misc + 32
    ldr     r0, =0x20001000
    str     r0, [r4, #0]
    movs    r0, #7
    str     r0, [r4, #4]
    movs    r0, #3
    ldr     r1, =0x00012345
    ldr     r2, =0x00023456
    movs    r3, #0x82
    bl      crash_rec
    ldr     r1, =.Le_crash3
    bl      out_eq
    EQ      1
    movs    r0, #0x2A
    str     r0, [r4, #0]
    movs    r0, #0
    str     r0, [r4, #4]
    movs    r0, #8
    ldr     r1, =0x00027A10
    movs    r2, #0
    movw    r3, #0x1001
    bl      crash_rec
    ldr     r1, =.Le_crash8
    bl      out_eq
    EQ      1
    movw    r0, #512
    str     r0, [r4, #0]
    movs    r0, #2
    ldr     r1, =0x0800ABCD
    ldr     r2, =0x08001234
    movs    r3, #0
    bl      crash_rec
    ldr     r1, =.Le_crash2
    bl      out_eq
    EQ      1
    movs    r0, #9                  /* out of range code -> nothing */
    movs    r1, #0
    movs    r2, #0
    movs    r3, #0
    bl      crash_rec
    EQ      0
    ldr     r0, =t_misc
    movs    r1, #32
    bl      memzero
    ldr     r0, =t_misc
    ldr     r1, =t_out
    movs    r2, #128
    bl      mc_crash_format
    EQ      0                       /* no record */
    ldr     r0, =.Ln_crash
    bl      t_end
    pop     {r4, pc}
    .ltorg


/* ----------------------------------------------------------------------------
 * Noise floor: 64-sample batches, +14 dB spike filter, stuck-low reopen,
 * silent-radio zero batches ignored, -120 dBm clamp
 * ---------------------------------------------------------------------------- */
/* nf_feed(r0=rssi, r1=count) -> r0 = sum of returns */
    .type nf_feed, %function
    .thumb_func
nf_feed:
    push    {r4-r6, lr}
    mov     r4, r0
    mov     r5, r1
    movs    r6, #0
1:
    cbz     r5, 2f
    ldr     r0, =t_misc
    mov     r1, r4
    bl      mc_noise_floor_update
    add     r6, r6, r0
    subs    r5, r5, #1
    b       1b
2:
    mov     r0, r6
    pop     {r4-r6, pc}

    .type test_noise_floor, %function
    .thumb_func
test_noise_floor:
    push    {r4, lr}
    bl      t_begin
    ldr     r4, =t_misc
    mov     r0, r4
    movs    r1, #16
    bl      memzero
    mvn     r0, #99                 /* -100 */
    movs    r1, #63
    bl      nf_feed
    EQ      0
    mvn     r0, #99
    movs    r1, #1
    bl      nf_feed
    EQ      1
    ldrsh   r0, [r4, #0]
    EQ      -100
    /* spike at -80 (>= floor + 14) rejected */
    mvn     r0, #79
    movs    r1, #1
    bl      nf_feed
    EQ      0
    ldr     r0, [r4, #12]
    EQ      1
    /* quieter batch accepted */
    mvn     r0, #109                /* -110 */
    movs    r1, #64
    bl      nf_feed
    EQ      1
    ldrsh   r0, [r4, #0]
    EQ      -110
    /* silent radio (zeros): rejected as spikes until reopen, then a zero batch is ignored */
    movs    r0, #0
    movs    r1, #128
    bl      nf_feed
    EQ      0
    ldrsh   r0, [r4, #0]
    EQ      -110
    /* -130 batch clamps to -120 */
    mvn     r0, #129
    movs    r1, #64
    bl      nf_feed
    EQ      1
    ldrsh   r0, [r4, #0]
    EQ      -120
    /* stuck-low floor recovers: 64 rejected -90 samples reopen, next batch sets -90 */
    mvn     r0, #89
    movs    r1, #64
    bl      nf_feed
    EQ      0
    mvn     r0, #89
    movs    r1, #64
    bl      nf_feed
    EQ      1
    ldrsh   r0, [r4, #0]
    EQ      -90
    ldr     r0, =.Ln_noise
    bl      t_end
    pop     {r4, pc}
    .ltorg


/* ============================================================================
 * Part 4 suites (LPP, sensors, GPS, UI)
 * ============================================================================ */
    .type test_rest3_entry, %function
    .thumb_func
test_rest3_entry:
    push    {r4, lr}
    bl      test_lpp
    bl      test_sensors_power
    bl      test_sensors_env
    bl      test_ds3231_37
    bl      test_descriptor
    bl      test_gps_48
    bl      test_ui_buttons
    bl      test_ui_render
    bl      test_timesync_live
    bl      test_sx1262_cad_27
    pop     {r4, pc}


/* ----------------------------------------------------------------------------
 * CayenneLPP exact wire encoding (lpp.rs vectors)
 * ---------------------------------------------------------------------------- */
    .type test_lpp, %function
    .thumb_func
test_lpp:
    push    {r4-r5, lr}
    sub     sp, sp, #16
    bl      t_begin
    ldr     r4, =t_out
    movw    r0, #4137
    str     r0, [sp, #0]
    mov     r0, r4
    movs    r1, #64
    movs    r2, #0
    movs    r3, #2
    bl      mc_lpp_add_volt
    EQ      4
    mvn     r0, #11                 /* -12 mA */
    str     r0, [sp, #0]
    mov     r0, r4
    movs    r1, #64
    movs    r2, #4
    movs    r3, #2
    bl      mc_lpp_add_curr
    EQ      8
    movs    r0, #0
    str     r0, [sp, #0]
    mov     r0, r4
    movs    r1, #64
    movs    r2, #8
    movs    r3, #2
    bl      mc_lpp_add_power
    EQ      12
    mvn     r0, #24                 /* -2.5 C */
    str     r0, [sp, #0]
    mov     r0, r4
    movs    r1, #64
    movs    r2, #12
    movs    r3, #1
    bl      mc_lpp_add_temp
    EQ      16
    mov     r0, r4
    ldr     r1, =.Lv_lpp1
    movs    r2, #16
    bl      memeq
    EQ      1
    movs    r0, #92                 /* 46.3 % -> 92 half-percent */
    str     r0, [sp, #0]
    mov     r0, r4
    movs    r1, #64
    movs    r2, #16
    movs    r3, #2
    bl      mc_lpp_add_hum
    EQ      19
    movw    r0, #10132
    str     r0, [sp, #0]
    mov     r0, r4
    movs    r1, #64
    movs    r2, #19
    movs    r3, #2
    bl      mc_lpp_add_baro
    EQ      23
    ldr     r0, =55020575
    str     r0, [sp, #0]
    ldr     r0, =73409463
    str     r0, [sp, #4]
    ldr     r0, =130500
    str     r0, [sp, #8]
    mov     r0, r4
    movs    r1, #64
    movs    r2, #23
    movs    r3, #3
    bl      mc_lpp_add_gps
    EQ      34
    mvn     r0, #24                 /* -25 W -> magnitude 25 */
    str     r0, [sp, #0]
    mov     r0, r4
    movs    r1, #64
    movs    r2, #34
    movs    r3, #2
    bl      mc_lpp_add_power
    EQ      38
    adds    r0, r4, #16
    ldr     r1, =.Lv_lpp2
    movs    r2, #22
    bl      memeq
    EQ      1
    /* overflow -> 0 */
    mov     r0, r4
    movs    r1, #40
    movs    r2, #30
    movs    r3, #3
    bl      mc_lpp_add_gps
    EQ      0
    movs    r0, #1
    str     r0, [sp, #0]
    mov     r0, r4
    movs    r1, #20
    movs    r2, #17
    movs    r3, #1
    bl      mc_lpp_add_temp
    EQ      0
    add     sp, sp, #16
    ldr     r0, =.Ln_lpp
    bl      t_end
    pop     {r4-r5, pc}
    .ltorg


/* ----------------------------------------------------------------------------
 * INA219 (0x399F 12-bit, current read before power, #dev.17) and
 * INA226 (#43 DIE_ID 0x2260/0x2261, #34 triggered mode, #42 unsigned power)
 * ---------------------------------------------------------------------------- */
    .type test_sensors_power, %function
    .thumb_func
test_sensors_power:
    push    {r4-r5, lr}
    bl      t_begin
    ldr     r4, =t_misc
    /* INA219: bus 0x2052 -> 1034*4 = 4136 mV, cur -123 -> -12300 uA, pow 50 -> 100 mW */
    ldr     r0, =.Lv_ina219
    movw    r1, #0x399F
    mov     r2, r4
    bl      mc_sensor_decode_ina219
    EQ      1
    ldr     r0, [r4, #0]
    EQ      4136
    ldr     r0, [r4, #4]
    EQ      -12300
    ldr     r0, [r4, #8]
    EQ      100
    ldr     r0, =.Lv_ina219
    movw    r1, #0x39FF             /* 128-sample averaging breaks clones */
    mov     r2, r4
    bl      mc_sensor_decode_ina219
    EQ      0
    /* INA226: bus 3200 -> 4000 mV, cur 4096 -> 100000 uA, power 0x8000 -> +20000 mW */
    ldr     r0, =.Lv_ina226_a
    movw    r1, #0x2260
    movw    r2, #0x4523
    mov     r3, r4
    bl      mc_sensor_decode_ina226
    EQ      1
    ldr     r0, [r4, #0]
    EQ      4000
    ldr     r0, [r4, #4]
    EQ      100000
    ldr     r0, [r4, #8]
    EQ      20000                   /* #42: >= 20 W never wraps negative */
    /* #43 DIE_ID 0x2261 revision accepted; 0x9C40 -> 24414 mW; negative current */
    ldr     r0, =.Lv_ina226_b
    movw    r1, #0x2261
    movw    r2, #0x4523
    mov     r3, r4
    bl      mc_sensor_decode_ina226
    EQ      1
    ldr     r0, [r4, #4]
    EQ      -100000
    ldr     r0, [r4, #8]
    EQ      24414
    /* wrong die id (INA219 at 0x44) rejected */
    ldr     r0, =.Lv_ina226_b
    movw    r1, #0x2262
    movw    r2, #0x4523
    mov     r3, r4
    bl      mc_sensor_decode_ina226
    EQ      0
    /* #34: continuous mode config rejected; power-down accepted */
    ldr     r0, =.Lv_ina226_b
    movw    r1, #0x2261
    movw    r2, #0x4527
    mov     r3, r4
    bl      mc_sensor_decode_ina226
    EQ      0
    ldr     r0, =.Lv_ina226_b
    movw    r1, #0x2261
    movw    r2, #0x4520
    mov     r3, r4
    bl      mc_sensor_decode_ina226
    EQ      1
    ldr     r0, =.Ln_power
    bl      t_end
    pop     {r4-r5, pc}
    .ltorg


/* ----------------------------------------------------------------------------
 * BME280 exact Bosch integer compensation + SHT3x/SHT4x CRC-8 + clamps
 * ---------------------------------------------------------------------------- */
    .type test_sensors_env, %function
    .thumb_func
test_sensors_env:
    push    {r4-r5, lr}
    bl      t_begin
    ldr     r4, =t_misc
    ldr     r0, =.Lv_bme_calib
    ldr     r1, =.Lv_bme_data
    mov     r2, r4
    bl      mc_sensor_decode_bme280
    EQ      1
    ldr     r0, [r4, #12]
    EQ      128422                  /* t_fine (datasheet 8.2) */
    ldr     r0, [r4, #0]
    EQ      2508                    /* 25.08 C */
    ldr     r0, [r4, #4]
    EQ      100653                  /* Pa */
    ldr     r0, [r4, #8]
    EQ      6981                    /* 69.81 %RH */

    /* SHT3x: 0x6666 -> 25.00 C, 0x8000 -> 50.00 % */
    ldr     r0, =.Lv_sht_a
    movs    r1, #0
    mov     r2, r4
    bl      mc_sensor_decode_sht3x_4x
    EQ      1
    ldr     r0, [r4, #0]
    EQ      2500
    ldr     r0, [r4, #4]
    EQ      5000
    /* SHT4x: same raw -> 56.50 % */
    ldr     r0, =.Lv_sht_a
    movs    r1, #1
    mov     r2, r4
    bl      mc_sensor_decode_sht3x_4x
    EQ      1
    ldr     r0, [r4, #4]
    EQ      5650
    /* SHT4x clamps: raw_h 0 -> 0 %, raw_h 0xFFFF -> 100 % */
    ldr     r0, =.Lv_sht_lo
    movs    r1, #1
    mov     r2, r4
    bl      mc_sensor_decode_sht3x_4x
    EQ      1
    ldr     r0, [r4, #4]
    EQ      0
    ldr     r0, =.Lv_sht_hi
    movs    r1, #1
    mov     r2, r4
    bl      mc_sensor_decode_sht3x_4x
    EQ      1
    ldr     r0, [r4, #4]
    EQ      10000
    /* bad CRC rejected */
    ldr     r0, =.Lv_sht_bad
    movs    r1, #0
    mov     r2, r4
    bl      mc_sensor_decode_sht3x_4x
    EQ      0
    ldr     r0, =.Ln_env
    bl      t_end
    pop     {r4-r5, pc}
    .ltorg


/* ----------------------------------------------------------------------------
 * #37 DS3231 BCD calendar -> UTC (leap day, 12 h mode, OSF/EOSC/century/BCD)
 * ---------------------------------------------------------------------------- */
/* ds(r0=cal7, r1=ctrl, r2=status) -> decode into t_misc[0] */
    .type ds, %function
    .thumb_func
ds:
    push    {r4, lr}
    ldr     r3, =t_misc
    movs    r4, #0
    str     r4, [r3]
    bl      mc_sensor_decode_ds3231
    pop     {r4, pc}

    .type test_ds3231_37, %function
    .thumb_func
test_ds3231_37:
    push    {r4, lr}
    bl      t_begin
    ldr     r4, =t_misc
    ldr     r0, =.Lv_ds_leap
    movs    r1, #0
    movs    r2, #0
    bl      ds
    EQ      1
    ldr     r0, [r4]
    EQ      1709251199              /* 2024-02-29 23:59:59 */
    ldr     r0, =.Lv_ds_2000
    movs    r1, #0
    movs    r2, #0
    bl      ds
    EQ      1
    ldr     r0, [r4]
    EQ      946684800
    ldr     r0, =.Lv_ds_12h
    movs    r1, #0
    movs    r2, #0
    bl      ds
    EQ      1
    ldr     r0, [r4]
    EQ      1709251199              /* 11 PM */
    ldr     r0, =.Lv_ds_leap
    movs    r1, #0
    movs    r2, #0x80               /* OSF: oscillator stopped */
    bl      ds
    EQ      0
    ldr     r0, =.Lv_ds_leap
    movs    r1, #0x80               /* EOSC: incomplete set_time */
    movs    r2, #0
    bl      ds
    EQ      0
    ldr     r0, =.Lv_ds_feb29_23
    movs    r1, #0
    movs    r2, #0
    bl      ds
    EQ      0                       /* 2023 is not leap */
    ldr     r0, =.Lv_ds_century
    movs    r1, #0
    movs    r2, #0
    bl      ds
    EQ      0
    ldr     r0, =.Lv_ds_badbcd
    movs    r1, #0
    movs    r2, #0
    bl      ds
    EQ      0
    ldr     r0, =.Ln_ds
    bl      t_end
    pop     {r4, pc}
    .ltorg


/* ----------------------------------------------------------------------------
 * Linear `sensor add` descriptor: ax+b on 1..4 B BE/LE signed/unsigned + SMBus PEC
 * ---------------------------------------------------------------------------- */
/* desc(r0=flags, r1=width, r2=raw, r3=raw_len) using t_tmp as descriptor */
    .type desc_eval, %function
    .thumb_func
desc_eval:
    push    {r4-r6, lr}
    ldr     r4, =t_tmp
    mov     r5, r2
    mov     r6, r3
    movs    r2, #0x48
    strb    r2, [r4, #0]
    movs    r2, #0x00
    strb    r2, [r4, #1]
    strb    r1, [r4, #2]
    strb    r0, [r4, #3]
    mov     r0, r4
    mov     r1, r5
    mov     r2, r6
    ldr     r3, =t_misc
    bl      mc_sensor_eval_descriptor
    pop     {r4-r6, pc}

    .type test_descriptor, %function
    .thumb_func
test_descriptor:
    push    {r4, lr}
    bl      t_begin
    ldr     r4, =t_tmp
    movs    r0, #100
    str     r0, [r4, #4]            /* scale num */
    mov     r0, #256
    str     r0, [r4, #8]            /* scale den */
    mvn     r0, #49                 /* offset -50 */
    str     r0, [r4, #12]
    /* BE signed + PEC: 0x0190 = 400 -> 400*100/256 - 50 = 106 */
    movs    r0, #(1 | 4)
    movs    r1, #2
    ldr     r2, =.Lv_desc_pec
    movs    r3, #3
    bl      desc_eval
    EQ      1
    ldr     r0, =t_misc
    ldr     r0, [r0]
    EQ      106
    /* bad PEC rejected */
    movs    r0, #(1 | 4)
    movs    r1, #2
    ldr     r2, =.Lv_desc_badpec
    movs    r3, #3
    bl      desc_eval
    EQ      0
    /* BE signed negative 0xFF38 = -200 -> -78 (toward zero) - 50 = -128 */
    movs    r0, #1
    movs    r1, #2
    ldr     r2, =.Lv_desc_neg
    movs    r3, #2
    bl      desc_eval
    EQ      1
    ldr     r0, =t_misc
    ldr     r0, [r0]
    EQ      -128
    /* same bytes unsigned: 65336*100/256 - 50 = 25471 */
    movs    r0, #0
    movs    r1, #2
    ldr     r2, =.Lv_desc_neg
    movs    r3, #2
    bl      desc_eval
    EQ      1
    ldr     r0, =t_misc
    ldr     r0, [r0]
    EQ      25471
    /* LE: [0x90, 0x01] = 400 -> 106 */
    movs    r0, #2
    movs    r1, #2
    ldr     r2, =.Lv_desc_le
    movs    r3, #2
    bl      desc_eval
    EQ      1
    ldr     r0, =t_misc
    ldr     r0, [r0]
    EQ      106
    /* width 3 unsigned BE, scale 1/1 offset 0 -> 65536 */
    movs    r0, #1
    str     r0, [r4, #4]
    str     r0, [r4, #8]
    movs    r0, #0
    str     r0, [r4, #12]
    movs    r0, #0
    movs    r1, #3
    ldr     r2, =.Lv_desc_w3
    movs    r3, #3
    bl      desc_eval
    EQ      1
    ldr     r0, =t_misc
    ldr     r0, [r0]
    EQ      65536
    /* short raw / width 5 rejected */
    movs    r0, #0
    movs    r1, #3
    ldr     r2, =.Lv_desc_w3
    movs    r3, #2
    bl      desc_eval
    EQ      0
    movs    r0, #0
    movs    r1, #5
    ldr     r2, =.Lv_desc_w3
    movs    r3, #8
    bl      desc_eval
    EQ      0
    ldr     r0, =.Ln_desc
    bl      t_end
    pop     {r4, pc}
    .ltorg


/* ----------------------------------------------------------------------------
 * #48 GPS NMEA: checksum, coherent UTC only from complete valid RMC, GGA never
 * stitches time-of-day onto yesterday's date, 5 s RMC freshness
 * ---------------------------------------------------------------------------- */
/* gps(r0=cstr, r1=now_ms) -> mc_gps_parse_nmea(t_big, line, strlen, now) */
    .type gps, %function
    .thumb_func
gps:
    push    {r4-r5, lr}
    mov     r4, r0
    mov     r5, r1
    bl      t_strlen
    mov     r2, r0
    ldr     r0, =t_big
    mov     r1, r4
    mov     r3, r5
    bl      mc_gps_parse_nmea
    pop     {r4-r5, pc}

    .type test_gps_48, %function
    .thumb_func
test_gps_48:
    push    {r4, lr}
    bl      t_begin
    ldr     r4, =t_big
    mov     r0, r4
    movs    r1, #48
    bl      memzero
    /* 23:59:59 on 2026-11-30 */
    ldr     r0, =.Lg_rmc1
    movw    r1, #1000
    bl      gps
    EQ      1
    ldr     r0, [r4, #12]
    EQ      1796083199
    ldr     r0, [r4, #0]
    EQ      55020575
    ldr     r0, [r4, #4]
    EQ      73409463
    ldrb    r0, [r4, #24]
    EQ      1
    /* GGA 00:00:00 just after midnight: position/alt/sats update, UTC untouched */
    ldr     r0, =.Lg_gga1
    movw    r1, #1500
    bl      gps
    EQ      1
    ldr     r0, [r4, #12]
    EQ      1796083199              /* never 2026-11-30 00:00:00 (1795996800) */
    ldr     r0, [r4, #16]
    EQ      1000                    /* rmc_at_ms not refreshed by GGA */
    ldr     r0, [r4, #8]
    EQ      130500
    ldrb    r0, [r4, #25]
    EQ      9
    /* next RMC carries the new date coherently */
    ldr     r0, =.Lg_rmc2
    movw    r1, #2000
    bl      gps
    EQ      1
    ldr     r0, [r4, #12]
    EQ      1796083200
    mov     r0, r4
    movw    r1, #6999
    bl      mc_gps_get_fresh_utc
    EQ      1796083200
    mov     r0, r4
    movw    r1, #7000
    bl      mc_gps_get_fresh_utc
    EQ      0                       /* stale after 5 s */
    /* GGA after freshness deadline drops cached UTC */
    ldr     r0, =.Lg_gga1
    movw    r1, #8000
    bl      gps
    EQ      1
    ldrb    r0, [r4, #26]
    EQ      0
    /* bad checksum ignored */
    ldr     r0, =.Lg_rmc1_bad
    movw    r1, #9000
    bl      gps
    EQ      0
    ldr     r0, [r4, #12]
    EQ      0
    /* leap day 2024-02-29 accepted (GPRMC, S/W hemispheres, CRLF) */
    ldr     r0, =.Lg_rmc_leap
    movw    r1, #9500
    bl      gps
    EQ      1
    ldr     r0, [r4, #12]
    EQ      1709164800
    ldr     r0, [r4, #0]
    EQ      -55020575
    ldr     r0, [r4, #4]
    EQ      -73409463
    /* invalid calendar date (Apr 31) clears cached UTC immediately */
    ldr     r0, =.Lg_rmc_apr31
    movw    r1, #9600
    bl      gps
    EQ      1
    ldrb    r0, [r4, #26]
    EQ      0
    ldr     r0, [r4, #12]
    EQ      0
    /* 2025-02-29 and leap second 60 rejected */
    ldr     r0, =.Lg_rmc_leap
    movw    r1, #9700
    bl      gps
    ldr     r0, =.Lg_rmc_feb29_25
    movw    r1, #9800
    bl      gps
    EQ      1
    ldrb    r0, [r4, #26]
    EQ      0
    ldr     r0, =.Lg_rmc_leap
    movw    r1, #9900
    bl      gps
    ldr     r0, =.Lg_rmc_sec60
    movw    r1, #9950
    bl      gps
    EQ      1
    ldrb    r0, [r4, #26]
    EQ      0
    /* status V (no fix) -> invalid, no UTC */
    ldr     r0, =.Lg_rmc_void
    movw    r1, #9990
    bl      gps
    EQ      1
    ldrb    r0, [r4, #24]
    EQ      0
    ldrb    r0, [r4, #26]
    EQ      0
    ldr     r0, =.Ln_gps
    bl      t_end
    pop     {r4, pc}
    .ltorg


/* ----------------------------------------------------------------------------
 * UI button intents: click=NEXT (after 280 ms), double=BACK, hold 1 s=ACT
 * ---------------------------------------------------------------------------- */
/* btn(r0=down, r1=now) -> mc_ui_btn_event(t_misc, down, now) */
    .type btn, %function
    .thumb_func
btn:
    push    {r4, lr}
    mov     r2, r1
    mov     r1, r0
    ldr     r0, =t_misc
    bl      mc_ui_btn_event
    pop     {r4, pc}

    .type test_ui_buttons, %function
    .thumb_func
test_ui_buttons:
    push    {r4, lr}
    bl      t_begin
    ldr     r0, =t_misc
    movs    r1, #16
    bl      memzero
    movs    r0, #1;  movs r1, #0;   bl btn; EQ 0
    movs    r0, #0;  movs r1, #100; bl btn; EQ 0
    movs    r0, #0;  movw r1, #300; bl btn; EQ 0
    movs    r0, #0;  movw r1, #400; bl btn; EQ 1        /* NEXT */
    movs    r0, #0;  movw r1, #500; bl btn; EQ 0
    /* double click */
    movs    r0, #1;  movw r1, #1000; bl btn; EQ 0
    movs    r0, #0;  movw r1, #1100; bl btn; EQ 0
    movs    r0, #1;  movw r1, #1200; bl btn; EQ 0
    movs    r0, #0;  movw r1, #1250; bl btn; EQ 2       /* BACK */
    movs    r0, #0;  movw r1, #1900; bl btn; EQ 0
    /* long press: reported once while held, release ignored */
    movs    r0, #1;  movw r1, #3000; bl btn; EQ 0
    movs    r0, #1;  movw r1, #3999; bl btn; EQ 0
    movs    r0, #1;  movw r1, #4000; bl btn; EQ 3       /* ACT */
    movs    r0, #1;  movw r1, #4500; bl btn; EQ 0
    movs    r0, #0;  movw r1, #4600; bl btn; EQ 0
    movs    r0, #0;  movw r1, #5500; bl btn; EQ 0
    ldr     r0, =.Ln_btn
    bl      t_end
    pop     {r4, pc}
    .ltorg


/* ----------------------------------------------------------------------------
 * UI renderer: AUTO/MANUAL/OFF, 5x7 ASCII + Cyrillic glyphs, role-split pages
 * ---------------------------------------------------------------------------- */
/* render(r0=node, r1=now) -> mc_ui_render(t_tmp(ui), node, now, t_big) */
    .type render, %function
    .thumb_func
render:
    push    {r4, lr}
    mov     r2, r1
    mov     r1, r0
    ldr     r0, =t_tmp
    ldr     r3, =t_big
    bl      mc_ui_render
    pop     {r4, pc}

/* intent(r0=intent, r1=role, r2=now) -> mc_ui_handle_intent(t_tmp, intent, role, now) */
    .type intent, %function
    .thumb_func
intent:
    push    {r4, lr}
    mov     r3, r2
    mov     r2, r1
    mov     r1, r0
    ldr     r0, =t_tmp
    bl      mc_ui_handle_intent
    pop     {r4, pc}

/* fb_pop() -> number of lit pixels in t_big[0..1023] */
    .type fb_pop, %function
    .thumb_func
fb_pop:
    ldr     r1, =t_big
    movs    r0, #0
    movw    r2, #1024
1:
    ldrb    r3, [r1], #1
2:
    cbz     r3, 3f
    sub     r12, r3, #1
    and     r3, r3, r12
    adds    r0, r0, #1
    b       2b
3:
    subs    r2, r2, #1
    bne     1b
    bx      lr

/* fb_sum() -> weighted checksum of framebuffer */
    .type fb_sum, %function
    .thumb_func
fb_sum:
    ldr     r1, =t_big
    movs    r0, #0
    movw    r2, #1024
1:
    ldrb    r3, [r1], #1
    add     r0, r3, r0, ror #31
    subs    r2, r2, #1
    bne     1b
    bx      lr

    .type test_ui_render, %function
    .thumb_func
test_ui_render:
    push    {r4-r7, lr}
    sub     sp, sp, #4
    bl      t_begin
    ldr     r4, =t_tmp
    mov     r0, r4
    movs    r1, #24
    bl      memzero
    ldr     r5, =t_nodeA            /* repeater role */
    movs    r0, #MC_ADV_TYPE_REPEATER
    strb    r0, [r5, #NODE_OFF_ROLE]
    /* AUTO with screen dark: nothing drawn, framebuffer cleared */
    ldr     r0, =t_big
    movw    r1, #1024
    movs    r2, #0xFF
    bl      memset8
    mov     r0, r5
    movw    r1, #500
    bl      render
    EQ      0
    bl      fb_pop
    EQ      0
    /* press on a dark screen only wakes it (page stays home) */
    movs    r0, #1
    movs    r1, #MC_ADV_TYPE_REPEATER
    movw    r2, #1000
    bl      intent
    EQ      0
    ldrb    r0, [r4, #1]
    EQ      0
    mov     r0, r5
    movw    r1, #2000
    bl      render
    EQ      1
    bl      fb_pop
    mov     r6, r0
    cmp     r0, #150
    ite     hs
    movhs   r0, #1
    movlo   r0, #0
    EQ      1                       /* plenty of pixels lit */
    /* Cyrillic title glyphs in the first 30 columns of page 0 */
    ldr     r0, =t_big
    movs    r1, #0
    movs    r2, #0
1:
    ldrb    r3, [r0, r2]
    orr     r1, r1, r3
    adds    r2, r2, #1
    cmp     r2, #30
    blo     1b
    mov     r0, r1
    NE      0
    /* divider rule across y = 10 (page 1, bit 2) */
    ldr     r0, =t_big + 128
    movs    r1, #0x04
    movs    r2, #0
2:
    ldrb    r3, [r0, r2]
    and     r1, r1, r3
    adds    r2, r2, #1
    cmp     r2, #128
    blo     2b
    mov     r0, r1
    EQ      0x04
    bl      fb_sum
    mov     r7, r0                  /* home page checksum */
    /* NEXT -> page 1 renders differently */
    movs    r0, #1
    movs    r1, #MC_ADV_TYPE_REPEATER
    movw    r2, #3000
    bl      intent
    EQ      0
    ldrb    r0, [r4, #1]
    EQ      1
    mov     r0, r5
    movw    r1, #3001
    bl      render
    EQ      1
    bl      fb_sum
    subs    r0, r0, r7
    NE      0
    /* Repeater has 5 pages: BACK from home wraps to page 4; 4 NEXTs wrap to 0 */
    movs    r0, #2
    movs    r1, #MC_ADV_TYPE_REPEATER
    movw    r2, #3100
    bl      intent
    movs    r0, #2
    movs    r1, #MC_ADV_TYPE_REPEATER
    movw    r2, #3200
    bl      intent
    ldrb    r0, [r4, #1]
    EQ      4
    movs    r0, #1
    movs    r1, #MC_ADV_TYPE_REPEATER
    movw    r2, #3300
    bl      intent
    ldrb    r0, [r4, #1]
    EQ      0
    /* Companion has 6 pages: BACK from home -> page 5 */
    movs    r0, #2
    movs    r1, #MC_ADV_TYPE_CHAT
    movw    r2, #3400
    bl      intent
    ldrb    r0, [r4, #1]
    EQ      5
    /* ACT reports page action */
    movs    r0, #3
    movs    r1, #MC_ADV_TYPE_CHAT
    movw    r2, #3500
    bl      intent
    EQ      6
    /* Role split: companion node renders its own page set (page 1 = messages) */
    ldr     r6, =t_nodeB
    movs    r0, #MC_ADV_TYPE_CHAT
    strb    r0, [r6, #NODE_OFF_ROLE]
    movs    r0, #1
    strb    r0, [r4, #1]
    mov     r0, r5
    movw    r1, #3600
    bl      render
    bl      fb_sum
    mov     r7, r0                  /* repeater page 1 */
    mov     r0, r6
    movw    r1, #3600
    bl      render
    EQ      1
    bl      fb_sum
    subs    r0, r0, r7
    NE      0
    /* MANUAL: lit regardless of timeout; manual_off -> dark; idle returns home */
    movs    r0, #1
    strb    r0, [r4, #0]
    movs    r0, #2
    strb    r0, [r4, #1]
    movs    r0, #0
    str     r0, [r4, #12]           /* last_press = 0 */
    mov     r0, r5
    ldr     r1, =500000
    bl      render
    EQ      1
    ldrb    r0, [r4, #1]
    EQ      0                       /* idle > 60 s -> home */
    movs    r0, #1
    strb    r0, [r4, #16]
    mov     r0, r5
    ldr     r1, =500001
    bl      render
    EQ      0
    /* OFF mode: dark, framebuffer cleared, presses ignored */
    movs    r0, #0
    strb    r0, [r4, #16]
    movs    r0, #2
    strb    r0, [r4, #0]
    ldr     r0, =t_big
    movw    r1, #1024
    movs    r2, #0xFF
    bl      memset8
    mov     r0, r5
    ldr     r1, =500002
    bl      render
    EQ      0
    bl      fb_pop
    EQ      0
    movs    r0, #3
    movs    r1, #MC_ADV_TYPE_REPEATER
    ldr     r2, =500003
    bl      intent
    EQ      0
    add     sp, sp, #4
    ldr     r0, =.Ln_ui
    bl      t_end
    pop     {r4-r7, pc}
    .ltorg


/* ----------------------------------------------------------------------------
 * Live over-the-air Clock Sync packets:
 *   1. #time (0xE4) encrypted GRP_DATA beacon -> forward-only trusted sync
 *   2. Gateway ADVERT (0x4000) -> ANON_REQ (0x1E) -> RESPONSE RTT/2 backward step
 *   3. Companion Home UI clock (--:-- vs HH:MM with tz.offset)
 *   4. Repeater LoRa admin ANON_REQ login + TXT_MSG "clock sync"
 * ---------------------------------------------------------------------------- */
/* c_rx(r0=pkt) -> mc_companion_rx_packet(t_nodeA, pkt, t_out, NULL) */
    .type c_rx, %function
    .thumb_func
c_rx:
    push    {r4, lr}
    mov     r1, r0
    ldr     r0, =t_nodeA
    ldr     r2, =t_out
    movs    r3, #0
    bl      mc_companion_rx_packet
    pop     {r4, pc}

/* comp_cli(r0=cstr) -> send CMD_RUN_CLI_COMMAND (50) frame via comp() */
    .type comp_cli, %function
    .thumb_func
comp_cli:
    push    {r4-r6, lr}
    mov     r4, r0
    bl      t_strlen
    mov     r5, r0                  /* cmd_len */
    ldr     r6, =t_in
    movs    r0, #'<'
    strb    r0, [r6, #0]
    adds    r0, r5, #1
    strb    r0, [r6, #1]
    movs    r0, #0
    strb    r0, [r6, #2]
    movs    r0, #CMD_RUN_CLI_COMMAND
    strb    r0, [r6, #3]
    adds    r0, r6, #4
    mov     r1, r4
    mov     r2, r5
    bl      memcpy8
    mov     r0, r6
    adds    r1, r5, #4
    bl      comp
    pop     {r4-r6, pc}

    .type test_timesync_live, %function
    .thumb_func
test_timesync_live:
    push    {r4-r10, lr}
    sub     sp, sp, #8
    bl      t_begin

    /* Fresh Companion (t_nodeA), Gateway/Admin peer (t_nodeB), and Server key (t_kpub) */
    ldr     r0, =t_nodeA
    ldr     r1, =.Lv_seed_a
    movs    r2, #MC_ADV_TYPE_CHAT
    bl      mk_node
    ldr     r0, =t_nodeB
    ldr     r1, =.Lv_seed_b
    movs    r2, #MC_ADV_TYPE_REPEATER
    bl      mk_node
    ldr     r0, =.Lv_seed_b
    ldr     r1, =t_kprv
    ldr     r2, =t_kpub
    bl      mc_ed25519_from_seed

    /* Reset global TimeSync state & register custom server key */
    ldr     r0, =g_ts_ctx
    movs    r1, #80
    bl      memzero
    ldr     r0, =t_kpub
    bl      mc_timesync_set_key
    movs    r0, #TIME_MODE_AUTO
    bl      mc_timesync_set_mode
    bl      mc_timesync_get_clock_state
    EQ      TIME_CLOCK_UNKNOWN

    /* --- 1. Companion UI clock shows --:-- while unsynced --- */
    ldr     r0, =.Lc_ui_clk1
    bl      comp_cli
    ldr     r0, =t_out
    ldrb    r0, [r0, #3]
    EQ      RESP_CODE_CLI_REPLY
    ldr     r0, =.Lc_tz_6
    bl      comp_cli
    ldr     r0, =g_comp_tz_sec
    ldr     r0, [r0]
    EQ      21600

    /* Wake UI (manual mode=1, page=0) and checksum unsynced "--:--" home screen */
    ldr     r0, =t_tmp
    movs    r1, #24
    bl      memzero
    ldr     r0, =t_tmp
    movs    r1, #1
    strb    r1, [r0, #0]            /* MANUAL lit */
    ldr     r0, =t_nodeA
    movw    r1, #1000
    bl      render
    EQ      1
    bl      fb_sum
    mov     r8, r0                  /* r8 = sum("--:--") */

    /* --- 2. Encrypted #time (0xE4) GRP_DATA beacon steps clock forward --- */
    ldr     r4, =t_nodeA
    movw    r0, #5000
    str     r0, [r4, #NODE_OFF_UPTIME_MS]
    movs    r0, #0
    str     r0, [r4, #NODE_OFF_RTC_SEC]

    ldr     r0, =TS_MS_LO
    ldr     r1, =TS_MS_HI
    ldr     r2, =.Lv_nonce
    bl      build_token

    /* Plaintext (94B) in t_in: [0x01, 0xFF, 91, gw_pub6, tok85] */
    ldr     r5, =t_in
    movs    r0, #0x01; strb r0, [r5, #0]
    movs    r0, #0xFF; strb r0, [r5, #1]
    movs    r0, #TIME_BEACON_PAYLOAD_LEN; strb r0, [r5, #2]
    adds    r0, r5, #3
    ldr     r1, =t_nodeB + NODE_OFF_PUB_KEY
    movs    r2, #6
    bl      memcpy8
    adds    r0, r5, #9
    ldr     r1, =t_tok
    movs    r2, #TIME_TOKEN_LEN
    bl      memcpy8

    /* #time secret32 = SHA-256("#time")[0..16] || 16x0x00 */
    ldr     r0, =t_secret
    movs    r1, #32
    bl      memzero
    ldr     r0, =t_secret
    ldr     r1, =.Lv_time_sec16
    movs    r2, #16
    bl      memcpy8

    ldr     r6, =t_pkt
    mov     r0, r6
    movw    r1, #PKT_STRUCT_SIZE
    bl      memzero
    movs    r0, #((MC_PT_GRP_DATA << 2) | MC_ROUTE_FLOOD)
    strb    r0, [r6, #PKT_OFF_HEADER]
    movs    r0, #TIME_CHAN_HASH
    strb    r0, [r6, #PKT_OFF_PAYLOAD]
    ldr     r0, =t_secret
    add     r1, r6, #(PKT_OFF_PAYLOAD + 1)
    mov     r2, r5
    movs    r3, #TIME_BEACON_PLAIN_LEN
    bl      mc_encrypt_then_mac
    NE      0
    adds    r0, r0, #1
    strh    r0, [r6, #PKT_OFF_PAYLOAD_LEN]

    ldr     r0, =g_comp_ts_dirty
    movs    r1, #0
    strb    r1, [r0]
    mov     r0, r6
    bl      c_rx
    EQ      0                       /* silent to app when #time not added */
    ldr     r0, =g_comp_ts_dirty
    ldrb    r0, [r0]
    EQ      1
    bl      mc_timesync_get_clock_state
    EQ      TIME_CLOCK_TRUSTED
    ldr     r0, [r4, #NODE_OFF_RTC_SEC]
    EQ      1792670000

    /* Replay / behind local clock -> rejected (beacon is forward-only) */
    ldr     r0, =1792670005
    str     r0, [r4, #NODE_OFF_RTC_SEC]
    ldr     r0, =g_comp_ts_dirty
    movs    r1, #0
    strb    r1, [r0]
    mov     r0, r6
    bl      c_rx
    EQ      0
    ldr     r0, =g_comp_ts_dirty
    ldrb    r0, [r0]
    EQ      0
    ldr     r0, [r4, #NODE_OFF_RTC_SEC]
    EQ      1792670005

    /* UI clock now renders HH:MM with +06:00 != "--:--", and changing tz to 0 changes HH:MM */
    mov     r0, r4
    movw    r1, #1001
    bl      render
    EQ      1
    bl      fb_sum
    mov     r9, r0                  /* r9 = sum(tz=+6) */
    subs    r0, r9, r8
    NE      0
    ldr     r0, =.Lc_tz_0
    bl      comp_cli
    mov     r0, r4
    movw    r1, #1002
    bl      render
    EQ      1
    bl      fb_sum
    mov     r10, r0                 /* r10 = sum(tz=0) */
    subs    r0, r10, r9
    NE      0
    subs    r0, r10, r8
    NE      0

    /* Restore UI prefs so global state stays clean */
    ldr     r0, =g_comp_ui_show_clock
    movs    r1, #0
    strb    r1, [r0]
    ldr     r0, =g_comp_tz_sec
    str     r1, [r0]

    /* --- 3. Gateway ADVERT (0x4000) -> ANON_REQ (0x1E) -> RESPONSE backward step --- */
    /* Build signed ADVERT from t_nodeB with app_data = [0x22, 0x00, 0x40] (REPEATER + FEAT1=0x4000)
     * arriving over 2 hops [0xA1, 0xB2] */
    mov     r0, r6
    movw    r1, #PKT_STRUCT_SIZE
    bl      memzero
    movs    r0, #((MC_PT_ADVERT << 2) | MC_ROUTE_FLOOD)
    strb    r0, [r6, #PKT_OFF_HEADER]
    movs    r0, #2
    strb    r0, [r6, #PKT_OFF_PATH_LEN]
    movs    r0, #0xA1; strb r0, [r6, #(PKT_OFF_PATH + 0)]
    movs    r0, #0xB2; strb r0, [r6, #(PKT_OFF_PATH + 1)]
    movs    r0, #103
    strh    r0, [r6, #PKT_OFF_PAYLOAD_LEN]
    add     r0, r6, #PKT_OFF_PAYLOAD
    ldr     r1, =t_nodeB + NODE_OFF_PUB_KEY
    movs    r2, #32
    bl      memcpy8
    ldr     r0, =1792660000
    str     r0, [r6, #(PKT_OFF_PAYLOAD + 32)]
    movs    r0, #(0x20 | MC_ADV_TYPE_REPEATER)
    strb    r0, [r6, #(PKT_OFF_PAYLOAD + 100)]
    movs    r0, #0x00
    strb    r0, [r6, #(PKT_OFF_PAYLOAD + 101)]
    movs    r0, #0x40
    strb    r0, [r6, #(PKT_OFF_PAYLOAD + 102)]

    /* Sign [pub32 | ts4 | app_data(3)] = 39B in t_in */
    mov     r0, r5
    add     r1, r6, #PKT_OFF_PAYLOAD
    movs    r2, #36
    bl      memcpy8
    adds    r0, r5, #36
    add     r1, r6, #(PKT_OFF_PAYLOAD + 100)
    movs    r2, #3
    bl      memcpy8
    add     r0, r6, #(PKT_OFF_PAYLOAD + 36)
    str     r0, [sp, #0]
    ldr     r0, =t_nodeB + NODE_OFF_PRV_KEY
    ldr     r1, =t_nodeB + NODE_OFF_PUB_KEY
    mov     r2, r5
    movs    r3, #39
    bl      mc_ed25519_sign

    mov     r0, r6
    bl      mc_advert_verify_packet
    EQ      1

    /* Deliver gateway ADVERT to Companion -> contact upserted AND gateway learned */
    mov     r0, r6
    bl      c_rx
    NE      0

    /* Build ANON_REQ (0x1E) -> verify reversed direct path [0xB2, 0xA1] */
    mov     r0, r4
    ldr     r1, =t_pkt2
    bl      mc_timesync_build_req
    EQ      1
    ldr     r7, =t_pkt2
    ldrb    r0, [r7, #PKT_OFF_HEADER]
    EQ      ((MC_PT_ANON_REQ << 2) | MC_ROUTE_DIRECT)
    ldrb    r0, [r7, #PKT_OFF_PATH_LEN]
    EQ      2
    ldrb    r0, [r7, #(PKT_OFF_PATH + 0)]
    EQ      0xB2
    ldrb    r0, [r7, #(PKT_OFF_PATH + 1)]
    EQ      0xA1

    /* Gateway decrypts ANON_REQ: [tag4 | 0x1E | reply_path_len(2) | A1 B2 | nonce8] */
    ldr     r0, =t_nodeB + NODE_OFF_PRV_KEY
    add     r1, r7, #(PKT_OFF_PAYLOAD + 1)
    ldr     r2, =t_secret
    bl      mc_ed25519_key_exchange
    EQ      1
    ldr     r0, =t_secret
    mov     r1, r5                  /* t_in = decrypted req */
    add     r2, r7, #(PKT_OFF_PAYLOAD + 33)
    ldrh    r3, [r7, #PKT_OFF_PAYLOAD_LEN]
    subs    r3, r3, #33
    bl      mc_mac_then_decrypt
    EQ      16                      /* 4 + 1 + 1 + 2 + 8 = 16 */
    ldrb    r0, [r5, #4]
    EQ      ANON_REQ_TYPE_TIME
    ldr     r8, [r5, #0]            /* save tag4 */

    /* Sign fresh token at 1792669985000 ms (20 s BEHIND t_nodeA's clock, inside 30 s sanity window!) */
    ldr     r0, =(TS_MS_LO - 15123)
    ldr     r1, =TS_MS_HI
    adds    r2, r5, #8              /* req nonce8 */
    bl      build_token

    /* Gateway builds MC_PT_RESPONSE: [dest=A, src=B, EtM([tag4 | 0(READY) | tok85])] */
    str     r8, [r5, #0]
    movs    r0, #TIME_STATUS_READY
    strb    r0, [r5, #4]
    adds    r0, r5, #5
    ldr     r1, =t_tok
    movs    r2, #TIME_TOKEN_LEN
    bl      memcpy8

    mov     r0, r6
    movw    r1, #PKT_STRUCT_SIZE
    bl      memzero
    movs    r0, #((MC_PT_RESPONSE << 2) | MC_ROUTE_DIRECT)
    strb    r0, [r6, #PKT_OFF_HEADER]
    ldrb    r0, [r4, #NODE_OFF_PUB_KEY]
    strb    r0, [r6, #(PKT_OFF_PAYLOAD + 0)]
    ldr     r1, =t_nodeB + NODE_OFF_PUB_KEY
    ldrb    r0, [r1]
    strb    r0, [r6, #(PKT_OFF_PAYLOAD + 1)]
    ldr     r0, =t_secret
    add     r1, r6, #(PKT_OFF_PAYLOAD + 2)
    mov     r2, r5
    movs    r3, #(5 + TIME_TOKEN_LEN)
    bl      mc_encrypt_then_mac
    NE      0
    adds    r0, r0, #2
    strh    r0, [r6, #PKT_OFF_PAYLOAD_LEN]

    /* Advance uptime by 400 ms (RTT = 400 ms <= 30 s) -> est = 1792669985200 ms -> 1792669985 s! */
    movw    r0, #5400
    str     r0, [r4, #NODE_OFF_UPTIME_MS]
    ldr     r0, =g_comp_ts_dirty
    movs    r1, #0
    strb    r1, [r0]
    mov     r0, r6
    bl      c_rx
    EQ      0                       /* consumed as time response despite gateway contact (62b4ab5) */
    ldr     r0, =g_comp_ts_dirty
    ldrb    r0, [r0]
    EQ      1
    ldr     r0, [r4, #NODE_OFF_RTC_SEC]
    EQ      1792669985

    /* --- 4. Repeater LoRa Admin ANON_REQ login + TXT_MSG "clock sync" --- */
    movs    r0, #MC_ADV_TYPE_REPEATER
    strb    r0, [r4, #NODE_OFF_ROLE]
    movw    r0, #1000
    str     r0, [r4, #NODE_OFF_RTC_SEC]
    add     r0, r4, #NODE_OFF_ADMIN_PASS
    ldr     r1, =.Ls_s3cret_pw
    movs    r2, #7
    bl      memcpy8

    /* Admin ANON_REQ login from t_nodeB: [dest_hash(1) | pub32 | EtM([ts4=2000 | "s3cret\0"])] */
    movw    r0, #2000
    str     r0, [r5, #0]
    adds    r0, r5, #4
    ldr     r1, =.Ls_s3cret_pw
    movs    r2, #7
    bl      memcpy8
    mov     r0, r6
    movw    r1, #PKT_STRUCT_SIZE
    bl      memzero
    movs    r0, #((MC_PT_ANON_REQ << 2) | MC_ROUTE_FLOOD)
    strb    r0, [r6, #PKT_OFF_HEADER]
    ldrb    r0, [r4, #NODE_OFF_PUB_KEY]
    strb    r0, [r6, #PKT_OFF_PAYLOAD]
    add     r0, r6, #(PKT_OFF_PAYLOAD + 1)
    ldr     r1, =t_nodeB + NODE_OFF_PUB_KEY
    movs    r2, #32
    bl      memcpy8
    ldr     r0, =t_secret
    add     r1, r6, #(PKT_OFF_PAYLOAD + 33)
    mov     r2, r5
    movs    r3, #11
    bl      mc_encrypt_then_mac
    adds    r0, r0, #33
    strh    r0, [r6, #PKT_OFF_PAYLOAD_LEN]

    mov     r0, r4
    mov     r1, r6
    mov     r2, r7                  /* out_reply_pkt = t_pkt2 */
    movs    r3, #0
    bl      mc_repeater_rx_admin_pkt
    EQ      1
    ldrb    r0, [r7, #PKT_OFF_HEADER]
    EQ      ((MC_PT_RESPONSE << 2) | MC_ROUTE_FLOOD)

    /* Admin TXT_MSG "clock sync" at sender_ts = 1792680000 -> rtc_sec becomes 1792680001 (+1s)! */
    ldr     r0, =1792680000
    str     r0, [r5, #0]
    movs    r0, #(MC_TXT_TYPE_CLI_DATA << 2)
    strb    r0, [r5, #4]
    adds    r0, r5, #5
    ldr     r1, =.Lc_clk_sync
    movs    r2, #11
    bl      memcpy8
    mov     r0, r6
    movw    r1, #PKT_STRUCT_SIZE
    bl      memzero
    movs    r0, #((MC_PT_TXT_MSG << 2) | MC_ROUTE_FLOOD)
    strb    r0, [r6, #PKT_OFF_HEADER]
    ldrb    r0, [r4, #NODE_OFF_PUB_KEY]
    strb    r0, [r6, #(PKT_OFF_PAYLOAD + 0)]
    ldr     r1, =t_nodeB + NODE_OFF_PUB_KEY
    ldrb    r0, [r1]
    strb    r0, [r6, #(PKT_OFF_PAYLOAD + 1)]
    ldr     r0, =t_secret
    add     r1, r6, #(PKT_OFF_PAYLOAD + 2)
    mov     r2, r5
    movs    r3, #16
    bl      mc_encrypt_then_mac
    adds    r0, r0, #2
    strh    r0, [r6, #PKT_OFF_PAYLOAD_LEN]

    mov     r0, r4
    mov     r1, r6
    mov     r2, r7
    movs    r3, #0
    bl      mc_repeater_rx_admin_pkt
    EQ      1
    ldr     r0, [r4, #NODE_OFF_RTC_SEC]
    EQ      1792680001

    /* If repeater clock is ahead (1792690000), "clock sync" at 1792680010 refuses backward step */
    ldr     r0, =1792690000
    str     r0, [r4, #NODE_OFF_RTC_SEC]
    ldr     r0, =1792680010
    str     r0, [r5, #0]
    ldr     r0, =t_secret
    add     r1, r6, #(PKT_OFF_PAYLOAD + 2)
    mov     r2, r5
    movs    r3, #16
    bl      mc_encrypt_then_mac
    adds    r0, r0, #2
    strh    r0, [r6, #PKT_OFF_PAYLOAD_LEN]
    mov     r0, r4
    mov     r1, r6
    mov     r2, r7
    movs    r3, #0
    bl      mc_repeater_rx_admin_pkt
    EQ      1
    ldr     r0, [r4, #NODE_OFF_RTC_SEC]
    EQ      1792690000
    /* Decrypt CLI reply in t_pkt2 and verify "ERR" prefix */
    ldr     r0, =t_secret
    ldr     r1, =t_out
    add     r2, r7, #(PKT_OFF_PAYLOAD + 2)
    ldrh    r3, [r7, #PKT_OFF_PAYLOAD_LEN]
    subs    r3, r3, #2
    bl      mc_mac_then_decrypt
    NE      0
    ldr     r0, =t_out + 5
    ldr     r1, =.Le_clk_back
    movs    r2, #28
    bl      memeq
    EQ      1

    add     sp, sp, #8
    ldr     r0, =.Ln_ts_live
    bl      t_end
    pop     {r4-r10, pc}
    .ltorg


/* ----------------------------------------------------------------------------
 * #27 effective-BW CAD timeout (only when arch/arm/radio/sx1262.S is linked)
 * ---------------------------------------------------------------------------- */
    .type test_sx1262_cad_27, %function
    .thumb_func
test_sx1262_cad_27:
    push    {r4, lr}
    ldr     r0, =sx1262_cad_timeout_ms
    cbnz    r0, 1f
    ldr     r0, =.Ls_skip
    bl      sys_write_str
    ldr     r0, =.Ln_cad
    bl      sys_write_str
    ldr     r0, =.Ls_nl
    bl      sys_write_str
    pop     {r4, pc}
1:
    bl      t_begin
    ldr     r4, =t_misc
    /* SF12 @ 7.8 kHz (eff 7812 Hz): 3 * 4096 * 1000 / 7812 + 20 = 1592 ms (>> old fixed timeout) */
    movw    r0, #7810
    str     r0, [r4, #RCFG_OFF_BW_HZ]
    movs    r0, #12
    strb    r0, [r4, #RCFG_OFF_SF]
    mov     r0, r4
    bl      sx1262_cad_timeout_ms
    EQ      1592
    /* SF8 @ 62.5 kHz: 3 * 256 * 1000 / 62500 + 20 = 32 ms */
    ldr     r0, =62500
    str     r0, [r4, #RCFG_OFF_BW_HZ]
    movs    r0, #8
    strb    r0, [r4, #RCFG_OFF_SF]
    mov     r0, r4
    bl      sx1262_cad_timeout_ms
    EQ      32
    ldr     r0, =.Ln_cad
    bl      t_end
    pop     {r4, pc}
    .ltorg


/* ============================================================================
 * Read-only data
 * ============================================================================ */
    .section .rodata
    .align 2
.Lv_seed_a:
    .byte 0x11,0x22,0x33,0x44,0x55,0x66,0x77,0x88,0x99,0xAA,0xBB,0xCC,0xDD,0xEE,0xFF,0x01
    .byte 0x02,0x03,0x04,0x05,0x06,0x07,0x08,0x09,0x0A,0x0B,0x0C,0x0D,0x0E,0x0F,0x10,0x12
.Lv_seed_b:
    .byte 0xAA,0xBB,0xCC,0xDD,0xEE,0xFF,0x00,0x11,0x22,0x33,0x44,0x55,0x66,0x77,0x88,0x99
    .byte 0x98,0x87,0x76,0x65,0x54,0x43,0x32,0x21,0x10,0x0F,0x1E,0x2D,0x3C,0x4B,0x5A,0x69
.Lv_peer6:      .byte 0xC1, 0xC2, 0xC3, 0xC4, 0xC5, 0xC6
    .align 2
.Ls_hexdig:     .ascii "0123456789ABCDEF"
.Ls_pass:       .asciz "[PASS] "
.Ls_fail:       .asciz "[FAIL] "
.Ls_skip:       .asciz "[SKIP] "
.Ls_nl:         .asciz "\n"
.Ls_chk:        .asciz "    chk#"
.Ls_got:        .asciz " got=0x"
.Ls_exp:        .asciz " exp=0x"
.Ls_at:         .asciz " @0x"
.Ls_summary_ok:   .asciz "=== ALL ARM PHASE 2 (meshcore-rs ext) TESTS PASSED ===\n"
.Ls_summary_fail: .asciz "=== ARM PHASE 2 TESTS FAILED ===\n"
.Ls_ok:         .asciz "OK"
.Ls_gt:         .asciz "> "
.Ls_ver:        .asciz "v1.18.0-asm"
.Ls_hello:      .asciz "hello"
.Ls_europe:     .asciz "#Europe"
.Lc_sg_pw:      .asciz "set guest.password s3cret"
.Lc_gg_pw:      .asciz "get guest.password"
.Le_gg_pw:      .asciz "> s3cret"
.Lc_sg_empty:   .asciz "set guest.password"
.Lc_so_info:    .asciz "set owner.info Ivan Omsk"
.Lc_go_info:    .asciz "get owner.info"
.Le_go_info:    .asciz "> Ivan Omsk"
.Lc_so_empty:   .asciz "set owner.info"
.Lc_mcrs:       .asciz "mcrs"
.Le_mcrs:       .asciz "> MCRS v3"
.Lc_fw:         .asciz "fw"
.Le_fw:         .asciz "> v1.18.0-asm"
.Lc_seen_100:   .asciz "set seen.size 100"
.Lc_seen_513:   .asciz "set seen.size 513"
.Le_seen_err:   .asciz "Error: range is 160-512"
.Lc_seen_256:   .asciz "set seen.size 256"
.Le_seen_256:   .asciz "OK - seen table size 256"
.Lc_gseen:      .asciz "get seen.size"
.Le_gseen:      .asciz "> 256"
.Lc_fttl_30:    .asciz "set flood.ttl 30"
.Le_fttl_30:    .asciz "OK - flood ttl 30s"
.Lc_fttl_3:     .asciz "set flood.ttl 3"
.Le_fttl_err:   .asciz "Error: 0 (off) or 5-60 seconds"
.Lc_fttl_off:   .asciz "set flood.ttl off"
.Le_fttl_off:   .asciz "OK - flood ttl off"
.Lc_gfttl:      .asciz "get flood.ttl"
.Le_gfttl0:     .asciz "> 0"
.Lc_dc_1:       .asciz "set dutycycle 1"
.Lc_gdc:        .asciz "get dutycycle"
.Le_gdc1:       .asciz "> 1%"
.Lc_dc_0:       .asciz "set dutycycle 0"
.Le_dc_err:     .asciz "ERROR: dutycycle must be 1-100"
.Ln_adv58:      .asciz "#58 ADVERT unsigned tail rejected (verify + mesh, seen not poisoned)"
.Ln_hops:       .asciz "#50/#32 TRACE/FLOOD capped at 63 hops, reserved hash mode + misaligned trace dropped"
.Ln_comp:       .asciz "#57/#49 SET_DEFAULT_FLOOD_SCOPE truncation + 176B frame cap + 0x70 wiring"
.Ln_cli:        .asciz "#22/#23/#28 repeater CLI: empty resets, mcrs, fw, seen.size, flood.ttl, dutycycle"
.Ln_dyncr:      .asciz "dyncr: mc_radio_dynamic_cr 15/7 dB margins"
.Ln_mcrs_acl:   .asciz "MCRS v3 SUB_INFO + #31 SUB_ACL_PAGE pagination"
.Ln_mcrs_pd:    .asciz "MCRS v3 SEND_PEER_DATA (ECDH+EtM, <=150B, ACK) + SYNC_PEER_DATA queue"
.Ln_ack:        .asciz "32-slot expected ACK table (8 primary + 24 overflow)"
.Ln_fg:         .asciz "flood.guard: 32-pkt dedup + 20s PATH/ACK + <=2-hop/180s short-route guard"
.Ln_pass:       .asciz "pass throttle: 10 bad / 10 min monotonic lockout"
.Ln_duty:       .asciz "#23/#28 shared duty-cycle budget (af 1..99)"
.Ls_russia:     .asciz "#Russia"
.Ls_hi_all:     .asciz "hi all"
.Lc_room_post:  .asciz "room.post hello"
.Le_room_empty: .asciz "ERR empty message"
.Lc_room_rep:   .asciz "set repeat on"
.Le_room_rep:   .asciz "ERR - repeat now deprecated"
.Lc_room_role:  .asciz "get role"
.Le_room_role:  .asciz "> room_server"
.Lc_room_nbr:   .asciz "neighbors"
.Le_room_nbr:   .asciz "not supported"
.Ls_ts_ctx:     .ascii "meshcore-time/1"
.Lv_nonce:      .byte 0x01, 0x23, 0x45, 0x67, 0x89, 0xAB, 0xCD, 0xEF, 0x10
.Ls_abcde:      .asciz "abcde"
.Ls_lvsitanos:  .asciz "LVSITANOS"
.Ls_wrong_secret: .asciz "LVSITANOX"
.Ls_mqtt_x:     .asciz "mqtt_x"
.Ls_meshcore:   .asciz "meshcore"
.Lv_mqtt_conn:  .byte 0x10, 38, 0, 4, 'M', 'Q', 'T', 'T', 4, 0xC2, 0, 30, 0, 6, 'm', 'q', 't', 't', '_', 'x'
.Ls_a_b:        .asciz "a/b"
.Ls_hi:         .asciz "hi"
.Lv_mqtt_pub:   .byte 0x33, 9, 0, 3, 'a', '/', 'b', 0, 7, 'h', 'i'
.Ls_t:          .asciz "t"
.Ls_Hello:      .asciz "Hello"
.Lv_ws_mask:    .byte 0x37, 0xfa, 0x21, 0x3d
.Lv_ws_hello:   .byte 0x81, 0x85, 0x37, 0xfa, 0x21, 0x3d, 0x7f, 0x9f, 0x4d, 0x51, 0x58
.Lv_zero4:      .byte 0, 0, 0, 0
.Lv_seed9:      .fill 32, 1, 9
.Ls_aud:        .asciz "agent.ommesh.ru"
.Le_jwt_hdr_payload:
    .ascii "eyJhbGciOiJFZDI1NTE5IiwidHlwIjoiSldUIn0."
    .ascii "eyJwdWJsaWNLZXkiOiJGRDE3MjQzODVBQTBDNzVCNjRGQjc4Q0Q2MDJGQTFEOTkxRkRFQkY3NkIxM0M1OEVENzAyRUFDODM1RTlGNjE4IiwiYXVkIjoiYWdlbnQub21tZXNoLnJ1IiwiaWF0IjoxNzkyNjcwMDAwLCJleHAiOjE3OTI2NzM2MDB9"
    .ascii "."
    .byte 0
.Ln_regions:    .asciz "Regions: #Europe=0xA347 #Russia=0x4068 + scoped/wildcard flood filter"
.Ln_room:       .asciz "Room Server: subscribers, post ring, push ACK, room CLI"
.Ln_ts:         .asciz "Signed TimeSync: meshcore-time/1 Ed25519 + key_id + beacon fwd-only + RTT<=30s"
.Ln_bridge:     .asciz "Bridge: Fletcher-16 + LVSITANOS + anti-loop + tamper/secret reject"
.Ln_uplink:     .asciz "Uplink: MQTT CONNECT/PUBLISH + WS RFC6455 + Ed25519 JWT verified"
.Ls_snapA:      .asciz "snapA"
.Ls_snapB:      .asciz "snapB-longer"
.Ls_cfg1:       .asciz "cfg-v1"
.Ls_cfg2:       .asciz "cfg-v2"
.Ls_cfg3:       .asciz "cfg-v3"
    .align 2
.Ls_rescue:     .ascii "MCRS-LNTlivedata"
.Ls_littlefs:   .ascii "littlefs"
.Ls_main_id:    .ascii "_main.id"
.Le_crash3:     .asciz "E03 pc=00012345 lr=00023456 mm=20001000 r7"
.Le_crash8:     .asciz "E08 sd=0x1001 pc=00027a10 info=0x2a"
.Le_crash2:     .asciz "E02 oom=512 pc=0800abcd lr=08001234"
.Ln_log:        .asciz "#54/#55/#51/#26/#33 power-fail-safe log: magic last, ambiguous commit, torn header, nWRITE<=2, no wipe"
.Ln_pair:       .asciz "#59 double-sector blob: peer read error never erases the live slot"
.Ln_rescue:     .asciz "#61/#62 rescue retire zeroes magic in place (no erase, conservative on error)"
.Ln_lfs:        .asciz "LittleFS v1 upstream _main.id (superblock + dir CRC + CTZ) key migration"
.Ln_crash:      .asciz "Crash log E01..E08 record + format"
.Ln_noise:      .asciz "Noise floor: 64-sample batch, spike filter, stuck-low reopen, silent ignore, -120 clamp"
.Lv_lpp1:       .byte 2, 116, 0x01, 0x9D, 2, 117, 0xFF, 0xF4, 2, 128, 0, 0, 1, 103, 0xFF, 0xE7
.Lv_lpp2:       .byte 2, 104, 0x5C, 2, 115, 0x27, 0x94
                .byte 3, 0x88, 0x08, 0x65, 0x3D, 0x0B, 0x33, 0x8E, 0x00, 0x32, 0xFA
                .byte 2, 128, 0x00, 0x19
.Lv_ina219:     .byte 0x20, 0x52, 0xFF, 0x85, 0x00, 0x32
.Lv_ina226_a:   .byte 0x0C, 0x80, 0x10, 0x00, 0x80, 0x00
.Lv_ina226_b:   .byte 0x0C, 0x80, 0xF0, 0x00, 0x9C, 0x40
.Lv_bme_calib:  .byte 0x70, 0x6B, 0x43, 0x67, 0x18, 0xFC          /* t1 t2 t3 */
                .byte 0x7D, 0x8E, 0x43, 0xD6, 0xD0, 0x0B          /* p1 p2 p3 */
                .byte 0x27, 0x0B, 0x8C, 0x00, 0xF9, 0xFF          /* p4 p5 p6 */
                .byte 0x8C, 0x3C, 0xF8, 0xC6, 0x70, 0x17          /* p7 p8 p9 */
                .byte 0x00, 75                                    /* -, h1 */
                .byte 0x6A, 0x01, 0x00, 0x13, 0x0D, 0x00, 30      /* h2 h3 E4 E5 E6 h6 */
.Lv_bme_data:   .byte 0x65, 0x5A, 0xC0, 0x7E, 0xED, 0x00, 0x80, 0x00
.Lv_sht_a:      .byte 0x66, 0x66, 0x93, 0x80, 0x00, 0xA2
.Lv_sht_lo:     .byte 0x66, 0x66, 0x93, 0x00, 0x00, 0x81
.Lv_sht_hi:     .byte 0x66, 0x66, 0x93, 0xFF, 0xFF, 0xAC
.Lv_sht_bad:    .byte 0x66, 0x66, 0x94, 0x80, 0x00, 0xA2
.Lv_ds_leap:    .byte 0x59, 0x59, 0x23, 5, 0x29, 0x02, 0x24
.Lv_ds_2000:    .byte 0, 0, 0, 7, 1, 1, 0
.Lv_ds_12h:     .byte 0x59, 0x59, 0x71, 5, 0x29, 0x02, 0x24
.Lv_ds_feb29_23: .byte 0, 0, 0, 4, 0x29, 0x02, 0x23
.Lv_ds_century: .byte 0, 0, 0, 4, 0x01, 0x81, 0x24
.Lv_ds_badbcd:  .byte 0x5A, 0, 0, 4, 0x01, 0x01, 0x24
.Lv_desc_pec:   .byte 0x01, 0x90, 0x8B
.Lv_desc_badpec: .byte 0x01, 0x90, 0x8C
.Lv_desc_neg:   .byte 0xFF, 0x38
.Lv_desc_le:    .byte 0x90, 0x01
.Lv_desc_w3:    .byte 0x01, 0x00, 0x00, 0, 0, 0, 0, 0
.Lg_rmc1:       .asciz "$GNRMC,235959.00,A,5501.2345,N,07324.5678,E,0.02,,301126,,,A*55"
.Lg_gga1:       .asciz "$GNGGA,000000.00,5501.2345,N,07324.5678,E,1,09,0.9,130.5,M,0.0,M,,*4A"
.Lg_rmc2:       .asciz "$GNRMC,000000.00,A,5501.2345,N,07324.5678,E,0.02,,011226,,,A*55"
.Lg_rmc1_bad:   .asciz "$GNRMC,235959.00,A,5501.2345,N,07324.5678,E,0.02,,301126,,,A*56"
.Lg_rmc_leap:   .asciz "$GPRMC,000000,A,5501.2345,S,07324.5678,W,0.02,,290224,,,A*63\r\n"
.Lg_rmc_apr31:  .asciz "$GNRMC,120000.00,A,5501.2345,N,07324.5678,E,0.02,,310426,,,A*52"
.Lg_rmc_feb29_25: .asciz "$GPRMC,120000,A,5501.2345,N,07324.5678,E,0.02,,290225,,,A*6E"
.Lg_rmc_sec60:  .asciz "$GPRMC,235960,A,5501.2345,N,07324.5678,E,0.02,,301126,,,A*6F"
.Lg_rmc_void:   .asciz "$GNRMC,101010.00,V,,,,,,,301126,,,N*65"
.Ln_lpp:        .asciz "CayenneLPP exact wire bytes (volt/curr/power/temp/hum/baro/gps)"
.Ln_power:      .asciz "INA219 0x399F + INA226 #42 unsigned power / #43 DIE_ID 0x2261 / #34 triggered"
.Ln_env:        .asciz "BME280 Bosch integer (25.08C/100653Pa/69.81%) + SHT3x/SHT4x CRC-8 + clamps"
.Ln_ds:         .asciz "#37 DS3231 BCD UTC: leap day, 12h, OSF/EOSC/century/BCD rejects"
.Ln_desc:       .asciz "Linear sensor descriptor ax+b (BE/LE, signed, 1..4B, SMBus PEC)"
.Ln_gps:        .asciz "#48 GPS NMEA: checksum + coherent UTC only from valid RMC + 5s freshness"
.Ln_btn:        .asciz "UI button: click=NEXT, double=BACK, hold=ACT"
.Ln_ui:         .asciz "UI render: auto/manual/off + ASCII/Cyrillic glyphs + role-split pages"
.Ln_ts_live:    .asciz "Live Clock Sync: #time GRP_DATA + ADVERT 0x4000/ANON_REQ 0x1E/RESPONSE + UI tz + LoRa clock sync"
.Ln_cad:        .asciz "#27 SX1262 effective-BW CAD timeout"
.Lc_ui_clk1:    .asciz "set ui.show_clock 1"
.Lc_tz_6:       .asciz "set tz.offset 6"
.Lc_tz_0:       .asciz "set tz.offset 0"
.Lc_adm_pw:     .asciz "password s3cret"
.Ls_s3cret_pw:  .asciz "s3cret"
.Lc_clk_sync:   .asciz "clock sync"
.Le_clk_back:   .asciz "ERR: clock cannot go backwards"
    .align 2
.Lv_time_sec16:
    .byte 0x5d,0x13,0x04,0x3d,0x9a,0x5e,0x61,0xbc,0x61,0xae,0xb6,0x32,0x08,0xf5,0xc6,0x4e
