/* ============================================================================
 * MeshCore Pure ARM Thumb-2 — v1.19 Common CLI Extensions & Shared State
 *   - #4014: get/set ro.password, password <pw> conflict checks
 *   - #3682: get/set flood.max.unscoped, get/set flood.max.advert
 *   (Extended in Packets 3 & 4 with advert.loc, adc.multiplier, ble.name,
 *    fractional tz.offset, and periodic GPS CLI commands.)
 * ============================================================================ */
    .syntax unified
    .thumb
    .include "meshcore_consts.inc"

    .bss
    .align 2
    .global g_rptr_ro_pass
g_rptr_ro_pass:     .space 16       /* NUL-terminated read-only password (#4014) */
    .global g_comp_ble_name
g_comp_ble_name:    .space 32       /* NUL-terminated custom BLE name (#3754) */
    .global g_gps_cli_cfg
g_gps_cli_cfg:      .space 16       /* +0 mode, +1 first_fix_done, +2 period_s, +4..15 timers */

    .text

/* ---- Local bounded buffer writers (r8=resp, r9=pos, r10=cap) ---- */
    .type _v19_putc, %function
    .thumb_func
_v19_putc:
    cmp     r9, r10
    bhs     1f
    strb    r0, [r8, r9]
    adds    r9, r9, #1
1:  bx      lr

    .type _v19_puts, %function
    .thumb_func
_v19_puts:
    push    {r4, lr}
    mov     r4, r0
1:  ldrb    r0, [r4], #1
    cbz     r0, 2f
    bl      _v19_putc
    b       1b
2:  pop     {r4, pc}

    .type _v19_put_u32, %function
    .thumb_func
_v19_put_u32:
    push    {r4-r6, lr}
    sub     sp, sp, #16
    movs    r4, #0
    movs    r5, #10
    cmp     r0, #0
    bne     1f
    movs    r0, #'0'
    bl      _v19_putc
    b       3f
1:  cbz     r0, 2f
    udiv    r6, r0, r5
    mls     r1, r6, r5, r0
    adds    r1, r1, #'0'
    strb    r1, [sp, r4]
    adds    r4, r4, #1
    mov     r0, r6
    b       1b
2:  cbz     r4, 3f
    subs    r4, r4, #1
    ldrb    r0, [sp, r4]
    bl      _v19_putc
    b       2b
3:  add     sp, sp, #16
    pop     {r4-r6, pc}

/* u32 _v19_eq(const u8 *s, u32 len, const char *lit) -> 1/0 */
    .type _v19_eq, %function
    .thumb_func
_v19_eq:
    movs    r3, #0
1:  ldrb    r12, [r2, r3]
    cmp     r12, #0
    beq     2f
    cmp     r3, r1
    bhs     3f
    push    {r0}
    ldrb    r0, [r0, r3]
    cmp     r0, r12
    pop     {r0}
    bne     3f
    adds    r3, r3, #1
    b       1b
2:  cmp     r3, r1
    bne     3f
    movs    r0, #1
    bx      lr
3:  movs    r0, #0
    bx      lr

/* u32 _v19_starts(const u8 *s, u32 len, const char *lit) -> prefix_len or 0 */
    .type _v19_starts, %function
    .thumb_func
_v19_starts:
    movs    r3, #0
1:  ldrb    r12, [r2, r3]
    cmp     r12, #0
    beq     2f
    cmp     r3, r1
    bhs     3f
    push    {r0}
    ldrb    r0, [r0, r3]
    cmp     r0, r12
    pop     {r0}
    bne     3f
    adds    r3, r3, #1
    b       1b
2:  mov     r0, r3
    bx      lr
3:  movs    r0, #0
    bx      lr

/* u32 _v19_parse_u32(const u8 *s, u32 len, u32 *out) -> 1/0 */
    .type _v19_parse_u32, %function
    .thumb_func
_v19_parse_u32:
    push    {r4-r6, lr}
    cmp     r1, #0
    beq     .Lpu_fail
    movs    r4, #0                  /* acc */
    movs    r5, #0                  /* i */
    movs    r6, #10
