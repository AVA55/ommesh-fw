/* ============================================================================
 * MeshCore Pure Assembly — Standalone LilyGO T-Echo OTA Installer (0xED000)
 * Port of C:\projects\meshcore_rust\firmware\models\t-echo\installer\src\{main.rs, lib.rs}
 *
 * 100% self-contained single-file ARM Thumb-2 executable (links alone at 0xED000, <12 KB):
 *   - Hardware QSPI peripheral init (P0.12 power, SCK P1.14, CSN P1.15,
 *     IO0..3 P1.12/P1.13/P0.07/P0.05, FAST_READ @ 8 MHz) & DMA read/write/erase
 *   - Hardware NVMC internal flash page erase & last-word-first write + readback
 *   - Hardware WDT reload across all active channels
 *   - Blue activity LED on P0.14 (active low)
 *   - MCRS-IN2 QSPI-to-internal 3-phase page swap + power-loss resume log at QSPI+0x1FF020
 *   - Inline SHA-256 verification of MCRS-NRF trailer before step 0
 *   - Safe rollback restore of SAVED_FIRST (QSPI+0x1FE000); DFU UF2 (0x57) on Broken/HardFault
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

    .equ NRF_QSPI_BASE,     0x40029000
    .equ QSPI_TASKS_ACT,    0x000
    .equ QSPI_TASKS_RD,     0x004
    .equ QSPI_TASKS_WR,     0x008
    .equ QSPI_TASKS_ER,     0x00C
    .equ QSPI_EVENTS_RDY,   0x100
    .equ QSPI_ENABLE,       0x500
    .equ QSPI_READ_SRC,     0x504
    .equ QSPI_READ_DST,     0x508
    .equ QSPI_READ_CNT,     0x50C
    .equ QSPI_WRITE_DST,    0x510
    .equ QSPI_WRITE_SRC,    0x514
    .equ QSPI_WRITE_CNT,    0x518
    .equ QSPI_ERASE_PTR,    0x51C
    .equ QSPI_ERASE_LEN,    0x520
    .equ QSPI_PSEL_SCK,     0x524
    .equ QSPI_PSEL_CSN,     0x528
    .equ QSPI_PSEL_IO0,     0x530
    .equ QSPI_PSEL_IO1,     0x534
    .equ QSPI_PSEL_IO2,     0x538
    .equ QSPI_PSEL_IO3,     0x53C
    .equ QSPI_XIPOFFSET,    0x540
    .equ QSPI_IFCONFIG0,    0x544
    .equ QSPI_IFCONFIG1,    0x600
    .equ QSPI_IFTIMING,     0x640

    .equ NRF_P0_BASE,       0x50000000
    .equ NRF_P1_BASE,       0x50000300
    .equ GPIO_OUTSET,       0x508
    .equ GPIO_OUTCLR,       0x50C
    .equ GPIO_PIN_CNF,      0x700

    .equ SCB_VTOR,          0xE000ED08
    .equ SCB_AIRCR,         0xE000ED0C
    .equ AIRCR_SYSRESET,    0x05FA0004

    /* T-Echo Flash & QSPI Address Map (t-echo/installer/src/lib.rs) */
    .equ APP_START,         0x00026000
    .equ APP_END,           0x000ED000
    .equ QSPI_MARKER,       0x12000000
    .equ STAGING_ADDR,      0x12110000      /* QSPI + 0x110000 */
    .equ SAVED_FIRST,       0x121FE000      /* QSPI + 0x1FE000 */
    .equ RECORD_ADDR,       0x121FF000      /* QSPI + 0x1FF000 */
    .equ LOG_ADDR,          0x121FF020      /* RECORD + 32 */

    .equ PAGE_SIZE,         4096
    .equ TRAILER_LEN,       64
    .equ CHIP_NRF52840,     0x52840

