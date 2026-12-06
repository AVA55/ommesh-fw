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

    .weak g_comp_tz_sec
    .weak g_comp_ts_dirty
    .weak g_comp_gps_dirty
    .weak mc_v119_gps_cli
    .weak mc_cli_ext

    .bss
    .align 2
    .global g_rptr_ro_pass
g_rptr_ro_pass:     .space 16       /* NUL-terminated read-only password (#4014) */
    .global g_comp_ble_name
g_comp_ble_name:    .space 32       /* NUL-terminated custom BLE name (#3754) */
    .global g_gps_cli_cfg
g_gps_cli_cfg:      .space 24       /* periodic GPS FSM state (#3753, #3823, #3845) */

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

/* u32 _v19_parse_milli(const u8 *s, u32 len, u32 *out) -> 1/0 (0..10000 for 0.000..10.000) */
    .type _v19_parse_milli, %function
    .thumb_func
_v19_parse_milli:
    push    {r4-r7, lr}
    cmp     r1, #0
    beq     .Lpm_fail
    movs    r4, #0                  /* int part */
    movs    r5, #0                  /* i */
    movs    r6, #10
    movs    r7, #0                  /* saw digit */
.Lpm_int:
    cmp     r5, r1
    bhs     .Lpm_no_frac
    ldrb    r3, [r0, r5]
    cmp     r3, #'.'
    beq     .Lpm_dot
    subs    r3, r3, #'0'
    cmp     r3, #9
    bhi     .Lpm_fail
    movs    r7, #1
    mul     r4, r4, r6
    add     r4, r4, r3
    cmp     r4, #10
    bhi     .Lpm_fail
    adds    r5, r5, #1
    b       .Lpm_int
.Lpm_no_frac:
    cmp     r7, #0
    beq     .Lpm_fail
    movw    r3, #1000
    mul     r4, r4, r3
    b       .Lpm_done
.Lpm_dot:
    adds    r5, r5, #1
    movw    r3, #1000
    mul     r4, r4, r3
    movs    r6, #100                /* weight: 100, 10, 1 */
    movs    r12, #0                 /* frac digits */
.Lpm_frac:
    cmp     r5, r1
    bhs     .Lpm_frac_end
    ldrb    r3, [r0, r5]
    subs    r3, r3, #'0'
    cmp     r3, #9
    bhi     .Lpm_fail
    movs    r7, #1
    cmp     r6, #0
    beq     1f
    mla     r4, r3, r6, r4
    movs    r3, #10
    udiv    r6, r6, r3
1:  adds    r5, r5, #1
    b       .Lpm_frac
.Lpm_frac_end:
    cmp     r7, #0
    beq     .Lpm_fail
.Lpm_done:
    movw    r3, #10000
    cmp     r4, r3
    bhi     .Lpm_fail
    str     r4, [r2]
    movs    r0, #1
    pop     {r4-r7, pc}
.Lpm_fail:
    movs    r0, #0
    pop     {r4-r7, pc}

/* void _v19_put_milli(u32 val_x1000) -> prints "X.YYY" */
    .type _v19_put_milli, %function
    .thumb_func
_v19_put_milli:
    push    {r4-r6, lr}
    movw    r4, #1000
    udiv    r5, r0, r4              /* whole */
    mls     r6, r5, r4, r0          /* frac 0..999 */
    mov     r0, r5
    bl      _v19_put_u32
    movs    r0, #'.'
    bl      _v19_putc
    movs    r4, #100
    udiv    r0, r6, r4
    mls     r6, r0, r4, r6
    adds    r0, r0, #'0'
    bl      _v19_putc
    movs    r4, #10
    udiv    r0, r6, r4
    mls     r6, r0, r4, r6
    adds    r0, r0, #'0'
    bl      _v19_putc
    adds    r0, r6, #'0'
    bl      _v19_putc
    pop     {r4-r6, pc}

/* u32 _v19_parse_tz_q(const u8 *s, u32 len, i32 *out_q) -> 1/0 (quarter hours -48..+56) */
    .type _v19_parse_tz_q, %function
    .thumb_func