1:  cmp     r5, r1
    bhs     2f
    ldrb    r12, [r0, r5]
    subs    r12, r12, #'0'
    cmp     r12, #9
    bhi     .Lpu_fail
    mul     r4, r4, r6
    add     r4, r4, r12
    adds    r5, r5, #1
    b       1b
2:  str     r4, [r2]
    movs    r0, #1
    pop     {r4-r6, pc}
.Lpu_fail:
    movs    r0, #0
    pop     {r4-r6, pc}

/* Helper: _v19_eq_cstr(const u8 *s, u32 len, const char *cstr) -> 1/0 (capped at 15B) */
    .type _v19_eq_cstr, %function
    .thumb_func
_v19_eq_cstr:
    cmp     r1, #15
    it      hi
    movhi   r1, #15
    b       _v19_eq

/* ============================================================================
 * u32 mc_v119_pw_conflict(const NodeState *node, const u8 *pw, u32 pw_len, u32 kind)
 *   kind: 0=admin, 1=guest, 2=ro
 *   Returns 1 if password collides with another active password, 0 if OK.
 * ============================================================================ */
    .section .text.mc_v119_cli, "ax", %progbits
    .balign 4
    .global mc_v119_pw_conflict
    .type mc_v119_pw_conflict, %function
    .thumb_func
mc_v119_pw_conflict:
    push    {r4-r7, lr}
    mov     r4, r0                  /* node */
    mov     r5, r1                  /* pw */
    mov     r6, r2                  /* pw_len */
    mov     r7, r3                  /* kind */
    cmp     r6, #0
    beq     .Lpwc_ok
    cmp     r6, #15
    it      hi
    movhi   r6, #15

    /* Check against admin_pass if kind != 0 */
    cmp     r7, #0
    beq     .Lpwc_chk_guest
    mov     r0, r5
    mov     r1, r6
    add     r2, r4, #NODE_OFF_ADMIN_PASS
    bl      _v19_eq_cstr
    cmp     r0, #0
    bne     .Lpwc_hit

