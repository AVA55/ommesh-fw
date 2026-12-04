/* ============================================================================
 * mc_fwstate_boot_trial(FwState *st) -> u32 action
 *   ESP32 3-boot rollback FSM (port of firmware/fw-core/src/esp_ota_trial.rs #29).
 *   Returns:
 *     0 = normal / settled (no trial active, rolled back, fallback, or rollback rejected)
 *     1 = trial_ok (trial boot 1..3 in progress)
 *     2 = rollback_triggered (boots >= 3 or ROLLBACK_PENDING: switch slot & lock writes!)
 * ============================================================================ */
    .section .text.mc_fwstate_boot_trial, "ax", @progbits
    .balign 4
    .globl mc_fwstate_boot_trial
    .type mc_fwstate_boot_trial, @function
mc_fwstate_boot_trial:
    lbu  t0, FWS_TRIAL_SLOT(a0)
    li   t1, FWS_NO_TRIAL
    beq  t0, t1, .Lfbt_normal

    lbu  t2, FWS_BOOTED_SLOT(a0)
    lbu  t3, FWS_BOOTS(a0)
    bne  t0, t2, .Lfbt_other_slot

    /* Booted into trial_slot: check ROLLBACK_SELECTED (#29 no reset loop!) */
    li   t1, FWS_ROLLBACK_SELECTED
    beq  t3, t1, .Lfbt_rb_rejected

    /* Check boots >= MAX_TRIAL_BOOTS (3) or ROLLBACK_PENDING (0xFF) */
    li   t1, FWS_MAX_TRIAL_BOOTS
    bgeu t3, t1, .Lfbt_rollback

    /* Trial boot 1..3 */
    addi t3, t3, 1
    sb   t3, FWS_BOOTS(a0)
    li   t1, 1
    sw   t1, FWS_LAST_OUTCOME(a0) /* Trial */
    li   a0, 1                  /* trial_ok */
    ret

.Lfbt_rollback:
    li   t1, FWS_ROLLBACK_PENDING
    sb   t1, FWS_BOOTS(a0)
    li   t1, 1
    sw   t1, FWS_WRITE_LOCKED(a0)
    li   t1, 2
    sw   t1, FWS_LAST_OUTCOME(a0) /* Rollback */
    li   a0, 2                  /* rollback_triggered */
    ret

.Lfbt_rb_rejected:
    li   t1, 1
    sw   t1, FWS_WRITE_LOCKED(a0)
    li   t1, 5
    sw   t1, FWS_LAST_OUTCOME(a0) /* RollbackRejected */
    li   a0, 0
    ret

.Lfbt_other_slot:
    /* Booted into non-trial slot: RolledBack if booted==prev && rollback_pending/selected */
    lbu  t4, FWS_PREV_SLOT(a0)
    li   t5, 3                  /* Fallback */
    bne  t2, t4, 1f
    li   t1, FWS_ROLLBACK_SELECTED
    bltu t3, t1, 1f             /* 0xFE or 0xFF => rollback_pending() */
    li   t5, 4                  /* RolledBack */
1:
    li   t1, FWS_NO_TRIAL
    sb   t1, FWS_TRIAL_SLOT(a0)
    sb   zero, FWS_BOOTS(a0)
    sw   zero, FWS_WRITE_LOCKED(a0)
    sw   t5, FWS_LAST_OUTCOME(a0)
    li   a0, 0
    ret

.Lfbt_normal:
    sw   zero, FWS_LAST_OUTCOME(a0)
    li   a0, 0
    ret
    .size mc_fwstate_boot_trial, .-mc_fwstate_boot_trial

/* ============================================================================
 * mc_fwstate_confirm(FwState *st)
 *   Confirms a healthy trial firmware. Refuses to clear a pending/selected
 *   rollback (#29).
 * ============================================================================ */
    .section .text.mc_fwstate_confirm, "ax", @progbits
    .balign 4
    .globl mc_fwstate_confirm
    .type mc_fwstate_confirm, @function
mc_fwstate_confirm:
    lbu  t0, FWS_TRIAL_SLOT(a0)
    li   t1, FWS_NO_TRIAL
    beq  t0, t1, .Lfcf_done
    lbu  t2, FWS_BOOTS(a0)
    li   t1, FWS_ROLLBACK_SELECTED
    bgeu t2, t1, .Lfcf_done     /* do NOT confirm while rollback pending/selected (#29) */
    li   t1, FWS_NO_TRIAL
    sb   t1, FWS_TRIAL_SLOT(a0)
    sb   zero, FWS_BOOTS(a0)
    sw   zero, FWS_LAST_OUTCOME(a0)
.Lfcf_done:
    ret
    .size mc_fwstate_confirm, .-mc_fwstate_confirm

/* ============================================================================
 * mc_fwpull_next_backoff_ms(u32 retry_idx, u32 rtt_ms) -> u32 ms
 *   Adaptive RTT base + x1.5 exponential backoff up to 60s (#40).
 *   Port of crates/meshcore/src/fwshare.rs (adapt_wait_ms + retry_wait_ms):
 *     base = clamp(rtt_ms + 4000, 8000, 30000)
 *     wait = base; repeat retry_idx times: wait = min((wait * 3) / 2, 60000)
 *   For rtt_ms <= 4000: retry 0..5 -> 8000, 12000, 18000, 27000, 40500, 60000
 *   For rtt_ms = 11000: retry 0..4 -> 15000, 22500, 33750, 50625, 60000
 * ============================================================================ */
    .section .text.mc_fwpull_next_backoff_ms, "ax", @progbits
    .balign 4
    .globl mc_fwpull_next_backoff_ms
    .type mc_fwpull_next_backoff_ms, @function
mc_fwpull_next_backoff_ms:
    /* base = clamp(rtt_ms + 4000, 8000, 30000) (overflow-safe) */
    li   t0, 26000
    bgeu a1, t0, .Lfp_base_max
    li   t0, 4000
    add  t1, a1, t0
    li   t2, 8000
    bgeu t1, t2, .Lfp_base_ok
    mv   t1, t2
    j    .Lfp_base_ok
.Lfp_base_max:
    li   t1, 30000

.Lfp_base_ok:
    li   t2, 60000              /* MAX_RETRY_WAIT_MS */
    beqz a0, .Lfp_done
    li   t3, 16
    bleu a0, t3, 1f
    mv   a0, t3                 /* cap iterations; saturates well before 16 */
1:
    /* wait = min((wait * 3) >> 1, 60000) */
    slli t4, t1, 1
    add  t1, t1, t4             /* wait * 3 */
    srli t1, t1, 1              /* / 2 */
    bleu t1, t2, 2f
    mv   t1, t2
2:
    addi a0, a0, -1
    bnez a0, 1b

.Lfp_done:
    mv   a0, t1
    ret
    .size mc_fwpull_next_backoff_ms, .-mc_fwpull_next_backoff_ms
