/* ============================================================================
 * MeshCore Pure Assembly — Standalone nRF52840 Pro Micro OTA Installer (0xEA000)
 * Port of C:\projects\meshcore_rust\firmware\models\promicro\installer\src\{main.rs, lib.rs}
 * + crates\inplace\src\lib.rs
 *
 * 100% self-contained single-file ARM Thumb-2 executable (links alone at 0xEA000, <12 KB):
 *   - Hardware NVMC page erase & word write (last-word-first NOR safety + verify)
 *   - Hardware WDT feed (reloads active RR0..RR7 channels during multi-page copy)
 *   - Activity LED on P0.15 (active high)
 *   - MCRS-IP1 in-place plan execution + power-loss resume log at 0xD9020
 *   - Legacy MCRS-IN2 3-phase page swap + inline SHA-256 MCRS-NRF verification
 *   - Safe restore of SAVED_FIRST (0xD8000) if no valid request; DFU UF2 (0x57) on Broken/HardFault
 * ============================================================================ */

    .syntax unified
    .cpu cortex-m4
    .thumb

    /* nRF52840 Peripheral Registers */
    .equ NRF_POWER_BASE,    0x40000000
    .equ POWER_GPREGRET,    0x51C
    .equ DFU_MAGIC_UF2,     0x57

    .equ NRF_WDT_BASE,      0x40010000
    .equ WDT_RUNSTATUS,     0x400
    .equ WDT_RREN,          0x508
    .equ WDT_RR0,           0x600
    .equ WDT_RELOAD_VAL,    0x6E524635

    .equ NRF_NVMC_BASE,     0x4001E000
    .equ NVMC_READY,        0x400
    .equ NVMC_CONFIG,       0x504
    .equ NVMC_ERASEPAGE,    0x508

    .equ NRF_P0_BASE,       0x50000000
    .equ GPIO_OUTSET,       0x508
    .equ GPIO_OUTCLR,       0x50C
    .equ GPIO_PIN_CNF_15,   (0x700 + 15 * 4)

    .equ SCB_VTOR,          0xE000ED08
    .equ SCB_AIRCR,         0xE000ED0C
    .equ AIRCR_SYSRESET,    0x05FA0004

    /* Flash Layout (ota_layout.rs + promicro/installer/src/lib.rs) */
    .equ APP_START,         0x00026000
    .equ APP_END_IP,        0x0008F000
    .equ STAGING_IP,        0x0008F000
    .equ STAGING_END_IP,    0x000D6000
    .equ APP_END_SWAP,      0x0007B000
    .equ STAGING_SWAP,      0x0007B000
    .equ SAVED_FIRST,       0x000D8000
    .equ RECORD_ADDR,       0x000D9000
    .equ LOG_ADDR,          0x000D9020

    .equ PAGE_SIZE,         4096
    .equ TRAILER_LEN,       64
    .equ CHIP_NRF52840,     0x52840
    .equ INPLACE_FIXED,     60
    .equ INPLACE_MAX_PAGES, 1009

/* ============================================================================
 * Minimal Cortex-M4F Vector Table (16 core exceptions, placed at 0x000EA000)
 * ============================================================================ */
    .section .isr_vector, "a", %progbits
    .balign 4
    .global _isr_vector
_isr_vector:
    .word _estack                   /* 0: Initial SP */
    .word Reset_Handler             /* 1: Reset */
    .word Fault_Handler             /* 2: NMI */
    .word Fault_Handler             /* 3: HardFault -> DFU UF2 */
    .word Fault_Handler             /* 4: MemManage */
    .word Fault_Handler             /* 5: BusFault */
    .word Fault_Handler             /* 6: UsageFault */
    .word 0, 0, 0, 0                /* 7..10: Reserved */
    .word Fault_Handler             /* 11: SVCall */
    .word Fault_Handler             /* 12: DebugMon */
    .word 0                         /* 13: Reserved */
    .word Fault_Handler             /* 14: PendSV */
    .word Fault_Handler             /* 15: SysTick */

/* ============================================================================
 * Constants & RAM Buffers
 * ============================================================================ */
    .section .rodata, "a", %progbits
    .balign 4
.Lsha256_iv:
    .word 0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a
    .word 0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19
.Lsha256_k:
    .word 0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5
    .word 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5
    .word 0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3
    .word 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174
    .word 0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc
    .word 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da
    .word 0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7
    .word 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967
    .word 0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13
    .word 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85
    .word 0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3
    .word 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070
    .word 0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5
    .word 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3
    .word 0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208
    .word 0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2

    .section .bss, "aw", %nobits
    .balign 4
page_buf:
    .space PAGE_SIZE
sha_ctx:
    .space 112
sha_out:
    .space 32

/* ============================================================================
 * Code Section
 * ============================================================================ */
    .section .text, "ax", %progbits

/* Fault_Handler: drop into Adafruit UF2 bootloader (GPREGRET = 0x57) */
    .thumb_func
    .type Fault_Handler, %function
Fault_Handler:
    movs    r0, #DFU_MAGIC_UF2
    b       sys_reset
    .size Fault_Handler, . - Fault_Handler