/* ============================================================================
 * Cortex-M4F Vector Table (placed at 0x000ED000)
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
    .word 0, 0, 0, 0
    .word Fault_Handler             /* 11: SVCall */
    .word Fault_Handler             /* 12: DebugMon */
    .word 0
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
    .space PAGE_SIZE                /* 4096B page transfer buffer */
verify_buf:
    .space 1024                     /* 1KB quarter-page verification buffer */
log_buf:
    .space 2400                     /* up to 600 log words (3 * 199 pages = 597) */
dma_tmp:
    .space 256                      /* DMA bounce buffer */
sha_ctx:
    .space 112
sha_out:
    .space 32
rec_buf:
    .space 64

/* ============================================================================
 * Code Section
 * ============================================================================ */
    .section .text, "ax", %progbits

    .thumb_func
    .type Fault_Handler, %function
Fault_Handler:
    movs    r0, #DFU_MAGIC_UF2
    b       sys_reset
    .size Fault_Handler, . - Fault_Handler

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
1:  lsrs    r1, r1, #1
    it      cs
    strcs   r2, [r0]
    adds    r0, r0, #4
    subs    r3, r3, #1
    bne     1b
2:  bx      lr
    .size wdt_feed, . - wdt_feed

    .thumb_func
    .type nvmc_wait_ready, %function
nvmc_wait_ready:
    ldr     r12, =NRF_NVMC_BASE
