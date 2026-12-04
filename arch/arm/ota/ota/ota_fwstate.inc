/* ============================================================================
 * u32 mc_fwstate_boot_trial(FwState *st)
 *   3-boot trial rollback FSM (#29, matching firmware/fw-core/src/esp_ota_trial.rs):
 *     - trial_active == 0 -> return 0 (normal)
 *     - trial_active == 2 -> return 2 (rollback already triggered)
 *     - boots >= 3        -> set trial_active=2, flags|=1, return 2 (rollback_triggered!)
 *     - else              -> boots += 1, return 1 (trial_ok)
 * ============================================================================ */
    .section .text.mc_fwstate, "ax", %progbits
    .global mc_fwstate_boot_trial
    .thumb_func
    .type mc_fwstate_boot_trial, %function
mc_fwstate_boot_trial:
    ldrb    r1, [r0, #FW_TRIAL_ACTIVE]
    cbz     r1, .Lfw_normal
    cmp     r1, #2
    beq     .Lfw_rollback
    ldrb    r2, [r0, #FW_BOOTS]
    cmp     r2, #FW_MAX_TRIAL_BOOTS
    bhs     .Lfw_trigger_rb
    adds    r2, r2, #1
    strb    r2, [r0, #FW_BOOTS]
    movs    r0, #1                  /* trial_ok */
    bx      lr
.Lfw_trigger_rb:
    movs    r1, #2
    strb    r1, [r0, #FW_TRIAL_ACTIVE]
    ldr     r2, [r0, #FW_FLAGS]
    orr     r2, r2, #1              /* rollback_selected */
    str     r2, [r0, #FW_FLAGS]
.Lfw_rollback:
    movs    r0, #2                  /* rollback_triggered */
    bx      lr
.Lfw_normal:
    movs    r0, #0                  /* normal */
    bx      lr
    .size mc_fwstate_boot_trial, . - mc_fwstate_boot_trial

/* ============================================================================
 * void mc_fwstate_confirm(FwState *st)
 *   Permanently confirms the running trial firmware.
 * ============================================================================ */
    .global mc_fwstate_confirm
    .thumb_func
    .type mc_fwstate_confirm, %function
mc_fwstate_confirm:
    movs    r1, #0
    strb    r1, [r0, #FW_TRIAL_ACTIVE]
    strb    r1, [r0, #FW_BOOTS]
    ldr     r2, [r0, #FW_FLAGS]
    bic     r2, r2, #1
    str     r2, [r0, #FW_FLAGS]
    bx      lr
    .size mc_fwstate_confirm, . - mc_fwstate_confirm

/* ============================================================================
 * u32 mc_fwpull_next_backoff_ms(u32 retry_idx, u32 rtt_ms)
 *   Port of crates/meshcore/src/fwshare.rs (#40):
 *     base = clamp(rtt_ms + 4000, 8000, 30000)  (or 8000 when rtt_ms == 0)
 *     for _ in 0..retry_idx: wait = min(wait * 3 / 2, 60000)
 *   For rtt_ms=0: 8000 -> 12000 -> 18000 -> 27000 -> 40500 -> 60000 (s).
 * ============================================================================ */
    .section .text.mc_fwpull_next_backoff_ms, "ax", %progbits
    .global mc_fwpull_next_backoff_ms
    .thumb_func
    .type mc_fwpull_next_backoff_ms, %function
mc_fwpull_next_backoff_ms:
    movw    r2, #8000               /* ANSWER_WAIT_MS */
    movw    r3, #30000              /* MAX_BASE_WAIT_MS */
    cbz     r1, .Lbp_base_ok
    adds    r1, r1, #4000
    /* Saturate on overflow */
    it      cs
    movcs   r1, r3
    cmp     r1, r2
    it      lo
    movlo   r1, r2
    cmp     r1, r3
    it      hi
    movhi   r1, r3
    mov     r2, r1                  /* base wait */
.Lbp_base_ok:
    movw    r3, #60000              /* MAX_RETRY_WAIT_MS */
.Lbp_retry_loop:
    cbz     r0, .Lbp_done
    /* wait = min((wait * 3) / 2, 60000) */
    add     r2, r2, r2, lsr #1      /* floor(wait * 1.5) == (wait * 3) / 2 for even, exact check below */
    /* Wait: for odd wait (e.g. 27001), (wait*3)/2 = wait + (wait+1)/2? No: (3*w)/2 = w + w/2!
     * Check: w=1 -> (3)/2 = 1 = 1 + 0; w=3 -> (9)/2 = 4 = 3 + 1; w=27000 -> 40500!
     * Exact integer identity: (3*w)/2 == w + (w >> 1) for ALL non-negative integers w! */
    cmp     r2, r3
    it      hi
    movhi   r2, r3
    subs    r0, r0, #1
    b       .Lbp_retry_loop
.Lbp_done:
    mov     r0, r2
    bx      lr
    .size mc_fwpull_next_backoff_ms, . - mc_fwpull_next_backoff_ms