/* void sys_reset(u8 gpregret) -> never returns */
    .thumb_func
    .type sys_reset, %function
sys_reset:
    ldr     r1, =NRF_POWER_BASE
    str     r0, [r1, #POWER_GPREGRET]
    dsb
    ldr     r1, =SCB_AIRCR
    ldr     r2, =AIRCR_SYSRESET
    str     r2, [r1]
    dsb
1:  wfe
    b       1b
    .size sys_reset, . - sys_reset

/* void wdt_feed(void): reload every enabled WDT channel if WDT is running */
    .thumb_func
    .type wdt_feed, %function
wdt_feed:
    ldr     r0, =NRF_WDT_BASE
    ldr     r1, [r0, #WDT_RUNSTATUS]
    tst     r1, #1
    beq     2f
    ldr     r1, [r0, #WDT_RREN]
    ldr     r2, =WDT_RELOAD_VAL
    adds    r0, r0, #WDT_RR0
    movs    r3, #8
1:
    lsrs    r1, r1, #1
    it      cs
    strcs   r2, [r0]
    adds    r0, r0, #4
    subs    r3, r3, #1
    bne     1b
2:
    bx      lr
    .size wdt_feed, . - wdt_feed

/* void nvmc_wait_ready(void) */
    .thumb_func
    .type nvmc_wait_ready, %function
nvmc_wait_ready:
    ldr     r12, =NRF_NVMC_BASE
1:
    ldr     r0, [r12, #NVMC_READY]
    tst     r0, #1
    beq     1b
    bx      lr
    .size nvmc_wait_ready, . - nvmc_wait_ready

/* void nvmc_erase_page(u32 page_addr) */
    .thumb_func
    .type nvmc_erase_page, %function
nvmc_erase_page:
    push    {r4, lr}
    mov     r4, r0
    ldr     r3, =NRF_NVMC_BASE
    bl      nvmc_wait_ready
    movs    r0, #2                  /* EEN */
    str     r0, [r3, #NVMC_CONFIG]
    bl      nvmc_wait_ready
    str     r4, [r3, #NVMC_ERASEPAGE]
    bl      nvmc_wait_ready
    movs    r0, #0                  /* REN */
    str     r0, [r3, #NVMC_CONFIG]
    bl      nvmc_wait_ready
    pop     {r4, pc}
    .size nvmc_erase_page, . - nvmc_erase_page

/* void nvmc_write_word(u32 addr, u32 word) */
    .thumb_func
    .type nvmc_write_word, %function
nvmc_write_word:
    push    {r4-r5, lr}
    mov     r4, r0
    mov     r5, r1
    ldr     r3, =NRF_NVMC_BASE
    bl      nvmc_wait_ready
    movs    r0, #1                  /* WEN */
    str     r0, [r3, #NVMC_CONFIG]
    bl      nvmc_wait_ready
    str     r5, [r4]
    bl      nvmc_wait_ready
    movs    r0, #0                  /* REN */
    str     r0, [r3, #NVMC_CONFIG]
    bl      nvmc_wait_ready
    pop     {r4-r5, pc}
    .size nvmc_write_word, . - nvmc_write_word

/* u32 page_holds(u32 flash_addr, const u32 *words) -> 1 if equal, 0 if diff */
    .thumb_func
    .type page_holds, %function
page_holds:
    mov     r2, #PAGE_SIZE
1:
    subs    r2, r2, #4
    ldr     r3, [r0, r2]
    ldr     r12, [r1, r2]
    cmp     r3, r12
    bne     2f
    cmp     r2, #0
    bne     1b
    movs    r0, #1
    bx      lr
2:
    movs    r0, #0
    bx      lr
    .size page_holds, . - page_holds

/* u32 put_page(u32 to_addr, const u32 *words) -> 1=ok, 0=err
 * Skips erase/write if flash already matches; writes last word first so
 * app page 0 (initial SP) commits atomically at the very end! */
    .thumb_func
    .type put_page, %function
put_page:
    push    {r4-r6, lr}
    mov     r4, r0                  /* to_addr */
    mov     r5, r1                  /* words */
    bl      page_holds
    cbnz    r0, .Lpp_ok

    mov     r0, r4
    bl      nvmc_erase_page

    /* Write words from offset 4092 down to 0, skipping 0xFFFFFFFF */
    ldr     r6, =NRF_NVMC_BASE
    bl      nvmc_wait_ready
    movs    r0, #1                  /* WEN */
    str     r0, [r6, #NVMC_CONFIG]
    bl      nvmc_wait_ready

    mov     r2, #PAGE_SIZE
.Lpp_wr:
    subs    r2, r2, #4
    ldr     r1, [r5, r2]
    cmn     r1, #1                  /* == 0xFFFFFFFF? */
    beq     .Lpp_skip
    str     r1, [r4, r2]
    bl      nvmc_wait_ready
.Lpp_skip:
    cmp     r2, #0
    bne     .Lpp_wr

    movs    r0, #0                  /* REN */
    str     r0, [r6, #NVMC_CONFIG]
    bl      nvmc_wait_ready

    /* Verify readback */
    mov     r0, r4
    mov     r1, r5
    bl      page_holds
    pop     {r4-r6, pc}
.Lpp_ok:
    movs    r0, #1
    pop     {r4-r6, pc}
    .size put_page, . - put_page

/* u32 copy_page(u32 to_addr, u32 from_addr) -> 1=ok, 0=err */
    .thumb_func
    .type copy_page, %function
copy_page:
    push    {r4-r5, lr}
    mov     r4, r0
    mov     r5, r1
    bl      wdt_feed
    ldr     r1, =page_buf
    mov     r2, #PAGE_SIZE
1:
    subs    r2, r2, #4
    ldr     r3, [r5, r2]
    str     r3, [r1, r2]
    bne     1b
    mov     r0, r4
    bl      put_page
    pop     {r4-r5, pc}
    .size copy_page, . - copy_page

/* ============================================================================
 * Compact Self-Contained SHA-256 (for legacy MCRS-IN2 image verification)
 * ============================================================================ */
    .thumb_func
    .type inst_sha256_compress, %function
inst_sha256_compress:
    push    {r4-r11, lr}
    sub     sp, sp, #268            /* W[64] + ctx */
    str     r0, [sp, #256]

    mov     r2, sp
    movs    r3, #16
1:  ldrb    r4, [r1], #1
    ldrb    r5, [r1], #1
    ldrb    r6, [r1], #1
    ldrb    r7, [r1], #1
    lsls    r4, r4, #24
    orr     r4, r4, r5, lsl #16
    orr     r4, r4, r6, lsl #8
    orr     r4, r4, r7
    str     r4, [r2], #4
    subs    r3, r3, #1
    bne     1b

    movs    r3, #48
2:  ldr     r4, [r2, #-60]
    ror     r5, r4, #7
    eor     r5, r5, r4, ror #18
    eor     r5, r5, r4, lsr #3
    ldr     r6, [r2, #-8]
    ror     r7, r6, #17
    eor     r7, r7, r6, ror #19
    eor     r7, r7, r6, lsr #10
    ldr     r4, [r2, #-64]
    ldr     r6, [r2, #-28]
    add     r4, r4, r5
    add     r4, r4, r6
    add     r4, r4, r7
    str     r4, [r2], #4
    subs    r3, r3, #1
    bne     2b

    ldr     r0, [sp, #256]
    ldr     r4,  [r0, #0]
    ldr     r5,  [r0, #4]
    ldr     r6,  [r0, #8]
    ldr     r7,  [r0, #12]
    ldr     r8,  [r0, #16]
    ldr     r9,  [r0, #20]
    ldr     r10, [r0, #24]
    ldr     r11, [r0, #28]
    mov     r12, sp
    ldr     lr, =.Lsha256_k
3:
    ldr     r0, [r12], #4
    ldr     r1, [lr], #4
    add     r0, r0, r1
    add     r0, r0, r11
    ror     r1, r8, #6
    eor     r1, r1, r8, ror #11
    eor     r1, r1, r8, ror #25
    add     r0, r0, r1
    and     r1, r8, r9
    bic     r2, r10, r8
    eor     r1, r1, r2
    add     r0, r0, r1              /* T1 */

    ror     r1, r4, #2
    eor     r1, r1, r4, ror #13
    eor     r1, r1, r4, ror #22
    and     r2, r4, r5
    and     r3, r4, r6
    orr     r2, r2, r3
    and     r3, r5, r6
    orr     r2, r2, r3
    add     r1, r1, r2              /* T2 */

    mov     r11, r10
    mov     r10, r9
    mov     r9, r8
    add     r8, r7, r0
    mov     r7, r6
    mov     r6, r5
    mov     r5, r4
    add     r4, r0, r1

    add     r0, sp, #256
    cmp     r12, r0
    bne     3b

    ldr     r0, [sp, #256]
    ldr     r1, [r0, #0];  add r1, r1, r4;  str r1, [r0, #0]
    ldr     r1, [r0, #4];  add r1, r1, r5;  str r1, [r0, #4]
    ldr     r1, [r0, #8];  add r1, r1, r6;  str r1, [r0, #8]
    ldr     r1, [r0, #12]; add r1, r1, r7;  str r1, [r0, #12]
    ldr     r1, [r0, #16]; add r1, r1, r8;  str r1, [r0, #16]
    ldr     r1, [r0, #20]; add r1, r1, r9;  str r1, [r0, #20]
    ldr     r1, [r0, #24]; add r1, r1, r10; str r1, [r0, #24]
    ldr     r1, [r0, #28]; add r1, r1, r11; str r1, [r0, #28]
    add     sp, sp, #268
    pop     {r4-r11, pc}
    .size inst_sha256_compress, . - inst_sha256_compress

/* void inst_sha256(const u8 *data, u32 len, u8 *out32) (feeds WDT every 4KB) */
    .thumb_func
    .type inst_sha256, %function
inst_sha256:
    push    {r4-r7, lr}
    mov     r4, r0                  /* data */
    mov     r5, r1                  /* len */
    mov     r6, r2                  /* out32 */
    ldr     r7, =sha_ctx

    /* Init IV */
    ldr     r0, =.Lsha256_iv
    movs    r1, #0
1:  ldr     r2, [r0, r1]
    str     r2, [r7, r1]
    adds    r1, r1, #4
    cmp     r1, #32
    blo     1b

    /* Compress full 64B blocks */
    movs    r3, #0                  /* off */
2:
    subs    r0, r5, r3
    cmp     r0, #64
    blo     3f
    lsls    r0, r3, #20
    it      eq
    bleq    wdt_feed
    mov     r0, r7
    adds    r1, r4, r3
    push    {r3, r12}
    bl      inst_sha256_compress
    pop     {r3, r12}
    adds    r3, r3, #64
    b       2b

3:  /* Final padding block in sha_ctx + 40 */
    adds    r0, r7, #40
    movs    r1, #0
    movs    r2, #0
4:  str     r2, [r0, r1]
    adds    r1, r1, #4
    cmp     r1, #64
    blo     4b

    subs    r1, r5, r3              /* rem = 0..63 */
    movs    r2, #0
5:  cmp     r2, r1
    bhs     6f
    adds    r12, r3, r2
    ldrb    r12, [r4, r12]
    strb    r12, [r0, r2]
    adds    r2, r2, #1
    b       5b
6:
    movs    r12, #0x80
    strb    r12, [r0, r1]
    cmp     r1, #56
    blo     7f
    /* Two-block pad */
    mov     r0, r7
    adds    r1, r7, #40
    bl      inst_sha256_compress
    adds    r0, r7, #40
    movs    r1, #0
    movs    r2, #0
8:  str     r2, [r0, r1]
    adds    r1, r1, #4
    cmp     r1, #64
    blo     8b
7:
    /* Write 64-bit BE bit length at sha_ctx+40+56 */
    lsls    r1, r5, #3              /* bit_lo */
    lsrs    r2, r5, #29             /* bit_hi */
    rev     r2, r2
    rev     r1, r1
    str     r2, [r0, #56]
    str     r1, [r0, #60]
    mov     r0, r7
    adds    r1, r7, #40
    bl      inst_sha256_compress

    /* Store 8 BE words to out32 */
    movs    r1, #0
9:  ldr     r2, [r7, r1]
    rev     r2, r2
    str     r2, [r6, r1]
    adds    r1, r1, #4
    cmp     r1, #32
    blo     9b
    pop     {r4-r7, pc}
    .size inst_sha256, . - inst_sha256

/* ============================================================================
 * restore(): restore SAVED_FIRST (0xD8000) to APP_START (0x26000) if valid SP/Reset
 * Returns 0 = Kept, 1 = Broken
 * ============================================================================ */
    .thumb_func
    .type do_restore, %function
do_restore:
    push    {r4, lr}
    ldr     r4, =SAVED_FIRST
    ldr     r0, [r4, #0]            /* sp */
    ldr     r1, [r4, #4]            /* reset */
    bic     r1, r1, #1
    ldr     r2, =0x20000000
    cmp     r0, r2
    blo     .Lrst_broken
    ldr     r2, =0x20040000
    cmp     r0, r2
    bhi     .Lrst_broken
    ldr     r2, =APP_START
    cmp     r1, r2
    blo     .Lrst_broken
    ldr     r2, =APP_END_IP
    cmp     r1, r2
    bhs     .Lrst_broken

    ldr     r0, =APP_START
    mov     r1, r4
    bl      copy_page
    cbz     r0, .Lrst_broken
    movs    r0, #0                  /* Kept */
    pop     {r4, pc}
.Lrst_broken:
    movs    r0, #1                  /* Broken */
    pop     {r4, pc}
    .size do_restore, . - do_restore

/* ============================================================================
 * Legacy Swap Rollback Installer (MCRS-IN2, promicro/installer/src/lib.rs)
 *   r0 = total, r1 = running -> returns 0=Installed/Kept, 1=Broken
 * ============================================================================ */
    .thumb_func
    .type run_legacy_swap, %function
run_legacy_swap:
    push    {r4-r10, lr}
    mov     r4, r0                  /* total */
    mov     r5, r1                  /* running */

    /* m = max(ceil(total/4096), ceil(running/4096)) */
    subs    r6, r4, #1
    lsrs    r6, r6, #12
    adds    r6, r6, #1
    cbz     r5, 1f
    subs    r0, r5, #1
    lsrs    r0, r0, #12
    adds    r0, r0, #1
    cmp     r0, r6
    it      hi
    movhi   r6, r0                  /* m */
1:
    add     r7, r6, r6, lsl #1      /* steps = 3 * m */

    /* Find first unlogged step in LOG_ADDR */
    ldr     r8, =LOG_ADDR
    movs    r9, #0                  /* done */
2:  cmp     r9, r7
    bhs     .Lsw_ok
    ldr     r0, [r8, r9, lsl #2]
    cbnz    r0, 3f
    adds    r9, r9, #1
    b       2b

3:  /* If done == 0, verify MCRS-NRF trailer + SHA-256 before moving any page */
    cmp     r9, #0
    bne     .Lsw_loop
    subs    r10, r4, #TRAILER_LEN   /* app_len */
    ldr     r0, =STAGING_SWAP
    adds    r1, r0, r10             /* trailer ptr */
    ldr     r2, [r1, #0]
    movw    r3, #0x434D
    movt    r3, #0x5352             /* "MCRS" */
    cmp     r2, r3
    bne     .Lsw_restore
    ldr     r2, [r1, #4]
    movw    r3, #0x4E2D
    movt    r3, #0x4652             /* "-NRF" */
    cmp     r2, r3
    bne     .Lsw_restore
    ldr     r2, [r1, #8]
    cmp     r2, r10
    bne     .Lsw_restore
    ldr     r2, [r1, #12]
    ldr     r3, =APP_START
    cmp     r2, r3
    bne     .Lsw_restore
    ldr     r2, [r1, #16]
    ldr     r3, =CHIP_NRF52840
    cmp     r2, r3
    bne     .Lsw_restore

    /* Hash STAGING_SWAP[0..app_len) -> sha_out and compare to trailer+32 */
    ldr     r0, =STAGING_SWAP
    mov     r1, r10
    ldr     r2, =sha_out
    bl      inst_sha256
    ldr     r0, =sha_out
    ldr     r1, =STAGING_SWAP
    adds    r1, r1, r10
    adds    r1, r1, #32
    movs    r2, #0
4:  ldr     r3, [r0, r2]
    ldr     r12, [r1, r2]
    cmp     r3, r12
    bne     .Lsw_restore
    adds    r2, r2, #4
    cmp     r2, #32
    blo     4b

.Lsw_loop:
    cmp     r9, r7
    bhs     .Lsw_ok
    /* Compute (r0=to, r1=from) for step s=r9, m=r6 (exact lib.rs:76-93) */
    subs    r2, r6, #1              /* moves = m - 1 */
    cmp     r9, r2
    bhs     .Lsw_phase2
    /* Phase 1: k = m - 1 - s; to = STAGING + (k+1)*4096; from = STAGING + k*4096 */
    subs    r3, r2, r9              /* k */
    ldr     r12, =STAGING_SWAP
    add     r1, r12, r3, lsl #12
    adds    r0, r1, #PAGE_SIZE
    b       .Lsw_copy

.Lsw_phase2:
    add     r3, r2, r2, lsl #1      /* 3 * moves */
    cmp     r9, r3
    bhs     .Lsw_phase3
    subs    r3, r9, r2              /* d = s - moves */
    lsrs    r12, r3, #1
    adds    r12, r12, #1            /* k = 1 + d/2 */
    tst     r3, #1
    bne     .Lsw_p2_odd
    /* even: to = STAGING + k*4096, from = APP_START + k*4096 */
    ldr     r0, =STAGING_SWAP
    add     r0, r0, r12, lsl #12
    ldr     r1, =APP_START
    add     r1, r1, r12, lsl #12
    b       .Lsw_copy
.Lsw_p2_odd:
    /* odd: to = APP_START + k*4096, from = STAGING + (k+1)*4096 */
    ldr     r0, =APP_START
    add     r0, r0, r12, lsl #12
    adds    r12, r12, #1
    ldr     r1, =STAGING_SWAP
    add     r1, r1, r12, lsl #12
    b       .Lsw_copy

.Lsw_phase3:
    subs    r3, r9, r3              /* 0, 1, or 2 */
    cbnz    r3, .Lsw_p3_1
    /* 0: (staged(m), staged(0)) */
    ldr     r1, =STAGING_SWAP
    add     r0, r1, r6, lsl #12
    b       .Lsw_copy
.Lsw_p3_1:
    cmp     r3, #1
    bne     .Lsw_p3_2
    /* 1: (staged(0), SAVED_FIRST) */
    ldr     r0, =STAGING_SWAP
    ldr     r1, =SAVED_FIRST
    b       .Lsw_copy
.Lsw_p3_2:
    /* 2: (app(0), staged(m)) */
    ldr     r0, =APP_START
    ldr     r1, =STAGING_SWAP
    add     r1, r1, r6, lsl #12

.Lsw_copy:
    bl      copy_page
    cbz     r0, .Lsw_broken
    add     r0, r8, r9, lsl #2
    movs    r1, #0
    bl      nvmc_write_word
    adds    r9, r9, #1
    b       .Lsw_loop

.Lsw_ok:
    movs    r0, #0
    pop     {r4-r10, pc}
.Lsw_restore:
    bl      do_restore
    pop     {r4-r10, pc}
.Lsw_broken:
    movs    r0, #1
    pop     {r4-r10, pc}
    .size run_legacy_swap, . - run_legacy_swap

/* ============================================================================
 * Inline varint & make_page for MCRS-IP1 in-place plan execution
 * ============================================================================ */
    .thumb_func
    .type ip_varint, %function
ip_varint:
    /* r0=rec, r1=rec_len, r2=at -> r0=val_or_neg1, r1=new_at */
    push    {r4-r5, lr}
    movs    r3, #0
    movs    r4, #0
1:  cmp     r2, r1
    bhs     2f
    ldrb    r5, [r0, r2]
    adds    r2, r2, #1
    and     r12, r5, #0x7F
    lsl     r12, r12, r4
    orr     r3, r3, r12
    tst     r5, #0x80
    beq     3f
    adds    r4, r4, #7
    cmp     r4, #21
    blo     1b
2:  mvn     r0, #0
    mov     r1, r2
    pop     {r4-r5, pc}
3:  mov     r0, r3
    mov     r1, r2
    pop     {r4-r5, pc}
    .size ip_varint, . - ip_varint

/* u32 ip_make_page(const u8 *plan, u32 p, u32 rec_from, u32 rec_to) -> 1=ok, 0=err
 * Reads header directly from plan[0..59], moved old image at APP_START + shift,
 * outputs into page_buf[4096] (pre-filled with 0xFF). */
    .thumb_func
    .type ip_make_page, %function
ip_make_page:
    push    {r4-r11, lr}
    sub     sp, sp, #20             /* [0]=old_len, [4]=moved, [8]=lowest, [12]=page_len, [16]=op_n */

    ldr     r4, [r0, #8]            /* old_len */
    str     r4, [sp, #0]
    ldr     r5, [r0, #12]           /* new_len */
    ldr     r6, [r0, #16]           /* shift */
    ldr     r7, =APP_START
    adds    r7, r7, r6              /* moved = APP_START + shift */
    str     r7, [sp, #4]

    /* lowest(p) */
    cbnz    r1, 1f
    mvn     r4, #0
    b       2f
1:  adds    r4, r1, #1
    lsls    r4, r4, #12
    subs    r4, r4, r6
    it      lo
    movlo   r4, #0
2:  str     r4, [sp, #8]            /* lowest */

    /* page_len = min(4096, new_len - p*4096) */
    lsls    r4, r1, #12
    subs    r5, r5, r4
    cmp     r5, #PAGE_SIZE
    it      hi
    movhi   r5, #PAGE_SIZE
    str     r5, [sp, #12]

    adds    r8, r0, r2              /* rec */
    subs    r9, r3, r2              /* rec_len */
    ldr     r10, =page_buf

    /* Pre-fill page_buf with 0xFF */
    mvn     r0, #0
    mov     r1, #PAGE_SIZE
3:  subs    r1, r1, #4
    str     r0, [r10, r1]
    bne     3b

    movs    r6, #0                  /* at */
    movs    r7, #0                  /* pos */
.Limp_loop:
    ldr     r0, [sp, #12]           /* page_len */
    cmp     r7, r0
    bhs     .Limp_done
    cmp     r6, r9
    bhs     .Limp_err
    ldrb    r0, [r8, r6]
    cmp     r0, #1
    beq     .Limp_copy
    cmp     r0, #2
    beq     .Limp_lit
    b       .Limp_err

.Limp_copy:
    adds    r0, r6, #7
    cmp     r0, r9
    bhi     .Limp_err
    /* Read unaligned LE u32 from, u16 n */
    adds    r0, r8, r6
    ldrb    r1, [r0, #1]; ldrb r2, [r0, #2]; ldrb r3, [r0, #3]; ldrb r4, [r0, #4]
    orr     r1, r1, r2, lsl #8; orr r1, r1, r3, lsl #16; orr r4, r1, r4, lsl #24
    ldrb    r1, [r0, #5]; ldrb r2, [r0, #6]
    orr     r5, r1, r2, lsl #8      /* n */
    adds    r6, r6, #7

    cmp     r5, #0
    beq     .Limp_err
    ldr     r0, [sp, #12]
    subs    r0, r0, r7
    cmp     r5, r0
    bhi     .Limp_err
    ldr     r0, [sp, #8]            /* lowest */
    cmp     r4, r0
    blo     .Limp_err
    ldr     r0, [sp, #0]            /* old_len */
    cmp     r4, r0
    bhi     .Limp_err
    subs    r0, r0, r4
    cmp     r5, r0
    bhi     .Limp_err

    /* Copy n bytes from moved + from into page_buf + pos */
    ldr     r0, [sp, #4]
    adds    r0, r0, r4
    adds    r1, r10, r7
    mov     r2, r5
4:  ldrb    r3, [r0], #1
    strb    r3, [r1], #1
    subs    r2, r2, #1
    bne     4b

    str     r5, [sp, #16]           /* op_n */
    movs    r11, #0                 /* k */
.Limp_diff:
    ldr     r5, [sp, #16]
    cmp     r11, r5
    bhs     .Limp_diff_done
    mov     r0, r8; mov r1, r9; mov r2, r6
    bl      ip_varint
    cmp     r0, #0; blt .Limp_err
    mov     r6, r1
    adds    r11, r11, r0
    mov     r0, r8; mov r1, r9; mov r2, r6
    bl      ip_varint
    cmp     r0, #0; blt .Limp_err
    mov     r6, r1
    mov     r4, r0                  /* m */
    ldr     r5, [sp, #16]
    cmp     r11, r5; bhi .Limp_err
    subs    r0, r5, r11; cmp r4, r0; bhi .Limp_err
    subs    r0, r9, r6; cmp r4, r0; bhi .Limp_err
    adds    r1, r10, r7
    adds    r1, r1, r11
    cmp     r4, #0
    beq     .Limp_diff
    adds    r11, r11, r4
5:  ldrb    r2, [r1]
    ldrb    r3, [r8, r6]
    adds    r2, r2, r3
    strb    r2, [r1], #1
    adds    r6, r6, #1
    subs    r4, r4, #1
    bne     5b
    b       .Limp_diff
.Limp_diff_done:
    ldr     r5, [sp, #16]
    cmp     r11, r5; bne .Limp_err
    adds    r7, r7, r5
    b       .Limp_loop

.Limp_lit:
    adds    r0, r6, #3
    cmp     r0, r9; bhi .Limp_err
    adds    r0, r8, r6
    ldrb    r1, [r0, #1]; ldrb r2, [r0, #2]
    orr     r5, r1, r2, lsl #8
    adds    r6, r6, #3
    cmp     r5, #0
    beq     .Limp_err
    ldr     r0, [sp, #12]; subs r0, r0, r7; cmp r5, r0; bhi .Limp_err
    subs    r0, r9, r6; cmp r5, r0; bhi .Limp_err
6:  ldrb    r0, [r8, r6]
    strb    r0, [r10, r7]
    adds    r6, r6, #1
    adds    r7, r7, #1
    subs    r5, r5, #1
    bne     6b
    b       .Limp_loop

.Limp_done:
    cmp     r6, r9
    bne     .Limp_err
    movs    r0, #1
    b       .Limp_ret
.Limp_err:
    movs    r0, #0
.Limp_ret:
    add     sp, sp, #20
    pop     {r4-r11, pc}
    .size ip_make_page, . - ip_make_page

/* ============================================================================
 * In-Place Plan Installer (MCRS-IP1)
 *   Returns 0 = Installed/Kept, 1 = Broken
 * ============================================================================ */
    .thumb_func
    .type run_inplace, %function
run_inplace:
    push    {r4-r11, lr}
    ldr     r4, =RECORD_ADDR
    /* Check magic "MCRS-IP1" + complements */
    ldr     r0, [r4, #0]
    movw    r1, #0x434D; movt r1, #0x5352
    cmp     r0, r1; bne .Lip_restore
    ldr     r0, [r4, #4]
    movw    r1, #0x492D; movt r1, #0x3150
    cmp     r0, r1; bne .Lip_restore

    ldr     r5, [r4, #8]            /* at */
    ldr     r0, [r4, #12]; mvn r1, r5; cmp r0, r1; bne .Lip_restore
    ldr     r6, [r4, #16]           /* plan_len */
    ldr     r0, [r4, #20]; mvn r1, r6; cmp r0, r1; bne .Lip_restore
    ldr     r7, [r4, #24]           /* old_len */
    ldr     r0, [r4, #28]; mvn r1, r7; cmp r0, r1; bne .Lip_restore

    /* Bounds check plan inside STAGING_IP..STAGING_END_IP */
    ldr     r8, =STAGING_IP
    ldr     r0, =STAGING_END_IP
    subs    r0, r0, r8              /* staging_size */
    cmp     r5, r0; bhs .Lip_restore
    subs    r0, r0, r5
    cmp     r6, r0; bhi .Lip_restore
    adds    r8, r8, r5              /* plan_ptr */

    /* Validate MCIP v1 header at plan_ptr */
    cmp     r6, #PAGE_SIZE; blo .Lip_restore
    ldr     r0, [r8, #0]
    movw    r1, #0x434D; movt r1, #0x5049   /* "MCIP" */
    cmp     r0, r1; bne .Lip_restore
    ldrb    r0, [r8, #4]
    cmp     r0, #1; bne .Lip_restore

    ldr     r0, [r8, #8]            /* h.old_len */
    cmp     r0, r7; bne .Lip_restore
    ldr     r1, [r8, #24]           /* h.len */
    cmp     r1, r6; bne .Lip_restore
    ldr     r2, [r8, #16]           /* h.shift */
    movw    r3, #4095
    tst     r2, r3; bne .Lip_restore
    cmp     r2, #PAGE_SIZE; blo .Lip_restore
    ldr     r3, [r8, #12]           /* h.new_len */
    ldr     r12, =(APP_END_IP - APP_START)
    adds    r0, r7, r2
    cmp     r0, r12; bhi .Lip_restore
    cmp     r3, r12; bhi .Lip_restore

    ldr     r9, [r8, #20]           /* h.pages */
    cmp     r9, #0
    beq     .Lip_restore
    movw    r0, #INPLACE_MAX_PAGES
    cmp     r9, r0; bhi .Lip_restore

    /* old_pages (r10) = ceil(old_len / 4096); steps (r11) = old_pages + h.pages */
    cbz     r7, 1f
    subs    r10, r7, #1
    lsrs    r10, r10, #12
    adds    r10, r10, #1
    b       2f
1:  movs    r10, #0
2:  adds    r11, r10, r9            /* steps */

    /* Find first unlogged step s in LOG_ADDR */
    ldr     r4, =LOG_ADDR
    movs    r5, #0                  /* s = done */
3:  cmp     r5, r11
    bhs     .Lip_ok
    ldr     r0, [r4, r5, lsl #2]
    cbnz    r0, .Lip_loop
    adds    r5, r5, #1
    b       3b

.Lip_loop:
    cmp     r5, r11
    bhs     .Lip_ok
    bl      wdt_feed
    cmp     r5, r10
    bhs     .Lip_new_page

    /* Shift old page k = old_pages - 1 - s (k == 0 reads SAVED_FIRST!) */
    subs    r0, r10, #1
    subs    r0, r0, r5              /* k */
    cbnz    r0, 4f
    ldr     r1, =SAVED_FIRST
    b       5f
4:  ldr     r1, =APP_START
    add     r1, r1, r0, lsl #12
5:  ldr     r2, [r8, #16]           /* shift */
    ldr     r3, =APP_START
    adds    r3, r3, r2
    add     r0, r3, r0, lsl #12     /* to = APP_START + shift + k*4096 */
    bl      copy_page
    cbz     r0, .Lip_broken
    b       .Lip_log

.Lip_new_page:
    /* Write new page p: 1..pages-1 first, then page 0 LAST */
    subs    r0, r5, r10             /* i = s - old_pages */
    adds    r1, r0, #1
    cmp     r1, r9
    ite     lo
    movlo   r7, r1                  /* p = i + 1 */
    movhs   r7, #0                  /* p = 0 */

    adds    r0, r8, #INPLACE_FIXED
    ldr     r2, [r0, r7, lsl #2]    /* rec_from */
    adds    r1, r7, #1
    cmp     r1, r9
    bhs     6f
    ldr     r3, [r0, r1, lsl #2]    /* rec_to */
    b       7f
6:  ldr     r3, [r8, #24]           /* h.len */
7:
    mov     r0, r8                  /* plan */
    mov     r1, r7                  /* p */
    bl      ip_make_page
    cbz     r0, .Lip_broken

    ldr     r0, =APP_START
    add     r0, r0, r7, lsl #12
    ldr     r1, =page_buf
    bl      put_page
    cbz     r0, .Lip_broken

.Lip_log:
    add     r0, r4, r5, lsl #2
    movs    r1, #0
    bl      nvmc_write_word
    adds    r5, r5, #1
    b       .Lip_loop

.Lip_ok:
    movs    r0, #0
    pop     {r4-r11, pc}
.Lip_restore:
    bl      do_restore
    pop     {r4-r11, pc}
.Lip_broken:
    movs    r0, #1
    pop     {r4-r11, pc}
    .size run_inplace, . - run_inplace

/* ============================================================================
 * Reset_Handler: Entry Point (0x000EA000)
 * ============================================================================ */
    .global Reset_Handler
    .thumb_func
    .type Reset_Handler, %function
Reset_Handler:
    /* Point VTOR at installer vector table */
    ldr     r0, =SCB_VTOR
    ldr     r1, =_isr_vector
    str     r1, [r0]
    dsb
    isb

    /* Zero .bss */
    ldr     r0, =_sbss
    ldr     r1, =_ebss
    movs    r2, #0
1:  cmp     r0, r1
    bhs     2f
    str     r2, [r0], #4
    b       1b
2:
    /* Turn Pro Micro LED P0.15 ON (active high) */
    ldr     r4, =NRF_P0_BASE
    movs    r0, #1
    lsls    r0, r0, #15
    str     r0, [r4, #GPIO_OUTSET]
    movs    r1, #1                  /* DIR = Output */
    str     r1, [r4, #GPIO_PIN_CNF_15]

    /* Check if legacy MCRS-IN2 swap request is present */
    ldr     r5, =RECORD_ADDR
    ldr     r0, [r5, #0]
    movw    r1, #0x434D; movt r1, #0x5352   /* "MCRS" */
    cmp     r0, r1; bne .Lmain_inplace
    ldr     r0, [r5, #4]
    movw    r1, #0x492D; movt r1, #0x324E   /* "-IN2" */
    cmp     r0, r1; bne .Lmain_inplace

    ldr     r6, [r5, #8]            /* total */
    ldr     r0, [r5, #12]; mvn r1, r6; cmp r0, r1; bne .Lmain_inplace
    ldr     r7, [r5, #16]           /* running */
    ldr     r0, [r5, #20]; mvn r1, r7; cmp r0, r1; bne .Lmain_inplace
    tst     r6, #3; bne .Lmain_inplace
    ldr     r0, =(PAGE_SIZE + TRAILER_LEN)
    cmp     r6, r0; blo .Lmain_inplace
    ldr     r0, =(APP_END_SWAP - APP_START)
    cmp     r6, r0; bhi .Lmain_inplace
    cmp     r7, r0; bhi .Lmain_inplace

    mov     r0, r6
    mov     r1, r7
    bl      run_legacy_swap
    b       .Lmain_done

.Lmain_inplace:
    bl      run_inplace

.Lmain_done:
    /* r0: 0 = Installed/Kept -> reset(0), 1 = Broken -> reset(DFU_MAGIC_UF2) */
    mov     r5, r0
    ldr     r4, =NRF_P0_BASE
    movs    r0, #1
    lsls    r0, r0, #15
    str     r0, [r4, #GPIO_OUTCLR]  /* LED OFF */

    cmp     r5, #0
    ite     eq
    moveq   r0, #0
    movne   r0, #DFU_MAGIC_UF2
    b       sys_reset
    .size Reset_Handler, . - Reset_Handler
