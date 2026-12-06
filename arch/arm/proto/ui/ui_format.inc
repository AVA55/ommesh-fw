/* ----------------------------------------------------------------------------
 * Number, Unit & State Formatters (Zero Mocks!)
 * ---------------------------------------------------------------------------- */

    .type _fmt_chr, %function
    .thumb_func
_fmt_chr:
    strb    r1, [r0], #1
    movs    r2, #0
    strb    r2, [r0]
    bx      lr

    .type _fmt_cstr, %function
    .thumb_func
_fmt_cstr:
1:  ldrb    r2, [r1], #1
    strb    r2, [r0], #1
    cmp     r2, #0
    bne     1b
    subs    r0, r0, #1
    bx      lr

/* Copy up to r2 bytes of UTF-8 string r1 into r0 without splitting multi-byte char -> end_p */
    .type _fmt_utf8_trunc, %function
    .thumb_func
_fmt_utf8_trunc:
    push    {r4-r6, lr}
    mov     r4, r0                  /* dst */
    mov     r5, r1                  /* src */
    mov     r6, r2                  /* max_bytes */
    cmp     r5, #0; beq 3f
1:  ldrb    r0, [r5]
    cmp     r0, #0; beq 3f
    movs    r1, #1
    cmp     r0, #0xC0; blo 2f
    movs    r1, #2
    cmp     r0, #0xE0; blo 2f
    movs    r1, #3
    cmp     r0, #0xF0; blo 2f
    movs    r1, #4
2:  cmp     r1, r6; bhi 3f
    subs    r6, r6, r1
4:  ldrb    r0, [r5], #1
    strb    r0, [r4], #1
    subs    r1, r1, #1
    bne     4b
    b       1b
3:  movs    r0, #0
    strb    r0, [r4]
    mov     r0, r4
    pop     {r4-r6, pc}

    .type _fmt_u32_p, %function
    .thumb_func
_fmt_u32_p:
    push    {r4, lr}
    mov     r4, r0
    mov     r0, r1
    mov     r1, r4
    bl      _ui_u32_str
    add     r0, r4, r0
    pop     {r4, pc}

    .type _fmt_i32_p, %function
    .thumb_func
_fmt_i32_p:
    cmp     r1, #0
    bge     _fmt_u32_p
    movs    r2, #'-'
    strb    r2, [r0], #1
    rsbs    r1, r1, #0
    b       _fmt_u32_p

    .type _fmt_2d, %function
    .thumb_func
_fmt_2d:
    movs    r2, #10
    udiv    r3, r1, r2
    mls     r1, r3, r2, r1
    adds    r3, r3, #'0'
    adds    r1, r1, #'0'
    strb    r3, [r0], #1
    strb    r1, [r0], #1
    movs    r2, #0
    strb    r2, [r0]
    bx      lr

    .type _fmt_freq_mhz, %function
    .thumb_func
_fmt_freq_mhz:
    push    {r4-r6, lr}
    mov     r4, r0
    ldr     r2, =1000
    udiv    r5, r1, r2
    udiv    r1, r5, r2
    mls     r6, r1, r2, r5
    bl      _fmt_u32_p
    cmp     r6, #0; beq .Lff_done
    mov     r4, r0
    movs    r1, #'.'; strb r1, [r4], #1
    movs    r2, #100
    udiv    r1, r6, r2
    mls     r6, r1, r2, r6
    adds    r1, r1, #'0'; strb r1, [r4], #1
    movs    r2, #10
    udiv    r1, r6, r2
    mls     r6, r1, r2, r6
    adds    r1, r1, #'0'; strb r1, [r4], #1
    adds    r6, r6, #'0'; strb r6, [r4], #1
