/* ============================================================================
 * MeshCore Pure ARM Thumb-2 — Extended CLI Commands (Companion & Repeater Parity)
 * Exported:
 *   u32 mc_cli_ext(NodeState *node, const u8 *cmd, u32 cmd_len,
 *                  u8 *resp, u32 resp_cap) -> resp_len (0 if unhandled)
 * ============================================================================ */
    .syntax unified
    .thumb
    .include "meshcore_consts.inc"

    .weak g_rptr_af
    .weak g_rptr_af_set
    .weak g_rptr_admin_cnt
    .weak g_rptr_admin_acl
    .weak mc_mcrs_format_cli
    .weak mc_powersave_cli
    .weak mc_repeater_acl_upsert
    .weak g_comp_led_en

    .section .text.mc_cli_ext, "ax", %progbits
    .balign 4

/* ---- Bounded writers operating on (r8=resp, r9=pos, r10=cap) ---- */
    .type _ce_putc, %function
    .thumb_func
_ce_putc:
    cmp     r9, r10
    bhs     1f
    strb    r0, [r8, r9]
    add     r9, r9, #1
1:  bx      lr

    .type _ce_puts, %function
    .thumb_func
_ce_puts:
    push    {r4, lr}
    mov     r4, r0
1:  ldrb    r0, [r4], #1
    cbz     r0, 2f
    bl      _ce_putc
    b       1b
2:  pop     {r4, pc}

    .type _ce_put_u32, %function
    .thumb_func
_ce_put_u32:
    push    {r4-r6, lr}
    sub     sp, sp, #16
    movs    r4, #0
    movs    r5, #10
    cmp     r0, #0
    bne     1f
    movs    r0, #'0'
    bl      _ce_putc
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
    bl      _ce_putc
    b       2b
3:  add     sp, sp, #16
    pop     {r4-r6, pc}

    .type _ce_put_i32, %function
    .thumb_func
_ce_put_i32:
    push    {r4, lr}
    mov     r4, r0
    cmp     r4, #0
    bge     1f
    movs    r0, #'-'
    bl      _ce_putc
    rsbs    r4, r4, #0
1:  mov     r0, r4
    bl      _ce_put_u32
    pop     {r4, pc}

    .type _ce_put_3dig, %function
    .thumb_func
_ce_put_3dig:
    push    {r4-r5, lr}
    mov     r4, r0
    movs    r5, #100
    udiv    r0, r4, r5
    mls     r4, r0, r5, r4
    adds    r0, r0, #'0'
    bl      _ce_putc
    movs    r5, #10
    udiv    r0, r4, r5
    mls     r4, r0, r5, r4
    adds    r0, r0, #'0'
    bl      _ce_putc
    adds    r0, r4, #'0'
    bl      _ce_putc
    pop     {r4-r5, pc}

    .type _ce_put_hex_byte, %function
    .thumb_func
_ce_put_hex_byte:
    push    {r4-r5, lr}
    mov     r4, r0
    ldr     r5, =.Lce_hex_digits
    lsrs    r0, r4, #4
    ands    r0, r0, #0x0F
    ldrb    r0, [r5, r0]
    bl      _ce_putc
    ands    r0, r4, #0x0F
    ldrb    r0, [r5, r0]
    bl      _ce_putc
    pop     {r4-r5, pc}

    .type _ce_put_hex, %function
    .thumb_func
_ce_put_hex:
    push    {r4-r5, lr}
    mov     r4, r0
    mov     r5, r1
1:  cbz     r5, 2f
    ldrb    r0, [r4], #1
    bl      _ce_put_hex_byte
    subs    r5, r5, #1
    b       1b
2:  pop     {r4-r5, pc}

    .type _ce_put_micro, %function
    .thumb_func
_ce_put_micro:
    push    {r4-r6, lr}
    mov     r4, r0
    cmp     r4, #0
    bge     1f
    movs    r0, #'-'
    bl      _ce_putc
    rsbs    r4, r4, #0
1:  ldr     r5, =1000000
    udiv    r0, r4, r5
    mls     r6, r0, r5, r4          /* frac 0..999999 */
    bl      _ce_put_u32
    movs    r0, #'.'
    bl      _ce_putc
    movw    r5, #1000
    udiv    r0, r6, r5              /* hi 3 digits */
    mls     r6, r0, r5, r6          /* lo 3 digits */
    bl      _ce_put_3dig
    mov     r0, r6
    bl      _ce_put_3dig
    pop     {r4-r6, pc}
    .ltorg

/* ---- String matching & number parsing helpers ---- */

/* u32 _ce_eq(const u8 *s, u32 len, const char *lit) -> 1/0 */
    .type _ce_eq, %function
    .thumb_func
_ce_eq:
    push    {r4, lr}
    movs    r3, #0
1:  ldrb    r4, [r2, r3]
    cbz     r4, 2f
    cmp     r3, r1
    bhs     3f
    ldrb    r12, [r0, r3]
    cmp     r12, r4
    bne     3f
    adds    r3, r3, #1
    b       1b
2:  cmp     r3, r1
    bne     3f
    movs    r0, #1
    pop     {r4, pc}
3:  movs    r0, #0
    pop     {r4, pc}

/* u32 _ce_starts(const u8 *s, u32 len, const char *lit) -> prefix_len or 0 */
    .type _ce_starts, %function
    .thumb_func
_ce_starts:
    push    {r4, lr}
    movs    r3, #0
1:  ldrb    r4, [r2, r3]
    cbz     r4, 2f
    cmp     r3, r1
    bhs     3f
    ldrb    r12, [r0, r3]
    cmp     r12, r4
    bne     3f
    adds    r3, r3, #1
    b       1b
2:  mov     r0, r3
    pop     {r4, pc}
3:  movs    r0, #0
    pop     {r4, pc}

/* u32 _ce_parse_u32(const u8 *s, u32 len, u32 *out) -> 1/0 (saturates on u32 overflow) */
    .type _ce_parse_u32, %function
    .thumb_func
_ce_parse_u32:
    push    {r4-r7, lr}
    /* Trim leading/trailing spaces */
1:  cbz     r1, .Lcpu_fail
    ldrb    r3, [r0]
    cmp     r3, #' '
    bne     2f
    adds    r0, r0, #1
    subs    r1, r1, #1
    b       1b
2:  cbz     r1, .Lcpu_fail
    subs    r3, r1, #1
    ldrb    r3, [r0, r3]
    cmp     r3, #' '
    bne     3f
    subs    r1, r1, #1
    b       2b
3:  movs    r4, #0                  /* acc */
    movs    r5, #0                  /* i */
    movs    r6, #10
    movs    r7, #0                  /* overflow */
4:  cmp     r5, r1
    bhs     5f
    ldrb    r3, [r0, r5]
    subs    r3, r3, #'0'
    cmp     r3, #9
    bhi     .Lcpu_fail
    cbnz    r7, 6f
    umull   r4, r12, r4, r6
    cmp     r12, #0
    it      ne
    movne   r7, #1
    adds    r4, r4, r3
    it      cs
    movcs   r7, #1
6:  adds    r5, r5, #1
    b       4b