_v19_parse_tz_q:
    push    {r4-r7, lr}
    cmp     r1, #0
    beq     .Lptz_fail
    movs    r4, #0                  /* neg */
    movs    r5, #0                  /* i */
    ldrb    r3, [r0, #0]
    cmp     r3, #'-'
    bne     1f
    movs    r4, #1
    adds    r5, r5, #1
    b       2f
1:  cmp     r3, #'+'
    bne     2f
    adds    r5, r5, #1
2:  cmp     r5, r1
    bhs     .Lptz_fail
    movs    r6, #0                  /* hrs */
    movs    r7, #0                  /* digits */
.Lptz_hr:
    cmp     r5, r1
    bhs     .Lptz_nofrac
    ldrb    r3, [r0, r5]
    cmp     r3, #'.'
    beq     .Lptz_dot
    subs    r3, r3, #'0'
    cmp     r3, #9
    bhi     .Lptz_fail
    movs    r12, #10
    mul     r6, r6, r12
    add     r6, r6, r3
    cmp     r6, #14
    bhi     .Lptz_fail
    adds    r7, r7, #1
    adds    r5, r5, #1
    b       .Lptz_hr
.Lptz_nofrac:
    cmp     r7, #0
    beq     .Lptz_fail
    lsls    r6, r6, #2              /* hrs * 4 */
    b       .Lptz_sign
.Lptz_dot:
    cmp     r7, #0
    beq     .Lptz_fail
    adds    r5, r5, #1
    subs    r7, r1, r5              /* frac_len */
    cmp     r7, #1
    blo     .Lptz_fail
    cmp     r7, #2
    bhi     .Lptz_fail
    ldrb    r3, [r0, r5]
    subs    r3, r3, #'0'
    cmp     r3, #9
    bhi     .Lptz_fail
    movs    r12, #10
    mul     r3, r3, r12             /* d0 * 10 */
    cmp     r7, #2
    bne     3f
    adds    r5, r5, #1
    ldrb    r7, [r0, r5]
    subs    r7, r7, #'0'
    cmp     r7, #9
    bhi     .Lptz_fail
    add     r3, r3, r7              /* hundredths: 0, 25, 50, 75 */
3:  lsls    r6, r6, #2
    cmp     r3, #0
    beq     .Lptz_sign
    cmp     r3, #25
    it      eq
    addeq   r6, r6, #1
    beq     .Lptz_sign
    cmp     r3, #50
    it      eq
    addeq   r6, r6, #2
    beq     .Lptz_sign
    cmp     r3, #75
    it      eq
    addeq   r6, r6, #3
    beq     .Lptz_sign
    b       .Lptz_fail
.Lptz_sign:
    cmp     r4, #0
    beq     4f
    rsbs    r6, r6, #0
4:  cmn     r6, #48                 /* r6 < -48? */
    blt     .Lptz_fail
    cmp     r6, #56                 /* r6 > +56? */
    bgt     .Lptz_fail
    str     r6, [r2]
    movs    r0, #1
    pop     {r4-r7, pc}
.Lptz_fail:
    movs    r0, #0
    pop     {r4-r7, pc}

/* void _v19_put_tz_q(i32 q) -> prints "[-]H.0" / ".5" / ".25" / ".75" (#3617) */
    .type _v19_put_tz_q, %function
    .thumb_func
_v19_put_tz_q:
    push    {r4-r5, lr}
    mov     r4, r0
    cmp     r4, #0
    bge     1f
    movs    r0, #'-'
    bl      _v19_putc
    rsbs    r4, r4, #0
1:  lsrs    r0, r4, #2
    ands    r5, r4, #3
    bl      _v19_put_u32
    cmp     r5, #0
    beq     .Lptq_0
    cmp     r5, #1
    beq     .Lptq_25
    cmp     r5, #2
    beq     .Lptq_5
    ldr     r0, =.Ls_v19_q75
    bl      _v19_puts
    pop     {r4-r5, pc}
.Lptq_0:
    ldr     r0, =.Ls_v19_q0
    bl      _v19_puts
    pop     {r4-r5, pc}
.Lptq_25:
    ldr     r0, =.Ls_v19_q25
    bl      _v19_puts
    pop     {r4-r5, pc}
.Lptq_5:
    ldr     r0, =.Ls_v19_q5
    bl      _v19_puts
    pop     {r4-r5, pc}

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
    beq     .Lv19_get_aloc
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

    /* 9. "get advert.loc" (#3815) */
.Lv19_get_aloc:
    mov     r0, r5
    mov     r1, r6
    ldr     r2, =.Ls_v19_get_aloc
    bl      _v19_eq
    cmp     r0, #0
    beq     .Lv19_set_aloc
    ldrb    r0, [r4, #NODE_OFF_ADVERT_LOC_POLICY]
    cmp     r0, #ADVERT_LOC_NONE
    beq     1f
    cmp     r0, #ADVERT_LOC_SHARE
    beq     2f
    cmp     r0, #ADVERT_LOC_PREFS
    beq     3f
    ldr     r0, =.Ls_v19_err_pol
    bl      _v19_puts
    b       .Lv19_ret
1:  ldr     r0, =.Ls_v19_gt_none
    bl      _v19_puts
    b       .Lv19_ret
2:  ldr     r0, =.Ls_v19_gt_share
    bl      _v19_puts
    b       .Lv19_ret
3:  ldr     r0, =.Ls_v19_gt_prefs
    bl      _v19_puts
    b       .Lv19_ret

    /* 10. "set advert.loc <none|share|prefs>" (#3815) */
.Lv19_set_aloc:
    mov     r0, r5
    mov     r1, r6
    ldr     r2, =.Ls_v19_set_aloc
    bl      _v19_starts
    cmp     r0, #0
    beq     .Lv19_get_adc
    add     r7, r5, r0
    sub     r12, r6, r0
    str     r12, [sp, #0]
    mov     r0, r7
    mov     r1, r12
    ldr     r2, =.Ls_v19_none
    bl      _v19_eq
    cmp     r0, #0
    beq     1f
    movs    r0, #ADVERT_LOC_NONE
    b       4f
1:  mov     r0, r7
    ldr     r1, [sp, #0]
    ldr     r2, =.Ls_v19_share
    bl      _v19_eq
    cmp     r0, #0
    beq     2f
    movs    r0, #ADVERT_LOC_SHARE
    b       4f
2:  mov     r0, r7
    ldr     r1, [sp, #0]
    ldr     r2, =.Ls_v19_prefs
    bl      _v19_eq
    cmp     r0, #0
    beq     3f
    movs    r0, #ADVERT_LOC_PREFS
    b       4f
3:  ldr     r0, =.Ls_v19_err_pol
    bl      _v19_puts
    b       .Lv19_ret
4:  strb    r0, [r4, #NODE_OFF_ADVERT_LOC_POLICY]
    ldr     r0, =.Ls_v19_ok
    bl      _v19_puts
    b       .Lv19_ret

    /* 11. "get adc.multiplier" (#3785) */
.Lv19_get_adc:
    mov     r0, r5
    mov     r1, r6
    ldr     r2, =.Ls_v19_get_adc
    bl      _v19_eq
    cmp     r0, #0
    beq     .Lv19_set_adc
    ldr     r0, =.Ls_v19_gt
    bl      _v19_puts
    ldrh    r0, [r4, #NODE_OFF_ADC_MULT_X1000]
    bl      _v19_put_milli
    b       .Lv19_ret

    /* 12. "set adc.multiplier <0.0..10.0>" (#3785) */
.Lv19_set_adc:
    mov     r0, r5
    mov     r1, r6
    ldr     r2, =.Ls_v19_set_adc
    bl      _v19_starts
    cmp     r0, #0
    beq     .Lv19_get_ble
    add     r1, r5, r0
    sub     r2, r6, r0
    mov     r0, r1
    mov     r1, r2
    add     r2, sp, #4
    bl      _v19_parse_milli
    cmp     r0, #0
    beq     1f
    ldr     r7, [sp, #4]
    strh    r7, [r4, #NODE_OFF_ADC_MULT_X1000]
    cmp     r7, #0
    bne     2f
    ldr     r0, =.Ls_v19_adc_def
    bl      _v19_puts
    b       .Lv19_ret
2:  ldr     r0, =.Ls_v19_adc_set
    bl      _v19_puts
    mov     r0, r7
    bl      _v19_put_milli
    b       .Lv19_ret
1:  ldr     r0, =.Ls_v19_err_adc
    bl      _v19_puts
    b       .Lv19_ret

    /* 13. "get ble.name" (#3754) */
.Lv19_get_ble:
    mov     r0, r5
    mov     r1, r6
    ldr     r2, =.Ls_v19_get_ble
    bl      _v19_eq
    cmp     r0, #0
    beq     .Lv19_set_ble_bare
    ldr     r0, =.Ls_v19_gt
    bl      _v19_puts
    ldr     r7, =g_comp_ble_name
    ldrb    r0, [r7, #0]
    cmp     r0, #0
    beq     1f
    mov     r0, r7
    bl      _v19_puts
    b       .Lv19_ret
1:  ldr     r0, =.Ls_v19_mc_pfx
    bl      _v19_puts
    add     r0, r4, #NODE_OFF_NAME
    bl      _v19_puts
    b       .Lv19_ret

    /* 14. "set ble.name" (reset to default) */
.Lv19_set_ble_bare:
    mov     r0, r5
    mov     r1, r6
    ldr     r2, =.Ls_v19_set_ble_bare
    bl      _v19_eq
    cmp     r0, #0
    beq     .Lv19_set_ble
    ldr     r1, =g_comp_ble_name
    movs    r0, #0
    strb    r0, [r1]
    ldr     r0, =.Ls_v19_ble_rst
    bl      _v19_puts
    add     r0, r4, #NODE_OFF_NAME
    bl      _v19_puts
    ldr     r0, =.Ls_v19_reboot
    bl      _v19_puts
    b       .Lv19_ret

    /* 15. "set ble.name <name>" (#3754) */
.Lv19_set_ble:
    mov     r0, r5
    mov     r1, r6
    ldr     r2, =.Ls_v19_set_ble
    bl      _v19_starts
    cmp     r0, #0
    beq     .Lv19_get_tz
    add     r7, r5, r0
    sub     r2, r6, r0
    cmp     r2, #0
    beq     .Lv19_bad_ble
    cmp     r2, #31
    it      hi
    movhi   r2, #31
    /* Validate printable chars (no < 0x20 or 0x7F) */
    movs    r0, #0
1:  cmp     r0, r2
    bhs     2f
    ldrb    r1, [r7, r0]
    cmp     r1, #0x20
    blo     .Lv19_bad_ble
    cmp     r1, #0x7F
    beq     .Lv19_bad_ble
    adds    r0, r0, #1
    b       1b
2:  ldr     r3, =g_comp_ble_name
    movs    r0, #0
3:  cmp     r0, r2
    bhs     4f
    ldrb    r1, [r7, r0]
    strb    r1, [r3, r0]
    adds    r0, r0, #1
    b       3b
4:  movs    r1, #0
    strb    r1, [r3, r0]
    ldr     r0, =.Ls_v19_ble_now
    bl      _v19_puts
    ldr     r0, =g_comp_ble_name
    bl      _v19_puts
    ldr     r0, =.Ls_v19_reboot
    bl      _v19_puts
    b       .Lv19_ret
.Lv19_bad_ble:
    ldr     r0, =.Ls_v19_err_chr
    bl      _v19_puts
    b       .Lv19_ret

    /* 16. "get tz.offset" (#3610, #3617) */
.Lv19_get_tz:
    mov     r0, r5
    mov     r1, r6
    ldr     r2, =.Ls_v19_get_tz
    bl      _v19_eq
    cmp     r0, #0
    beq     .Lv19_set_tz
    ldr     r0, =.Ls_v19_gt
    bl      _v19_puts
    ldrsb   r0, [r4, #NODE_OFF_TZ_QUARTER_HRS]
    bl      _v19_put_tz_q
    b       .Lv19_ret

    /* 17. "set tz.offset <float>" (#3610, #3617) */
.Lv19_set_tz:
    mov     r0, r5
    mov     r1, r6
    ldr     r2, =.Ls_v19_set_tz
    bl      _v19_starts
    cmp     r0, #0
    beq     .Lv19_unhandled
    add     r1, r5, r0
    sub     r2, r6, r0
    mov     r0, r1
    mov     r1, r2
    add     r2, sp, #4
    bl      _v19_parse_tz_q
    cmp     r0, #0
    beq     1f
    ldr     r0, [sp, #4]
    strb    r0, [r4, #NODE_OFF_TZ_QUARTER_HRS]
    ldr     r1, =g_comp_tz_sec
    cmp     r1, #0
    beq     2f
    movw    r2, #900
    mul     r2, r0, r2
    str     r2, [r1]
2:  ldr     r1, =g_comp_ts_dirty
    cmp     r1, #0
    beq     3f
    movs    r2, #1
    strb    r2, [r1]
3:  ldr     r1, =g_comp_gps_dirty
    cmp     r1, #0
    beq     4f
    movs    r2, #1
    strb    r2, [r1]
4:  ldr     r0, =.Ls_v19_ok
    bl      _v19_puts
    b       .Lv19_ret
1:  ldr     r0, =.Ls_v19_err_tz
    bl      _v19_puts
    b       .Lv19_ret

.Lv19_err_rng:
    ldr     r0, =.Ls_v19_err_rng
    bl      _v19_puts
    b       .Lv19_ret

.Lv19_unhandled:
    ldr     r12, =mc_v119_gps_cli
    cmp     r12, #0
    beq     1f
    str     r10, [sp, #0]
    mov     r0, r4
    mov     r1, r5
    mov     r2, r6
    mov     r3, r8
    blx     r12
    cmp     r0, #0
    beq     1f
    mov     r9, r0
    b       .Lv19_ret
1:  ldr     r12, =mc_cli_ext
    cmp     r12, #0
    beq     2f
    str     r10, [sp, #0]
    mov     r0, r4
    mov     r1, r5
    mov     r2, r6
    mov     r3, r8
    blx     r12
    mov     r9, r0
    b       .Lv19_ret
2:  movs    r9, #0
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
.Ls_v19_get_aloc:       .asciz "get advert.loc"
.Ls_v19_set_aloc:       .asciz "set advert.loc "
.Ls_v19_none:           .asciz "none"
.Ls_v19_share:          .asciz "share"
.Ls_v19_prefs:          .asciz "prefs"
.Ls_v19_gt_none:        .asciz "> none"
.Ls_v19_gt_share:       .asciz "> share"
.Ls_v19_gt_prefs:       .asciz "> prefs"
.Ls_v19_err_pol:        .asciz "Error, invalid policy"
.Ls_v19_get_adc:        .asciz "get adc.multiplier"
.Ls_v19_set_adc:        .asciz "set adc.multiplier "
.Ls_v19_adc_def:        .asciz "OK - using default board multiplier"
.Ls_v19_adc_set:        .asciz "OK - multiplier set to "
.Ls_v19_err_adc:        .asciz "Error, must be from 0 to 10"
.Ls_v19_get_ble:        .asciz "get ble.name"
.Ls_v19_set_ble_bare:   .asciz "set ble.name"
.Ls_v19_set_ble:        .asciz "set ble.name "
.Ls_v19_mc_pfx:         .asciz "MeshCore-"
.Ls_v19_ble_rst:        .asciz "> BLE name reset to MeshCore-"
.Ls_v19_ble_now:        .asciz "> BLE name is now "
.Ls_v19_reboot:         .asciz " (reboot to apply)"
.Ls_v19_err_chr:        .asciz "Error, bad chars"
.Ls_v19_get_tz:         .asciz "get tz.offset"
.Ls_v19_set_tz:         .asciz "set tz.offset "
.Ls_v19_err_tz:         .asciz "Error, must be from -12 to +14"
.Ls_v19_q0:             .asciz ".0"
.Ls_v19_q25:            .asciz ".25"
.Ls_v19_q5:             .asciz ".5"
.Ls_v19_q75:            .asciz ".75"
