/* ============================================================================
 * MeshCore Pure ARM Thumb-2 — Power Saving State, Accounting & CLI
 * Matches meshcore-rs `powersaving` / `powersaving on|off|stats` contract
 * across both Repeater CLI and Companion CMD_RUN_CLI_COMMAND (66).
 *
 * Exports:
 *   g_ps_state                  (32B PowerSaveState)
 *   g_ui_sleep_pct              (u8, satisfies .weak g_ui_sleep_pct in UI)
 *   void mc_powersave_init(u32 now_ms)
 *   void mc_powersave_note_activity(u32 now_ms, u32 grace_ms)
 *   void mc_powersave_record(u32 slept_ms, u32 now_ms)
 *   u32  mc_powersave_format_stats(u32 now_ms, u8 *out, u32 cap)
 *   u32  mc_powersave_cli(NodeState *node, const u8 *cmd, u32 cmd_len,
 *                         u8 *resp, u32 cap)
 * ============================================================================ */
    .syntax unified
    .thumb
    .include "meshcore_consts.inc"

    .weak g_comp_gps_dirty

    .section .data.powersave, "aw", %progbits
    .balign 4
    .global g_ps_state
g_ps_state:
    .word   0                       /* +0  sleep_ms_lo */
    .word   0                       /* +4  sleep_ms_hi */
    .word   0                       /* +8  wake_count */
    .word   0                       /* +12 started_ms */
    .word   0                       /* +16 awake_until_ms */
    .word   0                       /* +20 last_sof_ms */
    .hword  0                       /* +24 last_sof_num */
    .byte   0                       /* +26 bridge_active */
    .byte   0                       /* +27 prefs_dirty */
    .byte   1                       /* +28 supported (1 by default on all boards) */
    .byte   0                       /* +29 usb_active */
    .byte   0                       /* +30 sleep_pct */
    .byte   0                       /* +31 flags (bit0 = initialized) */

    .section .bss.powersave, "aw", %nobits
    .balign 1
    .global g_ui_sleep_pct
g_ui_sleep_pct:
    .byte   0

/* ============================================================================
 * void mc_powersave_init(u32 now_ms)
 * ============================================================================ */
    .section .text.mc_powersave_init, "ax", %progbits
    .balign 4
    .global mc_powersave_init
    .type mc_powersave_init, %function
    .thumb_func