5:  cbz     r7, 7f
    mvn     r4, #0                  /* saturate to 0xFFFFFFFF */
7:  str     r4, [r2]
    movs    r0, #1
    pop     {r4-r7, pc}
.Lcpu_fail:
    movs    r0, #0
    pop     {r4-r7, pc}

/* u32 _ce_parse_i32(const u8 *s, u32 len, i32 *out) -> 1/0 */
    .type _ce_parse_i32, %function
    .thumb_func
_ce_parse_i32:
    push    {r4-r6, lr}
    sub     sp, sp, #8
1:  cbz     r1, .Lcpi_fail
    ldrb    r3, [r0]
    cmp     r3, #' '
    bne     2f
    adds    r0, r0, #1
    subs    r1, r1, #1
    b       1b
2:  movs    r4, #0                  /* neg */
    ldrb    r3, [r0]
    cmp     r3, #'-'
    bne     3f
    movs    r4, #1
    adds    r0, r0, #1
    subs    r1, r1, #1
    b       4f
3:  cmp     r3, #'+'
    bne     4f
    adds    r0, r0, #1
    subs    r1, r1, #1
4:  cbz     r1, .Lcpi_fail
    mov     r5, r2                  /* save out */
    mov     r2, sp
    bl      _ce_parse_u32
    cbz     r0, .Lcpi_fail
    ldr     r0, [sp, #0]
    ldr     r1, =0x7FFFFFFF
    cmp     r0, r1
    it      hi
    movhi   r0, r1
    cbz     r4, 5f
    rsbs    r0, r0, #0
5:  str     r0, [r5]
    movs    r0, #1
    add     sp, sp, #8
    pop     {r4-r6, pc}
.Lcpi_fail:
    movs    r0, #0
    add     sp, sp, #8
    pop     {r4-r6, pc}

/* u32 _ce_parse_scaled(const u8 *s, u32 len, u32 scale, u32 *out) -> 1/0
 * Parses unsigned decimal "int[.frac]" * scale. Saturates to 0xFFFFFFFF on overflow.
 */
    .type _ce_parse_scaled, %function
    .thumb_func
_ce_parse_scaled:
    push    {r4-r11, lr}            /* 36B */
    sub     sp, sp, #4              /* 40B (8B aligned) */
    mov     r11, r3                 /* out ptr */
    /* Trim leading/trailing spaces */
1:  cmp     r1, #0
    beq     .Lcps_fail
    ldrb    r3, [r0]
    cmp     r3, #' '
    bne     2f
    adds    r0, r0, #1
    subs    r1, r1, #1
    b       1b
2:  cmp     r1, #0
    beq     .Lcps_fail
    subs    r3, r1, #1
    ldrb    r3, [r0, r3]
    cmp     r3, #' '
    bne     3f
    subs    r1, r1, #1
    b       2b
3:  movs    r4, #0                  /* whole */
    movs    r5, #0                  /* i */
    movs    r6, #10
    movs    r7, #0                  /* saw_digit */
    movs    r8, #0                  /* overflow */
.Lcps_int:
    cmp     r5, r1
    bhs     .Lcps_nofrac
    ldrb    r3, [r0, r5]
    cmp     r3, #'.'
    beq     .Lcps_dot
    subs    r3, r3, #'0'
    cmp     r3, #9
    bhi     .Lcps_fail
    movs    r7, #1
    cmp     r8, #0
    bne     4f
    umull   r4, r12, r4, r6
    cmp     r12, #0
    it      ne
    movne   r8, #1
    adds    r4, r4, r3
    it      cs
    movcs   r8, #1
4:  adds    r5, r5, #1
    b       .Lcps_int
.Lcps_nofrac:
    cbz     r7, .Lcps_fail
    cmp     r8, #0
    bne     .Lcps_sat
    umull   r4, r12, r4, r2
    cmp     r12, #0
    bne     .Lcps_sat
    b       .Lcps_ok
.Lcps_dot:
    adds    r5, r5, #1
    cmp     r8, #0
    bne     5f
    umull   r4, r12, r4, r2
    cmp     r12, #0
    it      ne
    movne   r8, #1
5:  udiv    r9, r2, r6              /* weight = scale / 10 */
.Lcps_frac:
    cmp     r5, r1
    bhs     .Lcps_frac_end
    ldrb    r3, [r0, r5]
    subs    r3, r3, #'0'
    cmp     r3, #9
    bhi     .Lcps_fail
    movs    r7, #1
    cmp     r8, #0
    bne     6f
    cmp     r9, #0
    beq     6f
    mul     r12, r3, r9
    adds    r4, r4, r12
    it      cs
    movcs   r8, #1
    udiv    r9, r9, r6
6:  adds    r5, r5, #1
    b       .Lcps_frac
.Lcps_frac_end:
    cbz     r7, .Lcps_fail
    cmp     r8, #0
    bne     .Lcps_sat
.Lcps_ok:
    str     r4, [r11]
    movs    r0, #1
    add     sp, sp, #4
    pop     {r4-r11, pc}
.Lcps_sat:
    mvn     r4, #0
    str     r4, [r11]
    movs    r0, #1
    add     sp, sp, #4
    pop     {r4-r11, pc}
.Lcps_fail:
    movs    r0, #0
    add     sp, sp, #4
    pop     {r4-r11, pc}

/* u32 _ce_parse_micro(const u8 *s, u32 len, i32 *out, u32 limit) -> 1/0 */
    .type _ce_parse_micro, %function
    .thumb_func
_ce_parse_micro:
    push    {r4-r7, lr}             /* 20B */
    sub     sp, sp, #12             /* 32B (8B aligned) */
    mov     r4, r2                  /* out */
    mov     r5, r3                  /* limit */
    movs    r6, #0                  /* neg */
1:  cbz     r1, .Lcpm_fail
    ldrb    r3, [r0]
    cmp     r3, #' '
    bne     2f
    adds    r0, r0, #1
    subs    r1, r1, #1
    b       1b
2:  ldrb    r3, [r0]
    cmp     r3, #'-'
    bne     3f
    movs    r6, #1
    adds    r0, r0, #1
    subs    r1, r1, #1
    b       4f
3:  cmp     r3, #'+'
    bne     4f
    adds    r0, r0, #1
    subs    r1, r1, #1
4:  cbz     r1, .Lcpm_fail
    ldr     r2, =1000000
    mov     r3, sp
    bl      _ce_parse_scaled
    cbz     r0, .Lcpm_fail
    ldr     r0, [sp, #0]
    cmp     r0, r5
    bhi     .Lcpm_fail
    cbz     r6, 5f
    rsbs    r0, r0, #0
5:  str     r0, [r4]
    movs    r0, #1
    add     sp, sp, #12
    pop     {r4-r7, pc}
.Lcpm_fail:
    movs    r0, #0
    add     sp, sp, #12
    pop     {r4-r7, pc}

/* i32 _ce_hex_nibble(u8 c) -> 0..15 or -1 */
    .type _ce_hex_nibble, %function
    .thumb_func
_ce_hex_nibble:
    subs    r1, r0, #'0'
    cmp     r1, #9
    bls     1f
    subs    r1, r0, #'A'
    cmp     r1, #5
    bls     2f
    subs    r1, r0, #'a'
    cmp     r1, #5
    bls     2f
    movs    r0, #-1
    bx      lr
1:  mov     r0, r1
    bx      lr
2:  adds    r0, r1, #10
    bx      lr
    .ltorg

/* ---- Complex command handlers (r4=node, r8=resp, r9=pos, r10=cap) ---- */

/* void _ce_cmd_set_radio(const u8 *arg, u32 arg_len) */
    .type _ce_cmd_set_radio, %function
    .thumb_func
_ce_cmd_set_radio:
    push    {r4-r7, lr}             /* 20B */
    sub     sp, sp, #28             /* 48B (8B aligned):
                                     * sp+0=freq_hz, sp+4=bw_hz, sp+8=sf, sp+12=cr,
                                     * sp+16=node_saved */
    str     r4, [sp, #16]
    mov     r5, r0                  /* cur ptr */
    mov     r6, r1                  /* rem len */

    /* Split 4 comma-separated fields: freq, bw, sf, cr */
    /* Field 1: freq */
    movs    r7, #0
1:  cmp     r7, r6
    bhs     .Lcsr_bad
    ldrb    r0, [r5, r7]
    cmp     r0, #','
    beq     2f
    adds    r7, r7, #1
    b       1b
2:  mov     r0, r5
    mov     r1, r7
    ldr     r2, =1000000
    add     r3, sp, #0
    bl      _ce_parse_scaled
    cmp     r0, #0
    beq     .Lcsr_bad
    adds    r7, r7, #1
    add     r5, r5, r7
    subs    r6, r6, r7

    /* Field 2: bw */
    movs    r7, #0
3:  cmp     r7, r6
    bhs     .Lcsr_bad
    ldrb    r0, [r5, r7]
    cmp     r0, #','
    beq     4f
    adds    r7, r7, #1
    b       3b
4:  mov     r0, r5
    mov     r1, r7
    movw    r2, #1000
    add     r3, sp, #4
    bl      _ce_parse_scaled
    cmp     r0, #0
    beq     .Lcsr_bad
    adds    r7, r7, #1
    add     r5, r5, r7
    subs    r6, r6, r7

    /* Field 3: sf */
    movs    r7, #0
5:  cmp     r7, r6
    bhs     .Lcsr_bad
    ldrb    r0, [r5, r7]
    cmp     r0, #','
    beq     6f
    adds    r7, r7, #1
    b       5b
6:  mov     r0, r5
    mov     r1, r7
    add     r2, sp, #8
    bl      _ce_parse_u32
    cmp     r0, #0
    beq     .Lcsr_bad
    adds    r7, r7, #1
    add     r5, r5, r7
    subs    r6, r6, r7

    /* Field 4: cr (rest of string) */
    mov     r0, r5
    mov     r1, r6
    add     r2, sp, #12
    bl      _ce_parse_u32
    cmp     r0, #0
    beq     .Lcsr_bad

    /* Validate ranges:
     * freq_hz: 150000000..960000000
     * bw_hz:   7800..500000
     * sf:      5..12
     * cr:      5..8
     */
    ldr     r0, [sp, #0]
    ldr     r1, =150000000
    cmp     r0, r1
    blo     .Lcsr_rng
    ldr     r1, =960000000
    cmp     r0, r1
    bhi     .Lcsr_rng

    ldr     r1, [sp, #4]
    movw    r2, #7800
    cmp     r1, r2
    blo     .Lcsr_rng
    ldr     r2, =500000
    cmp     r1, r2
    bhi     .Lcsr_rng

    ldr     r2, [sp, #8]
    cmp     r2, #5
    blo     .Lcsr_rng
    cmp     r2, #12
    bhi     .Lcsr_rng

    ldr     r3, [sp, #12]
    cmp     r3, #5
    blo     .Lcsr_rng
    cmp     r3, #8
    bhi     .Lcsr_rng

    /* Commit radio params + set NODE_FLAG_RADIO_DIRTY */
    ldr     r4, [sp, #16]
    str     r0, [r4, #(NODE_OFF_RADIO + RCFG_OFF_FREQ_HZ)]
    str     r1, [r4, #(NODE_OFF_RADIO + RCFG_OFF_BW_HZ)]
    strb    r2, [r4, #(NODE_OFF_RADIO + RCFG_OFF_SF)]
    strb    r3, [r4, #(NODE_OFF_RADIO + RCFG_OFF_CR)]
    ldrh    r0, [r4, #NODE_OFF_FLAGS]
    orr     r0, r0, #NODE_FLAG_RADIO_DIRTY
    strh    r0, [r4, #NODE_OFF_FLAGS]
    ldr     r0, =.Ls_ce_ok
    bl      _ce_puts
    b       .Lcsr_ret

.Lcsr_bad:
    ldr     r0, =.Ls_ce_err_bad
    bl      _ce_puts
    b       .Lcsr_ret
.Lcsr_rng:
    ldr     r0, =.Ls_ce_err_rng
    bl      _ce_puts
.Lcsr_ret:
    add     sp, sp, #28
    pop     {r4-r7, pc}
    .ltorg

/* void _ce_cmd_setperm(const u8 *arg, u32 arg_len) */
    .type _ce_cmd_setperm, %function
    .thumb_func
_ce_cmd_setperm:
    push    {r4-r7, lr}             /* 20B */
    sub     sp, sp, #44             /* 64B (8B aligned):
                                     * sp+0..31  pub32 buf
                                     * sp+32     perm u32
                                     * sp+36     nbytes */
    mov     r4, r0                  /* arg */
    mov     r5, r1                  /* arg_len */

    /* Find space separating pubkey_hex and perm */
    movs    r6, #0
1:  cmp     r6, r5
    bhs     .Lcsp_bad_params
    ldrb    r0, [r4, r6]
    cmp     r0, #' '
    beq     2f
    adds    r6, r6, #1
    b       1b
2:  /* r6 = hex_len; skip spaces after r6 to find perm */
    adds    r7, r6, #1
3:  cmp     r7, r5
    bhs     .Lcsp_bad_params
    ldrb    r0, [r4, r7]
    cmp     r0, #' '
    bne     4f
    adds    r7, r7, #1
    b       3b
4:  /* Parse perm u32 (0..255) */
    add     r0, r4, r7
    sub     r1, r5, r7
    add     r2, sp, #32
    bl      _ce_parse_u32
    cmp     r0, #0
    beq     .Lcsp_bad_params
    ldr     r0, [sp, #32]
    cmp     r0, #255
    bhi     .Lcsp_bad_params

    /* Validate hex_len: even, >= 2, <= 64 */
    cmp     r6, #2
    blo     .Lcsp_bad_pub
    cmp     r6, #64
    bhi     .Lcsp_bad_pub
    tst     r6, #1
    bne     .Lcsp_bad_pub

    /* Zero 32B pub buf */
    movs    r0, #0
    movs    r1, #0
5:  str     r0, [sp, r1]
    adds    r1, r1, #4
    cmp     r1, #32
    blo     5b

    /* Decode hex_len/2 bytes into sp+0.. */
    lsrs    r7, r6, #1              /* nbytes */
    str     r7, [sp, #36]
    movs    r5, #0                  /* byte idx */
6:  cmp     r5, r7
    bhs     7f
    lsls    r1, r5, #1
    ldrb    r0, [r4, r1]
    bl      _ce_hex_nibble
    cmp     r0, #0
    blt     .Lcsp_bad_pub
    lsls    r6, r0, #4
    lsls    r1, r5, #1
    adds    r1, r1, #1
    ldrb    r0, [r4, r1]
    bl      _ce_hex_nibble
    cmp     r0, #0
    blt     .Lcsp_bad_pub
    orr     r0, r6, r0
    strb    r0, [sp, r5]
    adds    r5, r5, #1
    b       6b

7:  /* If nbytes < 32, search g_rptr_admin_acl for matching prefix */
    ldr     r7, [sp, #36]
    cmp     r7, #32
    beq     .Lcsp_upsert

    ldr     r4, =g_rptr_admin_cnt
    cmp     r4, #0
    beq     .Lcsp_bad_pub
    ldr     r4, [r4]
    cmp     r4, #16
    it      hi
    movhi   r4, #16
    ldr     r5, =g_rptr_admin_acl
    cmp     r5, #0
    beq     .Lcsp_bad_pub
    movs    r6, #0
.Lcsp_find:
    cmp     r6, r4
    bhs     .Lcsp_bad_pub
    movs    r0, #0
8:  cmp     r0, r7
    bhs     .Lcsp_found
    ldrb    r1, [r5, r0]
    ldrb    r2, [sp, r0]
    cmp     r1, r2
    bne     .Lcsp_fnext
    adds    r0, r0, #1
    b       8b
.Lcsp_fnext:
    adds    r5, r5, #40
    adds    r6, r6, #1
    b       .Lcsp_find

.Lcsp_found:
    /* Copy full 32B key from matched ACL entry into sp+0..31 */
    movs    r0, #0
9:  ldrb    r1, [r5, r0]
    strb    r1, [sp, r0]
    adds    r0, r0, #1
    cmp     r0, #32
    blo     9b

.Lcsp_upsert:
    ldr     r12, =mc_repeater_acl_upsert
    cmp     r12, #0
    beq     .Lcsp_inv
    mov     r0, sp
    ldr     r1, [sp, #32]
    movs    r2, #0
    blx     r12
    cbz     r0, .Lcsp_inv
    ldr     r0, =.Ls_ce_ok
    bl      _ce_puts
    b       .Lcsp_ret

.Lcsp_bad_params:
    ldr     r0, =.Ls_ce_err_bad
    bl      _ce_puts
    b       .Lcsp_ret
.Lcsp_bad_pub:
    ldr     r0, =.Ls_ce_err_pub
    bl      _ce_puts
    b       .Lcsp_ret
.Lcsp_inv:
    ldr     r0, =.Ls_ce_err_inv
    bl      _ce_puts
.Lcsp_ret:
    add     sp, sp, #44
    pop     {r4-r7, pc}
    .ltorg

/* void _ce_cmd_get_acl(void) */
    .type _ce_cmd_get_acl, %function
    .thumb_func
_ce_cmd_get_acl:
    push    {r4-r7, lr}             /* 20B */
    sub     sp, sp, #4              /* 24B (8B aligned) */
    movs    r7, #0                  /* emitted count */
    ldr     r4, =g_rptr_admin_cnt
    cmp     r4, #0
    beq     .Lcga_done
    ldr     r5, =g_rptr_admin_acl
    cmp     r5, #0
    beq     .Lcga_done
    ldr     r4, [r4]
    cmp     r4, #16
    it      hi
    movhi   r4, #16
    movs    r6, #0
.Lcga_lp:
    cmp     r6, r4
    bhs     .Lcga_done
    ldrb    r0, [r5, #32]           /* perm */
    cbz     r0, .Lcga_nxt
    bl      _ce_put_hex_byte
    movs    r0, #' '
    bl      _ce_putc
    mov     r0, r5
    movs    r1, #32
    bl      _ce_put_hex
    movs    r0, #'\n'
    bl      _ce_putc
    adds    r7, r7, #1
.Lcga_nxt:
    adds    r5, r5, #40
    adds    r6, r6, #1
    b       .Lcga_lp
.Lcga_done:
    cbnz    r7, 1f
    ldr     r0, =.Ls_ce_acl_empty
    bl      _ce_puts
1:  add     sp, sp, #4
    pop     {r4-r7, pc}
    .ltorg

/* ============================================================================
 * u32 mc_cli_ext(NodeState *node, const u8 *cmd, u32 cmd_len,
 *                u8 *resp, u32 resp_cap) -> resp_len (0 if unhandled)
 * Register map: r4=node, r5=cmd, r6=cmd_len, r8=resp, r9=pos, r10=cap
 * ============================================================================ */
    .balign 4
    .global mc_cli_ext
    .type mc_cli_ext, %function
    .thumb_func
mc_cli_ext:
    push    {r4-r10, lr}            /* 32B -> resp_cap at [sp, #32] */
    sub     sp, sp, #16             /* 48B (8B aligned): resp_cap at [sp, #48], scratch at [sp, #0..15] */
    cmp     r0, #0
    beq     .Lce_unhandled
    mov     r4, r0
    mov     r5, r1
    mov     r6, r2
    mov     r8, r3
    movs    r9, #0
    ldr     r10, [sp, #48]

    /* Trim leading spaces */
.Lce_trim_l:
    cmp     r6, #0
    beq     .Lce_unhandled
    ldrb    r0, [r5]
    cmp     r0, #' '
    bne     .Lce_trim_r
    adds    r5, r5, #1
    subs    r6, r6, #1
    b       .Lce_trim_l

    /* Trim trailing CR/LF/spaces */
.Lce_trim_r:
    cmp     r6, #0
    beq     .Lce_unhandled
    subs    r1, r6, #1
    ldrb    r0, [r5, r1]
    cmp     r0, #'\r'
    beq     1f
    cmp     r0, #'\n'
    beq     1f
    cmp     r0, #' '
    beq     1f
    b       .Lce_disp
1:  subs    r6, r6, #1
    b       .Lce_trim_r

.Lce_disp:
    /* 1. "board" */
    mov     r0, r5
    mov     r1, r6
    ldr     r2, =.Ls_ce_board
    bl      _ce_eq
    cbz     r0, .Lce_get_name
    ldrb    r0, [r4, #NODE_OFF_BOARD_ID]
    cmp     r0, #1
    blo     1f
    cmp     r0, #10
    bhi     1f
    subs    r0, r0, #1
    ldr     r1, =.Lce_board_tbl
    ldr     r0, [r1, r0, lsl #2]
    b       2f
1:  ldr     r0, =.Ls_ce_brd_def
2:  bl      _ce_puts
    b       .Lce_ret

    /* 2. "get name" */
.Lce_get_name:
    mov     r0, r5
    mov     r1, r6
    ldr     r2, =.Ls_ce_get_name
    bl      _ce_eq
    cbz     r0, .Lce_set_name
    ldr     r0, =.Ls_ce_gt
    bl      _ce_puts
    add     r0, r4, #NODE_OFF_NAME
    bl      _ce_puts
    b       .Lce_ret

    /* 3. "set name <name>" */
.Lce_set_name:
    mov     r0, r5
    mov     r1, r6
    ldr     r2, =.Ls_ce_set_name
    bl      _ce_starts
    cbz     r0, .Lce_get_radio
    add     r1, r5, r0
    sub     r2, r6, r0
    cmp     r2, #31
    it      hi
    movhi   r2, #31
    add     r3, r4, #NODE_OFF_NAME
    movs    r0, #0
1:  cmp     r0, r2
    bhs     2f
    ldrb    r7, [r1, r0]
    strb    r7, [r3, r0]
    adds    r0, r0, #1
    b       1b
2:  movs    r7, #0
    strb    r7, [r3, r0]
    ldr     r0, =.Ls_ce_ok
    bl      _ce_puts
    b       .Lce_ret

    /* 4. "get radio" */
.Lce_get_radio:
    mov     r0, r5
    mov     r1, r6
    ldr     r2, =.Ls_ce_get_radio
    bl      _ce_eq
    cbz     r0, .Lce_set_radio
    ldr     r0, =.Ls_ce_gt
    bl      _ce_puts
    ldr     r7, [r4, #(NODE_OFF_RADIO + RCFG_OFF_FREQ_HZ)]
    ldr     r1, =1000000
    udiv    r0, r7, r1
    mls     r7, r0, r1, r7
    bl      _ce_put_u32
    movs    r0, #'.'
    bl      _ce_putc
    movw    r1, #1000
    udiv    r0, r7, r1
    bl      _ce_put_3dig
    movs    r0, #','
    bl      _ce_putc
    ldr     r7, [r4, #(NODE_OFF_RADIO + RCFG_OFF_BW_HZ)]
    movw    r1, #1000
    udiv    r0, r7, r1
    mls     r7, r0, r1, r7
    bl      _ce_put_u32
    movs    r0, #'.'
    bl      _ce_putc
    movs    r1, #100
    udiv    r0, r7, r1
    bl      _ce_put_u32
    movs    r0, #','
    bl      _ce_putc
    ldrb    r0, [r4, #(NODE_OFF_RADIO + RCFG_OFF_SF)]
    bl      _ce_put_u32
    movs    r0, #','
    bl      _ce_putc
    ldrb    r0, [r4, #(NODE_OFF_RADIO + RCFG_OFF_CR)]
    bl      _ce_put_u32
    b       .Lce_ret

    /* 5. "set radio <freq_mhz>,<bw_khz>,<sf>,<cr>" */
.Lce_set_radio:
    mov     r0, r5
    mov     r1, r6
    ldr     r2, =.Ls_ce_set_radio
    bl      _ce_starts
    cbz     r0, .Lce_get_freq
    add     r1, r5, r0
    sub     r2, r6, r0
    mov     r0, r1
    mov     r1, r2
    bl      _ce_cmd_set_radio
    b       .Lce_ret

    /* 6. "get freq" */
.Lce_get_freq:
    mov     r0, r5
    mov     r1, r6
    ldr     r2, =.Ls_ce_get_freq
    bl      _ce_eq
    cbz     r0, .Lce_set_freq
    ldr     r0, =.Ls_ce_gt
    bl      _ce_puts
    ldr     r7, [r4, #(NODE_OFF_RADIO + RCFG_OFF_FREQ_HZ)]
    ldr     r1, =1000000
    udiv    r0, r7, r1
    mls     r7, r0, r1, r7
    bl      _ce_put_u32
    movs    r0, #'.'
    bl      _ce_putc
    movw    r1, #1000
    udiv    r0, r7, r1
    bl      _ce_put_3dig
    b       .Lce_ret

    /* 7. "set freq <freq_mhz>" */
.Lce_set_freq:
    mov     r0, r5
    mov     r1, r6
    ldr     r2, =.Ls_ce_set_freq
    bl      _ce_starts
    cbz     r0, .Lce_get_tx
    add     r1, r5, r0
    sub     r2, r6, r0
    mov     r0, r1
    mov     r1, r2
    ldr     r2, =1000000
    add     r3, sp, #0
    bl      _ce_parse_scaled
    cmp     r0, #0
    beq     .Lce_err_rng
    ldr     r0, [sp, #0]
    ldr     r1, =150000000
    cmp     r0, r1
    blo     .Lce_err_rng
    ldr     r1, =960000000
    cmp     r0, r1
    bhi     .Lce_err_rng
    str     r0, [r4, #(NODE_OFF_RADIO + RCFG_OFF_FREQ_HZ)]
    ldrh    r0, [r4, #NODE_OFF_FLAGS]
    orr     r0, r0, #NODE_FLAG_RADIO_DIRTY
    strh    r0, [r4, #NODE_OFF_FLAGS]
    ldr     r0, =.Ls_ce_ok
    bl      _ce_puts
    b       .Lce_ret

    /* 8. "get tx" */
.Lce_get_tx:
    mov     r0, r5
    mov     r1, r6
    ldr     r2, =.Ls_ce_get_tx
    bl      _ce_eq
    cbz     r0, .Lce_set_tx
    ldr     r0, =.Ls_ce_gt
    bl      _ce_puts
    ldrsb   r0, [r4, #(NODE_OFF_RADIO + RCFG_OFF_TX_POWER)]
    bl      _ce_put_i32
    b       .Lce_ret

    /* 9. "set tx <dbm>" */
.Lce_set_tx:
    mov     r0, r5
    mov     r1, r6
    ldr     r2, =.Ls_ce_set_tx
    bl      _ce_starts
    cbz     r0, .Lce_get_af
    add     r1, r5, r0
    sub     r2, r6, r0
    mov     r0, r1
    mov     r1, r2
    add     r2, sp, #0
    bl      _ce_parse_i32
    cmp     r0, #0
    beq     .Lce_err_rng
    ldr     r0, [sp, #0]
    cmp     r0, #-9
    blt     .Lce_err_rng
    cmp     r0, #22
    bgt     .Lce_err_rng
    strb    r0, [r4, #(NODE_OFF_RADIO + RCFG_OFF_TX_POWER)]
    ldrh    r0, [r4, #NODE_OFF_FLAGS]
    orr     r0, r0, #NODE_FLAG_RADIO_DIRTY
    strh    r0, [r4, #NODE_OFF_FLAGS]
    ldr     r0, =.Ls_ce_ok
    bl      _ce_puts
    b       .Lce_ret

    /* 10. "get af" */
.Lce_get_af:
    mov     r0, r5
    mov     r1, r6
    ldr     r2, =.Ls_ce_get_af
    bl      _ce_eq
    cbz     r0, .Lce_set_af
    ldr     r0, =.Ls_ce_gt
    bl      _ce_puts
    movs    r0, #1
    ldr     r1, =g_rptr_af_set
    cmp     r1, #0
    beq     1f
    ldr     r1, [r1]
    cbz     r1, 1f
    ldr     r2, =g_rptr_af
    cmp     r2, #0
    it      ne
    ldrne   r0, [r2]
1:  bl      _ce_put_u32
    b       .Lce_ret

    /* 11. "set af <0..99>" */
.Lce_set_af:
    mov     r0, r5
    mov     r1, r6
    ldr     r2, =.Ls_ce_set_af
    bl      _ce_starts
    cbz     r0, .Lce_get_dc
    add     r1, r5, r0
    sub     r2, r6, r0
    mov     r0, r1
    mov     r1, r2
    add     r2, sp, #0
    bl      _ce_parse_u32
    cmp     r0, #0
    beq     .Lce_err_rng
    ldr     r0, [sp, #0]
    cmp     r0, #99
    bhi     .Lce_err_rng
    ldr     r1, =g_rptr_af
    cmp     r1, #0
    it      ne
    strne   r0, [r1]
    ldr     r1, =g_rptr_af_set
    cmp     r1, #0
    beq     1f
    movs    r2, #1
    str     r2, [r1]
1:  ldr     r0, =.Ls_ce_ok
    bl      _ce_puts
    b       .Lce_ret

    /* 12. "get dutycycle" */
.Lce_get_dc:
    mov     r0, r5
    mov     r1, r6
    ldr     r2, =.Ls_ce_get_dc
    bl      _ce_eq
    cbz     r0, .Lce_set_dc
    ldr     r0, =.Ls_ce_gt
    bl      _ce_puts
    movs    r2, #1
    ldr     r1, =g_rptr_af_set
    cmp     r1, #0
    beq     1f
    ldr     r1, [r1]
    cbz     r1, 1f
    ldr     r3, =g_rptr_af
    cmp     r3, #0
    it      ne
    ldrne   r2, [r3]
1:  adds    r2, r2, #1
    movs    r0, #100
    udiv    r0, r0, r2
    bl      _ce_put_u32
    movs    r0, #'%'
    bl      _ce_putc
    b       .Lce_ret

    /* 13. "set dutycycle <1..100>" */
.Lce_set_dc:
    mov     r0, r5
    mov     r1, r6
    ldr     r2, =.Ls_ce_set_dc
    bl      _ce_starts
    cbz     r0, .Lce_get_rep
    add     r1, r5, r0
    sub     r2, r6, r0
    mov     r0, r1
    mov     r1, r2
    add     r2, sp, #0
    bl      _ce_parse_u32
    cbz     r0, 1f
    ldr     r7, [sp, #0]
    cmp     r7, #1
    blo     1f
    cmp     r7, #100
    bhi     1f
    movs    r0, #100
    udiv    r0, r0, r7
    subs    r0, r0, #1
    ldr     r1, =g_rptr_af
    cmp     r1, #0
    it      ne
    strne   r0, [r1]
    ldr     r1, =g_rptr_af_set
    cmp     r1, #0
    beq     2f
    movs    r2, #1
    str     r2, [r1]
2:  ldr     r0, =.Ls_ce_ok
    bl      _ce_puts
    b       .Lce_ret
1:  ldr     r0, =.Ls_ce_dc_err
    bl      _ce_puts
    b       .Lce_ret

    /* 14. "get repeat" */
.Lce_get_rep:
    mov     r0, r5
    mov     r1, r6
    ldr     r2, =.Ls_ce_get_rep
    bl      _ce_eq
    cbz     r0, .Lce_set_rep
    ldrh    r0, [r4, #NODE_OFF_FLAGS]
    tst     r0, #1
    bne     1f
    ldr     r0, =.Ls_ce_gt_off
    bl      _ce_puts
    b       .Lce_ret
1:  ldr     r0, =.Ls_ce_gt_on
    bl      _ce_puts
    b       .Lce_ret

    /* 15. "set repeat <on|off>" */
.Lce_set_rep:
    mov     r0, r5
    mov     r1, r6
    ldr     r2, =.Ls_ce_set_rep
    bl      _ce_starts
    cmp     r0, #0
    beq     .Lce_get_lat
    add     r7, r5, r0
    sub     r1, r6, r0
    str     r1, [sp, #0]
    mov     r0, r7
    ldr     r2, =.Ls_ce_on
    bl      _ce_eq
    cbz     r0, 1f
    ldrh    r0, [r4, #NODE_OFF_FLAGS]
    orr     r0, r0, #1
    strh    r0, [r4, #NODE_OFF_FLAGS]
    ldr     r0, =.Ls_ce_ok
    bl      _ce_puts
    b       .Lce_ret
1:  mov     r0, r7
    ldr     r1, [sp, #0]
    ldr     r2, =.Ls_ce_off
    bl      _ce_eq
    cbz     r0, 2f
    ldrh    r0, [r4, #NODE_OFF_FLAGS]
    bic     r0, r0, #1
    strh    r0, [r4, #NODE_OFF_FLAGS]
    ldr     r0, =.Ls_ce_ok
    bl      _ce_puts
    b       .Lce_ret
2:  ldr     r0, =.Ls_ce_err_bad
    bl      _ce_puts
    b       .Lce_ret
    .ltorg

    /* 16a. "get lat" */
.Lce_get_lat:
    mov     r0, r5
    mov     r1, r6
    ldr     r2, =.Ls_ce_get_lat
    bl      _ce_eq
    cbz     r0, .Lce_get_lon
    ldr     r0, =.Ls_ce_gt
    bl      _ce_puts
    ldr     r0, [r4, #NODE_OFF_LAT]
    bl      _ce_put_micro
    b       .Lce_ret

    /* 16b. "get lon" */
.Lce_get_lon:
    mov     r0, r5
    mov     r1, r6
    ldr     r2, =.Ls_ce_get_lon
    bl      _ce_eq
    cbz     r0, .Lce_set_lat
    ldr     r0, =.Ls_ce_gt
    bl      _ce_puts
    ldr     r0, [r4, #NODE_OFF_LON]
    bl      _ce_put_micro
    b       .Lce_ret

    /* 17a. "set lat <deg>" */
.Lce_set_lat:
    mov     r0, r5
    mov     r1, r6
    ldr     r2, =.Ls_ce_set_lat
    bl      _ce_starts
    cbz     r0, .Lce_set_lon
    add     r1, r5, r0
    sub     r2, r6, r0
    mov     r0, r1
    mov     r1, r2
    add     r2, sp, #0
    ldr     r3, =90000000
    bl      _ce_parse_micro
    cmp     r0, #0
    beq     .Lce_err_rng
    ldr     r0, [sp, #0]
    str     r0, [r4, #NODE_OFF_LAT]
    ldr     r0, =.Ls_ce_ok
    bl      _ce_puts
    b       .Lce_ret

    /* 17b. "set lon <deg>" */
.Lce_set_lon:
    mov     r0, r5
    mov     r1, r6
    ldr     r2, =.Ls_ce_set_lon
    bl      _ce_starts
    cbz     r0, .Lce_get_fmax
    add     r1, r5, r0
    sub     r2, r6, r0
    mov     r0, r1
    mov     r1, r2
    add     r2, sp, #0
    ldr     r3, =180000000
    bl      _ce_parse_micro
    cmp     r0, #0
    beq     .Lce_err_rng
    ldr     r0, [sp, #0]
    str     r0, [r4, #NODE_OFF_LON]
    ldr     r0, =.Ls_ce_ok
    bl      _ce_puts
    b       .Lce_ret

    /* 18. "get flood.max" */
.Lce_get_fmax:
    mov     r0, r5
    mov     r1, r6
    ldr     r2, =.Ls_ce_get_fmax
    bl      _ce_eq
    cbz     r0, .Lce_set_fmax
    ldr     r0, =.Ls_ce_gt
    bl      _ce_puts
    ldrb    r0, [r4, #NODE_OFF_MAX_HOPS]
    bl      _ce_put_u32
    b       .Lce_ret

    /* 19. "set flood.max <1..64>" */
.Lce_set_fmax:
    mov     r0, r5
    mov     r1, r6
    ldr     r2, =.Ls_ce_set_fmax
    bl      _ce_starts
    cbz     r0, .Lce_adv_zh
    add     r1, r5, r0
    sub     r2, r6, r0
    mov     r0, r1
    mov     r1, r2
    add     r2, sp, #0
    bl      _ce_parse_u32
    cmp     r0, #0
    beq     .Lce_err_rng
    ldr     r0, [sp, #0]
    cmp     r0, #1
    blo     .Lce_err_rng
    cmp     r0, #64
    bhi     .Lce_err_rng
    strb    r0, [r4, #NODE_OFF_MAX_HOPS]
    ldr     r0, =.Ls_ce_ok
    bl      _ce_puts
    b       .Lce_ret

    /* 20. "advert.zerohop" */
.Lce_adv_zh:
    mov     r0, r5
    mov     r1, r6
    ldr     r2, =.Ls_ce_adv_zh
    bl      _ce_eq
    cbz     r0, .Lce_clr_stats
    ldrh    r0, [r4, #NODE_OFF_FLAGS]
    orr     r0, r0, #(NODE_FLAG_ADVERT | NODE_FLAG_ADVERT_ZEROHOP)
    bic     r0, r0, #NODE_FLAG_ADVERT_FLOOD
    strh    r0, [r4, #NODE_OFF_FLAGS]
    ldr     r0, =.Ls_ce_adv_zh_ok
    bl      _ce_puts
    b       .Lce_ret

    /* 21. "clear stats" */
.Lce_clr_stats:
    mov     r0, r5
    mov     r1, r6
    ldr     r2, =.Ls_ce_clr_stats
    bl      _ce_eq
    cbz     r0, .Lce_poweroff
    movs    r0, #0
    str     r0, [r4, #NODE_OFF_RX_COUNT]
    str     r0, [r4, #NODE_OFF_TX_COUNT]
    str     r0, [r4, #NODE_OFF_FWD_COUNT]
    str     r0, [r4, #NODE_OFF_DUP_COUNT]
    str     r0, [r4, #NODE_OFF_ERR_COUNT]
    ldr     r0, =.Ls_ce_ok
    bl      _ce_puts
    b       .Lce_ret

    /* 22. "poweroff" / "shutdown" */
.Lce_poweroff:
    mov     r0, r5
    mov     r1, r6
    ldr     r2, =.Ls_ce_poweroff
    bl      _ce_eq
    cbnz    r0, 1f
    mov     r0, r5
    mov     r1, r6
    ldr     r2, =.Ls_ce_shutdown
    bl      _ce_eq
    cbz     r0, .Lce_reboot
1:  ldrh    r0, [r4, #NODE_OFF_FLAGS]
    orr     r0, r0, #NODE_FLAG_POWEROFF
    strh    r0, [r4, #NODE_OFF_FLAGS]
    ldr     r0, =.Ls_ce_pwroff_ok
    bl      _ce_puts
    b       .Lce_ret

    /* 23. "reboot" */
.Lce_reboot:
    mov     r0, r5
    mov     r1, r6
    ldr     r2, =.Ls_ce_reboot
    bl      _ce_eq
    cbz     r0, .Lce_mcrs
    ldrh    r0, [r4, #NODE_OFF_FLAGS]
    orr     r0, r0, #NODE_FLAG_REBOOT
    strh    r0, [r4, #NODE_OFF_FLAGS]
    ldr     r0, =.Ls_ce_reboot_ok
    bl      _ce_puts
    b       .Lce_ret

    /* 24. "mcrs" */
.Lce_mcrs:
    mov     r0, r5
    mov     r1, r6
    ldr     r2, =.Ls_ce_mcrs
    bl      _ce_eq
    cbz     r0, .Lce_fw
    ldr     r12, =mc_mcrs_format_cli
    cmp     r12, #0
    beq     1f
    mov     r0, r4
    add     r1, r8, r9
    subs    r2, r10, r9
    blx     r12
    cbz     r0, 1f
    add     r9, r9, r0
    b       .Lce_ret
1:  ldr     r0, =.Ls_ce_mcrs_resp
    bl      _ce_puts
    b       .Lce_ret

    /* 25. "fw" */
.Lce_fw:
    mov     r0, r5
    mov     r1, r6
    ldr     r2, =.Ls_ce_fw
    bl      _ce_eq
    cbz     r0, .Lce_get_led
    ldr     r0, =.Ls_ce_fw_resp
    bl      _ce_puts
    b       .Lce_ret

    /* 26. "get led" */
.Lce_get_led:
    mov     r0, r5
    mov     r1, r6
    ldr     r2, =.Ls_ce_get_led
    bl      _ce_eq
    cbz     r0, .Lce_set_led
    ldrh    r0, [r4, #NODE_OFF_FLAGS]
    tst     r0, #NODE_FLAG_LED_OFF
    bne     1f
    ldr     r0, =.Ls_ce_gt_on
    bl      _ce_puts
    b       .Lce_ret
1:  ldr     r0, =.Ls_ce_gt_off
    bl      _ce_puts
    b       .Lce_ret

    /* 27. "set led <on|off|1|0>" */
.Lce_set_led:
    mov     r0, r5
    mov     r1, r6
    ldr     r2, =.Ls_ce_set_led
    bl      _ce_starts
    cmp     r0, #0
    beq     .Lce_setperm
    add     r7, r5, r0
    sub     r1, r6, r0
    str     r1, [sp, #0]
    mov     r0, r7
    ldr     r2, =.Ls_ce_on
    bl      _ce_eq
    cbnz    r0, .Lce_led_on
    mov     r0, r7
    ldr     r1, [sp, #0]
    ldr     r2, =.Ls_ce_one
    bl      _ce_eq
    cbnz    r0, .Lce_led_on
    mov     r0, r7
    ldr     r1, [sp, #0]
    ldr     r2, =.Ls_ce_off
    bl      _ce_eq
    cbnz    r0, .Lce_led_off
    mov     r0, r7
    ldr     r1, [sp, #0]
    ldr     r2, =.Ls_ce_zero
    bl      _ce_eq
    cbnz    r0, .Lce_led_off
    ldr     r0, =.Ls_ce_led_err
    bl      _ce_puts
    b       .Lce_ret
.Lce_led_on:
    ldrh    r0, [r4, #NODE_OFF_FLAGS]
    bic     r0, r0, #NODE_FLAG_LED_OFF
    strh    r0, [r4, #NODE_OFF_FLAGS]
    ldr     r1, =g_comp_led_en
    cmp     r1, #0
    beq     1f
    movs    r0, #1
    strb    r0, [r1]
1:  ldr     r0, =.Ls_ce_ok
    bl      _ce_puts
    b       .Lce_ret
.Lce_led_off:
    ldrh    r0, [r4, #NODE_OFF_FLAGS]
    orr     r0, r0, #NODE_FLAG_LED_OFF
    strh    r0, [r4, #NODE_OFF_FLAGS]
    ldr     r1, =g_comp_led_en
    cmp     r1, #0
    beq     1f
    movs    r0, #0
    strb    r0, [r1]
1:  ldr     r0, =.Ls_ce_ok
    bl      _ce_puts
    b       .Lce_ret

    /* 28. "setperm <pubkey_hex> <perm>" */
.Lce_setperm:
    mov     r0, r5
    mov     r1, r6
    ldr     r2, =.Ls_ce_setperm
    bl      _ce_starts
    cbz     r0, .Lce_get_acl
    add     r1, r5, r0
    sub     r2, r6, r0
    mov     r0, r1
    mov     r1, r2
    bl      _ce_cmd_setperm
    b       .Lce_ret

    /* 29. "get acl" */
.Lce_get_acl:
    mov     r0, r5
    mov     r1, r6
    ldr     r2, =.Ls_ce_get_acl
    bl      _ce_eq
    cbz     r0, .Lce_powersave
    bl      _ce_cmd_get_acl
    b       .Lce_ret

    /* 30. "powersaving" / "powersaving on|off|stats" / "set bridge.enabled on|off" */
.Lce_powersave:
    ldr     r12, =mc_powersave_cli
    cmp     r12, #0
    beq     .Lce_unhandled
    str     r10, [sp, #0]
    mov     r0, r4
    mov     r1, r5
    mov     r2, r6
    mov     r3, r8
    blx     r12
    cmp     r0, #0
    beq     .Lce_unhandled
    mov     r9, r0
    b       .Lce_ret

.Lce_err_rng:
    ldr     r0, =.Ls_ce_err_rng
    bl      _ce_puts
    b       .Lce_ret

.Lce_unhandled:
    movs    r9, #0
.Lce_ret:
    mov     r0, r9
    add     sp, sp, #16
    pop     {r4-r10, pc}
    .size mc_cli_ext, . - mc_cli_ext
    .ltorg

    .section .rodata
    .balign 4
.Lce_board_tbl:
    .word   .Ls_ce_brd_1
    .word   .Ls_ce_brd_2
    .word   .Ls_ce_brd_3
    .word   .Ls_ce_brd_4
    .word   .Ls_ce_brd_5
    .word   .Ls_ce_brd_6
    .word   .Ls_ce_brd_7
    .word   .Ls_ce_brd_8
    .word   .Ls_ce_brd_9
    .word   .Ls_ce_brd_10

.Lce_hex_digits:    .ascii "0123456789ABCDEF"
.Ls_ce_brd_1:       .asciz "promicro"
.Ls_ce_brd_2:       .asciz "t-echo"
.Ls_ce_brd_3:       .asciz "t114"
.Ls_ce_brd_4:       .asciz "t096"
.Ls_ce_brd_5:       .asciz "mesh-pocket"
.Ls_ce_brd_6:       .asciz "xiao-c6"
.Ls_ce_brd_7:       .asciz "heltec-v4"
.Ls_ce_brd_8:       .asciz "heltec-v3"
.Ls_ce_brd_9:       .asciz "heltec-paper"
.Ls_ce_brd_10:      .asciz "t3s3"
.Ls_ce_brd_def:     .asciz "ommesh-fw"

.Ls_ce_gt:          .asciz "> "
.Ls_ce_ok:          .asciz "OK"
.Ls_ce_gt_on:       .asciz "> on"
.Ls_ce_gt_off:      .asciz "> off"
.Ls_ce_on:          .asciz "on"
.Ls_ce_off:         .asciz "off"
.Ls_ce_one:         .asciz "1"
.Ls_ce_zero:        .asciz "0"
.Ls_ce_err_bad:     .asciz "Err - bad params"
.Ls_ce_err_rng:     .asciz "Err - out of range"
.Ls_ce_err_pub:     .asciz "Err - bad pubkey"
.Ls_ce_err_inv:     .asciz "Err - invalid params"
.Ls_ce_dc_err:      .asciz "ERROR: dutycycle must be 1-100"
.Ls_ce_led_err:     .asciz "Error: on or off"
.Ls_ce_adv_zh_ok:   .asciz "OK - zerohop advert sent"
.Ls_ce_pwroff_ok:   .asciz "OK - powering off"
.Ls_ce_reboot_ok:   .asciz "OK - rebooting"
.Ls_ce_mcrs_resp:   .asciz "> MCRS v3 (ommesh-fw 1)"
.Ls_ce_fw_resp:     .asciz "> ommesh-fw 1 (no pending update)"
.Ls_ce_acl_empty:   .asciz "ACL: empty"

.Ls_ce_board:       .asciz "board"
.Ls_ce_get_name:    .asciz "get name"
.Ls_ce_set_name:    .asciz "set name "
.Ls_ce_get_radio:   .asciz "get radio"
.Ls_ce_set_radio:   .asciz "set radio "
.Ls_ce_get_freq:    .asciz "get freq"
.Ls_ce_set_freq:    .asciz "set freq "
.Ls_ce_get_tx:      .asciz "get tx"
.Ls_ce_set_tx:      .asciz "set tx "
.Ls_ce_get_af:      .asciz "get af"
.Ls_ce_set_af:      .asciz "set af "
.Ls_ce_get_dc:      .asciz "get dutycycle"
.Ls_ce_set_dc:      .asciz "set dutycycle "
.Ls_ce_get_rep:     .asciz "get repeat"
.Ls_ce_set_rep:     .asciz "set repeat "
.Ls_ce_get_lat:     .asciz "get lat"
.Ls_ce_get_lon:     .asciz "get lon"
.Ls_ce_set_lat:     .asciz "set lat "
.Ls_ce_set_lon:     .asciz "set lon "
.Ls_ce_get_fmax:    .asciz "get flood.max"
.Ls_ce_set_fmax:    .asciz "set flood.max "
.Ls_ce_adv_zh:      .asciz "advert.zerohop"
.Ls_ce_clr_stats:   .asciz "clear stats"
.Ls_ce_poweroff:    .asciz "poweroff"
.Ls_ce_shutdown:    .asciz "shutdown"
.Ls_ce_reboot:      .asciz "reboot"
.Ls_ce_mcrs:        .asciz "mcrs"
.Ls_ce_fw:          .asciz "fw"
.Ls_ce_get_led:     .asciz "get led"
.Ls_ce_set_led:     .asciz "set led "
.Ls_ce_setperm:     .asciz "setperm "
.Ls_ce_get_acl:     .asciz "get acl"