1:  ldr     r0, [r12, #NVMC_READY]
    tst     r0, #1
    beq     1b
    bx      lr
    .size nvmc_wait_ready, . - nvmc_wait_ready

/* ============================================================================
 * T-Echo QSPI Hardware Init (P0.12 power, SCK P1.14, CSN P1.15, IO0..3)
 * ============================================================================ */
    .thumb_func
    .type qspi_cfg_pin, %function
qspi_cfg_pin:
    /* r0 = gpio_base, r1 = pin_num (0..31) */
    movs    r2, #1
    lsl     r2, r2, r1
    str     r2, [r0, #GPIO_OUTSET]
    movw    r3, #0x0301             /* DIR=Output | DRIVE=H0H1 */
    add     r2, r0, #GPIO_PIN_CNF
    str     r3, [r2, r1, lsl #2]
    bx      lr
    .size qspi_cfg_pin, . - qspi_cfg_pin

    .thumb_func
    .type qspi_init, %function
qspi_init:
    push    {r4-r5, lr}
    /* Power QSPI flash on P0.12 high */
    ldr     r4, =NRF_P0_BASE
    movs    r0, #1
    lsls    r0, r0, #12
    str     r0, [r4, #GPIO_OUTSET]
    movs    r1, #1                  /* DIR=Output */
    str     r1, [r4, #(GPIO_PIN_CNF + 12 * 4)]

    /* ~10 ms power-up delay at 64 MHz */
    ldr     r0, =220000
1:  subs    r0, r0, #1
    bne     1b

    /* Configure QSPI pins with H0H1 drive */
    ldr     r5, =NRF_P1_BASE
    mov     r0, r5; movs r1, #14; bl qspi_cfg_pin   /* SCK P1.14 */
    mov     r0, r5; movs r1, #15; bl qspi_cfg_pin   /* CSN P1.15 */
    mov     r0, r5; movs r1, #12; bl qspi_cfg_pin   /* IO0 P1.12 */
    mov     r0, r5; movs r1, #13; bl qspi_cfg_pin   /* IO1 P1.13 */
    mov     r0, r4; movs r1, #7;  bl qspi_cfg_pin   /* IO2 P0.07 */
    mov     r0, r4; movs r1, #5;  bl qspi_cfg_pin   /* IO3 P0.05 */

    ldr     r4, =NRF_QSPI_BASE
    movs    r0, #(32 + 14); str r0, [r4, #QSPI_PSEL_SCK]
    movs    r0, #(32 + 15); str r0, [r4, #QSPI_PSEL_CSN]
    movs    r0, #(32 + 12); str r0, [r4, #QSPI_PSEL_IO0]
    movs    r0, #(32 + 13); str r0, [r4, #QSPI_PSEL_IO1]
    movs    r0, #7;         str r0, [r4, #QSPI_PSEL_IO2]
    movs    r0, #5;         str r0, [r4, #QSPI_PSEL_IO3]

    /* IFCONFIG0: 24-bit addr, 256B page, FAST_READ, PP -> 0 */
    movs    r0, #0
    str     r0, [r4, #QSPI_IFCONFIG0]
    /* IFCONFIG1: SCKDELAY=80, Mode0, SCKFREQ=3 (8 MHz) */
    movw    r0, #80
    movt    r0, #0x3000             /* 3 << 28 */
    str     r0, [r4, #QSPI_IFCONFIG1]
    /* IFTIMING: RXDELAY=2 */
    movw    r0, #0x0200
    str     r0, [r4, #QSPI_IFTIMING]
    /* XIPOFFSET = 0, ENABLE = 1, TASKS_ACTIVATE = 1 */
    movs    r0, #0
    str     r0, [r4, #QSPI_XIPOFFSET]
    movs    r1, #1
    str     r1, [r4, #QSPI_ENABLE]
    str     r0, [r4, #QSPI_EVENTS_RDY]
    str     r1, [r4, #QSPI_TASKS_ACT]
2:  ldr     r0, [r4, #QSPI_EVENTS_RDY]
    cmp     r0, #0
    beq     2b
    pop     {r4-r5, pc}
    .size qspi_init, . - qspi_init

/* ============================================================================
 * Unified Flash Driver: addr >= QSPI_MARKER -> QSPI DMA, else Internal NVMC
 *   flash_read(u32 addr, u32 *dst_ram, u32 byte_len)
 *   flash_erase(u32 page_addr)
 *   flash_write(u32 addr, const u32 *src_ram, u32 byte_len)  (word 0 last!)
 * ============================================================================ */
    .thumb_func
    .type flash_read, %function
flash_read:
    ldr     r3, =QSPI_MARKER
    cmp     r0, r3
    blo     .Lfr_internal
    subs    r0, r0, r3              /* QSPI offset */
    ldr     r3, =NRF_QSPI_BASE
    str     r0, [r3, #QSPI_READ_SRC]
    str     r1, [r3, #QSPI_READ_DST]
    str     r2, [r3, #QSPI_READ_CNT]
    movs    r0, #0
    str     r0, [r3, #QSPI_EVENTS_RDY]
    movs    r0, #1
    str     r0, [r3, #QSPI_TASKS_RD]
1:  ldr     r0, [r3, #QSPI_EVENTS_RDY]
    cmp     r0, #0
    beq     1b
    bx      lr
.Lfr_internal:
    cbz     r2, 3f
2:  ldr     r3, [r0], #4
    str     r3, [r1], #4
    subs    r2, r2, #4
    bne     2b
3:  bx      lr
    .size flash_read, . - flash_read

    .thumb_func
    .type flash_erase, %function
flash_erase:
    push    {r4, lr}
    ldr     r3, =QSPI_MARKER
    cmp     r0, r3
    blo     .Lfe_internal
    subs    r0, r0, r3
    ldr     r3, =NRF_QSPI_BASE
    str     r0, [r3, #QSPI_ERASE_PTR]
    movs    r0, #0                  /* 4 KB sector */
    str     r0, [r3, #QSPI_ERASE_LEN]
    str     r0, [r3, #QSPI_EVENTS_RDY]
    movs    r0, #1
    str     r0, [r3, #QSPI_TASKS_ER]
1:  ldr     r0, [r3, #QSPI_EVENTS_RDY]
    cmp     r0, #0
    beq     1b
    pop     {r4, pc}
.Lfe_internal:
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
    .size flash_erase, . - flash_erase

/* Helper: qspi_dma_write(u32 qspi_off, const u32 *ram_src, u32 bytes) */
    .thumb_func
    .type qspi_dma_write, %function
qspi_dma_write:
    cbz     r2, 2f
    ldr     r3, =NRF_QSPI_BASE
    str     r0, [r3, #QSPI_WRITE_DST]
    str     r1, [r3, #QSPI_WRITE_SRC]
    str     r2, [r3, #QSPI_WRITE_CNT]
    movs    r0, #0
    str     r0, [r3, #QSPI_EVENTS_RDY]
    movs    r0, #1
    str     r0, [r3, #QSPI_TASKS_WR]
1:  ldr     r0, [r3, #QSPI_EVENTS_RDY]
    cmp     r0, #0
    beq     1b
2:  bx      lr
    .size qspi_dma_write, . - qspi_dma_write

/* void flash_write(u32 addr, const u32 *ram_src, u32 byte_len) (word 0 last!) */
    .thumb_func
    .type flash_write, %function
flash_write:
    push    {r4-r7, lr}
    cbz     r2, .Lfw_done
    mov     r4, r0                  /* addr */
    mov     r5, r1                  /* ram_src */
    mov     r6, r2                  /* byte_len */
    ldr     r3, =QSPI_MARKER
    cmp     r4, r3
    blo     .Lfw_internal

    /* QSPI write: words 1..N first, then word 0 last (exact t-echo main.rs:72-73) */
    subs    r4, r4, r3              /* qspi_off */
    cmp     r6, #4
    bls     .Lfw_qspi_w0
    adds    r0, r4, #4
    adds    r1, r5, #4
    subs    r2, r6, #4
    bl      qspi_dma_write
.Lfw_qspi_w0:
    mov     r0, r4
    mov     r1, r5
    movs    r2, #4
    bl      qspi_dma_write
    b       .Lfw_done

.Lfw_internal:
    /* NVMC write: last word down to word 0, skipping 0xFFFFFFFF */
    ldr     r7, =NRF_NVMC_BASE
    bl      nvmc_wait_ready
    movs    r0, #1                  /* WEN */
    str     r0, [r7, #NVMC_CONFIG]
    bl      nvmc_wait_ready
.Lfw_int_loop:
    subs    r6, r6, #4
    ldr     r1, [r5, r6]
    cmn     r1, #1
    beq     .Lfw_int_skip
    str     r1, [r4, r6]
    bl      nvmc_wait_ready
.Lfw_int_skip:
    cmp     r6, #0
    bne     .Lfw_int_loop
    movs    r0, #0                  /* REN */
    str     r0, [r7, #NVMC_CONFIG]
    bl      nvmc_wait_ready
.Lfw_done:
    pop     {r4-r7, pc}
    .size flash_write, . - flash_write

/* u32 page_holds(u32 addr, const u32 *want_page) -> 1 if equal, 0 if diff */
    .thumb_func
    .type page_holds, %function
page_holds:
    push    {r4-r7, lr}
    mov     r4, r0                  /* addr */
    mov     r5, r1                  /* want_page */
    movs    r6, #0                  /* quarter offset: 0, 1024, 2048, 3072 */
.Lph_q:
    adds    r0, r4, r6
    ldr     r1, =verify_buf
    mov     r2, #1024
    bl      flash_read
    ldr     r0, =verify_buf
    adds    r1, r5, r6
    mov     r2, #1024
1:  subs    r2, r2, #4
    ldr     r3, [r0, r2]
    ldr     r7, [r1, r2]
    cmp     r3, r7
    bne     .Lph_no
    cmp     r2, #0
    bne     1b
    adds    r6, r6, #1024
    cmp     r6, #PAGE_SIZE
    blo     .Lph_q
    movs    r0, #1
    pop     {r4-r7, pc}
.Lph_no:
    movs    r0, #0
    pop     {r4-r7, pc}
    .size page_holds, . - page_holds

/* u32 copy_page(u32 to_addr, u32 from_addr) -> 1=ok, 0=err */
    .thumb_func
    .type copy_page, %function
copy_page:
    push    {r4-r5, lr}
    mov     r4, r0                  /* to */
    mov     r5, r1                  /* from */
    bl      wdt_feed
    mov     r0, r5
    ldr     r1, =page_buf
    mov     r2, #PAGE_SIZE
    bl      flash_read
    mov     r0, r4
    ldr     r1, =page_buf
    bl      page_holds
    cbnz    r0, 1f
    mov     r0, r4
    bl      flash_erase
    mov     r0, r4
    ldr     r1, =page_buf
    mov     r2, #PAGE_SIZE
    bl      flash_write
    mov     r0, r4
    ldr     r1, =page_buf
    bl      page_holds
    pop     {r4-r5, pc}
1:  movs    r0, #1
    pop     {r4-r5, pc}
    .size copy_page, . - copy_page

/* ============================================================================
 * Compact Inline SHA-256 (streams QSPI flash via dma_tmp[256] for image_ok)
 * ============================================================================ */
    .thumb_func
    .type inst_sha256_compress, %function
inst_sha256_compress:
    push    {r4-r11, lr}
    sub     sp, sp, #268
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
    ror     r5, r4, #7; eor r5, r5, r4, ror #18; eor r5, r5, r4, lsr #3
    ldr     r6, [r2, #-8]
    ror     r7, r6, #17; eor r7, r7, r6, ror #19; eor r7, r7, r6, lsr #10
    ldr     r4, [r2, #-64]; ldr r6, [r2, #-28]
    add     r4, r4, r5; add r4, r4, r6; add r4, r4, r7
    str     r4, [r2], #4
    subs    r3, r3, #1
    bne     2b
    ldr     r0, [sp, #256]
    ldr     r4, [r0,#0];  ldr r5, [r0,#4];  ldr r6, [r0,#8];  ldr r7, [r0,#12]
    ldr     r8, [r0,#16]; ldr r9, [r0,#20]; ldr r10,[r0,#24]; ldr r11,[r0,#28]
    mov     r12, sp
    ldr     lr, =.Lsha256_k
3:  ldr     r0, [r12], #4; ldr r1, [lr], #4
    add     r0, r0, r1; add r0, r0, r11
    ror     r1, r8, #6; eor r1, r1, r8, ror #11; eor r1, r1, r8, ror #25
    add     r0, r0, r1
    and     r1, r8, r9; bic r2, r10, r8; eor r1, r1, r2
    add     r0, r0, r1
    ror     r1, r4, #2; eor r1, r1, r4, ror #13; eor r1, r1, r4, ror #22
    and     r2, r4, r5; and r3, r4, r6; orr r2, r2, r3; and r3, r5, r6; orr r2, r2, r3
    add     r1, r1, r2
    mov     r11, r10; mov r10, r9; mov r9, r8; add r8, r7, r0
    mov     r7, r6; mov r6, r5; mov r5, r4; add r4, r0, r1
    add     r0, sp, #256
    cmp     r12, r0
    bne     3b
    ldr     r0, [sp, #256]
    ldr     r1, [r0,#0];  add r1, r1, r4;  str r1, [r0,#0]
    ldr     r1, [r0,#4];  add r1, r1, r5;  str r1, [r0,#4]
    ldr     r1, [r0,#8];  add r1, r1, r6;  str r1, [r0,#8]
    ldr     r1, [r0,#12]; add r1, r1, r7;  str r1, [r0,#12]
    ldr     r1, [r0,#16]; add r1, r1, r8;  str r1, [r0,#16]
    ldr     r1, [r0,#20]; add r1, r1, r9;  str r1, [r0,#20]
    ldr     r1, [r0,#24]; add r1, r1, r10; str r1, [r0,#24]
    ldr     r1, [r0,#28]; add r1, r1, r11; str r1, [r0,#28]
    add     sp, sp, #268
    pop     {r4-r11, pc}
    .size inst_sha256_compress, . - inst_sha256_compress

/* u32 verify_staged_image(u32 total) -> 1=ok, 0=invalid */
    .thumb_func
    .type verify_staged_image, %function
verify_staged_image:
    push    {r4-r8, lr}
    subs    r4, r0, #TRAILER_LEN    /* app_len */
    ldr     r0, =STAGING_ADDR
    adds    r0, r0, r4
    ldr     r1, =rec_buf
    movs    r2, #TRAILER_LEN
    bl      flash_read

    ldr     r5, =rec_buf
    ldr     r0, [r5, #0]; movw r1, #0x434D; movt r1, #0x5352; cmp r0, r1; bne .Lvsi_no
    ldr     r0, [r5, #4]; movw r1, #0x4E2D; movt r1, #0x4652; cmp r0, r1; bne .Lvsi_no
    ldr     r0, [r5, #8]; cmp r0, r4; bne .Lvsi_no
    ldr     r0, [r5, #12]; ldr r1, =APP_START; cmp r0, r1; bne .Lvsi_no
    ldr     r0, [r5, #16]; ldr r1, =CHIP_NRF52840; cmp r0, r1; bne .Lvsi_no

    /* Init SHA-256 */
    ldr     r6, =sha_ctx
    ldr     r0, =.Lsha256_iv
    movs    r1, #0
1:  ldr     r2, [r0, r1]
    str     r2, [r6, r1]
    adds    r1, r1, #4
    cmp     r1, #32
    blo     1b

    /* Stream STAGING_ADDR[0..app_len) in 64-byte blocks via dma_tmp */
    movs    r7, #0                  /* off */
2:  subs    r0, r4, r7
    cmp     r0, #64
    blo     3f
    lsls    r0, r7, #20
    it      eq
    bleq    wdt_feed
    ldr     r0, =STAGING_ADDR
    adds    r0, r0, r7
    ldr     r1, =dma_tmp
    movs    r2, #64
    bl      flash_read
    mov     r0, r6
    ldr     r1, =dma_tmp
    bl      inst_sha256_compress
    adds    r7, r7, #64
    b       2b

3:  /* Final padding block */
    ldr     r8, =dma_tmp
    movs    r1, #0
    movs    r2, #0
4:  str     r2, [r8, r1]
    adds    r1, r1, #4
    cmp     r1, #64
    blo     4b
    subs    r1, r4, r7              /* rem (multiple of 4, 0..60) */
    cbz     r1, 5f
    push    {r1, r12}
    ldr     r0, =STAGING_ADDR
    adds    r0, r0, r7
    mov     r2, r1
    mov     r1, r8
    bl      flash_read
    pop     {r1, r12}
5:  movs    r2, #0x80
    strb    r2, [r8, r1]
    cmp     r1, #56
    blo     6f
    mov     r0, r6
    mov     r1, r8
    bl      inst_sha256_compress
    movs    r1, #0
    movs    r2, #0
7:  str     r2, [r8, r1]
    adds    r1, r1, #4
    cmp     r1, #64
    blo     7b
6:  lsls    r1, r4, #3
    lsrs    r2, r4, #29
    rev     r2, r2
    rev     r1, r1
    str     r2, [r8, #56]
    str     r1, [r8, #60]
    mov     r0, r6
    mov     r1, r8
    bl      inst_sha256_compress

    /* Compare digest to rec_buf[32..64] */
    movs    r1, #0
8:  ldr     r2, [r6, r1]
    rev     r2, r2
    adds    r3, r1, #32
    ldr     r0, [r5, r3]
    cmp     r2, r0
    bne     .Lvsi_no
    adds    r1, r1, #4
    cmp     r1, #32
    blo     8b
    movs    r0, #1
    pop     {r4-r8, pc}
.Lvsi_no:
    movs    r0, #0
    pop     {r4-r8, pc}
    .size verify_staged_image, . - verify_staged_image

/* ============================================================================
 * do_restore(): restore SAVED_FIRST (QSPI) -> APP_START (internal) if valid app
 * Returns 0 = Kept, 1 = Broken
 * ============================================================================ */
    .thumb_func
    .type do_restore, %function
do_restore:
    push    {r4, lr}
    ldr     r0, =SAVED_FIRST
    ldr     r1, =rec_buf
    movs    r2, #8
    bl      flash_read
    ldr     r4, =rec_buf
    ldr     r0, [r4, #0]            /* sp */
    ldr     r1, [r4, #4]            /* reset */
    bic     r1, r1, #1
    ldr     r2, =0x20000000; cmp r0, r2; blo 1f
    ldr     r2, =0x20040000; cmp r0, r2; bhi 1f
    ldr     r2, =APP_START;  cmp r1, r2; blo 1f
    ldr     r2, =APP_END;    cmp r1, r2; bhs 1f

    ldr     r0, =APP_START
    ldr     r1, =SAVED_FIRST
    bl      copy_page
    cbz     r0, 1f
    movs    r0, #0                  /* Kept */
    pop     {r4, pc}
1:  movs    r0, #1                  /* Broken */
    pop     {r4, pc}
    .size do_restore, . - do_restore

/* ============================================================================
 * Reset_Handler: Entry Point (0x000ED000)
 * ============================================================================ */
    .global Reset_Handler
    .thumb_func
    .type Reset_Handler, %function
Reset_Handler:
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
    /* Blue LED P0.14 ON (active low) */
    ldr     r4, =NRF_P0_BASE
    movs    r0, #1
    lsls    r0, r0, #14
    str     r0, [r4, #GPIO_OUTCLR]
    movs    r1, #1
    str     r1, [r4, #(GPIO_PIN_CNF + 14 * 4)]

    /* Initialize QSPI peripheral & external flash */
    bl      qspi_init

    /* Read MCRS-IN2 request header (24 bytes) from QSPI RECORD_ADDR */
    ldr     r0, =RECORD_ADDR
    ldr     r1, =rec_buf
    movs    r2, #24
    bl      flash_read

    ldr     r5, =rec_buf
    ldr     r0, [r5, #0]; movw r1, #0x434D; movt r1, #0x5352; cmp r0, r1; bne .Lte_restore
    ldr     r0, [r5, #4]; movw r1, #0x492D; movt r1, #0x324E; cmp r0, r1; bne .Lte_restore

    ldr     r6, [r5, #8]            /* total */
    ldr     r0, [r5, #12]; mvn r1, r6; cmp r0, r1; bne .Lte_restore
    ldr     r7, [r5, #16]           /* running */
    ldr     r0, [r5, #20]; mvn r1, r7; cmp r0, r1; bne .Lte_restore
    tst     r6, #3; bne .Lte_restore
    ldr     r0, =(PAGE_SIZE + TRAILER_LEN); cmp r6, r0; blo .Lte_restore
    ldr     r0, =(APP_END - APP_START)
    cmp     r6, r0; bhi .Lte_restore
    cmp     r7, r0; bhi .Lte_restore

    /* m = max(ceil(total/4096), ceil(running/4096)); steps = 3 * m */
    subs    r8, r6, #1
    lsrs    r8, r8, #12
    adds    r8, r8, #1
    cbz     r7, 3f
    subs    r0, r7, #1
    lsrs    r0, r0, #12
    adds    r0, r0, #1
    cmp     r0, r8
    it      hi
    movhi   r8, r0                  /* m */
3:  add     r9, r8, r8, lsl #1      /* steps = 3 * m */

    /* Read step log from QSPI LOG_ADDR into log_buf */
    ldr     r0, =LOG_ADDR
    ldr     r1, =log_buf
    lsls    r2, r9, #2
    bl      flash_read

    ldr     r4, =log_buf
    movs    r10, #0                 /* done */
4:  cmp     r10, r9
    bhs     .Lte_ok
    ldr     r0, [r4, r10, lsl #2]
    cbnz    r0, 5f
    adds    r10, r10, #1
    b       4b

5:  /* Verify staged MCRS-NRF trailer + SHA-256 before step 0 */
    cmp     r10, #0
    bne     .Lte_loop
    mov     r0, r6
    bl      verify_staged_image
    cmp     r0, #0
    beq     .Lte_restore

.Lte_loop:
    cmp     r10, r9
    bhs     .Lte_ok
    /* 3-phase QSPI <-> internal page swap (exact t-echo/installer/src/lib.rs:94-111) */
    subs    r2, r8, #1              /* moves = m - 1 */
    cmp     r10, r2
    bhs     .Lte_p2
    subs    r3, r2, r10             /* k = m - 1 - s */
    ldr     r12, =STAGING_ADDR
    add     r1, r12, r3, lsl #12
    adds    r0, r1, #PAGE_SIZE
    b       .Lte_cp

.Lte_p2:
    add     r3, r2, r2, lsl #1      /* 3 * moves */
    cmp     r10, r3
    bhs     .Lte_p3
    subs    r3, r10, r2             /* d = s - moves */
    lsrs    r12, r3, #1
    adds    r12, r12, #1            /* k = 1 + d/2 */
    tst     r3, #1
    bne     .Lte_p2_odd
    ldr     r0, =STAGING_ADDR
    add     r0, r0, r12, lsl #12
    ldr     r1, =APP_START
    add     r1, r1, r12, lsl #12
    b       .Lte_cp
.Lte_p2_odd:
    ldr     r0, =APP_START
    add     r0, r0, r12, lsl #12
    adds    r12, r12, #1
    ldr     r1, =STAGING_ADDR
    add     r1, r1, r12, lsl #12
    b       .Lte_cp

.Lte_p3:
    subs    r3, r10, r3
    cbnz    r3, .Lte_p3_1
    ldr     r1, =STAGING_ADDR
    add     r0, r1, r8, lsl #12
    b       .Lte_cp
.Lte_p3_1:
    cmp     r3, #1
    bne     .Lte_p3_2
    ldr     r0, =STAGING_ADDR
    ldr     r1, =SAVED_FIRST
    b       .Lte_cp
.Lte_p3_2:
    ldr     r0, =APP_START
    ldr     r1, =STAGING_ADDR
    add     r1, r1, r8, lsl #12

.Lte_cp:
    bl      copy_page
    cbz     r0, .Lte_broken

    /* Log step completion (write 0 word to LOG_ADDR + 4*s via RAM zero word) */
    ldr     r1, =dma_tmp
    movs    r0, #0
    str     r0, [r1]
    ldr     r0, =LOG_ADDR
    add     r0, r0, r10, lsl #2
    movs    r2, #4
    bl      flash_write
    adds    r10, r10, #1
    b       .Lte_loop

.Lte_ok:
    movs    r5, #0
    b       .Lte_finish
.Lte_restore:
    bl      do_restore
    mov     r5, r0
    b       .Lte_finish
.Lte_broken:
    movs    r5, #1

.Lte_finish:
    /* Blue LED P0.14 OFF (active low -> OUTSET) */
    ldr     r4, =NRF_P0_BASE
    movs    r0, #1
    lsls    r0, r0, #14
    str     r0, [r4, #GPIO_OUTSET]

    cmp     r5, #0
    ite     eq
    moveq   r0, #0
    movne   r0, #DFU_MAGIC_UF2
    b       sys_reset
    .size Reset_Handler, . - Reset_Handler