1:  ldrb    r1, [r4, #-1]
    cmp     r1, #'0'; bne 2f
    subs    r4, r4, #1
    b       1b
2:  movs    r1, #0
    strb    r1, [r4]
    mov     r0, r4
.Lff_done:
    pop     {r4-r6, pc}

    .type _fmt_bw_khz, %function
    .thumb_func
_fmt_bw_khz:
    push    {r4-r5, lr}
    mov     r4, r0
    movs    r2, #100
    udiv    r5, r1, r2
    movs    r2, #10
    udiv    r1, r5, r2
    mls     r5, r1, r2, r5
    bl      _fmt_u32_p
    cmp     r5, #0; beq 1f
    movs    r1, #'.'; strb r1, [r0], #1
    adds    r5, r5, #'0'; strb r5, [r0], #1
    movs    r1, #0; strb r1, [r0]
1:  pop     {r4-r5, pc}

    .type _fmt_ble_pin6, %function
    .thumb_func
_fmt_ble_pin6:
    push    {r4-r5, lr}
    mov     r4, r0
    ldr     r0, =g_ui_ble_pin
    cmp     r0, #0
    ite     ne
    ldrne   r1, [r0]
    moveq   r1, #0
    ldr     r2, =1000000
    udiv    r3, r1, r2
    mls     r1, r3, r2, r1
    movs    r2, #10
    movs    r5, #6
1:  udiv    r3, r1, r2
    mls     r0, r3, r2, r1
    adds    r0, r0, #'0'
    mov     r1, r3
    subs    r5, r5, #1
    cmp     r5, #3
    ite     hs
    addhs   r3, r5, #1
    movlo   r3, r5
    strb    r0, [r4, r3]
    cmp     r5, #0
    bne     1b
    movs    r0, #' '
    strb    r0, [r4, #3]
    movs    r0, #0
    strb    r0, [r4, #7]
    adds    r0, r4, #7
    pop     {r4-r5, pc}

/* char *_fmt_volts(char *p=r0, u32 mv=r1, u32 space=r2) -> end_p
 * Zero fake voltage when mv==0 (returns empty string); rounds (mv+5)/10 when >0. */
    .type _fmt_volts, %function
    .thumb_func
_fmt_volts:
    push    {r4-r6, lr}
    mov     r4, r0
    mov     r6, r2
    cmp     r1, #0
    bne     1f
    movs    r2, #0
    strb    r2, [r4]
    mov     r0, r4
    pop     {r4-r6, pc}
1:  adds    r1, r1, #5
    movs    r2, #10
    udiv    r1, r1, r2              /* centivolts */
    movs    r2, #100
    udiv    r3, r1, r2
    mls     r5, r3, r2, r1          /* hundredths 0..99 */
    mov     r1, r3
    bl      _fmt_u32_p
    movs    r1, #'.'; strb r1, [r0], #1
    mov     r1, r5
    bl      _fmt_2d
    cmp     r6, #0
    beq     2f
    movs    r1, #' '; strb r1, [r0], #1
2:  ldr     r1, =.Ls_v_cyr
    bl      _fmt_cstr
    pop     {r4-r6, pc}

    .type _fmt_udeg, %function
    .thumb_func
_fmt_udeg:
    push    {r4-r5, lr}
    cmp     r1, #0
    bge     1f
    movs    r2, #'-'; strb r2, [r0], #1
    rsbs    r1, r1, #0
1:  ldr     r2, =1000000
    udiv    r4, r1, r2
    mls     r5, r4, r2, r1
    movs    r2, #10
    udiv    r5, r5, r2
    mov     r1, r4
    bl      _fmt_u32_p
    movs    r1, #'.'; strb r1, [r0], #1
    movw    r2, #10000
    movs    r3, #5
2:  udiv    r4, r5, r2
    mls     r5, r4, r2, r5
    adds    r4, r4, #'0'
    strb    r4, [r0], #1
    movs    r1, #10
    udiv    r2, r2, r1
    subs    r3, r3, #1
    bne     2b
    movs    r1, #0; strb r1, [r0]
    pop     {r4-r5, pc}

    .type _fmt_uptime, %function
    .thumb_func
_fmt_uptime:
    push    {r4-r5, lr}
    ldr     r2, =60000
    udiv    r4, r1, r2
    cmp     r4, #60
    bhs     1f
    mov     r1, r4
    bl      _fmt_u32_p
    ldr     r1, =.Ls_m_cyr
    bl      _fmt_cstr
    pop     {r4-r5, pc}
1:  movw    r2, #1440
    cmp     r4, r2
    bhs     2f
    movs    r2, #60
    udiv    r1, r4, r2
    mls     r5, r1, r2, r4
    bl      _fmt_u32_p
    ldr     r1, =.Ls_h_sp_cyr
    bl      _fmt_cstr
    mov     r1, r5
    bl      _fmt_u32_p
    ldr     r1, =.Ls_m_cyr
    bl      _fmt_cstr
    pop     {r4-r5, pc}
2:  udiv    r1, r4, r2
    mls     r5, r1, r2, r4
    movs    r2, #60
    udiv    r5, r5, r2
    bl      _fmt_u32_p
    ldr     r1, =.Ls_d_sp_cyr
    bl      _fmt_cstr
    mov     r1, r5
    bl      _fmt_u32_p
    ldr     r1, =.Ls_h_cyr
    bl      _fmt_cstr
    pop     {r4-r5, pc}

    .type _fmt_hex, %function
    .thumb_func
_fmt_hex:
    ldr     r3, =.Lhex_chars
1:  cmp     r2, #0; beq 2f
    ldrb    r12, [r1], #1
    lsrs    r12, r12, #4
    ldrb    r12, [r3, r12]
    strb    r12, [r0], #1
    ldrb    r12, [r1, #-1]
    and     r12, r12, #0x0F
    ldrb    r12, [r3, r12]
    strb    r12, [r0], #1
    subs    r2, r2, #1
    b       1b
2:  movs    r12, #0
    strb    r12, [r0]
    bx      lr

    .type _fmt_snr_q4, %function
    .thumb_func
_fmt_snr_q4:
    push    {r4-r5, lr}
    sxtb    r1, r1
    cmp     r1, #0
    ble     1f
    movs    r2, #'+'; strb r2, [r0], #1
    b       2f
1:  bge     2f
    movs    r2, #'-'; strb r2, [r0], #1
    rsbs    r1, r1, #0
2:  movs    r2, #10
    mul     r1, r1, r2
    lsrs    r5, r1, #2
    udiv    r1, r5, r2
    mls     r5, r1, r2, r5
    bl      _fmt_u32_p
    movs    r1, #'.'; strb r1, [r0], #1
    adds    r5, r5, #'0'; strb r5, [r0], #1
    movs    r1, #0; strb r1, [r0]
    pop     {r4-r5, pc}

/* Format permille (0..1000, e.g. 12 -> "1.2%") into p=r0, val=r1 -> end_p */
    .type _fmt_permille_pct, %function
    .thumb_func
_fmt_permille_pct:
    push    {r4, lr}
    movs    r2, #10
    udiv    r3, r1, r2
    mls     r4, r3, r2, r1
    mov     r1, r3
    bl      _fmt_u32_p
    movs    r1, #'.'; strb r1, [r0], #1
    adds    r4, r4, #'0'; strb r4, [r0], #1
    movs    r1, #'%'; strb r1, [r0], #1
    movs    r1, #0; strb r1, [r0]
    pop     {r4, pc}

/* Format relative message timestamp: r0=dst, r1=node, r2=msg_ts -> end_p
 * Returns "" if msg_ts==0 or node->rtc_sec==0 or rtc_sec < msg_ts! */
    .type _fmt_msg_ts, %function
    .thumb_func
_fmt_msg_ts:
    push    {r4, lr}
    cmp     r2, #0; beq .Lfmt_ts_empty
    ldr     r3, [r1, #NODE_OFF_RTC_SEC]
    cmp     r3, #0; beq .Lfmt_ts_empty
    cmp     r3, r2; blo .Lfmt_ts_empty
    subs    r3, r3, r2              /* diff_sec */
    cmp     r3, #60
    bhs     1f
    ldr     r1, =.Ls_lt1m
    bl      _fmt_cstr
    pop     {r4, pc}
1:  movw    r12, #3600
    cmp     r3, r12
    bhs     2f
    movs    r2, #60
    udiv    r1, r3, r2
    bl      _fmt_u32_p
    ldr     r1, =.Ls_m_cyr
    bl      _fmt_cstr
    pop     {r4, pc}
2:  ldr     r12, =86400
    cmp     r3, r12
    bhs     3f
    movw    r2, #3600
    udiv    r1, r3, r2
    bl      _fmt_u32_p
    ldr     r1, =.Ls_h_cyr
    bl      _fmt_cstr
    pop     {r4, pc}
3:  udiv    r1, r3, r12
    bl      _fmt_u32_p
    ldr     r1, =.Ls_d_cyr
    bl      _fmt_cstr
    pop     {r4, pc}
.Lfmt_ts_empty:
    movs    r2, #0
    strb    r2, [r0]
    pop     {r4, pc}

/* u32 _ui_get_msg(u32 age_idx=r0, const char **out_from=r1, const char **out_text=r2, u32 *out_ts=r3)
 * Returns avail_count (1..4) if message at age_idx exists, else 0. Pure runtime state! */
    .type _ui_get_msg, %function
    .thumb_func
_ui_get_msg:
    push    {r4-r7, lr}
    ldr     r4, =g_ui_msg_count
    ldr     r5, =g_ui_msg_ring
    cmp     r4, #0; beq .Lugm_fallback
    cmp     r5, #0; beq .Lugm_fallback
    ldr     r6, [r4]                /* total received count */
    cmp     r6, #0; beq .Lugm_fallback
    mov     r7, r6
    cmp     r7, #UI_MSG_RING_CAP
    it      hi
    movhi   r7, #UI_MSG_RING_CAP    /* avail = min(cnt, 4) */
    cmp     r0, r7
    bhs     .Lugm_none
    subs    r4, r6, #1
    subs    r4, r4, r0
    and     r4, r4, #(UI_MSG_RING_CAP - 1)
    movs    r6, #UI_MSG_STRIDE
    mla     r5, r4, r6, r5          /* slot_ptr */
    ldrb    r6, [r5, #UI_MSG_OFF_TEXT]
    cmp     r6, #0; beq .Lugm_none
    ldr     r6, [r5, #UI_MSG_OFF_TS]
    str     r6, [r3]
    adds    r6, r5, #UI_MSG_OFF_FROM
    str     r6, [r1]
    adds    r6, r5, #UI_MSG_OFF_TEXT
    str     r6, [r2]
    mov     r0, r7
    pop     {r4-r7, pc}

.Lugm_fallback:
    cmp     r0, #0; bne .Lugm_none
    ldr     r5, =g_last_msg_text
    cmp     r5, #0; beq .Lugm_none
    ldrb    r6, [r5]
    cmp     r6, #0; beq .Lugm_none
    str     r5, [r2]
    ldr     r4, =g_last_msg_from
    cmp     r4, #0
    it      eq
    ldreq   r4, =.Ls_empty
    str     r4, [r1]
    movs    r6, #0
    ldr     r4, =g_last_msg_ts
    cmp     r4, #0
    it      ne
    ldrne   r6, [r4]
    str     r6, [r3]
    movs    r0, #1
    pop     {r4-r7, pc}

.Lugm_none:
    movs    r0, #0
    pop     {r4-r7, pc}

/* Look up contact name by 32B/8B pubkey prefix in g_comp_contacts, or format #XXXX.
 * void _fmt_nbr_entry(const u8 *node=r0, u32 idx=r1, char *buf_l=r2, char *buf_r=r3, u32 wide=[sp+0]) */
    .type _fmt_nbr_entry, %function
    .thumb_func
_fmt_nbr_entry:
    push    {r4-r10, lr}            /* 32B */
    movs    r4, #NEIGHBOR_STRIDE
    mul     r4, r1, r4
    add     r5, r0, #NODE_OFF_NEIGHBORS
    adds    r4, r5, r4              /* r4 = nbr_ptr */
    mov     r6, r2                  /* buf_l */
    mov     r7, r3                  /* buf_r */
    ldr     r8, [sp, #32]           /* wide */

    /* Search g_comp_contacts for matching 8-byte pubkey prefix */
    movs    r9, #0                  /* matched name ptr */
    ldr     r0, =g_comp_contact_cnt
    ldr     r1, =g_comp_contacts
    cmp     r0, #0; beq .Lfne_chk_resv
    cmp     r1, #0; beq .Lfne_chk_resv
    ldr     r0, [r0]
    cmp     r0, #128; it hi; movhi r0, #128
    movs    r2, #0
.Lfne_clp:
    cmp     r2, r0; bhs .Lfne_chk_resv
    ldr     r3, [r1, #0]
    ldr     r12, [r4, #0]
    cmp     r3, r12; bne .Lfne_cnxt
    ldr     r3, [r1, #4]
    ldr     r12, [r4, #4]
    cmp     r3, r12; bne .Lfne_cnxt
    ldrb    r3, [r1, #32]
    cmp     r3, #0; beq .Lfne_cnxt
    adds    r9, r1, #32
    b       .Lfne_left
.Lfne_cnxt:
    adds    r1, r1, #COMP_CONT_STRIDE_UI
    adds    r2, r2, #1
    b       .Lfne_clp

.Lfne_chk_resv:
    /* Optional short name in nbr_ptr+40..47 if non-zero */
    ldrb    r0, [r4, #40]
    cmp     r0, #0
    it      ne
    addne   r9, r4, #40

.Lfne_left:
    cmp     r9, #0
    beq     .Lfne_hex_only
    mov     r0, r6
    mov     r1, r9
    cmp     r8, #0
    ite     ne
    movne   r2, #18
    moveq   r2, #14
    bl      _fmt_utf8_trunc
    cmp     r8, #0; beq .Lfne_right
    /* On wide screens append " · #XXXX" if name is short (<= 10 bytes) */
    subs    r2, r0, r6
    cmp     r2, #10; bhi .Lfne_right
    ldr     r1, =.Ls_dot_id; bl _fmt_cstr
    mov     r1, r4; movs r2, #2; bl _fmt_hex
    b       .Lfne_right

.Lfne_hex_only:
    mov     r0, r6
    ldr     r1, =.Ls_id_pfx; bl _fmt_cstr
    mov     r1, r4; movs r2, #2; bl _fmt_hex

.Lfne_right:
    mov     r0, r7
    ldrb    r1, [r4, #38]           /* hops */
    cmp     r8, #0
    beq     .Lfne_r_compact
    bl      _fmt_u32_p
    ldr     r1, =.Ls_hop_dot; bl _fmt_cstr
    ldrsb   r1, [r4, #36]           /* snr_x4 */
    bl      _fmt_snr_q4
    ldr     r1, =.Ls_db_sp; bl _fmt_cstr
    pop     {r4-r10, pc}

.Lfne_r_compact:
    ldrsb   r1, [r4, #36]
    bl      _fmt_snr_q4
    ldr     r1, =.Ls_db_sp; bl _fmt_cstr
    pop     {r4-r10, pc}

/* Format noise floor into r0=buf, r1=with_unit (1="Шум -112 дБм"/"Шум -- дБм", 0="Шум -112"/"Шум --") */
    .type _fmt_noise, %function
    .thumb_func
_fmt_noise:
    push    {r4-r5, lr}
    mov     r4, r0
    mov     r5, r1
    ldr     r1, =.Ls_shum_sp
    bl      _fmt_cstr
    ldr     r2, =g_ui_noise_dbm
    movs    r1, #0
    cmp     r2, #0
    it      ne
    ldrshne r1, [r2]
    cmp     r1, #0
    bne     1f
    ldr     r1, =.Ls_dash2
    bl      _fmt_cstr
    b       2f
1:  bl      _fmt_i32_p
2:  cmp     r5, #0
    beq     3f
    ldr     r1, =.Ls_sp_dbm
    bl      _fmt_cstr
3:  pop     {r4-r5, pc}

/* Format Companion Radio RSSI+RX/TX label into r0=buf, r1=node, r2=wide (1/0) */
    .type _fmt_rssi_lbl, %function
    .thumb_func
_fmt_rssi_lbl:
    push    {r4-r5, lr}
    mov     r4, r0
    mov     r5, r2
    movs    r3, #0
    ldr     r2, =g_ui_last_rssi
    cmp     r2, #0
    it      ne
    ldrshne r3, [r2]
    cmp     r3, #0
    bne     1f
    /* Fallback to first neighbor's real rssi_abs if present */
    ldr     r2, [r1, #NODE_OFF_NEIGHBOR_COUNT]
    cmp     r2, #0; beq .Lfrl_no_rssi
    add     r2, r1, #NODE_OFF_NEIGHBORS
    ldrb    r3, [r2, #37]
    cmp     r3, #0; beq .Lfrl_no_rssi
    rsbs    r3, r3, #0
1:  mov     r0, r4
    cmp     r5, #0
    ite     ne
    ldrne   r1, =.Ls_rssi_sp
    ldreq   r1, =.Ls_rssi_nosp
    mov     r4, r3
    bl      _fmt_cstr
    mov     r1, r4
    bl      _fmt_i32_p
    cmp     r5, #0
    ite     ne
    ldrne   r1, =.Ls_dot_rxtx
    ldreq   r1, =.Ls_sp_rxtx
    bl      _fmt_cstr
    pop     {r4-r5, pc}
.Lfrl_no_rssi:
    mov     r0, r4
    ldr     r1, =.Ls_rx_sl_tx
    bl      _fmt_cstr
    pop     {r4-r5, pc}

/* Format Repeater Traffic airtime value ("TX% / RX%") from g_ui_air_tx/rx_permille */
    .type _fmt_airtime_val, %function
    .thumb_func
_fmt_airtime_val:
    push    {r4, lr}
    movs    r1, #0
    ldr     r2, =g_ui_air_tx_permille
    cmp     r2, #0; it ne; ldrhne r1, [r2]
    bl      _fmt_permille_pct
    ldr     r1, =.Ls_sl_sp
    bl      _fmt_cstr
    movs    r1, #0
    ldr     r2, =g_ui_air_rx_permille
    cmp     r2, #0; it ne; ldrhne r1, [r2]
    bl      _fmt_permille_pct
    pop     {r4, pc}

/* Format Repeater Powersave value into r0=buf, r1=node */
    .type _fmt_powersave_val, %function
    .thumb_func
_fmt_powersave_val:
    push    {r4, lr}
    ldrh    r2, [r1, #NODE_OFF_FLAGS]
    tst     r2, #2
    bne     1f
    ldr     r1, =.Ls_off_ru
    bl      _fmt_cstr
    pop     {r4, pc}
1:  movs    r3, #0
    ldr     r2, =g_ui_sleep_pct
    cmp     r2, #0; it ne; ldrbne r3, [r2]
    cmp     r3, #0
    bne     2f
    ldr     r1, =.Ls_on_ru
    bl      _fmt_cstr
    pop     {r4, pc}
2:  mov     r4, r3
    ldr     r1, =.Ls_son_sp
    bl      _fmt_cstr
    mov     r1, r4
    bl      _fmt_u32_p
    movs    r1, #'%'
    bl      _fmt_chr
    pop     {r4, pc}

/* Format Repeater Duty-Cycle limit into r0=buf */
    .type _fmt_duty_val, %function
    .thumb_func
_fmt_duty_val:
    push    {r4, lr}
    movs    r1, #0
    ldr     r2, =g_ui_duty_pct
    cmp     r2, #0; it ne; ldrbne r1, [r2]
    cmp     r1, #0
    bne     1f
    ldr     r1, =.Ls_off_ru
    bl      _fmt_cstr
    pop     {r4, pc}
1:  bl      _fmt_u32_p
    movs    r1, #'%'
    bl      _fmt_chr
    pop     {r4, pc}

/* Query GPS UI state: r0=node, r1=status_buf -> r0 = state (0=searching, 1=fix, 2=off) */
    .type _ui_gps_info, %function
    .thumb_func
_ui_gps_info:
    push    {r4-r5, lr}
    mov     r4, r0
    mov     r5, r1
    movs    r2, #0
    ldr     r3, =g_ui_gps_valid
    cmp     r3, #0; it ne; ldrbne r2, [r3]
    cmp     r2, #0xFF
    bne     1f
    mov     r0, r5; ldr r1, =.Ls_gps_off; bl _fmt_cstr
    movs    r0, #2
    pop     {r4-r5, pc}
1:  ldr     r0, [r4, #NODE_OFF_LAT]
    ldr     r1, [r4, #NODE_OFF_LON]
    orrs    r0, r0, r1
    orrs    r0, r0, r2
    bne     2f
    mov     r0, r5; ldr r1, =.Ls_gps_search; bl _fmt_cstr
    movs    r0, #0
    pop     {r4-r5, pc}
2:  movs    r1, #0
    ldr     r3, =g_ui_gps_sats
    cmp     r3, #0; it ne; ldrbne r1, [r3]
    cmp     r1, #0
    beq     3f
    mov     r0, r5
    bl      _fmt_u32_p
    ldr     r1, =.Ls_sats_3d
    bl      _fmt_cstr
    movs    r0, #1
    pop     {r4-r5, pc}
3:  mov     r0, r5; ldr r1, =.Ls_fix_3d; bl _fmt_cstr
    movs    r0, #1
    pop     {r4-r5, pc}

/* Resolve OTA stage string & done/total/ver:
 * r0=ota_state, r1=&done_out, r2=&total_out, r3=&ver_cstr_out -> r0=stage_cstr */
    .type _ui_ota_info, %function
    .thumb_func
_ui_ota_info:
    push    {r4-r6, lr}
    mov     r4, r0                  /* state */
    movs    r5, #0
    ldr     r0, =g_ui_ota_done
    cmp     r0, #0; it ne; ldrne r5, [r0]
    movs    r6, #0
    ldr     r0, =g_ui_ota_total
    cmp     r0, #0; it ne; ldrne r6, [r0]

    /* If state==0 (preview/manual page) and total>0, show Приём... */
    cmp     r4, #OTA_UI_IDLE
    bne     1f
    cmp     r6, #0
    it      ne
    movne   r4, #OTA_UI_RECEIVING
1:
    cmp     r4, #OTA_UI_VERIFYING; beq 2f
    cmp     r4, #OTA_UI_READY;     bne 3f
2:  cmp     r5, #0
    it      eq
    moveq   r5, r6
3:  cmp     r6, #0
    beq     4f
    cmp     r5, r6
    it      hi
    movhi   r5, r6
4:  str     r5, [r1]
    str     r6, [r2]

    ldr     r0, =g_ui_ota_ver
    cmp     r0, #0; beq 5f
    ldrb    r12, [r0]
    cmp     r12, #0; bne 6f
5:  ldr     r0, =.Ls_fw_brand
6:  str     r0, [r3]

    cmp     r4, #OTA_UI_RECEIVING; beq .Luoi_rcv
    cmp     r4, #OTA_UI_VERIFYING; beq .Luoi_vfy
    cmp     r4, #OTA_UI_READY;     beq .Luoi_rdy
    cmp     r4, #OTA_UI_ERROR;     beq .Luoi_err
    ldr     r0, =.Ls_ota_idle
    pop     {r4-r6, pc}
.Luoi_rcv:
    ldr     r0, =.Ls_ota_rcv; pop {r4-r6, pc}
.Luoi_vfy:
    ldr     r0, =.Ls_ota_vfy; pop {r4-r6, pc}
.Luoi_rdy:
    ldr     r0, =.Ls_ota_rdy; pop {r4-r6, pc}
.Luoi_err:
    ldr     r0, =.Ls_ota_err; pop {r4-r6, pc}

/* Resolve Companion OTA tab idle/check strings:
 * u32 _ui_ota_chk_info(const char **out_top=r0, const char **out_left=r1, const char **out_right=r2)
 * Returns r0 = show_pill (0 while OTA_CHK_CHECKING, 1 otherwise). */
    .type _ui_ota_chk_info, %function
    .thumb_func
_ui_ota_chk_info:
    push    {r4-r6, lr}
    movs    r3, #0
    ldr     r4, =g_ui_ota_chk
    cmp     r4, #0
    it      ne
    ldrbne  r3, [r4]

    movs    r5, #0
    ldr     r4, =g_ui_ota_src
    cmp     r4, #0; beq 1f
    ldrb    r6, [r4]
    cmp     r6, #0; it ne; movne r5, r4
1:  movs    r6, #0
    ldr     r4, =g_ui_ota_ver
    cmp     r4, #0; beq 2f
    ldrb    r12, [r4]
    cmp     r12, #0; it ne; movne r6, r4
2:
    cmp     r3, #OTA_CHK_CHECKING;   beq .Luc_chk
    cmp     r3, #OTA_CHK_NO_ROOT;    beq .Luc_noroot
    cmp     r3, #OTA_CHK_NO_RPTR;    beq .Luc_norptr
    cmp     r3, #OTA_CHK_UP_TO_DATE; beq .Luc_ok
    cmp     r3, #OTA_CHK_NO_REPLY;   beq .Luc_noreply
    cmp     r3, #OTA_CHK_FETCHING;   beq .Luc_fetch
    cmp     r3, #OTA_CHK_UNAVAIL;    beq .Luc_unavail
    cmp     r3, #OTA_CHK_TOO_LARGE;  beq .Luc_large
    cmp     r3, #OTA_CHK_AVAILABLE;  beq .Luc_avail

    ldr     r3, =.Ls_ota_idle;    str r3, [r0]
    ldr     r3, =.Ls_lbl_fw;      str r3, [r1]
    ldr     r3, =.Ls_fw_passport; str r3, [r2]
    movs    r0, #1
    pop     {r4-r6, pc}
.Luc_chk:
    ldr     r3, =.Ls_ota_vfy;  str r3, [r0]
    ldr     r3, =.Ls_lbl_src;  str r3, [r1]
    cmp     r5, #0; ite ne; movne r3, r5; ldreq r3, =.Ls_val_lora
    str     r3, [r2]
    movs    r0, #0
    pop     {r4-r6, pc}
.Luc_noroot:
    ldr     r3, =.Ls_ota_no_root;  str r3, [r0]
    ldr     r3, =.Ls_lbl_key;      str r3, [r1]
    ldr     r3, =.Ls_val_ota_root; str r3, [r2]
    movs    r0, #1
    pop     {r4-r6, pc}
.Luc_norptr:
    ldr     r3, =.Ls_ota_no_rptr; str r3, [r0]
    ldr     r3, =.Ls_lbl_air;     str r3, [r1]
    ldr     r3, =.Ls_adv_0hop;    str r3, [r2]
    movs    r0, #1
    pop     {r4-r6, pc}
.Luc_ok:
    ldr     r3, =.Ls_ota_uptodate; str r3, [r0]
    ldr     r3, =.Lt_c_home;       str r3, [r1]
    cmp     r5, #0; ite ne; movne r3, r5; ldreq r3, =.Ls_fw_passport
    str     r3, [r2]
    movs    r0, #1
    pop     {r4-r6, pc}
.Luc_noreply:
    ldr     r3, =.Ls_ota_noreply; str r3, [r0]
    ldr     r3, =.Lt_c_home;      str r3, [r1]
    cmp     r5, #0; ite ne; movne r3, r5; ldreq r3, =.Ls_dash2
    str     r3, [r2]
    movs    r0, #1
    pop     {r4-r6, pc}
.Luc_fetch:
    ldr     r3, =.Ls_ota_fetching; str r3, [r0]
    ldr     r3, =.Ls_lbl_retry;    str r3, [r1]
    ldr     r3, =.Ls_val_1min;     str r3, [r2]
    movs    r0, #1
    pop     {r4-r6, pc}
.Luc_unavail:
    ldr     r3, =.Ls_ota_unavail; str r3, [r0]
    ldr     r3, =.Lt_c_home;      str r3, [r1]
    cmp     r5, #0; ite ne; movne r3, r5; ldreq r3, =.Ls_val_no_ota
    str     r3, [r2]
    movs    r0, #1
    pop     {r4-r6, pc}
.Luc_large:
    ldr     r3, =.Ls_ota_toolarge; str r3, [r0]
    ldr     r3, =.Ls_lbl_src;      str r3, [r1]
    ldr     r3, =.Ls_val_usb_ble;  str r3, [r2]
    movs    r0, #1
    pop     {r4-r6, pc}
.Luc_avail:
    ldr     r3, =.Ls_ota_avail; str r3, [r0]
    ldr     r3, =.Ls_lbl_ver;   str r3, [r1]
    cmp     r6, #0; ite ne; movne r3, r6; ldreq r3, =.Ls_val_usb_ble
    str     r3, [r2]
    movs    r0, #1
    pop     {r4-r6, pc}

/* Helper: return Companion Advert subtitle (.Ls_adv_sent if g_ui_adv_feedback!=0 else .Ls_adv_0hop) */
    .type _ui_adv_comp_sub, %function
    .thumb_func
_ui_adv_comp_sub:
    ldr     r0, =g_ui_adv_feedback
    cmp     r0, #0; beq 1f
    ldrb    r0, [r0]
    cmp     r0, #0; beq 1f
    ldr     r0, =.Ls_adv_sent
    bx      lr
1:  ldr     r0, =.Ls_adv_0hop
    bx      lr

/* Format OTA right-side percentage or error code: r0=dst, r1=ota_state, r2=done, r3=total */
    .type _fmt_ota_right, %function
    .thumb_func
_fmt_ota_right:
    push    {r4, lr}
    cmp     r1, #OTA_UI_ERROR
    bne     1f
    mov     r4, r0
    movs    r2, #0
    ldr     r3, =g_ui_ota_err
    cmp     r3, #0; it ne; ldrne r2, [r3]
    cmp     r2, #0
    beq     .Lfor_sboy
    ldr     r1, =.Ls_err_hash
    mov     r3, r2
    push    {r3, r4}
    bl      _fmt_cstr
    pop     {r1, r4}
    bl      _fmt_u32_p
    pop     {r4, pc}
.Lfor_sboy:
    ldr     r1, =.Ls_sboy
    bl      _fmt_cstr
    pop     {r4, pc}
1:  movs    r1, #0
    cmp     r3, #0
    beq     2f
    push    {r0}
    movs    r4, #100
    umull   r0, r1, r2, r4
    mov     r2, r3
    movs    r3, #0
    bl      _u64_div
    mov     r1, r0
    cmp     r1, #100; it hi; movhi r1, #100
    pop     {r0}
2:  bl      _fmt_u32_p
    movs    r1, #'%'
    bl      _fmt_chr
    pop     {r4, pc}
    .ltorg

/* ----------------------------------------------------------------------------
 * Signature meshcore-rs Graphical Icons & Widgets
 * ---------------------------------------------------------------------------- */

    .type _cv_icon_ble, %function
    .thumb_func
_cv_icon_ble:
    push    {r4-r10, lr}
    sub     sp, sp, #8
    mov     r4, r0; mov r5, r1; mov r6, r2; mov r7, r3

    ldrh    r8, [r4, #CV_FG]
    ldrh    r9, [r4, #CV_BG]
    ldrb    r0, [r4, #CV_MODE]
    cmp     r0, #1; blo 1f
    cmp     r0, #2; bhi 1f
    movw    r8, #COL_TFT_BLE
    movw    r9, #COL_TFT_FG
1:
    cmp     r7, #0
    bne     .Lble_big

    movs    r0, #9; str r0, [sp, #0]
    str     r8, [sp, #4]
    mov     r0, r4; mov r1, r5; mov r2, r6; movs r3, #7
    bl      _cv_round_fill

    ldr     r7, =.Lglyph_ble_5x7
    movs    r10, #0
2:  ldrb    r0, [r7, r10]
    movs    r8, #0
3:  lsrs    r1, r0, r8
    tst     r1, #1; beq 4f
    push    {r0, r3}
    adds    r1, r5, #1; add r1, r1, r10
    adds    r2, r6, #1; add r2, r2, r8
    mov     r0, r4; mov r3, r9
    bl      _cv_pset
    pop     {r0, r3}
4:  adds    r8, r8, #1
    cmp     r8, #7; blo 3b
    adds    r10, r10, #1
    cmp     r10, #5; blo 2b
    b       .Lble_done

.Lble_big:
    movs    r0, #16; str r0, [sp, #0]
    str     r8, [sp, #4]
    mov     r0, r4; mov r1, r5; mov r2, r6; movs r3, #14
    bl      _cv_round_fill

    ldrb    r7, [r4, #CV_SCALE]
    movs    r0, #2; strb r0, [r4, #CV_SCALE]
    str     r9, [sp, #0]
    mov     r0, r4
    adds    r1, r5, #2
    adds    r2, r6, #1
    ldr     r3, =.Lglyph_ble_5x7
    bl      _cv_draw_glyph
    strb    r7, [r4, #CV_SCALE]

.Lble_done:
    add     sp, sp, #8
    pop     {r4-r10, pc}

    .type _cv_icon_env, %function
    .thumb_func
_cv_icon_env:
    push    {r4-r9, lr}
    sub     sp, sp, #12
    mov     r4, r0; mov r5, r1; mov r6, r2; mov r7, r3
    ldr     r8, [sp, #40]
    ldr     r9, [sp, #44]

    cmp     r9, #0
    beq     .Lenv_empty
    ldrh    r0, [r4, #CV_ACC]
    str     r8, [sp, #0]
    str     r0, [sp, #4]
    mov     r0, r4; mov r1, r5; mov r2, r6; mov r3, r7
    bl      _cv_round_fill
    ldrh    r9, [r4, #CV_BG]
    ldrb    r0, [r4, #CV_MODE]
    cmp     r0, #1; blo .Lenv_flap
    cmp     r0, #2; bhi .Lenv_flap
    movw    r9, #COL_TFT_DARKTXT
    b       .Lenv_flap

.Lenv_empty:
    ldrh    r9, [r4, #CV_FG]
    str     r8, [sp, #0]
    str     r9, [sp, #4]
    mov     r0, r4; mov r1, r5; mov r2, r6; mov r3, r7
    bl      _cv_stroke_round

.Lenv_flap:
    lsrs    r8, r8, #1
    lsrs    r7, r7, #1
    subs    r0, r7, #2
    cmp     r0, #1; ble .Lenv_done
    movs    r1, #0
1:
    cmp     r1, r0; bhi .Lenv_done
    mul     r2, r1, r8
    udiv    r2, r2, r0
    push    {r0, r1, r2, r3}
    adds    r1, r5, #2
    ldr     r3, [sp, #4]
    adds    r1, r1, r3
    adds    r2, r6, #2
    ldr     r3, [sp, #8]
    adds    r2, r2, r3
    mov     r0, r4; mov r3, r9
    bl      _cv_pset
    cmp     r7, #14; blo 2f
    ldr     r1, [sp, #4]; adds r1, r5, r1; adds r1, r1, #2
    ldr     r2, [sp, #8]; adds r2, r6, r2; adds r2, r2, #3
    mov     r0, r4; mov r3, r9; bl _cv_pset
2:
    add     r1, r5, r7, lsl #1
    subs    r1, r1, #3
    ldr     r3, [sp, #4]
    subs    r1, r1, r3
    adds    r2, r6, #2
    ldr     r3, [sp, #8]
    adds    r2, r2, r3
    mov     r0, r4; mov r3, r9
    bl      _cv_pset
    cmp     r7, #14; blo 3f
    add     r1, r5, r7, lsl #1; subs r1, r1, #3
    ldr     r3, [sp, #4]; subs r1, r1, r3
    ldr     r2, [sp, #8]; adds r2, r6, r2; adds r2, r2, #3
    mov     r0, r4; mov r3, r9; bl _cv_pset
3:
    pop     {r0, r1, r2, r3}
    adds    r1, r1, #1
    b       1b
.Lenv_done:
    add     sp, sp, #12
    pop     {r4-r9, pc}

    .type _ui_isqrt, %function
    .thumb_func
_ui_isqrt:
    movs    r1, #0
    mov     r2, #(1 << 14)
1:  cmp     r2, r0; bls 2f
    lsrs    r2, r2, #2; b 1b
2:  cmp     r2, #0; beq 4f
    adds    r3, r1, r2
    cmp     r0, r3; blo 3f
    subs    r0, r0, r3
    lsrs    r1, r1, #1
    adds    r1, r1, r2
    b       5f
3:  lsrs    r1, r1, #1
5:  lsrs    r2, r2, #2
    b       2b
4:  mov     r0, r1
    bx      lr

    .type _cv_icon_beacon, %function
    .thumb_func
_cv_icon_beacon:
    push    {r4-r10, lr}
    sub     sp, sp, #12
    mov     r4, r0; mov r5, r1; mov r6, r2; mov r7, r3
    ldr     r8, [sp, #44]
    ldrh    r9, [r4, #CV_ACC]

    movs    r10, #1
    cmp     r7, #14; it hs; movhs r10, #2
    adds    r0, r7, #1
    str     r0, [sp, #0]; str r9, [sp, #4]
    mov     r0, r4; sub r1, r5, r10, lsr #1; mov r2, r6; mov r3, r10
    bl      _cv_fill_rect

    movs    r0, #3
    cmp     r7, #14; it hs; movhs r0, #5
    str     r0, [sp, #0]; str r9, [sp, #4]
    lsrs    r1, r0, #1
    mov     r3, r0
    mov     r0, r4; subs r2, r6, r1; subs r1, r5, r1
    bl      _cv_fill_rect

    movs    r0, #3
    udiv    r1, r7, r0
    cmp     r1, #3; it lo; movlo r1, #3
    str     r10, [sp, #0]; str r9, [sp, #4]
    lsls    r3, r1, #1; adds r3, r3, #1
    subs    r1, r5, r1; add r2, r6, r7
    mov     r0, r4
    bl      _cv_fill_rect

    ldrh    r9, [r4, #CV_FG]
    movs    r0, #0
.Lbc_ring:
    movs    r1, #2
    cmp     r8, #0; it ne; movne r1, #3
    cmp     r0, r1; bhs .Lbc_done
    str     r0, [sp, #8]
    movs    r1, #32
    mul     r1, r0, r1
    adds    r1, r1, #50
    mul     r1, r7, r1
    movs    r2, #100
    udiv    r1, r1, r2
    cmp     r1, #3; it lo; movlo r1, #3
    movs    r2, #58
    mul     r2, r1, r2
    movs    r3, #100
    udiv    r2, r2, r3
    rsbs    r3, r2, #0
.Lbc_dy:
    cmp     r3, r2; bgt .Lbc_next_r
    push    {r1, r2, r3, r12}
    mul     r0, r1, r1
    mul     r12, r3, r3
    subs    r0, r0, r12
    cmp     r0, #0; it lt; movlt r0, #0
    bl      _ui_isqrt
    ldr     r3, [sp, #8]
    push    {r0, r1}
    subs    r1, r5, r0
    adds    r2, r6, r3
    mov     r0, r4; mov r3, r9; bl _cv_pset
    pop     {r0, r1}
    ldr     r3, [sp, #8]
    adds    r1, r5, r0
    adds    r2, r6, r3
    mov     r0, r4; mov r3, r9; bl _cv_pset
    pop     {r1, r2, r3, r12}
    adds    r3, r3, #1
    b       .Lbc_dy
.Lbc_next_r:
    ldr     r0, [sp, #8]
    adds    r0, r0, #1
    b       .Lbc_ring
.Lbc_done:
    add     sp, sp, #12
    pop     {r4-r10, pc}

    .type _cv_sat, %function
    .thumb_func
_cv_sat:
    push    {r4-r10, lr}
    sub     sp, sp, #8
    mov     r4, r0; mov r5, r1; mov r6, r2; mov r7, r3
    ldrh    r8, [r4, #CV_ACC]
    movs    r0, #3
    cmp     r7, #14; it hs; movhs r0, #4
    str     r0, [sp, #0]; str r8, [sp, #4]
    adds    r1, r5, #1
    add     r2, r6, r7; subs r2, r2, r0; subs r2, r2, #1
    mov     r3, r0; mov r0, r4
    bl      _cv_fill_rect

    ldrh    r8, [r4, #CV_FG]
    lsrs    r9, r7, #1
    cmp     r9, #4; it lo; movlo r9, #4
    movs    r10, #0
1:  cmp     r10, r9; bhi 2f
    mul     r0, r9, r9
    mul     r1, r10, r10
    subs    r0, r0, r1
    bl      _ui_isqrt
    push    {r0, r1}
    adds    r1, r5, #2; adds r1, r1, r10
    add     r2, r6, r7; subs r2, r2, #3; subs r2, r2, r0
    mov     r0, r4; mov r3, r8; bl _cv_pset
    pop     {r0, r1}
    adds    r1, r5, #2; adds r1, r1, r0
    add     r2, r6, r7; subs r2, r2, #3; subs r2, r2, r10
    mov     r0, r4; mov r3, r8; bl _cv_pset
    adds    r10, r10, #1; b 1b
2:  subs    r9, r7, #3
    movs    r10, #0
3:  cmp     r10, r9; bhi 4f
    mul     r0, r9, r9
    mul     r1, r10, r10
    subs    r0, r0, r1
    bl      _ui_isqrt
    push    {r0, r1}
    adds    r1, r5, #2; adds r1, r1, r10
    add     r2, r6, r7; subs r2, r2, #3; subs r2, r2, r0
    mov     r0, r4; mov r3, r8; bl _cv_pset
    pop     {r0, r1}
    adds    r1, r5, #2; adds r1, r1, r0
    add     r2, r6, r7; subs r2, r2, #3; subs r2, r2, r10
    mov     r0, r4; mov r3, r8; bl _cv_pset
    adds    r10, r10, #1; b 3b
4:  add     sp, sp, #8
    pop     {r4-r10, pc}

    .type _cv_hold_pill, %function
    .thumb_func
_cv_hold_pill:
    push    {r4-r10, lr}
    sub     sp, sp, #12
    mov     r4, r0; mov r5, r1; mov r6, r2; mov r7, r3
    ldr     r8, [sp, #44]

    ldrb    r9, [r4, #CV_SCALE]
    mov     r0, r8; mov r1, r9
    bl      _cv_utf8_width
    movs    r1, #5
    mul     r10, r1, r9
    add     r3, r10, r7
    adds    r3, r3, r0
    adds    r3, r3, r10
    ldrh    r1, [r4, #CV_W]
    subs    r1, r1, r5
    cmp     r3, r1; it gt; movgt r3, r1

    ldrh    r0, [r4, #CV_FG]
    ldrh    r1, [r4, #CV_BG]
    ldrb    r2, [r4, #CV_MODE]
    cmp     r2, #1; blo 1f
    cmp     r2, #2; bhi 1f
    ldrh    r0, [r4, #CV_ACC]
    movw    r1, #COL_TFT_DARKTXT
1:  str     r1, [sp, #8]
    str     r7, [sp, #0]
    str     r0, [sp, #4]
    mov     r0, r4; mov r1, r5; mov r2, r6
    bl      _cv_round_fill

    subs    r3, r7, #4
    cmp     r3, #5; it lo; movlo r3, #5
    ldr     r0, [sp, #8]
    str     r3, [sp, #0]; str r0, [sp, #4]
    add     r1, r5, r10
    subs    r2, r7, r3; lsrs r2, r2, #1; adds r2, r6, r2
    mov     r0, r4
    bl      _cv_stroke_round

    movs    r3, #3
    cmp     r7, #16; it lo; movlo r3, #1
    ldr     r0, [sp, #8]
    str     r3, [sp, #0]; str r0, [sp, #4]
    subs    r1, r7, #4; cmp r1, #5; it lo; movlo r1, #5
    subs    r1, r1, r3; lsrs r1, r1, #1
    add     r1, r1, r5; add r1, r1, r10
    subs    r2, r7, r3; lsrs r2, r2, #1; adds r2, r6, r2
    mov     r0, r4
    bl      _cv_fill_rect

    movs    r0, #7
    mul     r0, r0, r9
    subs    r2, r7, r0
    lsrs    r2, r2, #1
    adds    r2, r6, r2
    add     r1, r5, r10
    add     r1, r1, r7
    ldr     r0, [sp, #8]
    str     r0, [sp, #0]
    mov     r0, r4; mov r3, r8
    bl      _cv_text_col

    add     sp, sp, #12
    pop     {r4-r10, pc}

    .type _cv_progress, %function
    .thumb_func
_cv_progress:
    push    {r4-r10, lr}
    sub     sp, sp, #12
    mov     r4, r0; mov r5, r1; mov r6, r2; mov r7, r3
    ldr     r8, [sp, #44]           /* h */
    ldr     r9, [sp, #48]           /* done */
    ldr     r10, [sp, #52]          /* total */

    ldrh    r0, [r4, #CV_FG]
    str     r8, [sp, #0]; str r0, [sp, #4]
    mov     r0, r4; mov r1, r5; mov r2, r6; mov r3, r7
    bl      _cv_stroke_round

    cmp     r10, #0; beq .Lpg_done
    cmp     r9, r10; it hi; movhi r9, r10
    subs    r0, r7, #6
    cmp     r0, #1; ble .Lpg_done
    umull   r1, r2, r9, r0
    mov     r0, r1; mov r1, r2; mov r2, r10; movs r3, #0
    bl      _u64_div
    cmp     r0, #0; beq .Lpg_done
    mov     r3, r0
    subs    r0, r8, #6
    cmp     r0, #2; it lt; movlt r0, #2
    ldrh    r1, [r4, #CV_ACC]
    str     r0, [sp, #0]; str r1, [sp, #4]
    mov     r0, r4
    adds    r1, r5, #3
    adds    r2, r6, #3
    bl      _cv_fill_rect
.Lpg_done:
    add     sp, sp, #12
    pop     {r4-r10, pc}

/* Resolve page title string:
 * r0=node, r1=is_comp (1/0), r2=page_idx (0..8) -> r0=cstr */
    .type _resolve_title, %function
    .thumb_func
_resolve_title:
    cmp     r2, #UI_PAGE_OTA_PROMPT
    bne     1f
    ldr     r0, =.Lt_ota_prompt
    bx      lr
1:  cmp     r2, #UI_PAGE_BLE_PIN
    bne     2f
    ldr     r0, =.Lt_ble_pin
    bx      lr
2:  cmp     r2, #UI_PAGE_OTA_STATUS
    bne     3f
    ldr     r0, =.Lt_ota_status
    bx      lr
3:  cmp     r2, #0
    bne     4f
    adds    r12, r0, #NODE_OFF_NAME
    ldrb    r0, [r12]
    cmp     r0, #0
    beq     4f
    mov     r0, r12
    bx      lr
4:  cmp     r1, #0
    beq     5f
    cmp     r2, #UI_COMP_PAGES; bhs .Lrt_ota_fb
    ldr     r0, =.Lui_comp_titles
    ldr     r0, [r0, r2, lsl #2]
    bx      lr
5:  cmp     r2, #UI_RPTR_PAGES; bhs .Lrt_ota_fb
    ldr     r0, =.Lui_rptr_titles
    ldr     r0, [r0, r2, lsl #2]
    bx      lr
.Lrt_ota_fb:
    ldr     r0, =.Lt_ota_status
    bx      lr

/* Format Companion Home clock ("--:--" while Unknown or rtc_sec==0, else "HH:MM" in tz_offset).
 * Args: r0=dst_buf, r1=node. Preserves r4-r11! */
    .type _ui_fmt_home_clock, %function
    .thumb_func
_ui_fmt_home_clock:
    push    {r4-r7, lr}
    mov     r6, r0
    ldr     r2, =g_ts_ctx
    cbz     r2, .Lufc_chk_rtc
    ldrb    r3, [r2, #17]
    cbz     r3, .Lufc_unknown
.Lufc_chk_rtc:
    ldr     r2, [r1, #NODE_OFF_RTC_SEC]
    /* v1.19 (#3966): RTC guard — require >= 2025-01-01 UTC (1735689600) */
    ldr     r3, =1735689600
    cmp     r2, r3
    bhs     .Lufc_known
.Lufc_unknown:
    movs    r2, #'-'
    strb    r2, [r6, #0]
    strb    r2, [r6, #1]
    movs    r3, #':'
    strb    r3, [r6, #2]
    strb    r2, [r6, #3]
    strb    r2, [r6, #4]
    movs    r2, #0
    strb    r2, [r6, #5]
    pop     {r4-r7, pc}

.Lufc_known:
    ldr     r4, =86400
    udiv    r5, r2, r4
    mls     r2, r5, r4, r2
    ldr     r3, =g_comp_tz_sec
    cbz     r3, 1f
    ldr     r3, [r3]
    adds    r2, r2, r3
    cmp     r2, #0
    it      lt
    addlt   r2, r2, r4
    cmp     r2, r4
    it      ge
    subge   r2, r2, r4
1:  movw    r4, #3600
    udiv    r5, r2, r4
    mls     r2, r5, r4, r2
    movs    r4, #60
    udiv    r7, r2, r4
    mov     r0, r6
    mov     r1, r5
    bl      _fmt_2d
    movs    r1, #':'
    bl      _fmt_chr
    mov     r1, r7
    bl      _fmt_2d
    pop     {r4-r7, pc}
    .ltorg
