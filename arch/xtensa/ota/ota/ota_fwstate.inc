/* ============================================================================
 * u32 mc_fwstate_boot_trial(FwState *st)
 *   a2 = st (16B FwState)
 *   ESP32 3-boot rollback FSM (fixes #29 — prevents bootloop when bootloader
 *   rejects rollback selection!).
 *   Returns:
 *     0 = normal (no active trial, or already fell back / rollback rejected)
 *     1 = trial_ok (incremented boots to 1..3; firmware should run & confirm)
 *     2 = rollback_triggered (3 unconfirmed boots exhausted -> switch back!)
 * ============================================================================ */
    .align 4
    .global mc_fwstate_boot_trial
    .type mc_fwstate_boot_trial, @function
mc_fwstate_boot_trial:
    entry   sp, 16

    l8ui    a3, a2, FW_OFF_TRIAL_SLOT
    movi    a8, FW_NO_TRIAL
    beq     a3, a8, .Lfbt_normal    /* no trial active */

    l8ui    a4, a2, FW_OFF_BOOTED_SLOT
    l8ui    a5, a2, FW_OFF_PREV_SLOT
    l8ui    a6, a2, FW_OFF_BOOTS

    bne     a3, a4, .Lfbt_other_slot

    /* Booted the trial slot itself */
    movi    a8, FW_ROLLBACK_SELECTED
    bne     a6, a8, .Lfbt_not_rej
    /* Fix #29: bootloader rejected rollback and returned here; stop looping! */
    l32i    a9, a2, FW_OFF_FLAGS
    movi    a8, 4
    or      a9, a9, a8              /* flag bit2: rollback_rejected */
    s32i    a9, a2, FW_OFF_FLAGS
    movi    a2, 0
    retw.n

.Lfbt_not_rej:
    /* If boots >= 3 (including ROLLBACK_PENDING 0xFF) -> trigger rollback! */
    bltui   a6, FW_MAX_TRIAL_BOOTS, .Lfbt_inc
    movi    a8, FW_ROLLBACK_PENDING
    s8i     a8, a2, FW_OFF_BOOTS
    movi    a2, 2                   /* rollback_triggered */
    retw.n

.Lfbt_inc:
    addi    a6, a6, 1
    s8i     a6, a2, FW_OFF_BOOTS
    movi    a2, 1                   /* trial_ok */
    retw.n

.Lfbt_other_slot:
    /* Booted another slot (prev_slot after rollback, or fallback) */
    bne     a4, a5, .Lfbt_clear
    movi    a8, FW_ROLLBACK_PENDING
    beq     a6, a8, .Lfbt_mark_rb
    movi    a8, FW_ROLLBACK_SELECTED
    bne     a6, a8, .Lfbt_clear
.Lfbt_mark_rb:
    l32i    a9, a2, FW_OFF_FLAGS
    movi    a8, 2
    or      a9, a9, a8              /* flag bit1: rolled_back */
    s32i    a9, a2, FW_OFF_FLAGS
.Lfbt_clear:
    movi    a8, FW_NO_TRIAL
    s8i     a8, a2, FW_OFF_TRIAL_SLOT
    movi    a8, 0
    s8i     a8, a2, FW_OFF_BOOTS
.Lfbt_normal:
    movi    a2, 0
    retw.n
    .size mc_fwstate_boot_trial, .-mc_fwstate_boot_trial


/* ============================================================================
 * void mc_fwstate_confirm(FwState *st)
 *   a2 = st (16B FwState)
 *   Confirms running trial firmware as good, ending trial mode.
 * ============================================================================ */
    .align 4
    .global mc_fwstate_confirm
    .type mc_fwstate_confirm, @function
mc_fwstate_confirm:
    entry   sp, 16
    movi    a3, FW_NO_TRIAL
    s8i     a3, a2, FW_OFF_TRIAL_SLOT
    movi    a3, 0
    s8i     a3, a2, FW_OFF_BOOTS
    l32i    a4, a2, FW_OFF_FLAGS
    movi    a3, 1
    or      a4, a4, a3              /* flag bit0: confirmed */
    s32i    a4, a2, FW_OFF_FLAGS
    retw.n
    .size mc_fwstate_confirm, .-mc_fwstate_confirm