.Lpwc_chk_guest:
    /* Check against guest_pass if kind != 1 (and guest_pass[0] != 0) */
    cmp     r7, #1
    beq     .Lpwc_chk_ro
    add     r2, r4, #NODE_OFF_GUEST_PASS
    ldrb    r0, [r2, #0]
    cmp     r0, #0
    beq     .Lpwc_chk_ro
    mov     r0, r5
    mov     r1, r6
    bl      _v19_eq_cstr
    cmp     r0, #0
    bne     .Lpwc_hit

.Lpwc_chk_ro:
    /* Check against g_rptr_ro_pass if kind != 2 (and g_rptr_ro_pass[0] != 0) */
    cmp     r7, #2
    beq     .Lpwc_ok
    ldr     r2, =g_rptr_ro_pass
    ldrb    r0, [r2, #0]
    cmp     r0, #0
    beq     .Lpwc_ok
    mov     r0, r5
    mov     r1, r6
    bl      _v19_eq_cstr
    cmp     r0, #0
    bne     .Lpwc_hit

.Lpwc_ok:
    movs    r0, #0
    pop     {r4-r7, pc}
.Lpwc_hit:
    movs    r0, #1
    pop     {r4-r7, pc}
    .size mc_v119_pw_conflict, . - mc_v119_pw_conflict

/* ============================================================================
 * u32 mc_v119_cli_ext(NodeState *node, const u8 *cmd, u32 cmd_len,
 *                     u8 *resp, u32 resp_cap) -> resp_len (0 if unhandled)
 * Register map: r4=node, r5=cmd, r6=cmd_len, r8=resp, r9=pos, r10=cap
 * ============================================================================ */
    .balign 4
    .global mc_v119_cli_ext
    .type mc_v119_cli_ext, %function
    .thumb_func
mc_v119_cli_ext:
    push    {r4-r10, lr}            /* 32B -> resp_cap at [sp,#32] */
    sub     sp, sp, #16
    mov     r4, r0
    mov     r5, r1
    mov     r6, r2
    mov     r8, r3
    movs    r9, #0
    ldr     r10, [sp, #48]

    /* 1. "get ro.password" */
    mov     r0, r5
    mov     r1, r6
    ldr     r2, =.Ls_v19_get_ro
    bl      _v19_eq
    cmp     r0, #0
    beq     .Lv19_set_ro_bare
    ldr     r0, =.Ls_v19_gt
    bl      _v19_puts
    ldr     r0, =g_rptr_ro_pass
    bl      _v19_puts
    b       .Lv19_ret

    /* 2. "set ro.password" (clear) */
.Lv19_set_ro_bare:
    mov     r0, r5
    mov     r1, r6
    ldr     r2, =.Ls_v19_set_ro_bare
    bl      _v19_eq
    cmp     r0, #0
    beq     .Lv19_set_ro
    ldr     r1, =g_rptr_ro_pass
    movs    r0, #0
    strb    r0, [r1]
    ldr     r0, =.Ls_v19_ok
    bl      _v19_puts
    b       .Lv19_ret

    /* 3. "set ro.password <pw>" */
.Lv19_set_ro:
    mov     r0, r5
    mov     r1, r6
    ldr     r2, =.Ls_v19_set_ro
    bl      _v19_starts
    cmp     r0, #0
    beq     .Lv19_set_admin_pw
    add     r1, r5, r0
    sub     r2, r6, r0
    cmp     r2, #15
    it      hi
    movhi   r2, #15
    mov     r7, r1
    str     r2, [sp, #0]
    mov     r0, r4
    movs    r3, #2                  /* kind = ro */
    bl      mc_v119_pw_conflict
    cmp     r0, #0
    beq     1f
    ldr     r0, =.Ls_v19_err_ro
    bl      _v19_puts
    b       .Lv19_ret
1:  ldr     r2, [sp, #0]
    ldr     r3, =g_rptr_ro_pass
    movs    r0, #0
2:  cmp     r0, r2
    bhs     3f
    ldrb    r1, [r7, r0]
    strb    r1, [r3, r0]
    adds    r0, r0, #1
    b       2b
3:  movs    r1, #0
    strb    r1, [r3, r0]
    ldr     r0, =.Ls_v19_ok
    bl      _v19_puts
    b       .Lv19_ret

    /* 4. "password <pw>" (admin password change with #4014 conflict check) */
.Lv19_set_admin_pw:
    mov     r0, r5
    mov     r1, r6
    ldr     r2, =.Ls_v19_pw
    bl      _v19_starts
    cmp     r0, #0
    beq     .Lv19_get_fmu
    add     r1, r5, r0
    sub     r2, r6, r0
    cmp     r2, #15
    it      hi
    movhi   r2, #15
    mov     r7, r1
    str     r2, [sp, #0]
    mov     r0, r4
    movs    r3, #0                  /* kind = admin */
    bl      mc_v119_pw_conflict
    cmp     r0, #0
    beq     1f
    ldr     r0, =.Ls_v19_err_adm
    bl      _v19_puts
    b       .Lv19_ret
1:  ldr     r2, [sp, #0]
    add     r3, r4, #NODE_OFF_ADMIN_PASS
    movs    r0, #0
2:  cmp     r0, r2
    bhs     3f
    ldrb    r1, [r7, r0]
    strb    r1, [r3, r0]
    adds    r0, r0, #1
    b       2b
3:  movs    r1, #0
    strb    r1, [r3, r0]
    ldr     r0, =.Ls_v19_pw_now
    bl      _v19_puts
    add     r0, r4, #NODE_OFF_ADMIN_PASS
    bl      _v19_puts
    b       .Lv19_ret

    /* 5. "get flood.max.unscoped" */
.Lv19_get_fmu:
    mov     r0, r5
    mov     r1, r6
    ldr     r2, =.Ls_v19_get_fmu
    bl      _v19_eq
    cmp     r0, #0
    beq     .Lv19_set_fmu
    ldr     r0, =.Ls_v19_gt
    bl      _v19_puts
    ldrb    r0, [r4, #NODE_OFF_FLOOD_MAX_UNSCOPED]
    bl      _v19_put_u32
    b       .Lv19_ret

    /* 6. "set flood.max.unscoped <0..64>" */
.Lv19_set_fmu:
    mov     r0, r5
    mov     r1, r6
    ldr     r2, =.Ls_v19_set_fmu
    bl      _v19_starts
    cmp     r0, #0
    beq     .Lv19_get_fma
    add     r1, r5, r0
    sub     r2, r6, r0
    mov     r0, r1
    mov     r1, r2
    add     r2, sp, #4
    bl      _v19_parse_u32
    cmp     r0, #0
    beq     .Lv19_err_rng
    ldr     r0, [sp, #4]
    cmp     r0, #64
    bhi     .Lv19_err_rng
    strb    r0, [r4, #NODE_OFF_FLOOD_MAX_UNSCOPED]
    ldr     r0, =.Ls_v19_ok
    bl      _v19_puts
    b       .Lv19_ret

    /* 7. "get flood.max.advert" */
.Lv19_get_fma:
    mov     r0, r5
    mov     r1, r6
    ldr     r2, =.Ls_v19_get_fma
    bl      _v19_eq
    cmp     r0, #0
    beq     .Lv19_set_fma
    ldr     r0, =.Ls_v19_gt
    bl      _v19_puts
    ldrb    r0, [r4, #NODE_OFF_FLOOD_MAX_ADVERT]
    bl      _v19_put_u32
    b       .Lv19_ret

    /* 8. "set flood.max.advert <0..64>" */
.Lv19_set_fma:
    mov     r0, r5
    mov     r1, r6
    ldr     r2, =.Ls_v19_set_fma
    bl      _v19_starts
    cmp     r0, #0
    beq     .Lv19_unhandled
    add     r1, r5, r0
    sub     r2, r6, r0
    mov     r0, r1
    mov     r1, r2
    add     r2, sp, #4
    bl      _v19_parse_u32
    cmp     r0, #0
    beq     .Lv19_err_rng
    ldr     r0, [sp, #4]
    cmp     r0, #64
    bhi     .Lv19_err_rng
    strb    r0, [r4, #NODE_OFF_FLOOD_MAX_ADVERT]
    ldr     r0, =.Ls_v19_ok
    bl      _v19_puts
    b       .Lv19_ret

.Lv19_err_rng:
    ldr     r0, =.Ls_v19_err_rng
    bl      _v19_puts
    b       .Lv19_ret

.Lv19_unhandled:
    movs    r9, #0
.Lv19_ret:
    mov     r0, r9
    add     sp, sp, #16
    pop     {r4-r10, pc}
    .size mc_v119_cli_ext, . - mc_v119_cli_ext
    .ltorg

    .section .rodata
.Ls_v19_gt:             .asciz "> "
.Ls_v19_ok:             .asciz "OK"
.Ls_v19_err_rng:        .asciz "Err - out of range"
.Ls_v19_err_ro:         .asciz "Error, must differ from admin and guest passwords"
.Ls_v19_err_adm:        .asciz "Error, must differ from guest and ro passwords"
.Ls_v19_pw_now:         .asciz "password now: "
.Ls_v19_get_ro:         .asciz "get ro.password"
.Ls_v19_set_ro_bare:    .asciz "set ro.password"
.Ls_v19_set_ro:         .asciz "set ro.password "
.Ls_v19_pw:             .asciz "password "
.Ls_v19_get_fmu:        .asciz "get flood.max.unscoped"
.Ls_v19_set_fmu:        .asciz "set flood.max.unscoped "
.Ls_v19_get_fma:        .asciz "get flood.max.advert"
.Ls_v19_set_fma:        .asciz "set flood.max.advert "