mc_powersave_init:
    ldr     r1, =g_ps_state
    movs    r2, #0
    str     r2, [r1, #PS_OFF_SLEEP_MS_LO]
    str     r2, [r1, #PS_OFF_SLEEP_MS_HI]
    str     r2, [r1, #PS_OFF_WAKE_COUNT]
    str     r0, [r1, #PS_OFF_STARTED_MS]
    movw    r3, #2000
    adds    r3, r0, r3
    str     r3, [r1, #PS_OFF_AWAKE_UNTIL_MS]
    str     r2, [r1, #PS_OFF_LAST_SOF_MS]
    strh    r2, [r1, #PS_OFF_LAST_SOF_NUM]
    strb    r2, [r1, #PS_OFF_BRIDGE_ACTIVE]
    strb    r2, [r1, #PS_OFF_PREFS_DIRTY]
    movs    r3, #1
    strb    r3, [r1, #PS_OFF_SUPPORTED]
    strb    r2, [r1, #PS_OFF_USB_ACTIVE]
    strb    r2, [r1, #PS_OFF_SLEEP_PCT]
    strb    r3, [r1, #PS_OFF_FLAGS]
    ldr     r1, =g_ui_sleep_pct
    strb    r2, [r1]
    bx      lr
    .ltorg
    .size mc_powersave_init, . - mc_powersave_init

/* ============================================================================
 * void mc_powersave_note_activity(u32 now_ms, u32 grace_ms)
 * Pushes awake_until_ms = max(awake_until_ms, now_ms + grace_ms) (wrap-safe).
 * ============================================================================ */
    .section .text.mc_powersave_note_activity, "ax", %progbits
    .balign 4
    .global mc_powersave_note_activity
    .type mc_powersave_note_activity, %function
    .thumb_func
mc_powersave_note_activity:
    ldr     r2, =g_ps_state
    adds    r0, r0, r1              /* deadline = now_ms + grace_ms */
    ldr     r3, [r2, #PS_OFF_AWAKE_UNTIL_MS]
    subs    r1, r0, r3
    cmp     r1, #0
    it      gt
    strgt   r0, [r2, #PS_OFF_AWAKE_UNTIL_MS]
    bx      lr
    .ltorg
    .size mc_powersave_note_activity, . - mc_powersave_note_activity

/* ============================================================================
 * void mc_powersave_record(u32 slept_ms, u32 now_ms)
 * Accumulates 64-bit slept_ms, increments wake_count, updates sleep_pct & UI.
 * ============================================================================ */
    .section .text.mc_powersave_record, "ax", %progbits
    .balign 4
    .global mc_powersave_record
    .type mc_powersave_record, %function
    .thumb_func
mc_powersave_record:
    push    {r4-r7, lr}
    ldr     r4, =g_ps_state

    /* Mark initialized without clobbering started_ms (keeps 0 if called directly) */
    ldrb    r2, [r4, #PS_OFF_FLAGS]
    orr     r2, r2, #1
    strb    r2, [r4, #PS_OFF_FLAGS]

    /* 64-bit add: sleep_ms += slept_ms */
    ldr     r2, [r4, #PS_OFF_SLEEP_MS_LO]
    ldr     r3, [r4, #PS_OFF_SLEEP_MS_HI]
    adds    r2, r2, r0
    adc     r3, r3, #0
    str     r2, [r4, #PS_OFF_SLEEP_MS_LO]
    str     r3, [r4, #PS_OFF_SLEEP_MS_HI]

    /* wake_count++ */
    ldr     r5, [r4, #PS_OFF_WAKE_COUNT]
    adds    r5, r5, #1
    str     r5, [r4, #PS_OFF_WAKE_COUNT]

    /* elapsed_ms = max(1, now_ms - started_ms) */
    ldr     r5, [r4, #PS_OFF_STARTED_MS]
    subs    r5, r1, r5
    cmp     r5, #0
    it      eq
    moveq   r5, #1

    /* If sleep_ms fits without overflow in (sleep_ms * 100), compute ms ratio directly
     * so first-minute stats are accurate; else divide both by 1000 to seconds first. */
    cmp     r3, #0
    bne     .Lpsr_sec
    ldr     r6, =40000000
    cmp     r2, r6
    bhs     .Lpsr_sec
    movs    r6, #100
    mul     r0, r2, r6
    udiv    r0, r0, r5
    b       .Lpsr_clamp

.Lpsr_sec:
    /* Approximate 64-bit sleep_ms / 1000 via shift-subtract (or (hi*4294967) + lo/1000) */
    movw    r6, #1000
    udiv    r7, r2, r6              /* lo / 1000 */
    ldr     r1, =4294967
    mla     r7, r3, r1, r7          /* sleep_s */
    udiv    r5, r5, r6              /* elapsed_s */
    cmp     r5, #0
    it      eq
    moveq   r5, #1
    movs    r6, #100
    umull   r0, r1, r7, r6          /* 64-bit sleep_s * 100 */
    cmp     r1, #0
    bne     .Lpsr_100
    udiv    r0, r0, r5
    b       .Lpsr_clamp
.Lpsr_100:
    movs    r0, #100

.Lpsr_clamp:
    cmp     r0, #100
    it      hi
    movhi   r0, #100
    strb    r0, [r4, #PS_OFF_SLEEP_PCT]
    ldr     r1, =g_ui_sleep_pct
    strb    r0, [r1]
    pop     {r4-r7, pc}
    .ltorg
    .size mc_powersave_record, . - mc_powersave_record

/* ============================================================================
 * u32 mc_powersave_format_stats(u32 now_ms, u8 *out, u32 cap)
 *   wake_count == 0 -> "> no sleep yet"
 *   else            -> "> asleep <pct>% of <up_min> min (<wakes> sleeps)"
 * ============================================================================ */
    .section .text.mc_powersave_format_stats, "ax", %progbits
    .balign 4
    .global mc_powersave_format_stats
    .type mc_powersave_format_stats, %function
    .thumb_func
mc_powersave_format_stats:
    push    {r4-r8, lr}
    mov     r4, r0                  /* now_ms */
    mov     r5, r1                  /* out */
    mov     r6, r2                  /* cap */
    movs    r7, #0                  /* pos */
    cmp     r5, #0
    beq     .Lpsf_done
    cmp     r6, #0
    beq     .Lpsf_done

    ldr     r8, =g_ps_state
    ldr     r0, [r8, #PS_OFF_WAKE_COUNT]
    cbnz    r0, .Lpsf_active
    ldr     r1, =.Ls_ps_nosleep
    bl      _ps_puts
    b       .Lpsf_done

.Lpsf_active:
    ldr     r1, =.Ls_ps_asleep
    bl      _ps_puts
    ldrb    r0, [r8, #PS_OFF_SLEEP_PCT]
    bl      _ps_put_u32
    ldr     r1, =.Ls_ps_pct_of
    bl      _ps_puts
    ldr     r1, [r8, #PS_OFF_STARTED_MS]
    subs    r0, r4, r1
    ldr     r1, =60000
    udiv    r0, r0, r1              /* up_min */
    bl      _ps_put_u32
    ldr     r1, =.Ls_ps_min_open
    bl      _ps_puts
    ldr     r0, [r8, #PS_OFF_WAKE_COUNT]
    bl      _ps_put_u32
    ldr     r1, =.Ls_ps_sleeps_end
    bl      _ps_puts

.Lpsf_done:
    mov     r0, r7
    pop     {r4-r8, pc}

/* Internal string & u32 formatters using r5=out, r6=cap, r7=pos */
_ps_puts:
1:  ldrb    r0, [r1], #1
    cbz     r0, 2f
    cmp     r7, r6
    bhs     2f
    strb    r0, [r5, r7]
    adds    r7, r7, #1
    b       1b
2:  bx      lr

_ps_put_u32:
    push    {r4, lr}
    sub     sp, sp, #16
    mov     r1, #10
    movs    r2, #0
1:  udiv    r3, r0, r1
    mls     r4, r3, r1, r0
    adds    r4, r4, #'0'
    strb    r4, [sp, r2]
    adds    r2, r2, #1
    mov     r0, r3
    cmp     r0, #0
    bne     1b
2:  subs    r2, r2, #1
    bmi     3f
    cmp     r7, r6
    bhs     3f
    ldrb    r0, [sp, r2]
    strb    r0, [r5, r7]
    adds    r7, r7, #1
    b       2b
3:  add     sp, sp, #16
    pop     {r4, pc}
    .ltorg
    .size mc_powersave_format_stats, . - mc_powersave_format_stats

/* ============================================================================
 * u32 mc_powersave_cli(NodeState *node, const u8 *cmd, u32 cmd_len,
 *                      u8 *resp, u32 cap)
 * Handles:
 *   "powersaving"            -> "on" | "off"
 *   "powersaving on"         -> "on - After 2 minutes" | "Board not supported" | "Bridge not supported"
 *   "powersaving off"        -> "off"
 *   "powersaving stats"      -> mc_powersave_format_stats(node->uptime_ms, ...)
 *   "set bridge.enabled on"  -> clears NODE_FLAG_POWERSAVING, bridge_active=1, "OK"
 *   "set bridge.enabled off" -> bridge_active=0, "OK"
 * Returns 0 if unhandled.
 * ============================================================================ */
    .section .text.mc_powersave_cli, "ax", %progbits
    .balign 4
    .global mc_powersave_cli
    .type mc_powersave_cli, %function
    .thumb_func
mc_powersave_cli:
    push    {r4-r9, lr}             /* 28B; push r10 too for 8B alignment -> 32B */
    push    {r10}
    /* Stack: 32B pushed -> cap at [sp, #32] */
    mov     r4, r0                  /* node */
    mov     r5, r1                  /* cmd */
    mov     r6, r2                  /* cmd_len */
    mov     r8, r3                  /* resp */
    ldr     r9, [sp, #32]           /* cap */
    cmp     r4, #0
    beq     .Lpsc_unhandled
    cmp     r8, #0
    beq     .Lpsc_unhandled

    /* Trim leading spaces */
1:  cmp     r6, #0
    beq     .Lpsc_unhandled
    ldrb    r0, [r5]
    cmp     r0, #' '
    bne     2f
    adds    r5, r5, #1
    subs    r6, r6, #1
    b       1b
    /* Trim trailing CR/LF/spaces */
2:  cmp     r6, #0
    beq     .Lpsc_unhandled
    subs    r1, r6, #1
    ldrb    r0, [r5, r1]
    cmp     r0, #'\r'; beq 3f
    cmp     r0, #'\n'; beq 3f
    cmp     r0, #' ';  beq 3f
    b       4f
3:  subs    r6, r6, #1
    b       2b

4:
    /* 1. "powersaving" */
    mov     r0, r5; mov r1, r6; ldr r2, =.Ls_cmd_ps
    bl      _ps_eq
    cbz     r0, .Lpsc_chk_on
    ldrh    r0, [r4, #NODE_OFF_FLAGS]
    tst     r0, #NODE_FLAG_POWERSAVING
    ite     ne
    ldrne   r1, =.Ls_ps_on
    ldreq   r1, =.Ls_ps_off
    b       .Lpsc_copy_ret

.Lpsc_chk_on:
    /* 2. "powersaving on" */
    mov     r0, r5; mov r1, r6; ldr r2, =.Ls_cmd_ps_on
    bl      _ps_eq
    cbz     r0, .Lpsc_chk_off
    ldr     r7, =g_ps_state
    ldrb    r0, [r7, #PS_OFF_SUPPORTED]
    cmp     r0, #0
    bne     1f
    ldr     r1, =.Ls_ps_nosup
    b       .Lpsc_copy_ret
1:  ldrb    r0, [r7, #PS_OFF_BRIDGE_ACTIVE]
    cmp     r0, #0
    beq     2f
    ldr     r1, =.Ls_ps_nobridge
    b       .Lpsc_copy_ret
2:  ldrh    r0, [r4, #NODE_OFF_FLAGS]
    orr     r0, r0, #NODE_FLAG_POWERSAVING
    strh    r0, [r4, #NODE_OFF_FLAGS]
    movs    r0, #1
    strb    r0, [r7, #PS_OFF_PREFS_DIRTY]
    ldr     r2, =g_comp_gps_dirty
    cmp     r2, #0
    it      ne
    strbne  r0, [r2]
    ldr     r1, =.Ls_ps_on_2min
    b       .Lpsc_copy_ret

.Lpsc_chk_off:
    /* 3. "powersaving off" */
    mov     r0, r5; mov r1, r6; ldr r2, =.Ls_cmd_ps_off
    bl      _ps_eq
    cbz     r0, .Lpsc_chk_stats
    ldrh    r0, [r4, #NODE_OFF_FLAGS]
    bic     r0, r0, #NODE_FLAG_POWERSAVING
    strh    r0, [r4, #NODE_OFF_FLAGS]
    ldr     r7, =g_ps_state
    movs    r0, #1
    strb    r0, [r7, #PS_OFF_PREFS_DIRTY]
    ldr     r2, =g_comp_gps_dirty
    cmp     r2, #0
    it      ne
    strbne  r0, [r2]
    ldr     r1, =.Ls_ps_off
    b       .Lpsc_copy_ret

.Lpsc_chk_stats:
    /* 4. "powersaving stats" */
    mov     r0, r5; mov r1, r6; ldr r2, =.Ls_cmd_ps_stats
    bl      _ps_eq
    cbz     r0, .Lpsc_chk_br_on
    ldr     r0, [r4, #NODE_OFF_UPTIME_MS]
    mov     r1, r8
    mov     r2, r9
    bl      mc_powersave_format_stats
    b       .Lpsc_ret

.Lpsc_chk_br_on:
    /* 5. "set bridge.enabled on" -> mutual exclusion with powersaving */
    mov     r0, r5; mov r1, r6; ldr r2, =.Ls_cmd_br_on
    bl      _ps_eq
    cbz     r0, .Lpsc_chk_br_off
    ldrh    r0, [r4, #NODE_OFF_FLAGS]
    bic     r0, r0, #NODE_FLAG_POWERSAVING
    strh    r0, [r4, #NODE_OFF_FLAGS]
    ldr     r7, =g_ps_state
    movs    r0, #1
    strb    r0, [r7, #PS_OFF_BRIDGE_ACTIVE]
    ldr     r1, =.Ls_ps_ok
    b       .Lpsc_copy_ret

.Lpsc_chk_br_off:
    /* 6. "set bridge.enabled off" */
    mov     r0, r5; mov r1, r6; ldr r2, =.Ls_cmd_br_off
    bl      _ps_eq
    cbz     r0, .Lpsc_unhandled
    ldr     r7, =g_ps_state
    movs    r0, #0
    strb    r0, [r7, #PS_OFF_BRIDGE_ACTIVE]
    ldr     r1, =.Ls_ps_ok

.Lpsc_copy_ret:
    movs    r0, #0
1:  ldrb    r2, [r1, r0]
    cbz     r2, .Lpsc_ret
    cmp     r0, r9
    bhs     .Lpsc_ret
    strb    r2, [r8, r0]
    adds    r0, r0, #1
    b       1b

.Lpsc_unhandled:
    movs    r0, #0
.Lpsc_ret:
    pop     {r10}
    pop     {r4-r9, pc}

/* Exact string match: r0=buf, r1=len, r2=cstr -> r0=1 if equal else 0 */
_ps_eq:
    movs    r3, #0
1:  ldrb    r12, [r2, r3]
    cmp     r12, #0
    beq     2f
    cmp     r3, r1
    bhs     3f
    ldrb    r10, [r0, r3]
    cmp     r10, r12
    bne     3f
    adds    r3, r3, #1
    b       1b
2:  cmp     r3, r1
    bne     3f
    movs    r0, #1
    bx      lr
3:  movs    r0, #0
    bx      lr
    .ltorg
    .size mc_powersave_cli, . - mc_powersave_cli

    .section .rodata.powersave, "a", %progbits
.Ls_cmd_ps:         .asciz "powersaving"
.Ls_cmd_ps_on:      .asciz "powersaving on"
.Ls_cmd_ps_off:     .asciz "powersaving off"
.Ls_cmd_ps_stats:   .asciz "powersaving stats"
.Ls_cmd_br_on:      .asciz "set bridge.enabled on"
.Ls_cmd_br_off:     .asciz "set bridge.enabled off"
.Ls_ps_on:          .asciz "on"
.Ls_ps_off:         .asciz "off"
.Ls_ps_on_2min:     .asciz "on - After 2 minutes"
.Ls_ps_nosup:       .asciz "Board not supported"
.Ls_ps_nobridge:    .asciz "Bridge not supported"
.Ls_ps_ok:          .asciz "OK"
.Ls_ps_nosleep:     .asciz "> no sleep yet"
.Ls_ps_asleep:      .asciz "> asleep "
.Ls_ps_pct_of:      .asciz "% of "
.Ls_ps_min_open:    .asciz " min ("
.Ls_ps_sleeps_end:  .asciz " sleeps)"