/* ============================================================================
 * u32 mc_fwpull_next_backoff_ms(u32 retry_idx, u32 rtt_ms)
 *   a2 = retry_idx (0, 1, 2, ...), a3 = rtt_ms
 *   Matches crates/meshcore/src/fwshare.rs (issue #40):
 *     base = clamp(rtt_ms + 4000, 8000, 30000)
 *     wait = base; repeat retry_idx times: wait = min(wait * 3 / 2, 60000)
 *   Fast link (rtt <= 4000): 8000 -> 12000 -> 18000 -> 27000 -> 40500 -> 60000 ms
 * ============================================================================ */
    .align 4
    .global mc_fwpull_next_backoff_ms
    .type mc_fwpull_next_backoff_ms, @function
mc_fwpull_next_backoff_ms:
    entry   sp, 16

    movi    a4, 8000                /* ANSWER_WAIT_MS */
    movi    a5, 30000               /* MAX_BASE_WAIT_MS */
    movi    a6, 60000               /* MAX_RETRY_WAIT_MS */
    movi    a7, 26000               /* 30000 - 4000 (overflow-safe cap!) */

    bgeu    a3, a7, .Lbo_base_max
    movi    a8, 4000
    add     a8, a3, a8              /* target = rtt_ms + 4000 */
    bltu    a8, a4, .Lbo_base_min
    mov     a4, a8
    j       .Lbo_loop
.Lbo_base_max:
    mov     a4, a5                  /* base = 30000 */
.Lbo_base_min:
    /* a4 holds clamped base wait (8000..30000) */

.Lbo_loop:
    beqz    a2, .Lbo_done
    bgeu    a4, a6, .Lbo_cap
    addx2   a8, a4, a4              /* 3 * wait */
    srli    a4, a8, 1               /* (3 * wait) / 2 */
    bltu    a4, a6, .Lbo_next
.Lbo_cap:
    mov     a4, a6
    j       .Lbo_done
.Lbo_next:
    addi    a2, a2, -1
    j       .Lbo_loop

.Lbo_done:
    mov     a2, a4
    retw.n
    .size mc_fwpull_next_backoff_ms, .-mc_fwpull_next_backoff_ms


/* ============================================================================
 * .mcrs ELF Metadata Section — exported in every firmware ELF image
 * Non-alloc metadata record (never disturbs ESP32-S3 memory map / esptool).
 * ============================================================================ */
    .section .mcrs, "a", @progbits
    .align 4
    .global mc_mcrs_elf_meta
mc_mcrs_elf_meta:
    .ascii "MCRS"
    .byte MCRS_VERSION              /* 3 */
    .byte MCRS_META_BOARD
    .byte MCRS_META_ROLE
    .byte 0
    .word 0                         /* release counter (0 = local) */
#if defined(TARGET_BOARD_HELTEC_V3) || defined(TARGET_BOARD_HELTEC_PAPER) || defined(TARGET_BOARD_T3S3)
.equ MCRS_META_HW_CAPS,         (MCRS_CAP_SCREEN | MCRS_CAP_LED | MCRS_CAP_WIFI | MCRS_CAP_ADC_MULT | MCRS_CAP_SENSORS)
#else
.equ MCRS_META_HW_CAPS,         (MCRS_CAP_SCREEN | MCRS_CAP_LED | MCRS_CAP_WIFI | MCRS_CAP_FEM_LNA | MCRS_CAP_ADC_MULT | MCRS_CAP_SENSORS)
#endif
#if defined(ROLE_COMPANION)
.equ MCRS_META_ROLE_CAPS,       (MCRS_CAP_OTA | MCRS_CAP_ROLLBACK | MCRS_CAP_TIMESYNC | MCRS_CAP_POWERSAVING | MCRS_CAP_PEER_DATA)
#else
.equ MCRS_META_ROLE_CAPS,       (MCRS_CAP_OTA | MCRS_CAP_ROLLBACK | MCRS_CAP_TIMESYNC | MCRS_CAP_POWERSAVING | MCRS_CAP_ACL_PAGES | MCRS_CAP_MQTT | MCRS_CAP_WIFI_OTA | MCRS_CAP_BLE_OTA)
#endif
    .word (MCRS_META_HW_CAPS | MCRS_META_ROLE_CAPS)
    .byte 11                        /* version length */
    .ascii "ommesh-fw 1"
    .byte 0
